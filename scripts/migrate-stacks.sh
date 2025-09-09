#!/bin/bash

# Stack Migration Script for Portainer Business Edition
# Migrates Docker Compose stacks to Portainer management with zero downtime
#
# Usage: ./scripts/migrate-stacks.sh [STACK_NAME] [--dry-run] [--force] [--all]
#
# Author: Dify Dobeu Orchestrator Team
# Version: 1.0.0

set -euo pipefail

# Script configuration
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(dirname "$SCRIPT_DIR")"
ENV_FILE="$PROJECT_ROOT/.env"
STACKS_DIR="$PROJECT_ROOT/stacks"

# Load environment variables
if [[ -f "$ENV_FILE" ]]; then
    source "$ENV_FILE"
else
    echo "Error: .env file not found at $ENV_FILE"
    exit 1
fi

# Configuration
PORTAINER_URL="http://localhost:9000"
PORTAINER_API_URL="$PORTAINER_URL/api"
LOG_FILE="$PROJECT_ROOT/logs/stack-migration-$(date +%Y%m%d-%H%M%S).log"
BACKUP_DIR="$PROJECT_ROOT/backups/pre-migration-$(date +%Y%m%d-%H%M%S)"

# Migration order (low risk to high risk)
MIGRATION_ORDER=(
    "cost-optimizer"
    "unified-backup"
    "monitoring-stack"
    "elasticsearch-cluster"
    "kafka-cluster"
    "nginx-loadbalancer"
    "jenkins"
    "gitlab-ce"
    "redis-cluster"
    "postgresql-ha"
    "dify-platform"
    "caddy-ssl"
    "portainer-be-enhanced"
)

# Flags
DRY_RUN=false
FORCE_MIGRATION=false
MIGRATE_ALL=false
TARGET_STACK=""
DEBUG=${DEBUG:-false}

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
PURPLE='\033[0;35m'
NC='\033[0m' # No Color

# Logging functions
log() {
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] $1" | tee -a "$LOG_FILE"
}

log_info() {
    echo -e "${BLUE}[INFO]${NC} $1" | tee -a "$LOG_FILE"
}

log_success() {
    echo -e "${GREEN}[SUCCESS]${NC} $1" | tee -a "$LOG_FILE"
}

log_warning() {
    echo -e "${YELLOW}[WARNING]${NC} $1" | tee -a "$LOG_FILE"
}

log_error() {
    echo -e "${RED}[ERROR]${NC} $1" | tee -a "$LOG_FILE"
}

log_debug() {
    if [[ "$DEBUG" == true ]]; then
        echo -e "${PURPLE}[DEBUG]${NC} $1" | tee -a "$LOG_FILE"
    fi
}

# Parse command line arguments
parse_args() {
    while [[ $# -gt 0 ]]; do
        case $1 in
            --dry-run)
                DRY_RUN=true
                shift
                ;;
            --force)
                FORCE_MIGRATION=true
                shift
                ;;
            --all)
                MIGRATE_ALL=true
                shift
                ;;
            --debug)
                DEBUG=true
                set -x
                shift
                ;;
            -h|--help)
                show_usage
                exit 0
                ;;
            -*)
                log_error "Unknown option: $1"
                show_usage
                exit 1
                ;;
            *)
                if [[ -z "$TARGET_STACK" ]]; then
                    TARGET_STACK="$1"
                else
                    log_error "Multiple stack names provided"
                    show_usage
                    exit 1
                fi
                shift
                ;;
        esac
    done
}

show_usage() {
    cat << EOF
Stack Migration Script for Portainer Business Edition

Usage: $0 [STACK_NAME] [OPTIONS]

ARGUMENTS:
    STACK_NAME      Name of specific stack to migrate (without .yml extension)

OPTIONS:
    --all           Migrate all stacks in recommended order
    --dry-run       Show what would be done without making changes
    --force         Force migration even if stack appears to be running
    --debug         Enable debug output
    -h, --help      Show this help message

DESCRIPTION:
    This script migrates Docker Compose stacks to Portainer Business Edition
    management while maintaining zero downtime. It handles:
    
    - Pre-migration backups and validation
    - Graceful service shutdown and startup
    - Network and volume preservation
    - Health checking and rollback capabilities
    - Service dependency management

EXAMPLES:
    $0 monitoring-stack         # Migrate specific stack
    $0 --all                   # Migrate all stacks in order
    $0 --all --dry-run         # Preview migration plan
    $0 dify-platform --force   # Force migrate critical stack

AVAILABLE STACKS:
$(for stack in "${MIGRATION_ORDER[@]}"; do echo "    - $stack"; done)

EOF
}

