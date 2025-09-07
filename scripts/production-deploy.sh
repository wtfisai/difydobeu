#!/bin/bash

# Dify Dobeu Orchestrator - Single Command Production Deployment
#
# This script provides a production-ready deployment of the entire stack with a
# strong emphasis on security. It performs pre-flight checks, verifies repository
# integrity, runs security scans, and deploys all services in the correct order.
#
# Usage:
#   ./production-deploy.sh [OPTIONS]
#
# Options:
#   --generate-secrets      Generate production-grade secrets in the .env file.
#   --skip-gpg              Skip GPG commit verification.
#   --skip-ssh              Skip SSH key authentication checks.
#   --skip-security-scan    Skip the security scanning step (Trivy, TruffleHog).
#   --no-ssl                Disable SSL enforcement and automatic certificate generation.
#   --security-scan-only    Run only the security scan and exit.
#   --help, -h              Show this help message.

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(dirname "$SCRIPT_DIR")"

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
PURPLE='\033[0;35m'
CYAN='\033[0;36m'
NC='\033[0m'

# Security and production flags
REQUIRE_GPG_VERIFICATION=${REQUIRE_GPG_VERIFICATION:-true}
REQUIRE_SSH_KEY_AUTH=${REQUIRE_SSH_KEY_AUTH:-true}
ENABLE_SECURITY_SCANNING=${ENABLE_SECURITY_SCANNING:-true}
ENFORCE_SSL=${ENFORCE_SSL:-true}
ENABLE_BACKUP_ENCRYPTION=${ENABLE_BACKUP_ENCRYPTION:-true}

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

# security_notice prints a formatted security-related message.
security_notice() {
    echo -e "${CYAN}[SECURITY]${NC} $1"
}

# banner displays the script's title banner.
banner() {
    echo -e "${PURPLE}"
    cat << 'EOF'
╔═══════════════════════════════════════════════════════════════════╗
║                  DIFY DOBEU ORCHESTRATOR                          ║
║                   PRODUCTION DEPLOYMENT                           ║
║              🔐 Security First • 🚀 Single Command               ║
╚═══════════════════════════════════════════════════════════════════╝
EOF
    echo -e "${NC}"
}

# security_preflight runs a series of security checks before deployment.
# It verifies GPG and SSH setup, and checks the Docker daemon for warnings.
security_preflight() {
    log "Running security pre-flight checks..."
    
    # Check if running as root (security risk)
    if [ "$EUID" -eq 0 ]; then
        error "Do not run this script as root for security reasons"
    fi
    
    # Verify GPG setup if required
    if [ "$REQUIRE_GPG_VERIFICATION" = "true" ]; then
        if ! command -v gpg >/dev/null 2>&1; then
            error "GPG is required for commit verification but not installed"
        fi
        
        # Check for GPG key
        if ! gpg --list-secret-keys >/dev/null 2>&1; then
            warn "No GPG key found. Generate one with: gpg --gen-key"
            read -p "Continue without GPG verification? (y/N): " -n 1 -r
            echo
            if [[ ! $REPLY =~ ^[Yy]$ ]]; then
                exit 1
            fi
            REQUIRE_GPG_VERIFICATION=false
        else
            security_notice "GPG verification enabled ✅"
        fi
    fi
    
    # Verify SSH key authentication
    if [ "$REQUIRE_SSH_KEY_AUTH" = "true" ]; then
        if [ ! -f ~/.ssh/id_rsa ] && [ ! -f ~/.ssh/id_ed25519 ]; then
            warn "No SSH key found. Generate one with: ssh-keygen -t ed25519"
            read -p "Continue without SSH key authentication? (y/N): " -n 1 -r
            echo
            if [[ ! $REPLY =~ ^[Yy]$ ]]; then
                exit 1
            fi
            REQUIRE_SSH_KEY_AUTH=false
        else
            security_notice "SSH key authentication enabled ✅"
        fi
    fi
    
    # Check Docker daemon security
    if docker info 2>/dev/null | grep -q "WARNING"; then
        warn "Docker daemon has security warnings"
        docker info 2>/dev/null | grep "WARNING" || true
    fi
    
    info "Security pre-flight checks completed"
}

