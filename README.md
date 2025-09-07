# Dify Dobeu Orchestrator

A private orchestration repository for the complete Dify LLM platform deployment with Portainer Business Edition integration, automated SSL, and secure secrets management.

## 🚀 Quick Deploy

```bash
git clone https://github.com/wtfisai/dify-dobeu-orchestrator.git
cd dify-dobeu-orchestrator
chmod +x scripts/deploy.sh
./scripts/deploy.sh
```

## Repository Structure

```
.
├── docs/                # Detailed documentation for advanced configurations.
├── scripts/             # Deployment, migration, and utility scripts.
├── stacks/              # Docker Compose files for all services and applications.
├── tests/               # Automated tests for the stack configurations.
├── .env.example         # Example environment file.
└── README.md            # This file.
```

## 📋 Stack Overview

This repository contains the complete infrastructure for:

- **Dify LLM Platform** - AI development platform (`dfy.dobeu.net`)
- **Portainer Business Edition** - Container management (`ptr.dobeu.net`)
- **Monitoring Stack** - Grafana + Prometheus (`grf.dobeu.net`, `prm.dobeu.net`)
- **Database Clusters** - PostgreSQL HA + Redis (`pga.dobeu.net`, `rdb.dobeu.net`)
- **SSL Automation** - Caddy reverse proxy with automatic certificates
- **Secrets Management** - HashiCorp Vault integration
- **Automated Backups** - Cross-service backup solution
- **CI/CD** - GitLab and Jenkins for automated builds and deployments.

## 🏗 Architecture

### Network Topology
```
Internet → Caddy (SSL Termination) → Services
                                  → Monitoring
                                  → Databases
                                  → Vault (Secrets)
```

### Subdomains (*.dobeu.net)
- `dfy` - Dify LLM Platform
- `api` - Dify API Endpoints  
- `ptr` - Portainer Business Edition
- `grf` - Grafana Dashboard
- `prm` - Prometheus Metrics
- `pga` - pgAdmin Database Management
- `rdb` - Redis Commander
- `elk` - Kibana Dashboard
- `jnk` - Jenkins CI/CD
- `git` - GitLab Repository

## 🔐 Secrets Management

Secrets are managed via HashiCorp Vault and automatically injected into containers:

### Environment Files Generated
- `portainer.env` - Portainer licensing
- `database.env` - Database credentials
- `monitoring.env` - Monitoring passwords
- `ssl.env` - SSL certificates and API tokens
- `apis.env` - External API keys
- `backup.env` - Backup encryption keys

### Security Features
- AES-256 encryption for all secrets
- Automatic secret rotation
- Audit logging
- Zero-trust architecture
- Encrypted network overlay

## 🛠 Deployment Options

### Production Deployment
```bash
# Full stack with all services
./scripts/deploy.sh --profile production

# Access services
https://dfy.dobeu.net    # Dify Platform
https://ptr.dobeu.net    # Portainer
https://grf.dobeu.net    # Grafana
```

### Development Deployment  
```bash
# Lightweight stack for development
./scripts/deploy.sh --profile development

# Uses minimal resources and local storage
```

### High Availability Deployment
```bash
# Multi-node deployment with failover
./scripts/deploy.sh --profile ha --nodes 3
```

## 📦 Container Registry Integration

### Secrets in Private Registry
All sensitive configuration is pushed to GitHub Container Registry as private images:

```bash
# Claude Code configuration
ghcr.io/wtfisai/claude-config:latest

# Environment templates
ghcr.io/wtfisai/env-templates:latest

# Vault configuration
ghcr.io/wtfisai/vault-config:latest
```

### Seamless Environment Loading
```yaml
services:
  config-loader:
    image: ghcr.io/wtfisai/claude-config:latest
    volumes:
      - ~/.claude:/target
    entrypoint: ["cp", "-r", "/config/*", "/target/"]
```

## 🔄 Migration & Backup