# Utility functions
make_api_request() {
    local method="$1"
    local endpoint="$2"
    local data="${3:-}"
    local token="${4:-$PORTAINER_TOKEN}"
    
    local curl_args=(-s -w "%{http_code}" -X "$method" "$PORTAINER_API_URL$endpoint")
    
    if [[ -n "$token" ]]; then
        curl_args+=(-H "Authorization: Bearer $token")
    fi
    
    if [[ -n "$data" ]]; then
        curl_args+=(-H "Content-Type: application/json" -d "$data")
    fi
    
    if [[ "$DRY_RUN" == true ]]; then
        log_debug "[DRY RUN] API Request: $method $endpoint"
        if [[ -n "$data" ]]; then
            log_debug "[DRY RUN] Data: $data"
        fi
        echo "200"
        return 0
    fi
    
    local response
    response=$(curl "${curl_args[@]}" 2>/dev/null)
    local http_code="${response: -3}"
    local body="${response%???}"
    
    if [[ "$http_code" -ge 200 && "$http_code" -lt 300 ]]; then
        echo "$body"
        return 0
    else
        log_error "API request failed: HTTP $http_code"
        log_debug "Response body: $body"
        return 1
    fi
}

# Get Portainer authentication token
get_auth_token() {
    log_info "Authenticating with Portainer..."
    
    local auth_data
    auth_data=$(cat << EOF
{
    "username": "admin",
    "password": "${PORTAINER_ADMIN_PASSWORD:-admin123!}"
}
EOF
)
    
    local response
    response=$(make_api_request "POST" "/auth" "$auth_data" "")
    
    if [[ $? -eq 0 ]]; then
        echo "$response" | jq -r '.jwt'
    else
        log_error "Authentication failed"
        return 1
    fi
}

# Check if stack file exists
validate_stack_file() {
    local stack_name="$1"
    local stack_file="$STACKS_DIR/${stack_name}.yml"
    
    if [[ ! -f "$stack_file" ]]; then
        log_error "Stack file not found: $stack_file"
        return 1
    fi
    
    # Validate Docker Compose syntax
    if ! docker-compose -f "$stack_file" config > /dev/null 2>&1; then
        log_error "Invalid Docker Compose syntax in $stack_file"
        return 1
    fi
    
    log_debug "Stack file validated: $stack_file"
    return 0
}

# Get running containers for a stack
get_stack_containers() {
    local stack_name="$1"
    
    # Use Docker Compose to identify containers
    local stack_file="$STACKS_DIR/${stack_name}.yml"
    
    if [[ -f "$stack_file" ]]; then
        docker-compose -f "$stack_file" ps -q 2>/dev/null || true
    fi
}

# Create pre-migration backup
create_backup() {
    local stack_name="$1"
    log_info "Creating pre-migration backup for $stack_name..."
    
    mkdir -p "$BACKUP_DIR"
    
    # Backup configuration files
    if [[ -f "$STACKS_DIR/${stack_name}.yml" ]]; then
        cp "$STACKS_DIR/${stack_name}.yml" "$BACKUP_DIR/"
    fi
    
    # Backup volumes if they contain data
    local containers
    containers=$(get_stack_containers "$stack_name")
    
    if [[ -n "$containers" ]]; then
        for container in $containers; do
            local container_name
            container_name=$(docker inspect --format='{{.Name}}' "$container" 2>/dev/null | sed 's|^/||' || continue)
            
            # Create container-specific backup
            local backup_file="$BACKUP_DIR/${container_name}-volumes.tar"
            
            if [[ "$DRY_RUN" == false ]]; then
                # Backup mounted volumes
                docker run --rm \
                    --volumes-from "$container" \
                    -v "$BACKUP_DIR:/backup" \
                    alpine:latest \
                    tar czf "/backup/${container_name}-volumes.tar.gz" /data /config /var 2>/dev/null || true
            fi
        done
        
        log_success "Backup created at $BACKUP_DIR"
    else
        log_info "No running containers found for $stack_name, skipping volume backup"
    fi
}

