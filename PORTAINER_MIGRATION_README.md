# 🚀 Portainer Business Edition Migration Guide

Complete guide for migrating the Dify Dobeu Orchestrator from Docker Compose to Portainer Business Edition management with zero downtime.

## 📋 Quick Start

### Prerequisites Verification
```bash
# Verify Portainer is running
curl -s http://localhost:9000/api/system/info > /dev/null && echo "✅ Portainer accessible" || echo "❌ Portainer not accessible"

# Check license
grep -q "PORTAINER_LICENSE_KEY" .env && echo "✅ License configured" || echo "❌ License missing"

# Verify services
docker ps --format "table {{.Names}}\t{{.Status}}" | grep -E "(dify|postgres|redis|portainer)"
```

### One-Command Migration
```bash
# Complete automated migration
./scripts/master-migration.sh

# Preview migration plan
./scripts/master-migration.sh --dry-run

# Start from specific phase
./scripts/master-migration.sh --phase 3
```

## 📚 Migration Scripts Overview

### Core Migration Scripts

| Script | Purpose | Usage |
|--------|---------|-------|
| `master-migration.sh` | **Main orchestrator** - Coordinates entire migration | `./scripts/master-migration.sh` |
| `portainer-setup.sh` | Configures Portainer BE with templates and settings | `./scripts/portainer-setup.sh` |
| `migrate-stacks.sh` | Migrates individual or all stacks to Portainer | `./scripts/migrate-stacks.sh --all` |
| `migrate-databases.sh` | **Specialized database migration** with data integrity | `./scripts/migrate-databases.sh both` |
| `validate-migration.sh` | Comprehensive validation and health checks | `./scripts/validate-migration.sh --full --report` |

## 🔄 Migration Process

### Phase-by-Phase Breakdown

```mermaid
graph TD
    A[Phase 1: Preparation] --> B[Phase 2: Monitoring Services]
    B --> C[Phase 3: Database Services]
    C --> D[Phase 4: Core Applications]
    D --> E[Phase 5: Infrastructure]
    E --> F[Phase 6: Validation]
```

#### Phase 1: Preparation (15-30 minutes)
- Configure Portainer Business Edition
- Set up templates and environment variables
- Configure Docker registries and authentication
- Validate license and permissions

#### Phase 2: Monitoring Services (30-45 minutes)
- Migrate monitoring stack (Prometheus, Grafana, Loki)
- Migrate cost optimizer service
- Migrate Elasticsearch cluster (if present)
- **Risk Level**: LOW - Non-critical services

#### Phase 3: Database Services (45-90 minutes)
- **CRITICAL PHASE** - Migrate PostgreSQL HA cluster
- Migrate Redis cluster with Sentinels
- Comprehensive data backup and integrity validation
- **Risk Level**: HIGH - Stateful services with data

#### Phase 4: Core Applications (30-60 minutes)
- Migrate Dify platform (API, Web, Worker)
- **CRITICAL PHASE** - Main application services
- Extended health checks and validation
- **Risk Level**: HIGH - Core business functionality

#### Phase 5: Infrastructure (45-60 minutes)
- Migrate Jenkins CI/CD pipeline
- Migrate GitLab repository (if present)
- Migrate reverse proxy (Caddy/NGINX)
- **Risk Level**: MEDIUM - Infrastructure services

#### Phase 6: Validation (30-45 minutes)
- Comprehensive service validation
- Performance benchmarking
- Security verification
- Generate migration report

## 🛠️ Individual Migration Examples

### Database Migration Only
```bash
# Backup and migrate both databases
./scripts/migrate-databases.sh both

# PostgreSQL only
./scripts/migrate-databases.sh postgresql

# Redis cluster only
./scripts/migrate-databases.sh redis

# Backup only (no migration)
./scripts/migrate-databases.sh --backup-only both
```

### Specific Stack Migration
```bash
# Migrate monitoring stack
./scripts/migrate-stacks.sh monitoring-stack

# Migrate with force (override existing)
./scripts/migrate-stacks.sh dify-platform --force

# Preview migration
./scripts/migrate-stacks.sh --all --dry-run
```

### Validation and Testing
```bash
# Basic validation
./scripts/validate-migration.sh

# Comprehensive validation with report
./scripts/validate-migration.sh --full --report

# Validate specific stack
./scripts/validate-migration.sh --stack dify-platform
```

## 🔧 Advanced Configuration

### Environment Variables Setup
```bash
# Essential variables for migration
export PORTAINER_ADMIN_PASSWORD="your-secure-password"
export PORTAINER_LICENSE_KEY="your-license-key"
export DOMAIN="dobeu.net"

# Database passwords
export POSTGRES_PASSWORD="your-postgres-password"
export REDIS_PASSWORD="your-redis-password"

# Optional: Docker Hub credentials for private images
export DOCKER_HUB_USERNAME="your-username"
export DOCKER_HUB_TOKEN="your-token"
```

