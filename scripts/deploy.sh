#!/bin/bash

# Dify Dobeu Orchestrator - Main Deployment Script
#
# This script deploys the complete Dify LLM platform with Portainer Business Edition.
# It supports different deployment profiles (production, development, ha) and
# allows for customization through command-line arguments and the .env file.
#
# Usage:
#   ./deploy.sh [PROFILE] [OPTIONS]
#
# Profiles:
#   production    Full production stack (default).
#   development   Lightweight development stack.
#   ha            High availability multi-node deployment.
#
# Options:
#   --nodes N     Number of nodes for the HA profile.
#   --domain D    Custom domain (e.g., myapp.com).
#   --no-ssl      Disable automatic SSL certificate generation.
#   --dry-run     Show what would be deployed without executing.
#   --help, -h    Show this help message.

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(dirname "$SCRIPT_DIR")"
PROFILE="${1:-production}"

# Colors for logging
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
PURPLE='\033[0;35m'
NC='\033[0m'

# log prints a formatted log message.
log() {
    echo -e "${GREEN}[$(date '+%H:%M:%S')]${NC} $1"
}

# info prints a formatted informational message.
info() {
    echo -e "${BLUE}[INFO]${NC} $1"
}

# warn prints a formatted warning message.
warn() {
    echo -e "${YELLOW}[WARN]${NC} $1"
}

# error prints a formatted error message and exits the script.
error() {
    echo -e "${RED}[ERROR]${NC} $1"
    exit 1
}

# banner displays the script's title banner.
banner() {
    echo -e "${PURPLE}"
    cat << 'EOF'
╔══════════════════════════════════════════════════════════════╗
║                  DIFY DOBEU ORCHESTRATOR                     ║
║                  Portainer Business Edition                  ║
║                     Complete Stack Deploy                    ║
╚══════════════════════════════════════════════════════════════╝
EOF
    echo -e "${NC}"
}

# usage displays the script's usage instructions.
usage() {
    cat << EOF
Usage: $0 [PROFILE] [OPTIONS]

Profiles:
  production    Full production stack (default)
  development   Lightweight development stack
  ha            High availability multi-node deployment

Options:
  --nodes N     Number of nodes (for HA profile)
  --domain D    Custom domain (default: dobeu.net)
  --no-ssl      Disable SSL certificates
  --dry-run     Show what would be deployed without executing

Examples:
  $0                              # Production deployment
  $0 development                  # Development stack
  $0 ha --nodes 3                # HA cluster with 3 nodes
  $0 production --domain mysite.com

EOF
}

# check_prerequisites verifies that all required dependencies are installed.
check_prerequisites() {
    log "Checking prerequisites..."
    
    # Docker
    if ! command -v docker >/dev/null 2>&1; then
        error "Docker is not installed"
    fi
    
    # Docker Compose
    if ! docker compose version >/dev/null 2>&1; then
        error "Docker Compose is not available"
    fi
    
    # Git (for private registry access)
    if ! command -v git >/dev/null 2>&1; then
        error "Git is not installed"
    fi
    
    # System resources
    MEMORY_GB=$(free -g | awk 'NR==2{printf "%.0f", $2}')
    if [ "$MEMORY_GB" -lt 4 ]; then
        warn "Less than 4GB RAM detected. Some services may not run properly."
    fi
    
    # Disk space
    DISK_GB=$(df / | awk 'NR==2{printf "%.0f", $4/1024/1024}')
    if [ "$DISK_GB" -lt 20 ]; then
        warn "Less than 20GB free disk space. Consider freeing up space."
    fi
    
    info "Prerequisites check passed"
    info "Memory: ${MEMORY_GB}GB, Disk: ${DISK_GB}GB available"
}

# setup_environment prepares the deployment environment.
# This includes creating necessary directories and the .env file.
setup_environment() {
    log "Setting up deployment environment..."
    
    cd "$PROJECT_ROOT"
    
    # Create data directories
    mkdir -p {data,logs,backups}/{portainer,grafana,prometheus,postgres,redis,vault,caddy}
    
    # Set proper permissions
    chmod 700 data/vault
    chmod 755 data/{portainer,grafana,prometheus,postgres,redis,caddy}
    
    # Generate environment file if not exists
    if [ ! -f ".env" ]; then
        log "Generating default environment configuration..."
        cp .env.example .env 2>/dev/null || create_default_env
    fi
    
    info "Environment setup completed"
}

