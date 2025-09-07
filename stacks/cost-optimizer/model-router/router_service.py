#!/usr/bin/env python3
"""
Intelligent Model Router - Dynamic model selection and cost optimization
Handles real-time model switching based on cost, performance, and ML predictions
"""

import asyncio
import json
import logging
import os
import time
from datetime import datetime, timedelta
from decimal import Decimal
from typing import Dict, List, Optional, Any, Tuple
from dataclasses import dataclass, asdict

import httpx
import openai
import anthropic
from google.generativeai import GenerativeModel
import tiktoken
from fastapi import FastAPI, HTTPException, Request
from fastapi.middleware.cors import CORSMiddleware
from pydantic import BaseModel
import redis.asyncio as redis
from prometheus_client import Counter, Histogram, Gauge

# Configure logging
logging.basicConfig(level=logging.INFO)
logger = logging.getLogger(__name__)

# Prometheus metrics
router_requests_total = Counter('router_requests_total', 'Total router requests', ['strategy', 'selected_model'])
model_switches_total = Counter('model_switches_total', 'Total model switches', ['from_model', 'to_model', 'reason'])
routing_latency = Histogram('routing_latency_seconds', 'Model routing decision time')
cost_savings_total = Counter('cost_savings_total', 'Total cost savings from optimization')

@dataclass
class ModelCapabilities:
    """Represents the capabilities and metrics of an AI model."""
    max_tokens: int
    supports_streaming: bool
    supports_json_mode: bool
    supports_function_calling: bool
    context_window: int
    cost_per_1k_input: float
    cost_per_1k_output: float
    typical_response_time: float
    quality_score: float

@dataclass
class RoutingDecision:
    """Represents the decision made by the model router."""
    selected_model: str
    provider: str
    confidence: float
    estimated_cost: float
    expected_performance: float
    reasoning: str
    alternatives: List[Dict[str, Any]]
    optimization_savings: float

class RoutingRequest(BaseModel):
    """Represents a request to the model router."""
    prompt: str
    max_tokens: Optional[int] = 150
    temperature: Optional[float] = 0.7
    user_id: Optional[str] = None
    session_id: Optional[str] = None
    task_type: str = "general"
    cost_constraint: Optional[float] = None
    performance_requirement: Optional[float] = None
    preferred_providers: Optional[List[str]] = None
    context_history: Optional[List[Dict[str, str]]] = None

