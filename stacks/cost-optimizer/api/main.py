#!/usr/bin/env python3
"""
API Cost Manager - Central cost tracking and optimization service
Handles real-time cost tracking, model switching, and ML-driven optimization
"""

import asyncio
import json
import logging
import os
import time
from datetime import datetime, timedelta
from decimal import Decimal
from typing import Dict, List, Optional, Any
from contextlib import asynccontextmanager

import asyncpg
import redis.asyncio as redis
from fastapi import FastAPI, HTTPException, Depends, BackgroundTasks, WebSocket, WebSocketDisconnect
from fastapi.middleware.cors import CORSMiddleware
from fastapi.security import HTTPBearer, HTTPAuthorizationCredentials
from pydantic import BaseModel, Field
import httpx
import tiktoken
from prometheus_client import Counter, Histogram, Gauge, generate_latest
from prometheus_client.exposition import CONTENT_TYPE_LATEST

# Configure logging
logging.basicConfig(level=logging.INFO)
logger = logging.getLogger(__name__)

# Prometheus metrics
api_calls_total = Counter('api_calls_total', 'Total API calls', ['provider', 'model', 'endpoint'])
api_cost_total = Counter('api_cost_total', 'Total API costs in USD', ['provider', 'model'])
api_tokens_total = Counter('api_tokens_total', 'Total tokens used', ['provider', 'model', 'type'])
api_response_time = Histogram('api_response_time_seconds', 'API response time', ['provider', 'model'])
active_budget_gauge = Gauge('active_budget_remaining', 'Remaining budget', ['period'])
model_performance_score = Gauge('model_performance_score', 'Model performance score', ['provider', 'model'])

# Pydantic models
class APIRequest(BaseModel):
    """Represents a single API request to an LLM."""
    provider: str
    model: str
    endpoint: str
    prompt_tokens: int
    completion_tokens: Optional[int] = 0
    total_tokens: int
    cost: Decimal
    response_time: float
    quality_score: Optional[float] = None
    user_id: Optional[str] = None
    session_id: Optional[str] = None
    metadata: Optional[Dict[str, Any]] = None

class ModelSwitchRequest(BaseModel):
    """Represents a request for a model recommendation."""
    current_model: str
    target_task: str
    context_length: int
    budget_constraint: Optional[Decimal] = None
    performance_requirement: Optional[float] = None
    user_id: Optional[str] = None

class ModelRecommendation(BaseModel):
    """Represents a model recommendation response."""
    recommended_model: str
    provider: str
    estimated_cost: Decimal
    expected_performance: float
    confidence: float
    reasoning: str
    alternatives: List[Dict[str, Any]]

class BudgetAlert(BaseModel):
    """Represents a budget alert."""
    alert_type: str
    severity: str
    current_spend: Decimal
    budget_limit: Decimal
    period: str
    projected_overage: Optional[Decimal] = None
    recommended_actions: List[str]

class CostOptimizationSettings(BaseModel):
    """Represents the settings for cost optimization."""
    monthly_budget: Decimal
    alert_threshold: float = 0.8
    auto_switch_enabled: bool = True
    preferred_providers: List[str] = []
    max_cost_per_request: Optional[Decimal] = None
    performance_weight: float = 0.6
    cost_weight: float = 0.4

# Model pricing configuration (per 1K tokens)
MODEL_PRICING = {
    'openai': {
        'gpt-4': {'input': 0.03, 'output': 0.06},
        'gpt-4-turbo': {'input': 0.01, 'output': 0.03},
        'gpt-3.5-turbo': {'input': 0.0015, 'output': 0.002},
        'gpt-3.5-turbo-16k': {'input': 0.003, 'output': 0.004},
    },
    'anthropic': {
        'claude-3-opus': {'input': 0.015, 'output': 0.075},
        'claude-3-sonnet': {'input': 0.003, 'output': 0.015},
        'claude-3-haiku': {'input': 0.00025, 'output': 0.00125},
    },
    'google': {
        'gemini-pro': {'input': 0.0005, 'output': 0.0015},
        'gemini-pro-vision': {'input': 0.00025, 'output': 0.0005},
    },
    'cohere': {
        'command': {'input': 0.0015, 'output': 0.002},
        'command-light': {'input': 0.0003, 'output': 0.0006},
    }
}