# verify_repository checks the integrity of the git repository.
# It looks for unsigned commits and sensitive files.
verify_repository() {
    log "Verifying repository integrity..."
    
    cd "$PROJECT_ROOT"
    
    # Verify git repository
    if [ ! -d ".git" ]; then
        error "Not a git repository"
    fi
    
    # Check for unsigned commits if GPG verification enabled
    if [ "$REQUIRE_GPG_VERIFICATION" = "true" ]; then
        log "Verifying GPG signatures on recent commits..."
        commits=$(git rev-list --max-count=5 HEAD)
        unsigned_commits=0
        
        for commit in $commits; do
            if ! git verify-commit "$commit" 2>/dev/null; then
                warn "Commit $commit is not GPG signed"
                unsigned_commits=$((unsigned_commits + 1))
            fi
        done
        
        if [ $unsigned_commits -gt 0 ]; then
            warn "$unsigned_commits recent commits are not GPG signed"
            read -p "Continue anyway? (y/N): " -n 1 -r
            echo
            if [[ ! $REPLY =~ ^[Yy]$ ]]; then
                exit 1
            fi
        else
            security_notice "All recent commits are GPG signed ✅"
        fi
    fi
    
    # Verify no sensitive files in git
    sensitive_patterns=(
        "*.key"
        "*.pem" 
        "*.p12"
        ".env"
        "*password*"
        "*secret*"
        "*token*"
    )
    
    for pattern in "${sensitive_patterns[@]}"; do
        if git ls-files | grep -i "$pattern" | grep -v ".example" | grep -v ".gitignore" >/dev/null; then
            error "Sensitive files detected in repository: $(git ls-files | grep -i "$pattern" | grep -v ".example")"
        fi
    done
    
    security_notice "Repository integrity verified ✅"
}

# security_scan performs security scans on container images and configurations.
# It uses Trivy for vulnerability scanning and TruffleHog for secret detection.
security_scan() {
    if [ "$ENABLE_SECURITY_SCANNING" != "true" ]; then
        return 0
    fi
    
    log "Running security scans..."
    
    # Install Trivy if not available
    if ! command -v trivy >/dev/null 2>&1; then
        log "Installing Trivy security scanner..."
        curl -sfL https://raw.githubusercontent.com/aquasecurity/trivy/main/contrib/install.sh | sh -s -- -b /usr/local/bin
    fi
    
    # Scan Docker Compose files for security issues
    log "Scanning Docker Compose files..."
    find stacks/ -name "*.yml" | head -5 | while read compose_file; do
        info "Scanning $compose_file"
        trivy config "$compose_file" --severity HIGH,CRITICAL || warn "Security issues found in $compose_file"
    done
    
    # Scan for secrets in codebase
    log "Scanning for hardcoded secrets..."
    if command -v trufflehog >/dev/null 2>&1; then
        trufflehog filesystem . --max-depth=3 || warn "Potential secrets detected"
    else
        # Basic secret detection
        if grep -r -i "password\|secret\|key\|token" --include="*.yml" --include="*.env" . | grep -v ".example" | grep -v ".gitignore"; then
            warn "Potential hardcoded secrets found"
        fi
    fi
    
    security_notice "Security scanning completed ✅"
}