class ModelRouter:
    """Manages the logic for routing requests to the optimal AI model."""
    def __init__(self):
        self.redis_client = None
        self.cost_manager_client = None
        self.ml_optimizer_client = None
        
        # Model registry with capabilities
        self.model_registry = {
            'openai': {
                'gpt-4': ModelCapabilities(
                    max_tokens=8192, supports_streaming=True, supports_json_mode=True,
                    supports_function_calling=True, context_window=8192,
                    cost_per_1k_input=0.03, cost_per_1k_output=0.06,
                    typical_response_time=2.5, quality_score=0.95
                ),
                'gpt-4-turbo': ModelCapabilities(
                    max_tokens=4096, supports_streaming=True, supports_json_mode=True,
                    supports_function_calling=True, context_window=128000,
                    cost_per_1k_input=0.01, cost_per_1k_output=0.03,
                    typical_response_time=1.8, quality_score=0.93
                ),
                'gpt-3.5-turbo': ModelCapabilities(
                    max_tokens=4096, supports_streaming=True, supports_json_mode=True,
                    supports_function_calling=True, context_window=16385,
                    cost_per_1k_input=0.0015, cost_per_1k_output=0.002,
                    typical_response_time=1.2, quality_score=0.85
                )
            },
            'anthropic': {
                'claude-3-opus': ModelCapabilities(
                    max_tokens=4096, supports_streaming=True, supports_json_mode=False,
                    supports_function_calling=True, context_window=200000,
                    cost_per_1k_input=0.015, cost_per_1k_output=0.075,
                    typical_response_time=3.2, quality_score=0.97
                ),
                'claude-3-sonnet': ModelCapabilities(
                    max_tokens=4096, supports_streaming=True, supports_json_mode=False,
                    supports_function_calling=True, context_window=200000,
                    cost_per_1k_input=0.003, cost_per_1k_output=0.015,
                    typical_response_time=2.1, quality_score=0.91
                ),
                'claude-3-haiku': ModelCapabilities(
                    max_tokens=4096, supports_streaming=True, supports_json_mode=False,
                    supports_function_calling=True, context_window=200000,
                    cost_per_1k_input=0.00025, cost_per_1k_output=0.00125,
                    typical_response_time=0.9, quality_score=0.82
                )
            },
            'google': {
                'gemini-pro': ModelCapabilities(
                    max_tokens=8192, supports_streaming=True, supports_json_mode=False,
                    supports_function_calling=True, context_window=32768,
                    cost_per_1k_input=0.0005, cost_per_1k_output=0.0015,
                    typical_response_time=1.5, quality_score=0.88
                )
            },
            'cohere': {
                'command': ModelCapabilities(
                    max_tokens=4096, supports_streaming=True, supports_json_mode=False,
                    supports_function_calling=False, context_window=4096,
                    cost_per_1k_input=0.0015, cost_per_1k_output=0.002,
                    typical_response_time=1.7, quality_score=0.86
                )
            }
        }
        
        # Routing strategies
        self.routing_strategies = {
            'cost_optimized': self._cost_optimized_routing,
            'performance_optimized': self._performance_optimized_routing,
            'balanced': self._balanced_routing,
            'ml_driven': self._ml_driven_routing,
            'user_preference': self._user_preference_routing
        }

    async def initialize(self):
        """Initializes connections to Redis and other microservices."""
        try:
            # Redis for caching
            self.redis_client = redis.from_url(
                os.getenv('REDIS_URL', 'redis://localhost:6379/0'),
                decode_responses=True
            )
            
            # Cost manager API client
            self.cost_manager_client = httpx.AsyncClient(
                base_url=os.getenv('COST_MANAGER_URL', 'http://localhost:8090'),
                timeout=30.0
            )
            
            # ML optimizer client
            self.ml_optimizer_client = httpx.AsyncClient(
                base_url=os.getenv('ML_OPTIMIZER_URL', 'http://localhost:8092'),
                timeout=30.0
            )
            
            # Load routing models and update performance metrics
            await self._load_routing_models()
            
            logger.info("Model Router initialized successfully")
            
        except Exception as e:
            logger.error(f"Failed to initialize Model Router: {e}")
            raise

    async def _load_routing_models(self):
        """Loads ML models for routing and updates performance metrics from the cost manager."""
        try:
            # Get recent performance data from cost manager
            async with self.cost_manager_client as client:
                response = await client.get('/api/v1/costs/summary?period=7d')
                if response.status_code == 200:
                    cost_data = response.json()
                    
                    # Update model performance scores based on real usage
                    for entry in cost_data.get('breakdown', []):
                        provider = entry['provider']
                        model = entry['model']
                        
                        if provider in self.model_registry and model in self.model_registry[provider]:
                            # Update quality score based on actual performance
                            if entry['avg_quality'] > 0:
                                self.model_registry[provider][model].quality_score = entry['avg_quality']
                            
                            # Update response time
                            if entry['avg_response_time'] > 0:
                                self.model_registry[provider][model].typical_response_time = entry['avg_response_time']
            
        except Exception as e:
            logger.warning(f"Failed to load routing models: {e}")

    async def route_request(self, request: RoutingRequest) -> RoutingDecision:
        """
        Routes a request to the optimal model based on the selected strategy.

        Args:
            request: The routing request.

        Returns:
            The routing decision.
        """
        start_time = time.time()
        
        try:
            # Determine routing strategy
            strategy = self._determine_strategy(request)
            
            # Get routing decision
            decision = await self.routing_strategies[strategy](request)
            
            # Track metrics
            router_requests_total.labels(
                strategy=strategy,
                selected_model=f"{decision.provider}:{decision.selected_model}"
            ).inc()
            
            routing_latency.observe(time.time() - start_time)
            
            # Cache decision for similar requests
            await self._cache_decision(request, decision)
            
            logger.info(f"Routed request to {decision.provider}:{decision.selected_model} "
                       f"(strategy: {strategy}, confidence: {decision.confidence:.2f})")
            
            return decision
            
        except Exception as e:
            logger.error(f"Failed to route request: {e}")
            # Fallback to default model
            return RoutingDecision(
                selected_model='gpt-3.5-turbo',
                provider='openai',
                confidence=0.5,
                estimated_cost=0.01,
                expected_performance=0.8,
                reasoning="Fallback due to routing error",
                alternatives=[],
                optimization_savings=0.0
            )

    def _determine_strategy(self, request: RoutingRequest) -> str:
        """
        Determines the routing strategy based on the request parameters.

        Args:
            request: The routing request.

        Returns:
            The name of the selected routing strategy.
        """
        # Priority-based strategy selection
        if request.cost_constraint and request.cost_constraint < 0.01:
            return 'cost_optimized'
        elif request.performance_requirement and request.performance_requirement > 0.9:
            return 'performance_optimized'
        elif request.preferred_providers:
            return 'user_preference'
        elif os.getenv('ML_LEARNING_ENABLED', 'true').lower() == 'true':
            return 'ml_driven'
        else:
            return 'balanced'

    async def _cost_optimized_routing(self, request: RoutingRequest) -> RoutingDecision:
        """
        Selects the model that minimizes cost while meeting a minimum quality threshold.

        Args:
            request: The routing request.

        Returns:
            The routing decision.
        """
        prompt_tokens = self._estimate_tokens(request.prompt)
        completion_tokens = request.max_tokens or 150
        
        best_model = None
        best_provider = None
        min_cost = float('inf')
        alternatives = []
        
        for provider, models in self.model_registry.items():
            for model_name, capabilities in models.items():
                # Check if model can handle the request
                if prompt_tokens + completion_tokens > capabilities.max_tokens:
                    continue
                
                # Calculate cost
                cost = (prompt_tokens * capabilities.cost_per_1k_input / 1000 + 
                       completion_tokens * capabilities.cost_per_1k_output / 1000)
                
                # Consider quality threshold
                if capabilities.quality_score >= 0.8:  # Minimum quality threshold
                    alternatives.append({
                        'provider': provider,
                        'model': model_name,
                        'cost': cost,
                        'quality': capabilities.quality_score
                    })
                    
                    if cost < min_cost:
                        min_cost = cost
                        best_model = model_name
                        best_provider = provider
        
        if not best_model:
            # Fallback
            best_model = 'gpt-3.5-turbo'
            best_provider = 'openai'
            min_cost = 0.005
        
        # Calculate savings compared to default (GPT-4)
        default_cost = (prompt_tokens * 0.03 / 1000 + completion_tokens * 0.06 / 1000)
        savings = max(0, default_cost - min_cost)
        
        return RoutingDecision(
            selected_model=best_model,
            provider=best_provider,
            confidence=0.9,
            estimated_cost=min_cost,
            expected_performance=self.model_registry[best_provider][best_model].quality_score,
            reasoning="Selected for minimum cost while maintaining quality threshold",
            alternatives=sorted(alternatives, key=lambda x: x['cost'])[:3],
            optimization_savings=savings
        )

    async def _performance_optimized_routing(self, request: RoutingRequest) -> RoutingDecision:
        """
        Selects the model with the highest quality score.

        Args:
            request: The routing request.

        Returns:
            The routing decision.
        """
        best_model = None
        best_provider = None
        max_quality = 0
        alternatives = []
        
        prompt_tokens = self._estimate_tokens(request.prompt)
        completion_tokens = request.max_tokens or 150
        
        for provider, models in self.model_registry.items():
            for model_name, capabilities in models.items():
                # Check if model can handle the request
                if prompt_tokens + completion_tokens > capabilities.max_tokens:
                    continue
                
                quality = capabilities.quality_score
                cost = (prompt_tokens * capabilities.cost_per_1k_input / 1000 + 
                       completion_tokens * capabilities.cost_per_1k_output / 1000)
                
                alternatives.append({
                    'provider': provider,
                    'model': model_name,
                    'quality': quality,
                    'cost': cost
                })
                
                if quality > max_quality:
                    max_quality = quality
                    best_model = model_name
                    best_provider = provider
        
        if not best_model:
            best_model = 'gpt-4'
            best_provider = 'openai'
            max_quality = 0.95
        
        estimated_cost = (prompt_tokens * self.model_registry[best_provider][best_model].cost_per_1k_input / 1000 + 
                         completion_tokens * self.model_registry[best_provider][best_model].cost_per_1k_output / 1000)
        
        return RoutingDecision(
            selected_model=best_model,
            provider=best_provider,
            confidence=0.95,
            estimated_cost=estimated_cost,
            expected_performance=max_quality,
            reasoning="Selected for maximum performance/quality",
            alternatives=sorted(alternatives, key=lambda x: x['quality'], reverse=True)[:3],
            optimization_savings=0.0  # Performance optimization doesn't focus on cost savings
        )

    async def _balanced_routing(self, request: RoutingRequest) -> RoutingDecision:
        """
        Selects the model with the best balance of cost and performance.

        Args:
            request: The routing request.

        Returns:
            The routing decision.
        """
        prompt_tokens = self._estimate_tokens(request.prompt)
        completion_tokens = request.max_tokens or 150
        
        best_model = None
        best_provider = None
        best_score = 0
        alternatives = []
        
        performance_weight = float(os.getenv('PERFORMANCE_WEIGHT', '0.6'))
        cost_weight = 1.0 - performance_weight
        
        for provider, models in self.model_registry.items():
            for model_name, capabilities in models.items():
                # Check if model can handle the request
                if prompt_tokens + completion_tokens > capabilities.max_tokens:
                    continue
                
                # Calculate normalized cost score (lower cost = higher score)
                cost = (prompt_tokens * capabilities.cost_per_1k_input / 1000 + 
                       completion_tokens * capabilities.cost_per_1k_output / 1000)
                max_cost = 0.1  # Normalize against maximum expected cost
                cost_score = max(0, (max_cost - cost) / max_cost)
                
                # Quality score is already normalized (0-1)
                quality_score = capabilities.quality_score
                
                # Combined score
                combined_score = (performance_weight * quality_score + 
                                cost_weight * cost_score)
                
                alternatives.append({
                    'provider': provider,
                    'model': model_name,
                    'score': combined_score,
                    'cost': cost,
                    'quality': quality_score
                })
                
                if combined_score > best_score:
                    best_score = combined_score
                    best_model = model_name
                    best_provider = provider
        
        if not best_model:
            best_model = 'claude-3-sonnet'
            best_provider = 'anthropic'
            best_score = 0.8
        
        estimated_cost = (prompt_tokens * self.model_registry[best_provider][best_model].cost_per_1k_input / 1000 + 
                         completion_tokens * self.model_registry[best_provider][best_model].cost_per_1k_output / 1000)
        
        # Calculate savings vs performance optimized choice
        performance_cost = (prompt_tokens * 0.03 / 1000 + completion_tokens * 0.06 / 1000)  # GPT-4 cost
        savings = max(0, performance_cost - estimated_cost)
        
        return RoutingDecision(
            selected_model=best_model,
            provider=best_provider,
            confidence=0.85,
            estimated_cost=estimated_cost,
            expected_performance=self.model_registry[best_provider][best_model].quality_score,
            reasoning=f"Selected for optimal cost/performance balance (score: {best_score:.3f})",
            alternatives=sorted(alternatives, key=lambda x: x['score'], reverse=True)[:3],
            optimization_savings=savings
        )

    async def _ml_driven_routing(self, request: RoutingRequest) -> RoutingDecision:
        """
        Uses an ML model to predict the optimal routing for a request.

        Args:
            request: The routing request.

        Returns:
            The routing decision.
        """
        try:
            # Prepare features for ML model
            features = {
                'prompt_length': len(request.prompt),
                'estimated_tokens': self._estimate_tokens(request.prompt),
                'max_tokens': request.max_tokens or 150,
                'task_type': request.task_type,
                'temperature': request.temperature or 0.7,
                'has_context': bool(request.context_history),
                'context_length': len(request.context_history) if request.context_history else 0,
                'user_id': request.user_id or 'anonymous',
                'cost_constraint': request.cost_constraint,
                'performance_requirement': request.performance_requirement
            }
            
            # Get ML prediction
            async with self.ml_optimizer_client as client:
                response = await client.post('/predict_routing', json=features)
                
                if response.status_code == 200:
                    ml_prediction = response.json()
                    
                    predicted_model = ml_prediction.get('predicted_model', 'claude-3-sonnet')
                    predicted_provider = ml_prediction.get('predicted_provider', 'anthropic')
                    confidence = ml_prediction.get('confidence', 0.7)
                    
                    # Validate prediction
                    if (predicted_provider in self.model_registry and 
                        predicted_model in self.model_registry[predicted_provider]):
                        
                        capabilities = self.model_registry[predicted_provider][predicted_model]
                        prompt_tokens = self._estimate_tokens(request.prompt)
                        completion_tokens = request.max_tokens or 150
                        
                        estimated_cost = (prompt_tokens * capabilities.cost_per_1k_input / 1000 + 
                                        completion_tokens * capabilities.cost_per_1k_output / 1000)
                        
                        return RoutingDecision(
                            selected_model=predicted_model,
                            provider=predicted_provider,
                            confidence=confidence,
                            estimated_cost=estimated_cost,
                            expected_performance=capabilities.quality_score,
                            reasoning=f"ML-driven selection based on historical patterns (confidence: {confidence:.2f})",
                            alternatives=ml_prediction.get('alternatives', []),
                            optimization_savings=ml_prediction.get('estimated_savings', 0.0)
                        )
            
        except Exception as e:
            logger.warning(f"ML routing failed, falling back to balanced: {e}")
        
        # Fallback to balanced routing
        return await self._balanced_routing(request)

    async def _user_preference_routing(self, request: RoutingRequest) -> RoutingDecision:
        """
        Routes a request based on the user's preferred providers.

        Args:
            request: The routing request.

        Returns:
            The routing decision.
        """
        if not request.preferred_providers:
            return await self._balanced_routing(request)
        
        # Filter models by preferred providers
        filtered_models = {}
        for provider in request.preferred_providers:
            if provider in self.model_registry:
                filtered_models[provider] = self.model_registry[provider]
        
        if not filtered_models:
            return await self._balanced_routing(request)
        
        # Apply balanced routing within preferred providers
        prompt_tokens = self._estimate_tokens(request.prompt)
        completion_tokens = request.max_tokens or 150
        
        best_model = None
        best_provider = None
        best_score = 0
        
        performance_weight = 0.6
        cost_weight = 0.4
        
        for provider, models in filtered_models.items():
            for model_name, capabilities in models.items():
                if prompt_tokens + completion_tokens > capabilities.max_tokens:
                    continue
                
                cost = (prompt_tokens * capabilities.cost_per_1k_input / 1000 + 
                       completion_tokens * capabilities.cost_per_1k_output / 1000)
                
                cost_score = max(0, (0.1 - cost) / 0.1)  # Normalize cost
                quality_score = capabilities.quality_score
                
                combined_score = (performance_weight * quality_score + 
                                cost_weight * cost_score)
                
                if combined_score > best_score:
                    best_score = combined_score
                    best_model = model_name
                    best_provider = provider
        
        if not best_model:
            # Use first available model from preferred providers
            for provider in request.preferred_providers:
                if provider in self.model_registry:
                    best_provider = provider
                    best_model = list(self.model_registry[provider].keys())[0]
                    break
        
        estimated_cost = (prompt_tokens * self.model_registry[best_provider][best_model].cost_per_1k_input / 1000 + 
                         completion_tokens * self.model_registry[best_provider][best_model].cost_per_1k_output / 1000)
        
        return RoutingDecision(
            selected_model=best_model,
            provider=best_provider,
            confidence=0.8,
            estimated_cost=estimated_cost,
            expected_performance=self.model_registry[best_provider][best_model].quality_score,
            reasoning=f"Selected from preferred providers: {', '.join(request.preferred_providers)}",
            alternatives=[],
            optimization_savings=0.0
        )

    def _estimate_tokens(self, text: str) -> int:
        """
        Estimates the number of tokens in a given text.

        Args:
            text: The text to estimate the token count for.

        Returns:
            The estimated number of tokens.
        """
        try:
            # Use tiktoken for OpenAI-compatible estimation
            encoder = tiktoken.get_encoding("cl100k_base")
            return len(encoder.encode(text))
        except Exception:
            # Fallback to rough estimation
            return len(text.split()) * 1.3

    async def _cache_decision(self, request: RoutingRequest, decision: RoutingDecision):
        """
        Caches a routing decision in Redis.

        Args:
            request: The routing request.
            decision: The routing decision to cache.
        """
        try:
            # Create cache key based on request characteristics
            cache_key = f"routing_cache:{hash(request.prompt[:100])}:{request.task_type}:{request.max_tokens}"
            
            cache_data = {
                'decision': asdict(decision),
                'timestamp': datetime.utcnow().isoformat(),
                'ttl': 3600  # 1 hour
            }
            
            await self.redis_client.setex(
                cache_key,
                3600,  # 1 hour TTL
                json.dumps(cache_data)
            )
            
        except Exception as e:
            logger.warning(f"Failed to cache routing decision: {e}")