# IDE Integration configurations
IDE_CONFIGS = {
    'cursor': {
        'webhook_endpoint': '/ide/cursor/webhook',
        'supported_events': ['completion', 'chat', 'edit', 'explain'],
        'cost_tracking': True,
        'real_time_optimization': True
    },
    'windsurf': {
        'webhook_endpoint': '/ide/windsurf/webhook',
        'supported_events': ['completion', 'chat', 'refactor', 'debug'],
        'cost_tracking': True,
        'real_time_optimization': True
    },
    'vscode': {
        'webhook_endpoint': '/ide/vscode/webhook',
        'supported_events': ['completion', 'chat', 'copilot'],
        'cost_tracking': True,
        'real_time_optimization': False
    }
}

class CostManager:
    """Manages all cost tracking, optimization, and recommendation logic."""
    def __init__(self):
        self.db_pool = None
        self.redis_client = None
        self.ml_optimizer_client = None
        self.active_websockets = set()
        
    async def initialize(self):
        """Initializes database connections, Redis, and the ML optimizer client."""
        try:
            # PostgreSQL connection
            self.db_pool = await asyncpg.create_pool(
                os.getenv('DATABASE_URL'),
                min_size=5,
                max_size=20,
                command_timeout=60
            )
            
            # Redis connection
            self.redis_client = redis.from_url(
                os.getenv('REDIS_URL', 'redis://localhost:6379/0'),
                decode_responses=True
            )
            
            # HTTP client for ML optimizer
            self.ml_optimizer_client = httpx.AsyncClient(
                base_url=os.getenv('ML_OPTIMIZER_URL', 'http://localhost:8092'),
                timeout=30.0
            )
            
            # Initialize database schema
            await self.setup_database()
            
            logger.info("Cost Manager initialized successfully")
            
        except Exception as e:
            logger.error(f"Failed to initialize Cost Manager: {e}")
            raise

    async def setup_database(self):
        """Sets up the database schema for cost tracking, including tables and indexes."""
        async with self.db_pool.acquire() as conn:
            # Create tables if they don't exist
            await conn.execute("""
                CREATE TABLE IF NOT EXISTS api_requests (
                    id SERIAL PRIMARY KEY,
                    timestamp TIMESTAMPTZ DEFAULT NOW(),
                    provider VARCHAR(50) NOT NULL,
                    model VARCHAR(100) NOT NULL,
                    endpoint VARCHAR(100) NOT NULL,
                    prompt_tokens INTEGER NOT NULL,
                    completion_tokens INTEGER DEFAULT 0,
                    total_tokens INTEGER NOT NULL,
                    cost DECIMAL(10,8) NOT NULL,
                    response_time FLOAT NOT NULL,
                    quality_score FLOAT,
                    user_id VARCHAR(100),
                    session_id VARCHAR(100),
                    metadata JSONB
                );
                
                CREATE TABLE IF NOT EXISTS cost_budgets (
                    id SERIAL PRIMARY KEY,
                    user_id VARCHAR(100),
                    period_type VARCHAR(20) NOT NULL DEFAULT 'monthly',
                    budget_limit DECIMAL(10,2) NOT NULL,
                    current_spend DECIMAL(10,2) DEFAULT 0,
                    alert_threshold FLOAT DEFAULT 0.8,
                    auto_switch_enabled BOOLEAN DEFAULT true,
                    created_at TIMESTAMPTZ DEFAULT NOW(),
                    updated_at TIMESTAMPTZ DEFAULT NOW()
                );
                
                CREATE TABLE IF NOT EXISTS model_performance (
                    id SERIAL PRIMARY KEY,
                    provider VARCHAR(50) NOT NULL,
                    model VARCHAR(100) NOT NULL,
                    task_type VARCHAR(50) NOT NULL,
                    performance_score FLOAT NOT NULL,
                    cost_per_token DECIMAL(10,8) NOT NULL,
                    average_response_time FLOAT NOT NULL,
                    success_rate FLOAT NOT NULL,
                    updated_at TIMESTAMPTZ DEFAULT NOW()
                );
                
                CREATE TABLE IF NOT EXISTS cost_alerts (
                    id SERIAL PRIMARY KEY,
                    user_id VARCHAR(100),
                    alert_type VARCHAR(50) NOT NULL,
                    severity VARCHAR(20) NOT NULL,
                    message TEXT NOT NULL,
                    data JSONB,
                    acknowledged BOOLEAN DEFAULT false,
                    created_at TIMESTAMPTZ DEFAULT NOW()
                );
                
                -- Create hypertables for time-series data (TimescaleDB)
                SELECT create_hypertable('api_requests', 'timestamp', if_not_exists => TRUE);
                
                -- Create indexes for performance
                CREATE INDEX IF NOT EXISTS idx_api_requests_provider_model ON api_requests(provider, model);
                CREATE INDEX IF NOT EXISTS idx_api_requests_timestamp ON api_requests(timestamp DESC);
                CREATE INDEX IF NOT EXISTS idx_api_requests_user_session ON api_requests(user_id, session_id);
                CREATE INDEX IF NOT EXISTS idx_cost_budgets_user ON cost_budgets(user_id);
                CREATE INDEX IF NOT EXISTS idx_model_performance_provider_model ON model_performance(provider, model);
            """)

    async def track_api_request(self, request: APIRequest) -> Dict[str, Any]:
        """
        Tracks an API request, updates Prometheus metrics, stores it in the database,
        and broadcasts updates via WebSocket.

        Args:
            request: The APIRequest object containing details of the request.

        Returns:
            A dictionary confirming that the request was tracked.
        """
        try:
            # Update Prometheus metrics
            api_calls_total.labels(
                provider=request.provider,
                model=request.model,
                endpoint=request.endpoint
            ).inc()
            
            api_cost_total.labels(
                provider=request.provider,
                model=request.model
            ).inc(float(request.cost))
            
            api_tokens_total.labels(
                provider=request.provider,
                model=request.model,
                type='prompt'
            ).inc(request.prompt_tokens)
            
            if request.completion_tokens:
                api_tokens_total.labels(
                    provider=request.provider,
                    model=request.model,
                    type='completion'
                ).inc(request.completion_tokens)
            
            api_response_time.labels(
                provider=request.provider,
                model=request.model
            ).observe(request.response_time)
            
            # Store in database
            async with self.db_pool.acquire() as conn:
                request_id = await conn.fetchval("""
                    INSERT INTO api_requests 
                    (provider, model, endpoint, prompt_tokens, completion_tokens, 
                     total_tokens, cost, response_time, quality_score, user_id, session_id, metadata)
                    VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12)
                    RETURNING id
                """, request.provider, request.model, request.endpoint,
                request.prompt_tokens, request.completion_tokens, request.total_tokens,
                request.cost, request.response_time, request.quality_score,
                request.user_id, request.session_id, request.metadata)
            
            # Update budget tracking
            await self.update_budget_tracking(request.user_id, request.cost)
            
            # Cache recent request for ML optimization
            await self.redis_client.lpush(
                f"recent_requests:{request.user_id or 'global'}",
                json.dumps({
                    'id': request_id,
                    'provider': request.provider,
                    'model': request.model,
                    'cost': str(request.cost),
                    'quality_score': request.quality_score,
                    'response_time': request.response_time,
                    'timestamp': datetime.utcnow().isoformat()
                })
            )
            
            # Keep only last 100 requests in cache
            await self.redis_client.ltrim(f"recent_requests:{request.user_id or 'global'}", 0, 99)
            
            # Send real-time updates to connected WebSocket clients
            await self.broadcast_cost_update({
                'type': 'api_request',
                'data': {
                    'provider': request.provider,
                    'model': request.model,
                    'cost': str(request.cost),
                    'tokens': request.total_tokens,
                    'timestamp': datetime.utcnow().isoformat()
                }
            })
            
            return {
                'request_id': request_id,
                'tracked': True,
                'timestamp': datetime.utcnow().isoformat()
            }
            
        except Exception as e:
            logger.error(f"Failed to track API request: {e}")
            raise HTTPException(status_code=500, detail="Failed to track API request")

    async def get_model_recommendation(self, switch_request: ModelSwitchRequest) -> ModelRecommendation:
        """
        Gets an ML-driven model recommendation for the optimal cost/performance balance.

        Args:
            switch_request: The ModelSwitchRequest object containing the context for the recommendation.

        Returns:
            A ModelRecommendation object with the suggested model and alternatives.
        """
        try:
            # Get ML recommendation from optimizer service
            async with self.ml_optimizer_client as client:
                response = await client.post('/recommend', json=switch_request.dict())
                ml_recommendation = response.json()
            
            # Get current model performance data
            async with self.db_pool.acquire() as conn:
                performance_data = await conn.fetch("""
                    SELECT provider, model, 
                           AVG(performance_score) as avg_performance,
                           AVG(cost / total_tokens * 1000) as cost_per_1k_tokens,
                           AVG(response_time) as avg_response_time,
                           COUNT(*) as usage_count
                    FROM api_requests 
                    WHERE timestamp >= NOW() - INTERVAL '7 days'
                      AND quality_score IS NOT NULL
                    GROUP BY provider, model
                    ORDER BY avg_performance DESC, cost_per_1k_tokens ASC
                """)
            
            # Calculate recommendation based on ML output and historical data
            best_model = ml_recommendation.get('model', switch_request.current_model)
            provider = ml_recommendation.get('provider', 'openai')
            
            # Get cost estimate
            estimated_cost = self.estimate_request_cost(
                provider=provider,
                model=best_model,
                context_length=switch_request.context_length
            )
            
            # Calculate expected performance based on historical data
            expected_performance = ml_recommendation.get('expected_performance', 0.8)
            confidence = ml_recommendation.get('confidence', 0.7)
            
            # Generate alternatives
            alternatives = []
            for row in performance_data[:3]:  # Top 3 alternatives
                if f"{row['provider']}:{row['model']}" != f"{provider}:{best_model}":
                    alt_cost = self.estimate_request_cost(
                        provider=row['provider'],
                        model=row['model'],
                        context_length=switch_request.context_length
                    )
                    alternatives.append({
                        'provider': row['provider'],
                        'model': row['model'],
                        'estimated_cost': str(alt_cost),
                        'expected_performance': float(row['avg_performance'] or 0.7),
                        'avg_response_time': float(row['avg_response_time'] or 1.0)
                    })
            
            reasoning = ml_recommendation.get('reasoning', 
                f"Selected based on optimal cost/performance ratio for task: {switch_request.target_task}")
            
            return ModelRecommendation(
                recommended_model=best_model,
                provider=provider,
                estimated_cost=estimated_cost,
                expected_performance=expected_performance,
                confidence=confidence,
                reasoning=reasoning,
                alternatives=alternatives
            )
            
        except Exception as e:
            logger.error(f"Failed to get model recommendation: {e}")
            # Fallback to simple cost-based recommendation
            return await self.get_fallback_recommendation(switch_request)

    def estimate_request_cost(self, provider: str, model: str, context_length: int, 
                            completion_length: int = 150) -> Decimal:
        """
        Estimates the cost of a request based on token counts and model pricing.

        Args:
            provider: The model provider (e.g., 'openai').
            model: The model name (e.g., 'gpt-4').
            context_length: The number of tokens in the prompt.
            completion_length: The estimated number of tokens in the completion.

        Returns:
            The estimated cost of the request as a Decimal.
        """
        try:
            pricing = MODEL_PRICING.get(provider, {}).get(model, {'input': 0.01, 'output': 0.02})
            
            input_cost = Decimal(str(pricing['input'])) * Decimal(context_length) / 1000
            output_cost = Decimal(str(pricing['output'])) * Decimal(completion_length) / 1000
            
            return input_cost + output_cost
            
        except Exception:
            # Fallback to average pricing
            return Decimal('0.01')

    async def broadcast_cost_update(self, message: Dict[str, Any]):
        """
        Broadcasts a message to all connected WebSocket clients.

        Args:
            message: The message to broadcast as a dictionary.
        """
        if self.active_websockets:
            disconnected = set()
            for websocket in self.active_websockets:
                try:
                    await websocket.send_json(message)
                except Exception:
                    disconnected.add(websocket)
            
            # Remove disconnected websockets
            self.active_websockets -= disconnected