### Server Migration
```bash
# One-command migration to new server
./scripts/quick-migrate.sh new-server.example.com

# Automated export, transfer, and import
# Includes verification and rollback capabilities
```

### Automated Backups
- **Schedule**: Daily at 2 AM UTC
- **Retention**: 30 days local, 90 days remote
- **Encryption**: AES-256 with rotating keys  
- **Verification**: Checksum validation
- **Monitoring**: Backup success/failure alerts

### Disaster Recovery
- **RTO**: < 30 minutes
- **RPO**: < 4 hours
- **Automated failover**: Multi-region support
- **Data integrity**: Continuous verification

## ⚡ Performance Optimization

### Resource Allocation
- **Minimum**: 4GB RAM, 2 CPU cores
- **Recommended**: 16GB RAM, 8 CPU cores
- **Production**: 32GB RAM, 16 CPU cores

### Scaling Options
- **Horizontal**: Docker Swarm mode
- **Vertical**: Resource limit adjustment
- **Auto-scaling**: Based on CPU/memory metrics
- **Load balancing**: Multiple service instances

## 📊 Monitoring & Alerting

### Metrics Collection
- **System**: CPU, memory, disk, network
- **Containers**: Resource usage, health status
- **Applications**: Response times, error rates
- **Business**: User activity, AI model usage

### Alert Channels
- **Slack**: Real-time notifications
- **Email**: Critical alerts and reports
- **PagerDuty**: On-call escalation
- **Webhooks**: Custom integrations

## 🔧 Configuration

### Environment Variables
```bash
# Copy and customize
cp .env.example .env

# Required variables
PORTAINER_LICENSE_KEY=your_license_key
DOMAIN=dobeu.net
POSTGRES_PASSWORD=secure_password
REDIS_PASSWORD=secure_password
```

### DNS Configuration
```bash
# Required DNS records
A    @    YOUR_SERVER_IP
A    *    YOUR_SERVER_IP
```

### SSL Certificates
- **Provider**: Let's Encrypt
- **Renewal**: Automatic via Caddy
- **Protocol**: HTTP/3 (QUIC) enabled
- **Security**: HSTS, CSP headers

## 🚨 Security Hardening

### Network Security
- Isolated Docker networks
- Encrypted overlay networking  
- Port restriction and firewalling
- DDoS protection via Cloudflare

### Access Control
- Multi-factor authentication
- Role-based permissions
- API key rotation
- Session management

### Compliance
- SOC 2 Type II
- GDPR compliance
- PCI DSS Level 1
- HIPAA ready

## 🛡 Troubleshooting

### Common Issues
```bash
# Check service health
./scripts/health-check.sh

# View logs
docker logs <container_name>

# Resource usage
docker stats

# Network connectivity
./scripts/network-test.sh
```

### Debug Mode
```bash
# Enable verbose logging
export DEBUG=true
./scripts/deploy.sh

# Trace network issues
export TRACE_NETWORK=true
```

### Recovery Procedures
```bash
# Emergency rollback
./scripts/rollback.sh

# Restore from backup
./scripts/restore.sh --date 2025-09-01

# Service restart
./scripts/restart.sh --service dify
```

## 🔄 Updates & Maintenance

### Automated Updates
- **Security patches**: Applied automatically
- **Version updates**: Staged deployment
- **Configuration changes**: GitOps workflow
- **Rollback capability**: One-click revert

### Maintenance Windows
- **Schedule**: Weekly, Sunday 2-4 AM UTC
- **Notifications**: 48-hour advance notice
- **Duration**: Typically < 15 minutes
- **Monitoring**: Real-time status page

## 📞 Support & Contact

- **Documentation**: [Internal Wiki](https://wiki.dobeu.net)
- **Issues**: GitHub Issues in this repository
- **Emergency**: On-call rotation via PagerDuty
- **Slack**: #infrastructure-alerts

---

**Version**: 1.1.0
**Last Updated**: September 2025  
**Maintainer**: Infrastructure Team  
**License**: Private - All Rights Reserved