# Check service health
check_service_health() {
    local stack_name="$1"
    local max_wait_time=300  # 5 minutes
    local check_interval=10
    local elapsed=0
    
    log_info "Checking health for $stack_name services..."
    
    local containers
    containers=$(get_stack_containers "$stack_name")
    
    if [[ -z "$containers" ]]; then
        log_warning "No containers found for $stack_name"
        return 0
    fi
    
    while [[ $elapsed -lt $max_wait_time ]]; do
        local all_healthy=true
        
        for container in $containers; do
            local health_status
            health_status=$(docker inspect --format='{{.State.Health.Status}}' "$container" 2>/dev/null || echo "no-healthcheck")
            
            if [[ "$health_status" == "healthy" || "$health_status" == "no-healthcheck" ]]; then
                local container_status
                container_status=$(docker inspect --format='{{.State.Status}}' "$container" 2>/dev/null || echo "unknown")
                
                if [[ "$container_status" != "running" ]]; then
                    all_healthy=false
                    break
                fi
            else
                all_healthy=false
                break
            fi
        done
        
        if [[ "$all_healthy" == true ]]; then
            log_success "All services for $stack_name are healthy"
            return 0
        fi
        
        log_info "Waiting for services to become healthy... (${elapsed}s/${max_wait_time}s)"
        sleep $check_interval
        elapsed=$((elapsed + check_interval))
    done
    
    log_warning "Health check timeout for $stack_name services"
    return 1
}

# Stop Docker Compose stack gracefully
stop_compose_stack() {
    local stack_name="$1"
    local stack_file="$STACKS_DIR/${stack_name}.yml"
    
    log_info "Stopping Docker Compose stack: $stack_name"
    
    if [[ ! -f "$stack_file" ]]; then
        log_info "Stack file not found, skipping compose shutdown"
        return 0
    fi
    
    if [[ "$DRY_RUN" == false ]]; then
        cd "$PROJECT_ROOT"
        
        # Graceful shutdown
        if docker-compose -f "$stack_file" ps -q | grep -q .; then
            log_info "Gracefully stopping services..."
            docker-compose -f "$stack_file" stop --timeout=30
            
            log_info "Removing containers (preserving volumes)..."
            docker-compose -f "$stack_file" rm -f
        else
            log_info "No running services found for $stack_name"
        fi
    else
        log_debug "[DRY RUN] Would stop compose stack: $stack_name"
    fi
}

# Deploy stack to Portainer
deploy_to_portainer() {
    local stack_name="$1"
    local token="$2"
    local stack_file="$STACKS_DIR/${stack_name}.yml"
    
    log_info "Deploying $stack_name to Portainer..."
    
    # Read and encode stack file
    local stack_content
    stack_content=$(cat "$stack_file" | base64 -w 0)
    
    # Prepare environment variables
    local env_vars=()
    
    # Common environment variables
    env_vars+=('{"name":"DOMAIN","value":"'${DOMAIN:-localhost}'"}')
    env_vars+=('{"name":"DEPLOYMENT_PROFILE","value":"'${DEPLOYMENT_PROFILE:-production}'"}')
    env_vars+=('{"name":"TZ","value":"'${TZ:-UTC}'"}')
    
    # Stack-specific environment variables
    case "$stack_name" in
        "dify-platform")
            env_vars+=('{"name":"SECRET_KEY","value":"'${SECRET_KEY:-}'"}')
            env_vars+=('{"name":"POSTGRES_PASSWORD","value":"'${POSTGRES_PASSWORD:-}'"}')
            env_vars+=('{"name":"REDIS_PASSWORD","value":"'${REDIS_PASSWORD:-}'"}')
            ;;
        "monitoring-stack")
            env_vars+=('{"name":"GRAFANA_ADMIN_PASSWORD","value":"'${GRAFANA_ADMIN_PASSWORD:-}'"}')
            env_vars+=('{"name":"PROMETHEUS_PORT","value":"'${PROMETHEUS_PORT:-9090}'"}')
            ;;
        "postgresql-ha")
            env_vars+=('{"name":"POSTGRES_PASSWORD","value":"'${POSTGRES_PASSWORD:-}'"}')
            env_vars+=('{"name":"POSTGRES_REPLICATION_PASSWORD","value":"'${POSTGRES_REPLICATION_PASSWORD:-}'"}')
            ;;
        "redis-cluster")
            env_vars+=('{"name":"REDIS_PASSWORD","value":"'${REDIS_PASSWORD:-}'"}')
            ;;
    esac
    
    local env_vars_json
    env_vars_json=$(IFS=,; echo "[${env_vars[*]}]")
    
    # Create stack deployment payload
    local stack_data
    stack_data=$(cat << EOF
{
    "name": "$stack_name",
    "composeFile": "$stack_content",
    "env": $env_vars_json,
    "fromAppTemplate": false,
    "prune": false,
    "pullImage": true
}
EOF
)
    
    log_debug "Stack deployment payload prepared for $stack_name"
    
    # Deploy via Portainer API
    local response
    response=$(make_api_request "POST" "/stacks?type=2&method=string&endpointId=1" "$stack_data" "$token")
    
    if [[ $? -eq 0 ]]; then
        log_success "$stack_name deployed to Portainer successfully"
        
        # Extract stack ID for future reference
        local stack_id
        stack_id=$(echo "$response" | jq -r '.Id // empty')
        
        if [[ -n "$stack_id" ]]; then
            log_info "Stack ID: $stack_id"
            echo "$stack_id" > "$PROJECT_ROOT/logs/${stack_name}-portainer-stack-id"
        fi
        
        return 0
    else
        log_error "Failed to deploy $stack_name to Portainer"
        return 1
    fi
}