# create_default_env generates a default .env file with random passwords.
create_default_env() {
    cat > .env << EOF
# Dify Dobeu Orchestrator Environment Configuration
# Generated on: $(date)

# Domain Configuration
DOMAIN=dobeu.net

# Profile Configuration
DEPLOYMENT_PROFILE=$PROFILE

# Portainer Business Edition
PORTAINER_LICENSE_KEY=REPLACE_WITH_YOUR_LICENSE

# Database Configuration
POSTGRES_PASSWORD=$(openssl rand -base64 32)
POSTGRES_REPLICATION_PASSWORD=$(openssl rand -base64 32)
REDIS_PASSWORD=$(openssl rand -base64 32)
WEAVIATE_API_KEY=$(openssl rand -base64 32)

# Monitoring Configuration
GRAFANA_ADMIN_PASSWORD=$(openssl rand -base64 16)

# SSL Configuration
ACME_EMAIL=admin@dobeu.net

# Backup Configuration
BACKUP_SCHEDULE=0 2 * * *
BACKUP_RETENTION_DAYS=30
BACKUP_ENCRYPTION_KEY=$(openssl rand -base64 32)

# Vault Configuration
VAULT_ROOT_TOKEN=$(openssl rand -base64 32)

# Resource Limits (adjust based on your system)
POSTGRES_MEMORY_LIMIT=1G
REDIS_MEMORY_LIMIT=512M
GRAFANA_MEMORY_LIMIT=512M
DIFY_API_MEMORY_LIMIT=2G
EOF
    
    warn "Default .env file created with random passwords"
    warn "Please review and customize .env before deploying to production"
}

# deploy_secrets deploys the secrets management service (HashiCorp Vault).
deploy_secrets() {
    log "Deploying secrets management..."
    
    # Deploy Vault for secrets
    docker compose -f stacks/secrets/secrets-manager.yml up -d
    
    # Wait for Vault to be ready
    log "Waiting for Vault to be ready..."
    timeout=60
    while [ $timeout -gt 0 ]; do
        if curl -s http://localhost:8200/v1/sys/health >/dev/null 2>&1; then
            break
        fi
        sleep 2
        timeout=$((timeout - 2))
    done
    
    if [ $timeout -le 0 ]; then
        warn "Vault took longer than expected to start, continuing..."
    else
        info "Vault is ready"
    fi
}

# deploy_monitoring deploys the monitoring stack (Prometheus and Grafana).
deploy_monitoring() {
    log "Deploying monitoring stack..."
    
    # Create monitoring network if it doesn't exist
    docker network create monitoring_network 2>/dev/null || true
    
    # Deploy monitoring services
    docker compose -f stacks/monitoring-stack.yml up -d
    
    info "Monitoring stack deployed"
    info "Grafana: http://localhost:3000"
    info "Prometheus: http://localhost:9090"
}

# deploy_databases deploys the database clusters (PostgreSQL and Redis).
deploy_databases() {
    log "Deploying database clusters..."
    
    # PostgreSQL HA
    if [ "$PROFILE" = "ha" ]; then
        docker compose -f stacks/postgresql-ha.yml up -d
    else
        docker compose -f stacks/postgresql-ha.yml --profile lite up -d
    fi
    
    # Redis cluster
    docker compose -f stacks/redis-cluster.yml up -d
    
    info "Database clusters deployed"
}

# deploy_portainer deploys Portainer Business Edition.
deploy_portainer() {
    log "Deploying Portainer Business Edition..."
    
    docker compose -f stacks/portainer-be.yml up -d
    
    # Wait for Portainer to be ready
    log "Waiting for Portainer to be ready..."
    timeout=120
    while [ $timeout -gt 0 ]; do
        if curl -s http://localhost:9000/api/system/info >/dev/null 2>&1; then
            break
        fi
        sleep 3
        timeout=$((timeout - 3))
    done
    
    info "Portainer Business Edition deployed"
    info "Access: http://localhost:9000"
}

# deploy_dify deploys the Dify LLM platform.
# It selects the appropriate profile (lite or full) based on system resources.
deploy_dify() {
    log "Deploying Dify LLM platform..."
    
    # Choose profile based on system resources
    if [ "$PROFILE" = "development" ] || [ "$MEMORY_GB" -lt 6 ]; then
        docker compose -f stacks/dify-platform.yml --profile lite up -d
        info "Dify deployed in lite mode (pgvector instead of Weaviate)"
    else
        docker compose -f stacks/dify-platform.yml --profile full up -d
        info "Dify deployed in full mode (with Weaviate)"
    fi
}

# deploy_ssl deploys the Caddy reverse proxy for automatic SSL.
deploy_ssl() {
    log "Deploying SSL reverse proxy..."
    
    # Create external networks
    docker network create nginx_network 2>/dev/null || true
    
    # Deploy Caddy SSL proxy
    docker compose -f stacks/caddy-ssl.yml up -d
    
    info "SSL reverse proxy deployed"
    info "Automatic SSL certificates will be obtained for *.dobeu.net"
}

# deploy_backup deploys the automated backup system.
deploy_backup() {
    log "Deploying backup system..."
    
    docker compose -f stacks/unified-backup.yml up -d
    
    info "Automated backup system deployed"
    info "Backup schedule: $(grep BACKUP_SCHEDULE .env | cut -d= -f2)"
}

