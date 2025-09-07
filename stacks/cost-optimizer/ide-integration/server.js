#!/usr/bin/env node
/**
 * @file IDE Integration Service
 * @description This service provides real-time WebSocket and HTTP endpoints for IDEs like
 * Cursor, Windsurf, and VS Code to integrate with the AI cost optimization platform.
 * It offers features like real-time cost tracking, token counting, and model recommendations.
 */

const express = require('express');
const { createServer } = require('http');
const { Server } = require('socket.io');
const WebSocket = require('ws');
const cors = require('cors');
const helmet = require('helmet');
const compression = require('compression');
const Redis = require('ioredis');
const axios = require('axios');
const { v4: uuidv4 } = require('uuid');
const jwt = require('jsonwebtoken');
const winston = require('winston');
const Joi = require('joi');
const _ = require('lodash');
const moment = require('moment');
const { get_encoding } = require('tiktoken');

// Configure logging
const logger = winston.createLogger({
  level: process.env.LOG_LEVEL || 'info',
  format: winston.format.combine(
    winston.format.timestamp(),
    winston.format.errors({ stack: true }),
    winston.format.json()
  ),
  transports: [
    new winston.transports.Console({
      format: winston.format.combine(
        winston.format.colorize(),
        winston.format.simple()
      )
    }),
    new winston.transports.File({ filename: '/data/ide-integration.log' })
  ]
});

// Configuration
const config = {
  port: process.env.PORT || 3000,
  wsPort: process.env.WS_PORT || 3001,
  redisUrl: process.env.REDIS_URL || 'redis://localhost:6379',
  costManagerUrl: process.env.COST_MANAGER_URL || 'http://localhost:8090',
  modelRouterUrl: process.env.MODEL_ROUTER_URL || 'http://localhost:8091',
  jwtSecret: process.env.JWT_SECRET || 'your-secret-key',
  
  // IDE-specific configurations
  cursorEnabled: process.env.CURSOR_INTEGRATION_ENABLED === 'true',
  windsurfEnabled: process.env.WINDSURF_INTEGRATION_ENABLED === 'true',
  vscodeEnabled: process.env.VS_CODE_INTEGRATION_ENABLED === 'true',
  
  // WebSocket settings
  wsHeartbeatInterval: parseInt(process.env.WS_HEARTBEAT_INTERVAL) || 30000,
  maxConnections: parseInt(process.env.MAX_CONNECTIONS) || 1000,
  
  // Update intervals
  costUpdateInterval: parseInt(process.env.COST_UPDATE_INTERVAL) || 5000,
  tokenCountInterval: parseInt(process.env.TOKEN_COUNT_INTERVAL) || 1000,
  modelSwitchNotifications: process.env.MODEL_SWITCH_NOTIFICATIONS === 'true'
};

// Initialize Express app
const app = express();
const server = createServer(app);

// Initialize Socket.IO
const io = new Server(server, {
  cors: {
    origin: "*",
    methods: ["GET", "POST"]
  },
  transports: ['websocket', 'polling']
});

// Initialize Redis
const redis = new Redis(config.redisUrl);

// Initialize WebSocket server for direct connections
const wss = new WebSocket.Server({ port: config.wsPort });

// Middleware
app.use(helmet({
  contentSecurityPolicy: {
    directives: {
      defaultSrc: ["'self'"],
      scriptSrc: ["'self'", "'unsafe-inline'"],
      styleSrc: ["'self'", "'unsafe-inline'"],
      connectSrc: ["'self'", "ws:", "wss:"]
    }
  }
}));
app.use(compression());
app.use(cors());
app.use(express.json({ limit: '10mb' }));
app.use(express.urlencoded({ extended: true, limit: '10mb' }));