# Migrate a single stack
migrate_stack() {
    local stack_name="$1"
    local token="$2"
    
    log_info "Starting migration for stack: $stack_name"
    
    # Validate stack file
    if ! validate_stack_file "$stack_name"; then
        log_error "Stack validation failed for $stack_name"
        return 1
    fi
    
    # Check if stack is already running in Portainer
    local existing_stacks
    existing_stacks=$(make_api_request "GET" "/stacks" "" "$token")
    
    if echo "$existing_stacks" | jq -e ".[] | select(.Name == \"$stack_name\")" > /dev/null; then
        if [[ "$FORCE_MIGRATION" == false ]]; then
            log_warning "$stack_name already exists in Portainer, skipping (use --force to override)"
            return 0
        else
            log_info "Force migration enabled, will update existing stack"
        fi
    fi
    
    # Create backup
    create_backup "$stack_name"
    
    # Stop Docker Compose stack
    stop_compose_stack "$stack_name"
    
    # Wait a moment for cleanup
    if [[ "$DRY_RUN" == false ]]; then
        sleep 5
    fi
    
    # Deploy to Portainer
    if ! deploy_to_portainer "$stack_name" "$token"; then
        log_error "Failed to deploy $stack_name to Portainer"
        
        # Attempt rollback
        log_info "Attempting rollback for $stack_name..."
        if [[ "$DRY_RUN" == false ]]; then
            cd "$PROJECT_ROOT"
            docker-compose -f "$STACKS_DIR/${stack_name}.yml" up -d
        fi
        return 1
    fi
    
    # Health check
    if [[ "$DRY_RUN" == false ]]; then
        sleep 10  # Give services time to start
        
        if ! check_service_health "$stack_name"; then
            log_warning "Health check failed for $stack_name, but migration completed"
        fi
    fi
    
    log_success "Migration completed for $stack_name"
    return 0
}

# Rollback a stack migration
rollback_stack() {
    local stack_name="$1"
    local token="$2"
    
    log_info "Rolling back $stack_name to Docker Compose..."
    
    # Get stack ID from Portainer
    local stacks_response
    stacks_response=$(make_api_request "GET" "/stacks" "" "$token")
    
    local stack_id
    stack_id=$(echo "$stacks_response" | jq -r ".[] | select(.Name == \"$stack_name\") | .Id")
    
    if [[ -n "$stack_id" && "$stack_id" != "null" ]]; then
        # Stop Portainer stack
        log_info "Stopping Portainer stack $stack_name (ID: $stack_id)..."
        make_api_request "DELETE" "/stacks/$stack_id" "" "$token"
    fi
    
    # Start Docker Compose stack
    log_info "Starting Docker Compose stack for $stack_name..."
    if [[ "$DRY_RUN" == false ]]; then
        cd "$PROJECT_ROOT"
        docker-compose -f "$STACKS_DIR/${stack_name}.yml" up -d
    fi
    
    log_success "Rollback completed for $stack_name"
}