# Initialize cost manager
cost_manager = CostManager()

@asynccontextmanager
async def lifespan(app: FastAPI):
    """
    Handles the startup and shutdown logic for the FastAPI application.
    """
    # Startup
    await cost_manager.initialize()
    yield
    # Shutdown
    if cost_manager.db_pool:
        await cost_manager.db_pool.close()
    if cost_manager.redis_client:
        await cost_manager.redis_client.close()
    if cost_manager.ml_optimizer_client:
        await cost_manager.ml_optimizer_client.aclose()

# Create FastAPI app
app = FastAPI(
    title="API Cost Manager",
    description="Advanced API cost tracking, optimization, and model switching",
    version="1.0.0",
    lifespan=lifespan
)

# Add CORS middleware
app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)

# Security
security = HTTPBearer()

@app.get("/health")
async def health_check():
    """Provides a health check endpoint for monitoring."""
    return {
        "status": "healthy",
        "timestamp": datetime.utcnow().isoformat(),
        "version": "1.0.0"
    }

@app.post("/api/v1/track")
async def track_request(request: APIRequest):
    """Endpoint to track an API request for cost and performance analysis."""
    return await cost_manager.track_api_request(request)

@app.post("/api/v1/recommend", response_model=ModelRecommendation)
async def recommend_model(switch_request: ModelSwitchRequest):
    """Endpoint to get an intelligent model recommendation."""
    return await cost_manager.get_model_recommendation(switch_request)

