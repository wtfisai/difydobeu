# 🚀 Portainer Operations Guide - Dify Dobeu Orchestrator

## Quick Start

### Access Points
- **Primary Management**: http://localhost:9000 (Portainer Dashboard)
- **Main Application**: http://localhost:3000 (Dify Platform)
- **Monitoring**: http://localhost:3001 (Grafana)
- **Database Admin**: http://localhost:5050 (pgAdmin)
- **Cache Management**: http://localhost:8081 (Redis Commander)

### Daily Operations

#### 1. Deploy New Services
```bash
# Using automation script
./scripts/portainer-deploy.sh

# Manual API deployment
curl -X POST "http://localhost:9000/api/stacks" \
  -H "Authorization: Bearer $TOKEN" \
  -H "Content-Type: application/json" \
  -d @portainer-stacks/new-service.yml
```

#### 2. Monitor System Health
```bash
# Check all containers
docker ps --format "table {{.Names}}\t{{.Status}}\t{{.Ports}}"

# Quick health validation
curl -s http://localhost:9000/api/system/info | jq '.version'
curl -s http://localhost:3001/api/health
```

#### 3. Scale Services
Via Portainer UI at localhost:9000 → Stacks → Select Stack → Editor → Scale services

## Service Management

### Core Stacks Available
1. **postgresql-cluster.yml** - HA database cluster
2. **redis-cluster.yml** - Cache cluster with Sentinel
3. **dify-complete.yml** - Complete AI platform
4. **monitoring-complete.yml** - Grafana + Prometheus stack

### Stack Deployment Workflow
```bash
# 1. Validate stack file
docker compose -f portainer-stacks/service.yml config

# 2. Deploy via API (automated)
./scripts/portainer-deploy.sh

# 3. Monitor deployment
curl -s "http://localhost:9000/api/stacks" | jq '.[] | {name: .Name, status: .Status}'

# 4. Validate services
curl -s http://localhost:3000/health  # Dify health
curl -s http://localhost:3001/api/health  # Grafana health
```

## Troubleshooting

### Common Issues

#### Portainer 502 Error (Domain Access)
**Issue**: https://ptr.dobeu.net returns 502
**Solution**: Use localhost:9000 until SSL certificates are renewed
```bash
# Check Portainer status
curl -s http://localhost:9000/api/system/info
```

#### Container Health Warnings
**Issue**: Containers show unhealthy but are functional
**Solution**: Review health check configurations
```bash
# Check specific container health
docker inspect container_name | jq '.[0].State.Health'
```

#### Domain Access HTTP 522
**Issue**: *.dobeu.net domains timeout
**Solution**: SSL certificate renewal required
```bash
# Check certificate status
curl -I https://dfy.dobeu.net
# Use localhost equivalents meanwhile
```

### Emergency Procedures

#### Rollback Stack Deployment
```bash
# Stop Portainer stack
curl -X DELETE "http://localhost:9000/api/stacks/$STACK_ID" \
  -H "Authorization: Bearer $TOKEN"

# Restart with Docker Compose
docker-compose -f stacks/service.yml up -d
```

#### Full System Recovery
```bash
# 1. Stop all services
docker stop $(docker ps -q)

# 2. Restart core services
docker-compose -f stacks/portainer-be-enhanced.yml up -d

# 3. Redeploy stacks via Portainer
./scripts/portainer-deploy.sh
```

## Automation

### Scheduled Tasks

#### Backup Automation
```bash
# Add to crontab
0 2 * * * /home/jeremyw/projects/difydobeu/scripts/backup-all.sh
```

#### Health Monitoring
```bash
# Monitor script (run every 5 minutes)
*/5 * * * * /home/jeremyw/projects/difydobeu/scripts/health-monitor.sh
```

### API Integration Examples

#### Get Stack Status
```bash
TOKEN=$(curl -s -X POST "http://localhost:9000/api/auth" \
  -H "Content-Type: application/json" \
  -d '{"Username":"admin","Password":"'$PORTAINER_ADMIN_PASSWORD'"}' | jq -r '.jwt')

curl -s "http://localhost:9000/api/stacks" \
  -H "Authorization: Bearer $TOKEN" | jq '.[] | {name: .Name, status: .Status}'
```

#### Deploy Stack Programmatically
```bash
# Base64 encode compose file
COMPOSE_CONTENT=$(base64 -w0 portainer-stacks/new-service.yml)

# Deploy stack
curl -X POST "http://localhost:9000/api/stacks" \
  -H "Authorization: Bearer $TOKEN" \
  -H "Content-Type: application/json" \
  -d "{
    \"Name\": \"new-service\",
    \"ComposeFile\": \"$COMPOSE_CONTENT\",
    \"EndpointId\": 1
  }"
```

## Security

### Access Control
- **Admin Access**: localhost:9000 (Portainer)
- **Default Credentials**: See DEPLOYMENT_COMPLETE.md
- **API Authentication**: Bearer token based
- **Network Security**: Docker overlay networks with encryption

### Credential Management
```bash
# Environment variables in .env
PORTAINER_ADMIN_PASSWORD=secure_password
GRAFANA_ADMIN_PASSWORD=secure_password
PGADMIN_PASSWORD=secure_password
```

### Audit Logging
Portainer Business Edition provides comprehensive audit logs:
- Container lifecycle events
- User authentication logs
- API access tracking
- Stack deployment history

## Performance

### Resource Monitoring
Access Grafana at http://localhost:3001 for:
- Container resource usage
- Database performance metrics
- API response times
- System health dashboards

### Optimization
```bash
# Container resource limits via Portainer UI
# Memory: 512MB-2GB per service
# CPU: 0.5-2.0 cores per service

# Database optimization
docker exec postgres-primary psql -U postgres -c "VACUUM ANALYZE;"
```

## Development Workflow

### Local Development
```bash
# 1. Clone configuration
git clone <repo> && cd difydobeu

# 2. Setup environment
cp .env.example .env
# Edit .env with your settings

# 3. Deploy development profile
./scripts/deploy.sh development

# 4. Access services via localhost
```

### Testing Changes
```bash
# Validate compose files
find portainer-stacks/ -name "*.yml" | xargs -I {} docker compose -f {} config

# Run tests
cd tests && python -m pytest

# Deploy to staging
./scripts/portainer-deploy.sh --environment staging
```

## Maintenance

### Regular Tasks
- **Weekly**: Review container logs and performance metrics
- **Monthly**: Update container images and security patches
- **Quarterly**: Full backup verification and disaster recovery testing

### Updates
```bash
# Update Portainer
docker pull portainer/portainer-ee:2.19.4
docker stop portainer
docker rm portainer
# Redeploy with new image

# Update service stacks
# Edit portainer-stacks/*.yml with new image tags
# Redeploy via Portainer UI
```

---

## 📞 Support

### Documentation
- **Full Stack Details**: See DEPLOYMENT_COMPLETE.md
- **Service Configuration**: Review portainer-stacks/ directory
- **API Reference**: Portainer API docs at localhost:9000/api/docs

### Logs
- **System Logs**: `/home/jeremyw/projects/difydobeu/logs/`
- **Container Logs**: `docker logs <container_name>`
- **Portainer Logs**: `docker logs portainer`

### Contact
- **Issues**: Document in project issue tracker
- **Monitoring**: Grafana alerts at localhost:3001
- **Emergency**: Use rollback procedures above