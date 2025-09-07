# Multi-Node Portainer Business Edition Deployment

This guide covers deploying Portainer Business Edition in a multi-node configuration with multiple license keys for enterprise scalability and high availability.

## 📋 Overview

The multi-node deployment includes:
- **Primary Manager Node** - Main Portainer instance with full management capabilities
- **Worker Node 2** - Secondary Portainer instance for load distribution  
- **Worker Node 3** - Optional third node for enhanced redundancy
- **Load Balancer** - HAProxy for intelligent traffic distribution
- **Cluster Agent** - Manages inter-node communication

## 🔑 License Requirements

### Required License Keys
You need separate Portainer Business Edition license keys for each node:

```env
# Primary license key for manager node
PORTAINER_LICENSE_KEY=3-HjlSKkiYshoR8i/JcS6xi+gRlHGY2ZXN0P11ZbJi6xqPTEh1eXFxYoSSK6cpOv04xMriKVUWDZ0=

# Secondary license key for node 2
PORTAINER_LICENSE_KEY_NODE2=3-YPk7/dUfFCYUp3hcXPDY8xgYYVH44UQ6A0IM5dJi5Zj7uLl/Jnd6wpbOhcjadZnl3ItpdEmrEJRVcw==

# Optional third license key for node 3
PORTAINER_LICENSE_KEY_NODE3=your_third_license_key_here
```

### License Validation
- Each license key must be valid and active
- Keys are environment-specific (dev/staging/prod)
- Multi-node deployments require Business Edition licenses
- Contact Portainer support for additional node licenses

## 🚀 Deployment Options

### Option 1: Quick Multi-Node Deployment
```bash
# Clone repository
git clone https://github.com/wtfisai/dify-dobeu-orchestrator.git
cd dify-dobeu-orchestrator

# Configure license keys in .env
cp .env.example .env
nano .env  # Add your license keys

# Deploy multi-node cluster
./scripts/production-deploy.sh --generate-secrets
```

### Option 2: Manual Docker Compose
```bash
# Deploy 2-node cluster (manager + node2)
docker compose -f stacks/portainer-be-multinode.yml up -d

# Deploy 3-node cluster (add node3)  
docker compose -f stacks/portainer-be-multinode.yml --profile multinode up -d
```

## 🏗 Architecture

### Network Topology
```
Internet → Caddy SSL → Load Balancer → Portainer Nodes
                                   ├── Manager Node (9000)
                                   ├── Worker Node 2 (9001)  
                                   └── Worker Node 3 (9002)
```

### Service URLs
- **Primary Access**: `https://ptr.dobeu.net` (load balanced)
- **Load Balancer**: `https://ptr-lb.dobeu.net` (HAProxy stats)
- **Direct Node Access**:
  - Manager: `https://ptr.dobeu.net:9000`
  - Node 2: `https://ptr2.dobeu.net`  
  - Node 3: `https://ptr3.dobeu.net`

## ⚙️ Configuration

### Environment Variables
```env
# Cluster Configuration
PORTAINER_CLUSTER_MODE=swarm
PORTAINER_ENABLE_EDGE_COMPUTE=true
PORTAINER_NODE_ROLE=manager

# Security
PORTAINER_CLUSTER_SECRET=your_cluster_secret_here
PORTAINER_AGENT_SECRET=your_agent_secret_here

# Load Balancer
HAPROXY_STATS_PASSWORD=secure_stats_password

# Resource Limits
PORTAINER_MEMORY_LIMIT=2G
PORTAINER_NODE2_MEMORY_LIMIT=1G  
PORTAINER_NODE3_MEMORY_LIMIT=1G
```

### Load Balancer Configuration
HAProxy provides:
- **Round-robin load balancing** across healthy nodes
- **Health checks** with automatic failover
- **Sticky sessions** for consistent user experience
- **WebSocket support** for real-time features
- **SSL termination** and security headers

## 📊 Health Monitoring

### Health Check Endpoints
- **Manager Node**: `http://localhost:9000/api/system/info`
- **Node 2**: `http://localhost:9001/api/system/info`
- **Node 3**: `http://localhost:9002/api/system/info`
- **Load Balancer**: `http://localhost:8404/stats`