// Request validation schemas
const ideRequestSchema = Joi.object({
  event: Joi.string().valid('completion', 'chat', 'edit', 'explain', 'refactor', 'debug').required(),
  ide: Joi.string().valid('cursor', 'windsurf', 'vscode').required(),
  prompt: Joi.string().required(),
  language: Joi.string().optional(),
  context: Joi.string().optional(),
  userId: Joi.string().optional(),
  sessionId: Joi.string().optional(),
  model: Joi.string().optional(),
  provider: Joi.string().optional(),
  maxTokens: Joi.number().integer().min(1).max(4000).optional(),
  temperature: Joi.number().min(0).max(2).optional(),
  stream: Joi.boolean().optional(),
  costConstraint: Joi.number().positive().optional(),
  performanceRequirement: Joi.number().min(0).max(1).optional()
});

// Connection tracking
const connections = new Map();
const ideConnections = new Map();

// Token encoder for cost calculation
const tokenEncoder = get_encoding('cl100k_base');

/**
 * @class IDEIntegrationService
 * @description Manages all logic for IDE integration, including request handling,
 * model recommendations, and real-time updates.
 */
class IDEIntegrationService {
  constructor() {
    this.costManager = axios.create({
      baseURL: config.costManagerUrl,
      timeout: 10000
    });
    
    this.modelRouter = axios.create({
      baseURL: config.modelRouterUrl,
      timeout: 10000
    });
    
    this.realTimeUpdates = new Map();
    this.setupPeriodicTasks();
  }

  /**
   * @description Sets up periodic tasks for broadcasting updates and sending heartbeats.
   */
  setupPeriodicTasks() {
    // Cost updates
    if (config.costUpdateInterval > 0) {
      setInterval(() => {
        this.broadcastCostUpdates();
      }, config.costUpdateInterval);
    }

    // Token count updates
    if (config.tokenCountInterval > 0) {
      setInterval(() => {
        this.updateTokenCounts();
      }, config.tokenCountInterval);
    }

    // Heartbeat for WebSocket connections
    setInterval(() => {
      this.sendHeartbeat();
    }, config.wsHeartbeatInterval);
  }

  /**
   * @description Handles incoming requests from IDEs.
   * @param {object} req - The Express request object.
   * @param {object} res - The Express response object.
   */
  async handleIDERequest(req, res) {
    try {
      // Validate request
      const { error, value } = ideRequestSchema.validate(req.body);
      if (error) {
        return res.status(400).json({ 
          error: 'Invalid request', 
          details: error.details 
        });
      }

      const request = value;
      const requestId = uuidv4();
      const startTime = Date.now();

      logger.info(`Processing ${request.ide} ${request.event} request`, {
        requestId,
        ide: request.ide,
        event: request.event,
        userId: request.userId
      });

      // Get model recommendation
      const recommendation = await this.getModelRecommendation(request);
      
      // Estimate tokens and cost
      const tokenEstimate = this.estimateTokens(request.prompt, request.context);
      const costEstimate = this.estimateCost(
        recommendation.provider,
        recommendation.selectedModel,
        tokenEstimate
      );

      // Process the request (simulate AI completion)
      const result = await this.processAIRequest(request, recommendation);

      // Track the request
      await this.trackRequest({
        requestId,
        ide: request.ide,
        event: request.event,
        provider: recommendation.provider,
        model: recommendation.selectedModel,
        promptTokens: tokenEstimate.prompt,
        completionTokens: tokenEstimate.completion,
        totalTokens: tokenEstimate.total,
        cost: result.actualCost,
        responseTime: Date.now() - startTime,
        userId: request.userId,
        sessionId: request.sessionId
      });

      // Send real-time update
      await this.broadcastRealTimeUpdate({
        type: 'completion',
        requestId,
        ide: request.ide,
        model: `${recommendation.provider}:${recommendation.selectedModel}`,
        cost: result.actualCost,
        tokens: tokenEstimate.total,
        responseTime: Date.now() - startTime
      });

      // Response
      res.json({
        requestId,
        recommendation: {
          model: recommendation.selectedModel,
          provider: recommendation.provider,
          estimatedCost: recommendation.estimatedCost,
          reasoning: recommendation.reasoning
        },
        result: result.completion,
        metadata: {
          tokenUsage: {
            promptTokens: tokenEstimate.prompt,
            completionTokens: tokenEstimate.completion,
            totalTokens: tokenEstimate.total
          },
          cost: {
            estimated: costEstimate,
            actual: result.actualCost
          },
          responseTime: Date.now() - startTime,
          optimizationSavings: recommendation.optimizationSavings
        }
      });

    } catch (error) {
      logger.error('IDE request processing failed', {
        error: error.message,
        stack: error.stack,
        body: req.body
      });

      res.status(500).json({
        error: 'Request processing failed',
        message: error.message
      });
    }
  }