# generate_secrets creates a .env file with strong, random passwords.
generate_secrets() {
    log "Generating production secrets..."
    
    if [ ! -f ".env" ]; then
        if [ ! -f ".env.example" ]; then
            error ".env.example not found"
        fi
        
        cp .env.example .env
        
        # Generate strong passwords
        POSTGRES_PASSWORD=$(openssl rand -base64 32 | tr -d "=+/" | cut -c1-25)
        POSTGRES_REPLICATION_PASSWORD=$(openssl rand -base64 32 | tr -d "=+/" | cut -c1-25)
        REDIS_PASSWORD=$(openssl rand -base64 32 | tr -d "=+/" | cut -c1-25)
        WEAVIATE_API_KEY=$(openssl rand -base64 32 | tr -d "=+/" | cut -c1-25)
        GRAFANA_ADMIN_PASSWORD=$(openssl rand -base64 16 | tr -d "=+/" | cut -c1-12)
        VAULT_ROOT_TOKEN=$(openssl rand -base64 32 | tr -d "=+/" | cut -c1-25)
        BACKUP_ENCRYPTION_KEY=$(openssl rand -base64 32)
        
        # Update .env with generated secrets
        sed -i "s/CHANGE_ME_STRONG_PASSWORD/$POSTGRES_PASSWORD/g" .env
        sed -i "s/CHANGE_ME_REPLICATION_PASSWORD/$POSTGRES_REPLICATION_PASSWORD/g" .env
        sed -i "s/CHANGE_ME_REDIS_PASSWORD/$REDIS_PASSWORD/g" .env
        sed -i "s/CHANGE_ME_WEAVIATE_KEY/$WEAVIATE_API_KEY/g" .env
        sed -i "s/CHANGE_ME_GRAFANA_PASSWORD/$GRAFANA_ADMIN_PASSWORD/g" .env
        sed -i "s/CHANGE_ME_VAULT_ROOT_TOKEN/$VAULT_ROOT_TOKEN/g" .env
        sed -i "s/CHANGE_ME_BACKUP_KEY/$BACKUP_ENCRYPTION_KEY/g" .env
        
        # Set secure permissions
        chmod 600 .env
        
        security_notice "Production secrets generated and secured ✅"
        warn "IMPORTANT: Review .env file and customize API keys before production use"
    else
        info ".env file already exists, skipping secret generation"
    fi
}

