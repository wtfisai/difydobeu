# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Repository Purpose
Dify Dobeu Orchestrator - A complete Docker-based orchestration platform for deploying Dify LLM platform with Portainer Business Edition, monitoring, databases, and automated SSL/secrets management.

## Key Commands

### Deployment Commands
```bash
# Main deployment script - supports multiple profiles
./scripts/deploy.sh [production|development|ha] [options]

# Production deployment script (recommended for production)
./scripts/production-deploy.sh [options]
./scripts/production-deploy.sh --generate-secrets
./scripts/production-deploy.sh --skip-security-scan
./scripts/production-deploy.sh --security-scan-only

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
cd tests && python -m pytest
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

# Interactive environment setup
./configure-env.sh
```

## Architecture Overview

### High-Level Structure
- **Internet** → **Caddy (SSL Termination)** → **Services/Monitoring/Databases**
- All services use encrypted Docker overlay networks
- Automatic SSL certificates via Let's Encrypt
- Secrets managed through HashiCorp Vault integration

### Key Directories
- **stacks/** - Docker Compose files for all services (15+ production-ready stacks)
- **scripts/** - Deployment, migration, and utility shell scripts  
- **tests/** - Python unit tests for stack configurations
- **docs/** - Detailed configuration documentation
- **claude-config/** - Claude Code configuration and settings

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
- `cost` - Cost Analytics Dashboard
- `vault` - HashiCorp Vault
- `ca` - Certificate Authority

### Core Stack Files
- **dify-platform.yml** - Main Dify LLM application stack
- **portainer-be-enhanced.yml** - Portainer Business Edition with full features
- **monitoring-stack.yml** - Grafana + Prometheus monitoring
- **postgresql-ha.yml** - PostgreSQL high availability cluster
- **redis-cluster.yml** - Redis cluster configuration
- **caddy-ssl.yml** - Reverse proxy with automatic SSL
- **cost-optimizer.yml** - AI cost optimization and analytics
- **backup/** - Automated backup and encryption services

### Deployment Profiles
- **production** - Full stack with all services, optimized for production
- **development** - Lightweight stack for local development  
- **ha** - High availability multi-node deployment with failover
- **multinode** - Multi-node Portainer Business Edition deployment

## Important Development Notes

### Security Requirements
- All commits must be GPG signed (enforced by CI/CD)
- No secrets/credentials in repository - use .env files and Vault
- Container security scanning with Trivy
- Network encryption mandatory for all services

### Testing
- Use `python -m pytest` in tests/ directory to run configuration tests
- Use `./scripts/deploy.sh --dry-run` to validate deployment scripts
- Use `./scripts/production-deploy.sh --security-scan-only` for security scanning
- CI/CD pipeline validates all Docker Compose files automatically
- Individual stack testing: `docker compose -f stacks/service.yml config`
- Test dependencies: `pip install -r tests/requirements.txt`

### Configuration Management  
- Environment variables defined in .env.example template
- Secrets injected via HashiCorp Vault integration
- Container configurations stored in stacks/ directory
- Portainer templates available in stacks/templates.json

### Resource Requirements
- **Minimum**: 4GB RAM, 2 CPU cores
- **Recommended**: 16GB RAM, 8 CPU cores  
- **Production**: 32GB RAM, 16 CPU cores

### Stack Architecture Patterns
- All stack files use shared environment variables with `x-shared-env` anchors
- Health checks implemented for all critical services
- Networks segmented: `dify_network`, `monitoring_network`, `portainer_network`
- Volume persistence configured for all stateful services
- Resource limits defined via deploy constraints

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
5. Check production checklist: Review PRODUCTION_CHECKLIST.md for deployment verification

## File Naming Conventions
- **Stack files**: `stacks/<service>-<variant>.yml` (e.g., `portainer-be-enhanced.yml`)
- **Configuration directories**: `stacks/<service>-config/` for service-specific configs
- **Deployment scripts**: `scripts/<action>-<target>.sh` format
- **Test files**: `tests/test_<stack_name>.py` following unittest structure

## Key Integration Points
- **Environment variables**: All services reference `.env` via `${VAR_NAME:-default}`
- **Network connectivity**: Services connect via named Docker networks defined in each stack
- **Volume mounting**: Persistent data in named volumes, configs via bind mounts
- **Service discovery**: Internal DNS resolution using container/service names
- **Load balancing**: Caddy reverse proxy handles SSL termination and routing

## Agent Usage and Quality Control

### Available Claude Code Agents
When working on this codebase, leverage these specialized agents for optimal results:
- **deployment-engineer**: For CI/CD pipelines, container orchestration, and cloud infrastructure
- **backend-architect**: For system architecture design, microservices, and API development
- **performance-engineer**: For optimization, bottleneck identification, and scalability
- **cloud-architect**: For infrastructure planning, cost optimization, and multi-cloud strategies
- **qa-expert**: For testing strategies, quality assessment, and comprehensive QA processes
- **documentation-expert**: For improving documentation and establishing documentation standards
- **code-reviewer**: For systematic code review and best practices adherence

### Quality Control Process
IMPORTANT: Every todo list must end with using the CLAUDE.md checker agent, and each stop point or new feature must utilize the quality control agent to ensure:
- Code quality and adherence to project standards
- Security compliance and vulnerability assessment
- Documentation completeness and accuracy
- Test coverage and validation procedures
- Performance optimization and resource utilization

### Memory Instructions
Commit the following CLAUDE.md contents to memory for consistent behavior across sessions:
1. Always use deployment scripts with appropriate profiles (production/development/ha)
2. Validate Docker Compose files before deployment using config commands
3. Run security scans and GPG verification for production deployments
4. Follow established naming conventions for stacks and configuration files
5. Utilize comprehensive testing procedures including unit tests and integration tests
6. Maintain security-first approach with encrypted networks and proper secrets management
- Commit to memory each of the features of this   🖥️ GUI Services Chart - Dify Dobeu Orchestrator

  ✅ OPERATIONAL GUI SERVICES (5 Services)

  | Service            | Frontend GUI Subdomain(s) | Hosted Port(s)
    | Key Functions
                                                                       |
  |--------------------|---------------------------|------------------------
  --|-----------------------------------------------------------------------
  ---------------------------------------------------------------------|
  | Dify LLM Platform  | https://dfy.dobeu.net     | 3000
    | • AI/ML model management interface• Chat and completion endpoints•
  Model routing and optimization• User workspace management               |
  | Grafana Monitoring | https://grf.dobeu.net     | 3001 (changed from
  3000) | • Real-time metrics visualization• Custom dashboard creation•
  Alert rule configuration• Performance monitoring
     |
  | pgAdmin Database   | https://pga.dobeu.net     | 5050
    | • PostgreSQL database administration• Query execution and
  optimization• Database backup/restore management• User and permission
  management |
  | Redis Commander    | https://rdb.dobeu.net     | 8081
    | • Redis cache visualization• Key-value pair management• Memory usage
  monitoring• Real-time cache performance                               |
  | Dify API Dashboard | https://api.dobeu.net     | 5001
    | • API endpoint testing interface• Authentication token management•
  Request/response monitoring• API health status                          |

  🟡 GUI SERVICES REQUIRING ATTENTION (3 Services)

  | Service                    | Frontend GUI Subdomain(s) | Hosted Port(s)
  | Key Functions
                                                | Status
            |
  |----------------------------|---------------------------|----------------
  |-------------------------------------------------------------------------
  ----------------------------------------------|---------------------------
  ----------|
  | Portainer Business Edition | https://ptr.dobeu.net     | 9000
  | • Docker container management• Stack deployment interface• Resource
  monitoring dashboard• Multi-node orchestration    | 🔴 502 Error - Needs
  initialization |
  | Jenkins CI/CD              | https://jnk.dobeu.net     | 8080
  | • Build pipeline management• Automated deployment workflows• Code
  integration monitoring• Plugin management interface | 🟡 404 Error -
  Configuration needed |
  | Prometheus Metrics         | https://prm.dobeu.net     | 9090
  | • Advanced metrics query interface• Time-series data visualization•
  Alert rule management• Target service monitoring  | 🟡 Basic Auth
  Protected             |

  🔴 GUI SERVICES PENDING DEPLOYMENT (7+ Services)

  | Service                  | Frontend GUI Subdomain(s)
    | Hosted Port(s) | Key Functions
                                                                       | SSL
   Status   |
  |--------------------------|----------------------------------------------
  --|----------------|------------------------------------------------------
  ---------------------------------------------------------------------|----
  ----------|
  | GitLab Repository        | https://git.dobeu.net
    | 80/443         | • Git repository management• Code review and
  collaboration• CI/CD pipeline configuration• Issue and project tracking
     | ✅ Cert Ready |
  | Kibana Analytics         | https://elk.dobeu.net
    | 5601           | • Elasticsearch data visualization• Log analysis and
  search• Custom dashboard creation• Data discovery interface          | ✅
  Cert Ready |
  | HashiCorp Vault          | https://vault.dobeu.net
    | 8200           | • Secrets management interface• Policy configuration
  dashboard• Token and certificate management• Audit log visualization | ✅
  Cert Ready |
  | Kafka UI                 | https://kfk.dobeu.net
    | 8080           | • Message queue visualization• Topic and partition
  management• Consumer group monitoring• Real-time message streaming     |
  ✅ Cert Ready |
  | Cost Analytics Dashboard |
  https://cost.dobeu.nethttps://costdb.dobeu.net | 3010/3011      | • AI
  model cost tracking• Usage analytics and reporting• Budget management
  interface• Cost optimization recommendations   | ✅ Cert Ready |
  | AlertManager             | https://alerts.dobeu.net
    | 9093           | • Alert rule configuration• Notification management•
  Incident response dashboard• Alert history and analytics             | ✅
  Cert Ready |
  | cAdvisor Metrics         | https://cadvisor.dobeu.net
    | 8082           | • Container resource monitoring• Performance metrics
  visualization• Resource usage analytics• Container health dashboard  | ✅
  Cert Ready |

  🔐 Authentication Summary

  Session-Based Login

  - Grafana: admin / GrafanaAdmin2024!Secure
  - pgAdmin: admin@dobeu.net / pgAdmin2024!SecureDB
  - Dify Platform: Initial setup required

  Basic HTTP Authentication

  - Redis Commander: admin / RedisCmd2024!Secure
  - Prometheus/AlertManager/cAdvisor: Protected (credentials in .env)

  API Key Authentication

  - Dify API: Bearer token based (setup via web interface)

  ---
  📊 Quick Access Summary

  Total GUI Services: 15+ plannedCurrently Operational: 5 GUI services
  (33%)Performance: Sub-130ms average response timeSecurity: A+ SSL rating
  with comprehensive headersAccess Method: All via HTTPS with automatic
  certificate management

  Primary Access Point: https://dfy.dobeu.net (Main Dify LLM Platform
  Interface)