# setup_claude_config sets up the configuration for the Claude Code assistant.
setup_claude_config() {
    log "Setting up Claude Code configuration..."
    
    if [ -d "claude-config" ] && [ "$(ls -A claude-config)" ]; then
        # Copy Claude config to user home
        mkdir -p ~/.claude
        cp -r claude-config/* ~/.claude/
        
        # Set proper permissions
        chmod 700 ~/.claude
        chmod 600 ~/.claude/settings.local.json 2>/dev/null || true
        
        info "Claude Code configuration installed"
    else
        warn "No Claude Code configuration found in claude-config/"
    fi
}

# verify_deployment checks the health and accessibility of the deployed services.
verify_deployment() {
    log "Verifying deployment..."
    
    # Check container health
    UNHEALTHY=$(docker ps --filter "health=unhealthy" -q | wc -l)
    if [ "$UNHEALTHY" -gt 0 ]; then
        warn "$UNHEALTHY containers are unhealthy"
        docker ps --filter "health=unhealthy" --format "table {{.Names}}\t{{.Status}}"
    fi
    
    # Check port accessibility
    SERVICES=(
        "Portainer:9000"
        "Grafana:3000" 
        "Prometheus:9090"
        "Caddy:80"
        "Vault:8200"
    )
    
    for service in "${SERVICES[@]}"; do
        name="${service%:*}"
        port="${service#*:}"
        if curl -s "http://localhost:$port" >/dev/null 2>&1; then
            info "$name is accessible on port $port ✅"
        else
            warn "$name is not accessible on port $port ❌"
        fi
    done
    
    # Resource usage
    info "Current resource usage:"
    docker stats --no-stream --format "table {{.Name}}\t{{.CPUPerc}}\t{{.MemUsage}}" | head -10
}

# show_deployment_info displays a summary of the deployment and next steps.
show_deployment_info() {
    log "Deployment completed successfully! 🎉"
    
    cat << EOF

${GREEN}=== DEPLOYMENT SUMMARY ===${NC}

${YELLOW}Profile:${NC} $PROFILE
${YELLOW}Domain:${NC} $(grep DOMAIN .env | cut -d= -f2)

${YELLOW}🌐 Service URLs:${NC}
  Portainer BE: http://localhost:9000
  Grafana:      http://localhost:3000 (admin/$(grep GRAFANA_ADMIN_PASSWORD .env | cut -d= -f2))
  Prometheus:   http://localhost:9090
  Vault:        http://localhost:8200

${YELLOW}🔐 SSL Domains (after DNS setup):${NC}
  https://ptr.dobeu.net - Portainer
  https://grf.dobeu.net - Grafana  
  https://dfy.dobeu.net - Dify Platform
  https://prm.dobeu.net - Prometheus

${YELLOW}📋 Next Steps:${NC}
  1. Configure DNS records (A records for @ and * to your server IP)
  2. Review and update .env file with your actual values
  3. Access Portainer and add the template repository:
     File: $(pwd)/stacks/templates.json
  4. Monitor services in Grafana dashboard

${YELLOW}🛠 Management Commands:${NC}
  View logs:       docker logs <service_name>
  Restart stack:   docker compose restart
  Update images:   docker compose pull && docker compose up -d
  Backup now:      docker exec unified-backup /usr/local/bin/backup-script.sh

${YELLOW}📊 System Resources:${NC}
  Memory: ${MEMORY_GB}GB total
  Disk:   ${DISK_GB}GB available
  Containers: $(docker ps -q | wc -l) running

EOF

    if [ "$PROFILE" = "development" ]; then
        echo -e "${YELLOW}💡 Development Mode:${NC}"
        echo "  - Using minimal resources"
        echo "  - Local storage only"
        echo "  - Suitable for testing and development"
    elif [ "$PROFILE" = "ha" ]; then
        echo -e "${YELLOW}🏗 High Availability Mode:${NC}"
        echo "  - Multi-node deployment"
        echo "  - Automatic failover enabled"
        echo "  - Production-ready clustering"
    fi
}

# main is the primary function of the script.
#
# It parses command-line arguments and orchestrates the deployment process.
main() {
    banner
    
    # Parse arguments
    while [[ $# -gt 0 ]]; do
        case $1 in
            production|development|ha)
                PROFILE="$1"
                shift
                ;;
            --nodes)
                NODES="$2"
                shift 2
                ;;
            --domain)
                CUSTOM_DOMAIN="$2"
                shift 2
                ;;
            --no-ssl)
                NO_SSL="true"
                shift
                ;;
            --dry-run)
                DRY_RUN="true"
                shift
                ;;
            --help|-h)
                usage
                exit 0
                ;;
            *)
                error "Unknown option: $1"
                ;;
        esac
    done
    
    info "Starting deployment with profile: $PROFILE"
    
    if [ "$DRY_RUN" = "true" ]; then
        info "DRY RUN MODE - No actual deployment will occur"
        return 0
    fi
    
    check_prerequisites
    setup_environment
    
    # Deploy in order
    deploy_secrets
    deploy_monitoring
    deploy_databases
    deploy_portainer
    deploy_dify
    
    if [ "$NO_SSL" != "true" ]; then
        deploy_ssl
    fi
    
    deploy_backup
    setup_claude_config
    
    # Wait a bit for services to stabilize
    log "Waiting for services to stabilize..."
    sleep 10
    
    verify_deployment
    show_deployment_info
    
    log "Dify Dobeu Orchestrator deployment completed! 🚀"
}

# Handle interrupts
trap 'error "Deployment interrupted by user"' INT TERM

# Run main function
main "$@"