@app.get("/api/v1/costs/summary")
async def get_cost_summary(
    user_id: Optional[str] = None,
    period: str = "24h",
    credentials: HTTPAuthorizationCredentials = Depends(security)
):
    """
    Endpoint to get a summary of API costs over a specified period.

    Args:
        user_id: The ID of the user to filter costs for (optional).
        period: The time period for the summary (e.g., '24h', '7d', '30d').
        credentials: The authentication credentials.

    Returns:
        A summary of costs, broken down by provider and model.
    """
    try:
        # Parse period
        if period == "24h":
            start_time = datetime.utcnow() - timedelta(hours=24)
        elif period == "7d":
            start_time = datetime.utcnow() - timedelta(days=7)
        elif period == "30d":
            start_time = datetime.utcnow() - timedelta(days=30)
        else:
            start_time = datetime.utcnow() - timedelta(hours=24)
        
        async with cost_manager.db_pool.acquire() as conn:
            # Get cost summary
            query = """
                SELECT 
                    provider,
                    model,
                    COUNT(*) as request_count,
                    SUM(cost) as total_cost,
                    SUM(total_tokens) as total_tokens,
                    AVG(response_time) as avg_response_time,
                    AVG(quality_score) as avg_quality
                FROM api_requests 
                WHERE timestamp >= $1
            """
            params = [start_time]
            
            if user_id:
                query += " AND user_id = $2"
                params.append(user_id)
            
            query += " GROUP BY provider, model ORDER BY total_cost DESC"
            
            results = await conn.fetch(query, *params)
            
            # Calculate totals
            total_cost = sum(row['total_cost'] for row in results)
            total_requests = sum(row['request_count'] for row in results)
            total_tokens = sum(row['total_tokens'] for row in results)
            
            return {
                "period": period,
                "total_cost": str(total_cost),
                "total_requests": total_requests,
                "total_tokens": total_tokens,
                "breakdown": [
                    {
                        "provider": row['provider'],
                        "model": row['model'],
                        "request_count": row['request_count'],
                        "total_cost": str(row['total_cost']),
                        "total_tokens": row['total_tokens'],
                        "avg_response_time": float(row['avg_response_time'] or 0),
                        "avg_quality": float(row['avg_quality'] or 0)
                    }
                    for row in results
                ]
            }
            
    except Exception as e:
        logger.error(f"Failed to get cost summary: {e}")
        raise HTTPException(status_code=500, detail="Failed to get cost summary")