  /**
   * @description Gets a model recommendation from the model router.
   * @param {object} request - The IDE request data.
   * @returns {Promise<object>} The model recommendation.
   */
  async getModelRecommendation(request) {
    try {
      const routingRequest = {
        prompt: request.prompt,
        maxTokens: request.maxTokens || 150,
        temperature: request.temperature || 0.7,
        userId: request.userId,
        sessionId: request.sessionId,
        taskType: request.event,
        costConstraint: request.costConstraint,
        performanceRequirement: request.performanceRequirement,
        contextHistory: request.context ? [{ role: 'user', content: request.context }] : null
      };

      const response = await this.modelRouter.post('/route', routingRequest);
      return response.data;

    } catch (error) {
      logger.warn('Failed to get model recommendation, using fallback', {
        error: error.message
      });

      // Fallback recommendation
      return {
        selectedModel: request.model || 'gpt-3.5-turbo',
        provider: request.provider || 'openai',
        estimatedCost: 0.01,
        expectedPerformance: 0.8,
        confidence: 0.5,
        reasoning: 'Fallback due to router unavailability',
        alternatives: [],
        optimizationSavings: 0.0
      };
    }
  }

  /**
   * @description Estimates the number of tokens in a given text.
   * @param {string} prompt - The prompt text.
   * @param {string} [context=''] - The context text.
   * @returns {{prompt: number, completion: number, total: number}} The token estimates.
   */
  estimateTokens(prompt, context = '') {
    try {
      const fullText = context + '\n\n' + prompt;
      const promptTokens = tokenEncoder.encode(fullText).length;
      const estimatedCompletionTokens = Math.min(150, promptTokens * 0.3); // Estimate based on prompt length
      
      return {
        prompt: promptTokens,
        completion: Math.ceil(estimatedCompletionTokens),
        total: promptTokens + Math.ceil(estimatedCompletionTokens)
      };
    } catch (error) {
      // Fallback estimation
      const wordCount = (prompt + context).split(/\s+/).length;
      const promptTokens = Math.ceil(wordCount * 1.3);
      const completionTokens = 150;
      
      return {
        prompt: promptTokens,
        completion: completionTokens,
        total: promptTokens + completionTokens
      };
    }
  }

  /**
   * @description Estimates the cost of a request based on the model and token count.
   * @param {string} provider - The model provider.
   * @param {string} model - The model name.
   * @param {object} tokenEstimate - The token estimate object.
   * @returns {number} The estimated cost.
   */
  estimateCost(provider, model, tokenEstimate) {
    // Model pricing per 1K tokens
    const pricing = {
      openai: {
        'gpt-4': { input: 0.03, output: 0.06 },
        'gpt-4-turbo': { input: 0.01, output: 0.03 },
        'gpt-3.5-turbo': { input: 0.0015, output: 0.002 }
      },
      anthropic: {
        'claude-3-opus': { input: 0.015, output: 0.075 },
        'claude-3-sonnet': { input: 0.003, output: 0.015 },
        'claude-3-haiku': { input: 0.00025, output: 0.00125 }
      },
      google: {
        'gemini-pro': { input: 0.0005, output: 0.0015 }
      }
    };

    const modelPricing = pricing[provider]?.[model] || { input: 0.01, output: 0.02 };
    
    const inputCost = (tokenEstimate.prompt / 1000) * modelPricing.input;
    const outputCost = (tokenEstimate.completion / 1000) * modelPricing.output;
    
    return parseFloat((inputCost + outputCost).toFixed(6));
  }