# Initialize router
model_router = ModelRouter()

# Create FastAPI app
app = FastAPI(
    title="Intelligent Model Router",
    description="Dynamic model selection and cost optimization",
    version="1.0.0"
)

app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)

@app.on_event("startup")
async def startup():
    """Initializes the model router on application startup."""
    await model_router.initialize()

@app.get("/health")
async def health_check():
    """Provides a health check endpoint for monitoring."""
    return {"status": "healthy", "timestamp": datetime.utcnow().isoformat()}

@app.post("/route", response_model=RoutingDecision)
async def route_request(request: RoutingRequest):
    """Endpoint to route a request to the optimal model."""
    return await model_router.route_request(request)

@app.get("/models")
async def list_models():
    """Endpoint to get a list of available models and their capabilities."""
    models = {}
    for provider, provider_models in model_router.model_registry.items():
        models[provider] = {}
        for model_name, capabilities in provider_models.items():
            models[provider][model_name] = asdict(capabilities)
    return models

@app.get("/strategies")
async def list_strategies():
    """Endpoint to get a list of available routing strategies."""
    return {
        "strategies": list(model_router.routing_strategies.keys()),
        "descriptions": {
            "cost_optimized": "Minimize cost while maintaining quality threshold",
            "performance_optimized": "Maximize performance regardless of cost",
            "balanced": "Optimize for cost/performance balance",
            "ml_driven": "Use machine learning to predict optimal model",
            "user_preference": "Route based on user preferred providers"
        }
    }

if __name__ == "__main__":
    import uvicorn
    uvicorn.run(app, host="0.0.0.0", port=8000)