@app.websocket("/ws/costs")
async def websocket_endpoint(websocket: WebSocket):
    """WebSocket endpoint for receiving real-time cost updates."""
    await websocket.accept()
    cost_manager.active_websockets.add(websocket)
    
    try:
        # Send initial status
        await websocket.send_json({
            "type": "connection",
            "status": "connected",
            "timestamp": datetime.utcnow().isoformat()
        })
        
        # Keep connection alive
        while True:
            try:
                # Wait for client messages (ping/pong)
                message = await asyncio.wait_for(websocket.receive_json(), timeout=30.0)
                
                if message.get("type") == "ping":
                    await websocket.send_json({
                        "type": "pong",
                        "timestamp": datetime.utcnow().isoformat()
                    })
                    
            except asyncio.TimeoutError:
                # Send heartbeat
                await websocket.send_json({
                    "type": "heartbeat",
                    "timestamp": datetime.utcnow().isoformat()
                })
                
    except WebSocketDisconnect:
        pass
    except Exception as e:
        logger.error(f"WebSocket error: {e}")
    finally:
        cost_manager.active_websockets.discard(websocket)

# IDE Integration endpoints
@app.post("/ide/cursor/webhook")
async def cursor_webhook(request: Dict[str, Any]):
    """Webhook endpoint for receiving events from the Cursor IDE."""
    try:
        event_type = request.get('event', 'completion')
        
        # Extract relevant data
        if event_type == 'completion':
            # Track completion request
            api_request = APIRequest(
                provider=request.get('provider', 'openai'),
                model=request.get('model', 'gpt-3.5-turbo'),
                endpoint='completion',
                prompt_tokens=request.get('prompt_tokens', 0),
                completion_tokens=request.get('completion_tokens', 0),
                total_tokens=request.get('total_tokens', 0),
                cost=Decimal(str(request.get('cost', 0))),
                response_time=request.get('response_time', 0),
                quality_score=request.get('quality_score'),
                user_id=request.get('user_id', 'cursor_user'),
                session_id=request.get('session_id'),
                metadata={'ide': 'cursor', 'event_type': event_type}
            )
            
            await cost_manager.track_api_request(api_request)
            
            # Get recommendation for next request if enabled
            if request.get('get_recommendation', False):
                switch_request = ModelSwitchRequest(
                    current_model=request.get('model', 'gpt-3.5-turbo'),
                    target_task=request.get('task', 'completion'),
                    context_length=request.get('context_length', 1000),
                    user_id=request.get('user_id', 'cursor_user')
                )
                
                recommendation = await cost_manager.get_model_recommendation(switch_request)
                return {
                    'tracked': True,
                    'recommendation': recommendation.dict()
                }
        
        return {'tracked': True}
        
    except Exception as e:
        logger.error(f"Cursor webhook error: {e}")
        raise HTTPException(status_code=500, detail="Failed to process Cursor webhook")