### Monitoring Commands
```bash
# Check cluster status
docker ps --filter "label=com.portainer.node.role=manager"
docker ps --filter "label=com.portainer.node.role=worker"

# View load balancer stats
curl http://localhost:8404/stats

# Check node health
curl http://localhost:9000/api/system/info
curl http://localhost:9001/api/system/info
```

## 🔧 Management Operations

### Adding a New Node
1. Obtain additional Portainer BE license key
2. Add license key to `.env` file:
   ```env
   PORTAINER_LICENSE_KEY_NODE4=your_new_license_key
   ```
3. Update `docker-compose.yml` with new node configuration
4. Deploy: `docker compose up -d portainer-node4`

### Removing a Node
1. Graceful shutdown: `docker compose stop portainer-node3`
2. Remove from load balancer configuration
3. Update DNS if using direct access URLs
4. Remove container: `docker compose rm portainer-node3`

### License Management
```bash
# Verify license status for each node
docker exec portainer-manager portainer --validate-license
docker exec portainer-node2 portainer --validate-license

# Update license key (requires container restart)
# 1. Update .env file
# 2. Restart specific node
docker compose restart portainer-node2
```

## 🛡️ Security Considerations

### Network Security
- All inter-node communication is encrypted
- Cluster secrets rotate automatically  
- Each node validates its license independently
- Load balancer enforces SSL/TLS

### Access Control
- **Manager Node**: Full administrative access
- **Worker Nodes**: Limited to assigned workloads
- **Load Balancer**: Statistics access restricted
- **Agent Communication**: Authenticated with shared secrets

## 📈 Scaling and Performance

### Horizontal Scaling
- **2 Nodes**: Suitable for most production environments
- **3 Nodes**: Recommended for high availability
- **4+ Nodes**: For large enterprise deployments

### Resource Planning
```yaml
# Minimum Resources (per node)
Manager Node:
  CPU: 1 core
  Memory: 1GB
  Storage: 10GB

Worker Nodes:  
  CPU: 0.5 cores
  Memory: 512MB
  Storage: 5GB
```

### Performance Tuning
- Increase `--snapshot-interval` for large environments
- Tune load balancer timeouts based on workload
- Monitor container resource usage and adjust limits
- Use SSD storage for better I/O performance

## 🚨 Troubleshooting

### Common Issues

#### License Key Invalid
```bash
# Check license validation
docker logs portainer-manager | grep -i license
docker logs portainer-node2 | grep -i license

# Verify license format
echo $PORTAINER_LICENSE_KEY | base64 -d
```

#### Node Cannot Join Cluster
```bash
# Check cluster communication
docker exec portainer-manager netstat -tulpn | grep 9000
docker exec portainer-node2 ping portainer-manager

# Verify secrets match
echo $PORTAINER_CLUSTER_SECRET
echo $PORTAINER_AGENT_SECRET
```

#### Load Balancer Not Routing
```bash
# Check HAProxy configuration
docker exec portainer-lb cat /usr/local/etc/haproxy/haproxy.cfg

# Test backend health
curl http://localhost:8405/health
```

### Recovery Procedures

#### Manager Node Failure
1. Promote worker node to manager:
   ```bash
   docker exec portainer-node2 portainer --promote-to-manager
   ```
2. Update load balancer to point to new manager
3. Restart failed manager node when available

#### Complete Cluster Failure
1. Restore from backup:
   ```bash
   ./scripts/restore.sh --cluster --date $(date -d "1 day ago" +%Y-%m-%d)
   ```
2. Verify all license keys are valid
3. Restart cluster in order: manager → workers → load balancer

## 📞 Support

### Getting Help
- **Documentation**: [Portainer Business Edition Docs](https://docs.portainer.io/v/be-2.19/)  
- **License Issues**: Contact Portainer support with your license keys
- **Cluster Problems**: Check inter-node connectivity and firewall rules
- **Performance Issues**: Review resource limits and scaling guidelines

### Useful Commands
```bash
# Full cluster status
docker compose -f stacks/portainer-be-multinode.yml ps

# View all Portainer containers
docker ps --filter "name=portainer"

# Check cluster logs
docker compose -f stacks/portainer-be-multinode.yml logs -f

# Restart entire cluster
docker compose -f stacks/portainer-be-multinode.yml restart
```