# validate_environment checks the .env file for required variables and valid formats.
validate_environment() {
    log "Validating environment configuration..."
    
    if [ ! -f ".env" ]; then
        error ".env file not found. Run with --generate-secrets first"
    fi
    
    # Source environment
    set -a
    source .env
    set +a
    
    # Required variables for production
    required_vars=(
        "DOMAIN"
        "POSTGRES_PASSWORD"
        "REDIS_PASSWORD"
        "VAULT_ROOT_TOKEN"
    )
    
    missing_vars=0
    for var in "${required_vars[@]}"; do
        if [ -z "${!var}" ]; then
            error "Required environment variable $var is not set"
            missing_vars=$((missing_vars + 1))
        fi
    done
    
    if [ $missing_vars -gt 0 ]; then
        error "$missing_vars required environment variables are missing"
    fi
    
    # Validate domain format
    if [[ ! "$DOMAIN" =~ ^[a-zA-Z0-9][a-zA-Z0-9-]{1,61}[a-zA-Z0-9]\.[a-zA-Z]{2,}$ ]]; then
        warn "Domain format may be invalid: $DOMAIN"
    fi
    
    # Check password strength
    for var in POSTGRES_PASSWORD REDIS_PASSWORD; do
        password="${!var}"
        if [ ${#password} -lt 12 ]; then
            warn "$var is less than 12 characters (current: ${#password})"
        fi
    done
    
    info "Environment validation completed ✅"
}

# setup_ssl prepares the directories for SSL certificates.
setup_ssl() {
    if [ "$ENFORCE_SSL" != "true" ]; then
        return 0
    fi
    
    log "Setting up SSL certificates..."
    
    # Create SSL directories
    mkdir -p data/certs
    chmod 700 data/certs
    
    # Check if Let's Encrypt certificates exist
    if [ ! -f "data/certs/${DOMAIN}.crt" ]; then
        info "SSL certificates will be automatically generated by Caddy"
        info "Ensure DNS records point to this server before starting services"
    fi
    
    security_notice "SSL enforcement enabled ✅"
}

# deploy_infrastructure sets up the necessary directories and networks.
deploy_infrastructure() {
    log "Deploying core infrastructure..."
    
    # Create networks
    docker network create monitoring_network 2>/dev/null || true
    docker network create portainer_network 2>/dev/null || true
    
    # Create data directories with proper permissions
    directories=(
        "data/portainer"
        "data/grafana" 
        "data/prometheus"
        "data/postgres"
        "data/redis"
        "data/vault"
        "data/caddy"
        "data/certs"
        "data/backups"
        "logs"
    )
    
    for dir in "${directories[@]}"; do
        mkdir -p "$dir"
        chmod 755 "$dir"
    done
    
    # Secure sensitive directories
    chmod 700 data/vault data/certs
    
    info "Infrastructure setup completed ✅"
}

# deploy_services deploys all the services in the correct order.
deploy_services() {
    log "Deploying services..."
    
    # Determine Portainer deployment type
    if [ -n "${PORTAINER_LICENSE_KEY_NODE2:-}" ] && [ -n "${PORTAINER_LICENSE_KEY_NODE3:-}" ]; then
        PORTAINER_STACK="portainer-be-multinode.yml:Portainer Multi-Node Cluster"
        info "Multi-node Portainer deployment detected (3 licenses configured)"
    elif [ -n "${PORTAINER_LICENSE_KEY_NODE2:-}" ]; then
        PORTAINER_STACK="portainer-be-multinode.yml:Portainer Multi-Node Cluster"  
        info "Multi-node Portainer deployment detected (2 licenses configured)"
    else
        PORTAINER_STACK="portainer-be-enhanced.yml:Portainer Business Edition"
        info "Single-node Portainer deployment (1 license configured)"
    fi

    services_order=(
        "secrets/secrets-manager.yml:Secrets Management"
        "monitoring-stack.yml:Monitoring Stack"  
        "postgresql-ha.yml:PostgreSQL Database"
        "redis-cluster.yml:Redis Cache"
        "$PORTAINER_STACK"
        "dify-platform.yml:Dify LLM Platform"
        "caddy-ssl.yml:SSL Reverse Proxy"
        "unified-backup.yml:Backup System"
    )
    
    for service in "${services_order[@]}"; do
        compose_file="${service%:*}"
        service_name="${service#*:}"
        
        if [ -f "stacks/$compose_file" ]; then
            log "Deploying $service_name..."
            
            if docker compose -f "stacks/$compose_file" up -d; then
                info "$service_name deployed successfully ✅"
                
                # Wait for service to be healthy
                sleep 10
            else
                error "Failed to deploy $service_name"
            fi
        else
            warn "Service file not found: stacks/$compose_file"
        fi
    done
}

# verify_deployment checks the health and accessibility of the deployed services.
verify_deployment() {
    log "Verifying deployment..."
    
    # Check container health
    unhealthy=$(docker ps --filter "health=unhealthy" -q | wc -l)
    if [ "$unhealthy" -gt 0 ]; then
        warn "$unhealthy containers are unhealthy"
        docker ps --filter "health=unhealthy" --format "table {{.Names}}\t{{.Status}}"
    else
        info "All containers are healthy ✅"
    fi
    
    # Check service ports
    services=(
        "Portainer:9000"
        "Grafana:3000"
        "Prometheus:9090" 
        "Vault:8200"
    )
    
    for service in "${services[@]}"; do
        name="${service%:*}"
        port="${service#*:}"
        
        if curl -s --connect-timeout 5 "http://localhost:$port" >/dev/null 2>&1; then
            info "$name is accessible ✅"
        else
            warn "$name is not accessible on port $port"
        fi
    done
    
    # Security verification
    if [ "$ENFORCE_SSL" = "true" ]; then
        log "Verifying SSL configuration..."
        if curl -s --connect-timeout 5 "https://$DOMAIN" >/dev/null 2>&1; then
            security_notice "SSL is working ✅"
        else
            warn "SSL verification failed - check DNS and certificates"
        fi
    fi
    
    info "Deployment verification completed"
}

# show_deployment_info displays a summary of the deployment and next steps.
show_deployment_info() {
    log "🎉 Production deployment completed successfully!"
    
    cat << EOF

${GREEN}=== PRODUCTION DEPLOYMENT SUMMARY ===${NC}

${YELLOW}🌐 Service URLs:${NC}
  Portainer BE:     https://ptr.$DOMAIN (admin/check-.env)
  Grafana:          https://grf.$DOMAIN 
  Prometheus:       https://prm.$DOMAIN
  Dify Platform:    https://dfy.$DOMAIN
  Vault:            https://vault.$DOMAIN

${YELLOW}🔐 Security Features Enabled:${NC}
$([ "$REQUIRE_GPG_VERIFICATION" = "true" ] && echo "  ✅ GPG commit verification" || echo "  ❌ GPG commit verification")
$([ "$REQUIRE_SSH_KEY_AUTH" = "true" ] && echo "  ✅ SSH key authentication" || echo "  ❌ SSH key authentication")  
$([ "$ENABLE_SECURITY_SCANNING" = "true" ] && echo "  ✅ Security scanning" || echo "  ❌ Security scanning")
$([ "$ENFORCE_SSL" = "true" ] && echo "  ✅ SSL/TLS enforcement" || echo "  ❌ SSL/TLS enforcement")
$([ "$ENABLE_BACKUP_ENCRYPTION" = "true" ] && echo "  ✅ Backup encryption" || echo "  ❌ Backup encryption")

${YELLOW}📋 Next Steps:${NC}
  1. Configure DNS A records for *.${DOMAIN} → $(curl -s ifconfig.me)
  2. Access Portainer and complete initial setup
  3. Review monitoring dashboards in Grafana
  4. Test backup system: docker exec unified-backup backup-now
  5. Configure Edge agents for IoT devices

${YELLOW}🛠 Management Commands:${NC}
  View logs:        docker compose logs <service>
  Restart stack:    docker compose restart
  Update images:    docker compose pull && docker compose up -d
  Backup now:       docker exec unified-backup /usr/local/bin/backup-script.sh
  Security scan:    ./scripts/production-deploy.sh --security-scan

${YELLOW}📊 System Status:${NC}
  Containers:       $(docker ps -q | wc -l) running
  Networks:         $(docker network ls -q | wc -l) created
  Volumes:          $(docker volume ls -q | wc -l) mounted

${RED}⚠️  IMPORTANT SECURITY NOTES:${NC}
  - Change default passwords in .env file
  - Configure firewall to restrict access
  - Enable automatic security updates
  - Monitor logs for suspicious activity
  - Regularly backup and test restore procedures

EOF
}

# main is the primary function of the script.
# It parses command-line arguments and orchestrates the deployment process.
main() {
    banner
    
    # Parse command line arguments
    while [[ $# -gt 0 ]]; do
        case $1 in
            --generate-secrets)
                GENERATE_SECRETS="true"
                shift
                ;;
            --skip-gpg)
                REQUIRE_GPG_VERIFICATION="false"
                shift
                ;;
            --skip-ssh)
                REQUIRE_SSH_KEY_AUTH="false"
                shift
                ;;
            --skip-security-scan)
                ENABLE_SECURITY_SCANNING="false"
                shift
                ;;
            --no-ssl)
                ENFORCE_SSL="false"
                shift
                ;;
            --security-scan-only)
                security_scan
                exit 0
                ;;
            --help|-h)
                cat << EOF