  /**
   * @description Simulates processing an AI request.
   * @param {object} request - The IDE request data.
   * @param {object} recommendation - The model recommendation.
   * @returns {Promise<{completion: string, actualCost: number}>} The simulated result.
   */
  async processAIRequest(request, recommendation) {
    // Simulate AI processing (in real implementation, this would call the actual AI API)
    const delay = Math.random() * 2000 + 500; // 0.5-2.5 seconds
    await new Promise(resolve => setTimeout(resolve, delay));

    // Simulate completion based on request type
    let completion = '';
    switch (request.event) {
      case 'completion':
        completion = '// AI-generated code completion\nfunction processData(input) {\n    return input.map(item => item.processed);\n}';
        break;
      case 'chat':
        completion = 'This is an AI-generated response to your query. The implementation would depend on your specific requirements.';
        break;
      case 'explain':
        completion = 'This code snippet appears to be processing data by mapping over an array and extracting processed items.';
        break;
      case 'refactor':
        completion = '// Refactored version\nconst processData = (input) => input.map(({ processed }) => processed);';
        break;
      default:
        completion = 'AI-generated response for ' + request.event;
    }

    // Calculate actual cost (would be based on real token usage)
    const actualTokens = this.estimateTokens(completion);
    const actualCost = this.estimateCost(
      recommendation.provider,
      recommendation.selectedModel,
      {
        prompt: this.estimateTokens(request.prompt).total,
        completion: actualTokens.total,
        total: this.estimateTokens(request.prompt).total + actualTokens.total
      }
    );

    return {
      completion,
      actualCost
    };
  }

  /**
   * @description Tracks a request by sending it to the cost manager and caching it in Redis.
   * @param {object} requestData - The data for the request to track.
   */
  async trackRequest(requestData) {
    try {
      // Send to cost manager
      await this.costManager.post('/api/v1/track', {
        provider: requestData.provider,
        model: requestData.model,
        endpoint: requestData.event,
        promptTokens: requestData.promptTokens,
        completionTokens: requestData.completionTokens,
        totalTokens: requestData.totalTokens,
        cost: requestData.cost,
        responseTime: requestData.responseTime / 1000, // Convert to seconds
        userId: requestData.userId,
        sessionId: requestData.sessionId,
        metadata: {
          ide: requestData.ide,
          event: requestData.event,
          requestId: requestData.requestId
        }
      });

      // Cache in Redis for real-time updates
      await redis.setex(
        `ide_request:${requestData.requestId}`,
        3600, // 1 hour TTL
        JSON.stringify(requestData)
      );

      // Update user session data
      if (requestData.userId) {
        await redis.lpush(
          `user_requests:${requestData.userId}`,
          JSON.stringify({
            requestId: requestData.requestId,
            timestamp: new Date().toISOString(),
            cost: requestData.cost,
            tokens: requestData.totalTokens,
            ide: requestData.ide
          })
        );
        
        // Keep only last 100 requests
        await redis.ltrim(`user_requests:${requestData.userId}`, 0, 99);
      }

    } catch (error) {
      logger.error('Failed to track request', {
        error: error.message,
        requestId: requestData.requestId
      });
    }
  }

  /**
   * @description Broadcasts a real-time update to all connected clients.
   * @param {object} update - The update to broadcast.
   */
  async broadcastRealTimeUpdate(update) {
    // Broadcast via Socket.IO
    io.emit('cost_update', update);
    
    // Broadcast via WebSocket
    wss.clients.forEach(client => {
      if (client.readyState === WebSocket.OPEN) {
        client.send(JSON.stringify(update));
      }
    });
    
    // Store in Redis for persistence
    await redis.lpush('real_time_updates', JSON.stringify({
      ...update,
      timestamp: new Date().toISOString()
    }));
    
    // Keep only last 1000 updates
    await redis.ltrim('real_time_updates', 0, 999);
  }

