# Portainer Business Edition Migration Strategy
## Zero-Downtime Migration from Docker Compose to Portainer Management

### Executive Summary

This document outlines the comprehensive strategy to migrate the Dify Dobeu Orchestrator from Docker Compose deployment to full Portainer Business Edition management while maintaining zero downtime and preserving all operational services.

### Current State Assessment

**Infrastructure:**
- 30+ running containers across 8 service stacks
- Portainer BE running on port 9000 (license configured)
- 15+ Docker networks for service isolation
- 20+ Docker Compose stack files ready for migration
- Comprehensive templates.json with 10+ service templates

**Service Categories:**
1. **Core Application**: Dify Platform (API, Web, Worker)
2. **Databases**: PostgreSQL HA, Redis Cluster, Weaviate
3. **Monitoring**: Prometheus, Grafana, Loki, AlertManager
4. **Infrastructure**: Caddy SSL, Jenkins CI/CD
5. **Management**: pgAdmin, Redis Commander

### Migration Strategy Overview

**Approach**: Incremental stack-by-stack migration with validation
**Timeline**: 4-6 hours for complete migration
**Risk Level**: LOW (with rollback capabilities)

## Phase 1: Portainer Configuration & Preparation
**Duration: 30-45 minutes**

### 1.1 Portainer Environment Setup
```bash
# Configure Portainer with existing environment
curl -X POST "http://localhost:9000/api/settings" \
  -H "Authorization: Bearer $PORTAINER_TOKEN" \
  -H "Content-Type: application/json" \
  -d '{
    "templatesURL": "https://raw.githubusercontent.com/your-org/portainer-templates/main/templates.json",
    "enableHostManagementFeatures": true,
    "snapshotInterval": "5m",
    "enableTelemetry": false
  }'
```

### 1.2 Environment Variables Migration
- Import .env variables into Portainer environment management
- Configure Docker registry credentials
- Set up secrets management for sensitive values

### 1.3 Network Preparation
- Verify all existing networks are visible in Portainer
- Create any missing overlay networks for multi-node support
- Document network connectivity requirements

## Phase 2: Non-Critical Services Migration
**Duration: 45-60 minutes**

### Migration Order (Low Risk First):
1. **Monitoring Stack** (Prometheus, Grafana, Loki)
2. **Cost Optimizer** (Independent service)
3. **Backup Services** (Non-critical for runtime)

### 2.1 Monitoring Stack Migration
```bash
# Stop Docker Compose stack
cd /home/jeremyw/projects/difydobeu
docker-compose -f stacks/monitoring-stack.yml down

# Deploy via Portainer API
curl -X POST "http://localhost:9000/api/stacks" \
  -H "Authorization: Bearer $PORTAINER_TOKEN" \
  -H "Content-Type: application/json" \
  -d '{
    "Name": "monitoring-stack",
    "SwarmID": "",
    "ComposeFile": "$(cat stacks/monitoring-stack.yml | base64 -w 0)",
    "Env": [
      {"name": "GRAFANA_ADMIN_PASSWORD", "value": "'$GRAFANA_ADMIN_PASSWORD'"},
      {"name": "PROMETHEUS_PORT", "value": "'$PROMETHEUS_PORT'"}
    ]
  }'
```

### 2.2 Validation After Each Migration
- Health checks for all migrated services
- Network connectivity verification
- Performance monitoring validation
- Rollback preparation if issues detected

## Phase 3: Database Services Migration
**Duration: 60-90 minutes**

**CRITICAL**: Stateful services require careful handling

### 3.1 Pre-Migration Backup
```bash
# PostgreSQL backup
docker exec postgres-primary pg_dumpall -U postgres > /backup/pre-migration-$(date +%Y%m%d-%H%M%S).sql

# Redis backup
docker exec redis-master redis-cli --rdb /data/dump.rdb
docker cp redis-master:/data/dump.rdb /backup/redis-backup-$(date +%Y%m%d-%H%M%S).rdb
```

### 3.2 PostgreSQL HA Migration
```bash
# Graceful shutdown with replication sync
docker exec postgres-primary psql -U postgres -c "SELECT pg_switch_wal();"
sleep 30

# Stop compose stack
docker-compose -f stacks/postgresql-ha.yml down

# Deploy via Portainer with volume preservation
# Note: Volumes are preserved and remounted automatically
```

### 3.3 Redis Cluster Migration
- Coordinate with Redis Sentinels for smooth transition
- Preserve master/slave relationships
- Maintain connection strings for dependent services

## Phase 4: Core Application Migration
**Duration: 30-45 minutes**

### 4.1 Dify Platform Migration
```bash
# Coordinate with load balancer for zero downtime
# Enable maintenance mode if available
curl -X POST "https://dfy.dobeu.net/api/maintenance" -H "X-Admin-Key: $ADMIN_KEY"

# Migrate Dify services
docker-compose -f stacks/dify-platform.yml down
# Deploy via Portainer API
```