### Custom Migration Order
```bash
# Start from specific phase (after failure)
./scripts/master-migration.sh --phase 4 --force

# Skip backup creation (not recommended)
./scripts/master-migration.sh --skip-backup

# Debug mode for troubleshooting
./scripts/master-migration.sh --debug
```

## 🔍 Monitoring and Troubleshooting

### Real-time Monitoring During Migration
```bash
# Monitor logs in real-time
tail -f logs/master-migration-*.log

# Check service health
watch 'docker ps --format "table {{.Names}}\t{{.Status}}"'

# Monitor resource usage
watch 'docker stats --no-stream | head -20'
```

### Common Issues and Solutions

#### Issue: Portainer Not Accessible
```bash
# Check Portainer container status
docker ps | grep portainer

# Restart if needed
docker restart portainer-business

# Check logs
docker logs portainer-business
```

#### Issue: Database Migration Fails
```bash
# Check database health before migration
docker exec postgres-primary pg_isready
docker exec redis-master redis-cli ping

# Run database-specific validation
./scripts/migrate-databases.sh --backup-only both
```

#### Issue: Service Endpoint Not Responding
```bash
# Test individual endpoints
curl -I https://dfy.dobeu.net
curl -I https://api.dobeu.net/health

# Check reverse proxy configuration
docker logs caddy-ssl-proxy
```

## 🔙 Rollback Procedures

### Emergency Rollback
```bash
# Quick rollback to Docker Compose for specific stack
cd /home/jeremyw/projects/difydobeu
docker-compose -f stacks/dify-platform.yml up -d

# Full rollback script (create if needed)
./scripts/rollback-migration.sh --stack dify-platform
```

### Backup Restoration
```bash
# Restore from pre-migration backup
BACKUP_DATE="20240908-143000"  # Use your backup timestamp
rsync -av backups/pre-migration-$BACKUP_DATE/ ./

# Restore specific database
docker exec -i postgres-primary psql -U postgres < backups/pre-migration-$BACKUP_DATE/postgresql-full-backup.sql
```

## 📊 Post-Migration Checklist

### Immediate Verification
- [ ] All containers running and healthy
- [ ] Portainer dashboard accessible at http://localhost:9000
- [ ] Dify platform accessible at https://dfy.dobeu.net
- [ ] Database connections functional
- [ ] Monitoring dashboards operational

### Performance Validation
- [ ] API response times < 5 seconds
- [ ] Database query performance normal
- [ ] Memory usage within expected ranges
- [ ] No error spikes in logs

### Security Validation
- [ ] SSL certificates valid and auto-renewing
- [ ] Security headers present
- [ ] Access controls preserved
- [ ] No exposed sensitive data

### Operational Readiness
- [ ] Backup schedules configured in Portainer
- [ ] Monitoring alerts configured
- [ ] User access and permissions verified
- [ ] Documentation updated

## 🎯 Key Benefits After Migration

### Operational Improvements
- **Centralized Management**: Single dashboard for all services
- **Automated Deployments**: Template-based service provisioning
- **Enhanced Monitoring**: Built-in resource tracking and alerts
- **Simplified Scaling**: Multi-node orchestration capabilities
- **Improved Security**: RBAC and audit logging

### Technical Advantages
- **GitOps Integration**: Git-based deployment workflows
- **Multi-Environment**: Dev/staging/prod isolation
- **Disaster Recovery**: Automated backup and restore
- **Cost Optimization**: Resource utilization tracking
- **Compliance**: Audit trails and access controls

## 🆘 Support and Resources

### Log Files Location
```bash
# Migration logs
ls -la logs/

# Key log files
logs/master-migration-*.log          # Main migration log
logs/portainer-setup-*.log          # Portainer configuration
logs/database-migration-*.log       # Database migration details
logs/validation-report-*.html       # Comprehensive validation report
```

### Useful Commands
```bash
# Check migration progress
ls -la logs/migration-checkpoints/

# View current Portainer stacks
curl -s -H "Authorization: Bearer $TOKEN" http://localhost:9000/api/stacks | jq '.[].Name'

# Emergency service restart
docker restart $(docker ps -q --filter "name=dify")
```

### Getting Help
1. **Check logs first**: Always review the detailed log files
2. **Run validation**: Use the validation script to identify issues
3. **Test endpoints**: Verify service accessibility manually
4. **Review documentation**: Check CLAUDE.md for project-specific guidance

---

## 🎉 Success!

Once migration is complete, you'll have:
- All services managed through Portainer Business Edition
- Enhanced monitoring and alerting capabilities
- Streamlined deployment processes
- Comprehensive backup and disaster recovery
- Professional-grade container orchestration

Welcome to the next level of container management! 🚀

---
*Generated by Dify Dobeu Orchestrator Migration System*