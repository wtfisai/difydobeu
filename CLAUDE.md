# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Repository Purpose
Dify Dobeu Orchestrator - A complete Docker-based orchestration platform for deploying Dify LLM platform with Portainer Business Edition, monitoring, databases, and automated SSL/secrets management.

## Key Commands

### Deployment Commands
```bash
# Main deployment script - supports multiple profiles
./scripts/deploy.sh [production|development|ha] [options]

# Quick production deployment  
./scripts/deploy.sh production

# Development deployment (lightweight)
./scripts/deploy.sh development

# High availability deployment
./scripts/deploy.sh ha --nodes 3

# Dry run to test configuration
./scripts/deploy.sh --dry-run

# Custom domain deployment
./scripts/deploy.sh --domain myapp.com
```

### Development Commands
```bash
# Validate all Docker Compose files
find stacks/ -name "*.yml" | while read f; do docker compose -f "$f" config --quiet; done

# Run tests
cd tests && python -m pytest test_gitlab_stack.py

# Export/backup stack configurations
./scripts/export-stack.sh

# Server migration
./scripts/quick-migrate.sh new-server.example.com
```

### Environment Setup
```bash
# Copy and configure environment
cp .env.example .env
# Edit .env with your settings (domain, passwords, license keys)

# Configure container registries
./scripts/configure-registries.sh
```

## Architecture Overview

### High-Level Structure
- **Internet** → **Caddy (SSL Termination)** → **Services/Monitoring/Databases**
- All services use encrypted Docker overlay networks
- Automatic SSL certificates via Let's Encrypt
- Secrets managed through HashiCorp Vault integration

### Key Directories
- **stacks/** - Docker Compose files for all services (23+ production-ready stacks)
- **scripts/** - Deployment, migration, and utility shell scripts  
- **tests/** - Python unit tests for stack configurations
- **docs/** - Detailed configuration documentation

### Service Topology
The platform deploys services across these subdomains (*.dobeu.net):
- `dfy` - Dify LLM Platform (main application)
- `api` - Dify API Endpoints
- `ptr` - Portainer Business Edition (container management)
- `grf` - Grafana Dashboard (monitoring)
- `prm` - Prometheus Metrics
- `pga` - pgAdmin Database Management
- `rdb` - Redis Commander
- `git` - GitLab Repository
- `jnk` - Jenkins CI/CD

### Core Stack Files
- **dify-platform.yml** - Main Dify LLM application stack
- **portainer-be-enhanced.yml** - Portainer Business Edition with full features
- **monitoring-stack.yml** - Grafana + Prometheus monitoring
- **postgresql-ha.yml** - PostgreSQL high availability cluster
- **redis-cluster.yml** - Redis cluster configuration
- **caddy-ssl.yml** - Reverse proxy with automatic SSL

### Deployment Profiles
- **production** - Full stack with all services, optimized for production
- **development** - Lightweight stack for local development  
- **ha** - High availability multi-node deployment with failover

## Important Development Notes

### Security Requirements
- All commits must be GPG signed (enforced by CI/CD)
- No secrets/credentials in repository - use .env files and Vault
- Container security scanning with Trivy
- Network encryption mandatory for all services

### Testing
- Use `python -m pytest` in tests/ directory to run configuration tests
- Use `./scripts/deploy.sh --dry-run` to validate deployment scripts
- CI/CD pipeline validates all Docker Compose files automatically

### Configuration Management  
- Environment variables defined in .env.example template
- Secrets injected via HashiCorp Vault integration
- Container configurations stored in stacks/ directory
- Portainer templates available in stacks/templates.json

### Resource Requirements
- **Minimum**: 4GB RAM, 2 CPU cores
- **Recommended**: 16GB RAM, 8 CPU cores  
- **Production**: 32GB RAM, 16 CPU cores

## Common Tasks

### Adding a New Service Stack
1. Create new .yml file in stacks/ directory
2. Follow existing patterns for networking, volumes, health checks
3. Add service configuration to templates.json
4. Update deployment script if needed
5. Add corresponding tests in tests/ directory

### Modifying Existing Services
1. Edit the appropriate .yml file in stacks/
2. Test with `docker compose -f stacks/service.yml config`
3. Run tests to validate configuration
4. Deploy with appropriate profile

### Debugging Deployments
1. Check service logs: `docker logs <container_name>`  
2. Validate compose files: `docker compose -f <file> config`
3. Run health checks: `./scripts/health-check.sh` (if available)
4. Use debug mode: `DEBUG=true ./scripts/deploy.sh`