  /**
   * @description Broadcasts cost summary updates to all clients.
   */
  async broadcastCostUpdates() {
    try {
      // Get recent cost summary
      const response = await this.costManager.get('/api/v1/costs/summary?period=1h');
      const costSummary = response.data;
      
      await this.broadcastRealTimeUpdate({
        type: 'cost_summary',
        data: costSummary
      });
      
    } catch (error) {
      logger.warn('Failed to broadcast cost updates', { error: error.message });
    }
  }

  /**
   * @description Updates token counts for active sessions.
   */
  async updateTokenCounts() {
    // Get active sessions and update their token counts
    const activeSessions = await redis.keys('session:*');
    
    for (const sessionKey of activeSessions) {
      try {
        const sessionData = await redis.get(sessionKey);
        if (sessionData) {
          const session = JSON.parse(sessionData);
          
          // Update token count for session
          await this.broadcastRealTimeUpdate({
            type: 'token_count',
            sessionId: session.sessionId,
            totalTokens: session.totalTokens || 0,
            totalCost: session.totalCost || 0
          });
        }
      } catch (error) {
        logger.warn('Failed to update token count for session', {
          sessionKey,
          error: error.message
        });
      }
    }
  }

  /**
   * @description Sends a heartbeat to all connected clients.
   */
  sendHeartbeat() {
    const heartbeat = {
      type: 'heartbeat',
      timestamp: new Date().toISOString(),
      activeConnections: connections.size,
      activeIDEConnections: ideConnections.size
    };

    // Socket.IO heartbeat
    io.emit('heartbeat', heartbeat);

    // WebSocket heartbeat
    wss.clients.forEach(client => {
      if (client.readyState === WebSocket.OPEN) {
        client.send(JSON.stringify(heartbeat));
      }
    });
  }
}

// Initialize service
const ideService = new IDEIntegrationService();

// Routes
app.get('/health', (req, res) => {
  res.json({
    status: 'healthy',
    timestamp: new Date().toISOString(),
    connections: {
      socketio: connections.size,
      websocket: wss.clients.size,
      ide: ideConnections.size
    },
    config: {
      cursorEnabled: config.cursorEnabled,
      windsurfEnabled: config.windsurfEnabled,
      vscodeEnabled: config.vscodeEnabled
    }
  });
});

app.get('/stats', async (req, res) => {
  try {
    const recentUpdates = await redis.lrange('real_time_updates', 0, 9);
    const updates = recentUpdates.map(update => JSON.parse(update));
    
    res.json({
      recentUpdates: updates,
      activeConnections: connections.size,
      activeIDEConnections: ideConnections.size,
      totalClients: wss.clients.size
    });
  } catch (error) {
    res.status(500).json({ error: 'Failed to get stats' });
  }
});

// IDE-specific endpoints
app.post('/ide/cursor/complete', (req, res) => {
  req.body.ide = 'cursor';
  req.body.event = req.body.event || 'completion';
  return ideService.handleIDERequest(req, res);
});

app.post('/ide/windsurf/complete', (req, res) => {
  req.body.ide = 'windsurf';
  req.body.event = req.body.event || 'completion';
  return ideService.handleIDERequest(req, res);
});

app.post('/ide/vscode/complete', (req, res) => {
  req.body.ide = 'vscode';
  req.body.event = req.body.event || 'completion';
  return ideService.handleIDERequest(req, res);
});

// Generic IDE endpoint
app.post('/ide/request', (req, res) => {
  return ideService.handleIDERequest(req, res);
});