### 4.2 Service Health Validation
- API endpoint testing
- Database connectivity verification
- User session preservation
- Performance monitoring

## Phase 5: Infrastructure Services Migration
**Duration: 45-60 minutes**

### 5.1 Jenkins CI/CD Migration
- Pause running builds
- Backup Jenkins home directory
- Migrate with Docker-in-Docker support

### 5.2 Caddy SSL Proxy Migration
**CRITICAL**: Last service to migrate (handles all traffic)
- Coordinate SSL certificate preservation
- Minimize DNS propagation issues
- Maintain reverse proxy configurations

## Phase 6: Post-Migration Optimization
**Duration: 30-45 minutes**

### 6.1 Portainer Configuration Optimization
- Configure auto-restart policies
- Set up resource limits and reservations
- Enable health monitoring
- Configure backup schedules

### 6.2 Template Deployment Testing
- Test all templates in templates.json
- Verify environment variable injection
- Validate network connectivity

### 6.3 Monitoring & Alerting Setup
- Configure Portainer-specific monitoring
- Set up stack deployment alerts
- Enable resource monitoring
- Test rollback procedures

## Rollback Strategy

### Automated Rollback Scripts
```bash
#!/bin/bash
# rollback-to-compose.sh
STACK_NAME=$1
echo "Rolling back $STACK_NAME to Docker Compose..."

# Stop Portainer stack
curl -X DELETE "http://localhost:9000/api/stacks/$STACK_ID" \
  -H "Authorization: Bearer $PORTAINER_TOKEN"

# Start Docker Compose stack
cd /home/jeremyw/projects/difydobeu
docker-compose -f stacks/${STACK_NAME}.yml up -d

echo "Rollback completed for $STACK_NAME"
```

### Emergency Procedures
1. **Database Corruption**: Restore from pre-migration backups
2. **Network Issues**: Revert to original bridge networks
3. **Service Failures**: Individual service rollback with preserved data
4. **Complete Failure**: Full environment restoration from backups

## Validation Checklist

### Service Health Checks
- [ ] All containers running and healthy
- [ ] Database connections established
- [ ] API endpoints responding
- [ ] SSL certificates valid
- [ ] Monitoring data flowing

### Performance Validation
- [ ] Response times within 10% of baseline
- [ ] Memory usage within expected ranges
- [ ] CPU utilization normal
- [ ] Network connectivity stable
- [ ] No error spikes in logs

### Functional Validation
- [ ] User authentication working
- [ ] Data persistence confirmed
- [ ] API functionality complete
- [ ] File uploads/downloads working
- [ ] Scheduled tasks running

### Security Validation
- [ ] SSL/TLS certificates valid
- [ ] Network segmentation maintained
- [ ] Access controls preserved
- [ ] Secrets properly injected
- [ ] No exposed sensitive data

## Risk Assessment

### High-Risk Areas
1. **Database Migration**: Potential data loss or corruption
2. **SSL Certificates**: Service interruption during proxy migration
3. **Network Connectivity**: Service isolation issues
4. **Volume Mounting**: Data access problems

### Mitigation Strategies
1. **Comprehensive Backups**: Before each phase
2. **Incremental Migration**: Service-by-service approach
3. **Health Monitoring**: Continuous validation
4. **Rapid Rollback**: Automated recovery procedures

## Success Metrics

### Technical Metrics
- **Uptime**: >99.9% during migration
- **Performance**: <10% degradation
- **Data Integrity**: 100% preservation
- **Security**: No vulnerabilities introduced

### Operational Metrics
- **Migration Time**: <6 hours total
- **Rollbacks**: <2 required
- **Manual Intervention**: <10% of tasks
- **Documentation**: 100% complete

## Post-Migration Benefits

### Operational Improvements
1. **Centralized Management**: Single pane of glass
2. **Automated Deployments**: Template-based provisioning
3. **Enhanced Monitoring**: Integrated resource tracking
4. **Simplified Scaling**: Multi-node orchestration
5. **Improved Security**: RBAC and audit logging

### Long-term Advantages
1. **GitOps Integration**: Git-based deployment workflows
2. **Multi-Environment Support**: Dev/staging/prod isolation
3. **Disaster Recovery**: Automated backup and restore
4. **Cost Optimization**: Resource utilization tracking
5. **Compliance**: Audit trails and access controls

## Conclusion

This migration strategy provides a comprehensive, risk-managed approach to transitioning from Docker Compose to Portainer Business Edition management. The incremental, service-by-service migration ensures minimal disruption while providing clear rollback capabilities at each stage.

The strategy prioritizes data preservation, service continuity, and operational efficiency while establishing a foundation for advanced container orchestration capabilities.