@app.post("/ide/windsurf/webhook") 
async def windsurf_webhook(request: Dict[str, Any]):
    """Webhook endpoint for receiving events from the Windsurf IDE."""
    try:
        event_type = request.get('event', 'completion')
        
        # Similar processing as Cursor but with Windsurf-specific handling
        api_request = APIRequest(
            provider=request.get('provider', 'anthropic'),
            model=request.get('model', 'claude-3-sonnet'),
            endpoint=event_type,
            prompt_tokens=request.get('prompt_tokens', 0),
            completion_tokens=request.get('completion_tokens', 0),
            total_tokens=request.get('total_tokens', 0),
            cost=Decimal(str(request.get('cost', 0))),
            response_time=request.get('response_time', 0),
            quality_score=request.get('quality_score'),
            user_id=request.get('user_id', 'windsurf_user'),
            session_id=request.get('session_id'),
            metadata={'ide': 'windsurf', 'event_type': event_type}
        )
        
        return await cost_manager.track_api_request(api_request)
        
    except Exception as e:
        logger.error(f"Windsurf webhook error: {e}")
        raise HTTPException(status_code=500, detail="Failed to process Windsurf webhook")

@app.get("/metrics")
async def get_metrics():
    """Endpoint for exposing Prometheus metrics."""
    return generate_latest().decode('utf-8')

if __name__ == "__main__":
    import uvicorn
    uvicorn.run(app, host="0.0.0.0", port=80)