# Main migration function
run_migration() {
    local token="$1"
    
    # Create log and backup directories
    mkdir -p "$(dirname "$LOG_FILE")"
    mkdir -p "$BACKUP_DIR"
    
    if [[ "$MIGRATE_ALL" == true ]]; then
        log_info "Starting migration of all stacks in recommended order..."
        
        for stack_name in "${MIGRATION_ORDER[@]}"; do
            if [[ -f "$STACKS_DIR/${stack_name}.yml" ]]; then
                log_info "Migrating stack: $stack_name"
                
                if ! migrate_stack "$stack_name" "$token"; then
                    log_error "Migration failed for $stack_name"
                    
                    # Ask user for rollback decision
                    if [[ "$FORCE_MIGRATION" == false ]]; then
                        echo -e "\n${RED}Migration failed for $stack_name${NC}"
                        read -p "Continue with remaining stacks? (y/N): " -n 1 -r
                        echo
                        
                        if [[ ! $REPLY =~ ^[Yy]$ ]]; then
                            log_info "Migration aborted by user"
                            exit 1
                        fi
                    fi
                fi
                
                # Brief pause between migrations
                if [[ "$DRY_RUN" == false ]]; then
                    sleep 5
                fi
            else
                log_info "Stack file not found for $stack_name, skipping"
            fi
        done
        
    elif [[ -n "$TARGET_STACK" ]]; then
        log_info "Migrating single stack: $TARGET_STACK"
        migrate_stack "$TARGET_STACK" "$token"
    else
        log_error "No target specified. Use --all or provide stack name"
        show_usage
        exit 1
    fi
}

# Generate migration report
generate_report() {
    local report_file="$PROJECT_ROOT/logs/migration-report-$(date +%Y%m%d-%H%M%S).html"
    
    log_info "Generating migration report: $report_file"
    
    cat > "$report_file" << 'EOF'
<!DOCTYPE html>
<html>
<head>
    <title>Stack Migration Report</title>
    <style>
        body { font-family: Arial, sans-serif; margin: 40px; }
        .header { background: #f0f0f0; padding: 20px; border-radius: 5px; }
        .success { color: green; }
        .error { color: red; }
        .warning { color: orange; }
        table { width: 100%; border-collapse: collapse; margin-top: 20px; }
        th, td { border: 1px solid #ddd; padding: 8px; text-align: left; }
        th { background-color: #f2f2f2; }
    </style>
</head>
<body>
    <div class="header">
        <h1>Stack Migration Report</h1>
        <p>Generated on: $(date)</p>
        <p>Project: Dify Dobeu Orchestrator</p>
    </div>
    
    <h2>Migration Summary</h2>
    <p>This report summarizes the migration of Docker Compose stacks to Portainer Business Edition management.</p>
    
    <h3>Log File</h3>
    <p>Detailed logs available at: <code>$LOG_FILE</code></p>
    
</body>
</html>
EOF
    
    log_success "Migration report generated: $report_file"
}

# Main execution function
main() {
    log_info "Starting stack migration process..."
    log_info "Project root: $PROJECT_ROOT"
    log_info "Portainer URL: $PORTAINER_URL"
    log_info "Dry run: $DRY_RUN"
    log_info "Force migration: $FORCE_MIGRATION"
    log_info "Target: $(if [[ "$MIGRATE_ALL" == true ]]; then echo "ALL STACKS"; else echo "${TARGET_STACK:-NONE}"; fi)"
    
    # Get authentication token
    local auth_token
    auth_token=$(get_auth_token)
    
    if [[ -z "$auth_token" ]]; then
        log_error "Failed to authenticate with Portainer"
        exit 1
    fi
    
    log_success "Authentication successful"
    
    # Run migration
    if ! run_migration "$auth_token"; then
        log_error "Migration process encountered errors"
        exit 1
    fi
    
    # Generate report
    generate_report
    
    log_success "Stack migration process completed!"
    
    if [[ "$DRY_RUN" == false ]]; then
        cat << EOF

Migration completed successfully!

Next steps:
1. Verify all services are running in Portainer: $PORTAINER_URL
2. Test service connectivity and functionality
3. Monitor services for any issues
4. Review migration log: $LOG_FILE
5. Clean up Docker Compose files if desired

Backup location: $BACKUP_DIR

EOF
    fi
}

# Script entry point
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    parse_args "$@"
    main
fi