// Socket.IO connection handling
io.on('connection', (socket) => {
  const connectionId = uuidv4();
  connections.set(connectionId, {
    socket,
    connectedAt: new Date(),
    lastActivity: new Date()
  });

  logger.info('Socket.IO client connected', { connectionId });

  socket.on('join_ide_room', (data) => {
    const { ide, userId, sessionId } = data;
    const room = `ide_${ide}`;
    socket.join(room);
    
    ideConnections.set(socket.id, {
      ide,
      userId,
      sessionId,
      room,
      connectedAt: new Date()
    });

    socket.emit('joined_room', { room, ide });
    logger.info('Client joined IDE room', { room, ide, userId });
  });

  socket.on('request_cost_update', async () => {
    try {
      const response = await ideService.costManager.get('/api/v1/costs/summary?period=24h');
      socket.emit('cost_update', {
        type: 'cost_summary',
        data: response.data
      });
    } catch (error) {
      socket.emit('error', { message: 'Failed to get cost update' });
    }
  });

  socket.on('disconnect', () => {
    connections.delete(connectionId);
    ideConnections.delete(socket.id);
    logger.info('Socket.IO client disconnected', { connectionId });
  });
});

// WebSocket server for direct connections
wss.on('connection', (ws, req) => {
  const connectionId = uuidv4();
  ws.connectionId = connectionId;
  ws.connectedAt = new Date();

  logger.info('WebSocket client connected', { connectionId });

  ws.on('message', async (message) => {
    try {
      const data = JSON.parse(message);
      
      if (data.type === 'ping') {
        ws.send(JSON.stringify({ type: 'pong', timestamp: new Date().toISOString() }));
      } else if (data.type === 'subscribe') {
        ws.subscriptions = data.channels || [];
      } else if (data.type === 'ide_request') {
        // Handle IDE request via WebSocket
        const request = data.payload;
        const result = await ideService.handleIDERequest({ body: request }, {
          json: (response) => {
            ws.send(JSON.stringify({
              type: 'ide_response',
              requestId: data.requestId,
              data: response
            }));
          },
          status: (code) => ({
            json: (response) => {
              ws.send(JSON.stringify({
                type: 'ide_error',
                requestId: data.requestId,
                status: code,
                data: response
              }));
            }
          })
        });
      }
    } catch (error) {
      ws.send(JSON.stringify({
        type: 'error',
        message: 'Invalid message format'
      }));
    }
  });

  ws.on('close', () => {
    logger.info('WebSocket client disconnected', { connectionId });
  });

  // Send welcome message
  ws.send(JSON.stringify({
    type: 'welcome',
    connectionId,
    timestamp: new Date().toISOString(),
    features: {
      costTracking: true,
      realTimeUpdates: true,
      modelOptimization: true
    }
  }));
});

// Error handling
app.use((error, req, res, next) => {
  logger.error('Unhandled error', {
    error: error.message,
    stack: error.stack,
    url: req.url,
    method: req.method
  });

  res.status(500).json({
    error: 'Internal server error',
    message: process.env.NODE_ENV === 'development' ? error.message : 'Something went wrong'
  });
});

// Graceful shutdown
process.on('SIGTERM', async () => {
  logger.info('SIGTERM received, shutting down gracefully');
  
  // Close servers
  server.close(() => {
    logger.info('HTTP server closed');
  });
  
  wss.close(() => {
    logger.info('WebSocket server closed');
  });
  
  // Close Redis connection
  await redis.disconnect();
  
  process.exit(0);
});

// Start servers
const httpServer = server.listen(config.port, () => {
  logger.info(`IDE Integration Service running on port ${config.port}`);
  logger.info(`WebSocket server running on port ${config.wsPort}`);
  logger.info('Configuration:', {
    cursorEnabled: config.cursorEnabled,
    windsurfEnabled: config.windsurfEnabled,
    vscodeEnabled: config.vscodeEnabled,
    realTimeUpdates: config.modelSwitchNotifications
  });
});

module.exports = { app, server, wss, ideService };