Production Deployment Script

Options:
  --generate-secrets     Generate production secrets
  --skip-gpg            Skip GPG verification
  --skip-ssh            Skip SSH key authentication
  --skip-security-scan  Skip security scanning
  --no-ssl              Disable SSL enforcement
  --security-scan-only  Run security scan only
  --help               Show this help

Examples:
  $0                           # Full production deployment
  $0 --generate-secrets        # Generate secrets and deploy
  $0 --skip-gpg --no-ssl      # Deploy without GPG or SSL
  $0 --security-scan-only     # Security scan only

EOF
                exit 0
                ;;
            *)
                error "Unknown option: $1"
                ;;
        esac
    done
    
    cd "$PROJECT_ROOT"
    
    # Execute deployment steps
    security_preflight
    verify_repository
    
    if [ "$GENERATE_SECRETS" = "true" ] || [ ! -f ".env" ]; then
        generate_secrets
    fi
    
    validate_environment
    security_scan
    setup_ssl
    deploy_infrastructure
    deploy_services
    
    # Wait for services to stabilize
    log "Waiting for services to stabilize..."
    sleep 30
    
    verify_deployment
    
    # Configure registries if Portainer is running
    if curl -s --connect-timeout 5 "http://localhost:9000/api/system/info" >/dev/null 2>&1; then
        log "Configuring Docker Hub registry in Portainer..."
        if [ -f "$SCRIPT_DIR/configure-registries.sh" ]; then
            "$SCRIPT_DIR/configure-registries.sh" || warn "Registry configuration failed, can be done manually"
        fi
    fi
    
    show_deployment_info
    
    security_notice "🔒 Production deployment completed with security measures enabled!"
}

# Handle interrupts gracefully
trap 'error "Deployment interrupted by user"' INT TERM

# Run main function with all arguments
main "$@"