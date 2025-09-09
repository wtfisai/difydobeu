#!/bin/bash

# =============================================================================
# Portainer Stack Manager - Automated Stack Lifecycle Management
# =============================================================================

set -euo pipefail

# Configuration
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"
PORTAINER_URL="http://localhost:9000"
STACKS_DIR="$PROJECT_DIR/portainer-stacks"

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

# Logging
log_info() { echo -e "${BLUE}[INFO]${NC} $1"; }
log_success() { echo -e "${GREEN}[SUCCESS]${NC} $1"; }
log_warning() { echo -e "${YELLOW}[WARNING]${NC} $1"; }
log_error() { echo -e "${RED}[ERROR]${NC} $1"; }

# Load environment
if [[ -f "$PROJECT_DIR/.env" ]]; then
    source "$PROJECT_DIR/.env"
fi

show_usage() {
    cat << EOF
Portainer Stack Manager

Usage: $0 <command> [options]

Commands:
    list                List all stacks
    deploy <stack>      Deploy a stack
    update <stack>      Update existing stack
    remove <stack>      Remove a stack
    restart <stack>     Restart stack services
    logs <stack>        Show stack logs
    health [stack]      Check stack health
    validate <stack>    Validate stack file
    backup <stack>      Backup stack configuration
    
Stack Options:
    postgresql-cluster  - HA PostgreSQL with pgAdmin
    redis-cluster      - Redis cluster with Sentinel
    dify-complete      - Complete Dify AI Platform
    monitoring-complete - Grafana + Prometheus

Global Options:
    --dry-run          Show what would be done
    --verbose          Enable verbose output
    --help             Show this help

Examples:
    $0 list
    $0 deploy dify-complete
    $0 health
    $0 update redis-cluster --verbose
    $0 backup postgresql-cluster
EOF
}

# Get Portainer auth token
get_auth_token() {
    local username="${PORTAINER_ADMIN_USER:-admin}"
    local password="${PORTAINER_ADMIN_PASSWORD:-}"
    
    if [[ -z "$password" ]]; then
        read -s -p "Enter Portainer admin password: " password
        echo
    fi
    
    local response
    response=$(curl -s -X POST "${PORTAINER_URL}/api/auth" \
        -H "Content-Type: application/json" \
        -d "{\"Username\":\"${username}\",\"Password\":\"${password}\"}")
    
    if [[ $? -eq 0 ]]; then
        echo "$response" | jq -r '.jwt // empty' 2>/dev/null
    else
        return 1
    fi
}

# List all stacks
list_stacks() {
    local token="$1"
    
    log_info "Listing Portainer stacks..."
    
    local response
    response=$(curl -s -X GET "${PORTAINER_URL}/api/stacks" \
        -H "Authorization: Bearer ${token}")
    
    if [[ $? -eq 0 ]]; then
        echo "$response" | jq -r '.[] | "\(.Name)\t\(.Status)\t\(.CreationDate)\t\(.UpdateDate)"' | \
        column -t -s $'\t' -N "NAME,STATUS,CREATED,UPDATED"
    else
        log_error "Failed to list stacks"
        return 1
    fi
}

# Deploy stack
deploy_stack() {
    local token="$1"
    local stack_name="$2"
    local dry_run="${3:-false}"
    
    local compose_file="$STACKS_DIR/${stack_name}.yml"
    
    if [[ ! -f "$compose_file" ]]; then
        log_error "Stack file not found: $compose_file"
        return 1
    fi
    
    log_info "Deploying stack: $stack_name"
    
    # Validate compose file first
    if ! docker compose -f "$compose_file" config --quiet; then
        log_error "Stack validation failed: $stack_name"
        return 1
    fi
    
    # Check if stack already exists
    local existing_stacks
    existing_stacks=$(curl -s -X GET "${PORTAINER_URL}/api/stacks" \
        -H "Authorization: Bearer ${token}")
    
    local stack_id
    stack_id=$(echo "$existing_stacks" | jq -r --arg name "$stack_name" '.[] | select(.Name == $name) | .Id // empty')
    
    if [[ -n "$stack_id" ]]; then
        log_warning "Stack $stack_name already exists (ID: $stack_id)"
        read -p "Update existing stack? (y/N): " -n 1 -r
        echo
        if [[ $REPLY =~ ^[Yy]$ ]]; then
            update_stack "$token" "$stack_name" "$dry_run"
            return $?
        else
            return 0
        fi
    fi
    
    if [[ "$dry_run" == "true" ]]; then
        log_info "[DRY RUN] Would deploy stack: $stack_name"
        return 0
    fi
    
    # Prepare environment variables based on stack type
    local env_vars='[]'
    case "$stack_name" in
        "postgresql-cluster")
            env_vars=$(jq -n \
                --arg pg_pass "${POSTGRES_PASSWORD:-}" \
                --arg repl_pass "${REPLICATION_PASSWORD:-}" \
                --arg pgadmin_email "${PGADMIN_EMAIL:-admin@dobeu.net}" \
                --arg pgadmin_pass "${PGADMIN_PASSWORD:-}" \
                '[
                    {name: "POSTGRES_PASSWORD", value: $pg_pass},
                    {name: "REPLICATION_PASSWORD", value: $repl_pass},
                    {name: "PGADMIN_EMAIL", value: $pgadmin_email},
                    {name: "PGADMIN_PASSWORD", value: $pgadmin_pass}
                ]')
            ;;
        "redis-cluster")
            env_vars=$(jq -n \
                --arg redis_pass "${REDIS_PASSWORD:-}" \
                --arg redis_cmd_user "${REDIS_COMMANDER_USER:-admin}" \
                --arg redis_cmd_pass "${REDIS_COMMANDER_PASSWORD:-}" \
                '[
                    {name: "REDIS_PASSWORD", value: $redis_pass},
                    {name: "REDIS_COMMANDER_USER", value: $redis_cmd_user},
                    {name: "REDIS_COMMANDER_PASSWORD", value: $redis_cmd_pass}
                ]')
            ;;
        "dify-complete")
            env_vars=$(jq -n \
                --arg secret_key "${SECRET_KEY:-}" \
                --arg init_pass "${INIT_PASSWORD:-}" \
                --arg pg_pass "${POSTGRES_PASSWORD:-}" \
                --arg redis_pass "${REDIS_PASSWORD:-}" \
                '[
                    {name: "SECRET_KEY", value: $secret_key},
                    {name: "INIT_PASSWORD", value: $init_pass},
                    {name: "POSTGRES_PASSWORD", value: $pg_pass},
                    {name: "REDIS_PASSWORD", value: $redis_pass}
                ]')
            ;;
        "monitoring-complete")
            env_vars=$(jq -n \
                --arg grafana_user "${GRAFANA_ADMIN_USER:-admin}" \
                --arg grafana_pass "${GRAFANA_ADMIN_PASSWORD:-}" \
                '[
                    {name: "GRAFANA_ADMIN_USER", value: $grafana_user},
                    {name: "GRAFANA_ADMIN_PASSWORD", value: $grafana_pass}
                ]')
            ;;
    esac
    
    # Base64 encode compose file
    local compose_content
    compose_content=$(base64 -w0 "$compose_file")
    
    # Create deployment payload
    local payload
    payload=$(jq -n \
        --arg name "$stack_name" \
        --arg compose "$compose_content" \
        --argjson env "$env_vars" \
        '{
            Name: $name,
            ComposeFile: $compose,
            Env: $env,
            EndpointId: 1
        }')
    
    # Deploy stack
    local response
    response=$(curl -s -X POST "${PORTAINER_URL}/api/stacks" \
        -H "Authorization: Bearer ${token}" \
        -H "Content-Type: application/json" \
        -d "$payload")
    
    if [[ $? -eq 0 ]]; then
        local new_stack_id
        new_stack_id=$(echo "$response" | jq -r '.Id // empty')
        
        if [[ -n "$new_stack_id" && "$new_stack_id" != "null" ]]; then
            log_success "Stack $stack_name deployed successfully (ID: $new_stack_id)"
            
            # Wait for deployment to complete
            log_info "Waiting for stack to become healthy..."
            sleep 10
            check_stack_health "$token" "$stack_name"
        else
            log_error "Stack deployment failed: $(echo "$response" | jq -r '.message // .error // "Unknown error"')"
            return 1
        fi
    else
        log_error "Failed to deploy stack $stack_name"
        return 1
    fi
}

# Update existing stack
update_stack() {
    local token="$1"
    local stack_name="$2"
    local dry_run="${3:-false}"
    
    log_info "Updating stack: $stack_name"
    
    # Get stack ID
    local stacks_response
    stacks_response=$(curl -s -X GET "${PORTAINER_URL}/api/stacks" \
        -H "Authorization: Bearer ${token}")
    
    local stack_id
    stack_id=$(echo "$stacks_response" | jq -r --arg name "$stack_name" '.[] | select(.Name == $name) | .Id // empty')
    
    if [[ -z "$stack_id" ]]; then
        log_error "Stack not found: $stack_name"
        return 1
    fi
    
    if [[ "$dry_run" == "true" ]]; then
        log_info "[DRY RUN] Would update stack: $stack_name (ID: $stack_id)"
        return 0
    fi
    
    # Update stack (simplified - pull latest images)
    local response
    response=$(curl -s -X PUT "${PORTAINER_URL}/api/stacks/${stack_id}?endpointId=1" \
        -H "Authorization: Bearer ${token}" \
        -H "Content-Type: application/json" \
        -d '{"PullImage": true}')
    
    if [[ $? -eq 0 ]]; then
        log_success "Stack $stack_name updated successfully"
    else
        log_error "Failed to update stack $stack_name"
        return 1
    fi
}

# Remove stack
remove_stack() {
    local token="$1"
    local stack_name="$2"
    local dry_run="${3:-false}"
    
    log_warning "Removing stack: $stack_name"
    read -p "Are you sure? (y/N): " -n 1 -r
    echo
    
    if [[ ! $REPLY =~ ^[Yy]$ ]]; then
        log_info "Operation cancelled"
        return 0
    fi
    
    # Get stack ID
    local stacks_response
    stacks_response=$(curl -s -X GET "${PORTAINER_URL}/api/stacks" \
        -H "Authorization: Bearer ${token}")
    
    local stack_id
    stack_id=$(echo "$stacks_response" | jq -r --arg name "$stack_name" '.[] | select(.Name == $name) | .Id // empty')
    
    if [[ -z "$stack_id" ]]; then
        log_error "Stack not found: $stack_name"
        return 1
    fi
    
    if [[ "$dry_run" == "true" ]]; then
        log_info "[DRY RUN] Would remove stack: $stack_name (ID: $stack_id)"
        return 0
    fi
    
    local response
    response=$(curl -s -X DELETE "${PORTAINER_URL}/api/stacks/${stack_id}?external=false&endpointId=1" \
        -H "Authorization: Bearer ${token}")
    
    if [[ $? -eq 0 ]]; then
        log_success "Stack $stack_name removed successfully"
    else
        log_error "Failed to remove stack $stack_name"
        return 1
    fi
}

# Check stack health
check_stack_health() {
    local token="$1"
    local stack_name="${2:-}"
    
    if [[ -n "$stack_name" ]]; then
        log_info "Checking health for stack: $stack_name"
        
        # Get stack containers and check their status
        local containers
        containers=$(docker ps --filter "label=com.docker.compose.project=$stack_name" --format "{{.Names}}\t{{.Status}}")
        
        if [[ -n "$containers" ]]; then
            echo "Container Status:"
            echo "$containers" | column -t -s $'\t'
            
            # Check if all containers are healthy
            local unhealthy_count
            unhealthy_count=$(echo "$containers" | grep -c "unhealthy\|Exited" || echo "0")
            
            if [[ "$unhealthy_count" -eq 0 ]]; then
                log_success "All containers in stack $stack_name are healthy"
            else
                log_warning "$unhealthy_count container(s) in stack $stack_name are unhealthy"
            fi
        else
            log_warning "No containers found for stack: $stack_name"
        fi
    else
        log_info "Checking overall system health..."
        
        # Check Portainer itself
        if curl -s "${PORTAINER_URL}/api/system/info" > /dev/null; then
            log_success "Portainer API is accessible"
        else
            log_error "Portainer API is not accessible"
        fi
        
        # Check all containers
        local total_containers
        total_containers=$(docker ps -q | wc -l)
        log_info "Total running containers: $total_containers"
        
        # Check key services
        local services=("dify-api" "postgres-primary" "redis-master" "grafana")
        for service in "${services[@]}"; do
            if docker ps --filter "name=$service" --format "{{.Names}}" | grep -q "$service"; then
                log_success "$service is running"
            else
                log_warning "$service is not running"
            fi
        done
    fi
}

# Validate stack file
validate_stack() {
    local stack_name="$1"
    local compose_file="$STACKS_DIR/${stack_name}.yml"
    
    log_info "Validating stack file: $stack_name"
    
    if [[ ! -f "$compose_file" ]]; then
        log_error "Stack file not found: $compose_file"
        return 1
    fi
    
    if docker compose -f "$compose_file" config --quiet; then
        log_success "Stack file $stack_name is valid"
    else
        log_error "Stack file $stack_name is invalid"
        return 1
    fi
}

# Main execution
main() {
    local command="${1:-help}"
    local stack_name="${2:-}"
    local dry_run=false
    local verbose=false
    
    # Parse options
    while [[ $# -gt 0 ]]; do
        case $1 in
            --dry-run)
                dry_run=true
                shift
                ;;
            --verbose)
                verbose=true
                set -x
                shift
                ;;
            --help)
                show_usage
                exit 0
                ;;
            *)
                shift
                ;;
        esac
    done
    
    case "$command" in
        list)
            local token
            token=$(get_auth_token) || { log_error "Authentication failed"; exit 1; }
            list_stacks "$token"
            ;;
        deploy)
            if [[ -z "$stack_name" ]]; then
                log_error "Stack name required for deploy command"
                show_usage
                exit 1
            fi
            local token
            token=$(get_auth_token) || { log_error "Authentication failed"; exit 1; }
            deploy_stack "$token" "$stack_name" "$dry_run"
            ;;
        update)
            if [[ -z "$stack_name" ]]; then
                log_error "Stack name required for update command"
                exit 1
            fi
            local token
            token=$(get_auth_token) || { log_error "Authentication failed"; exit 1; }
            update_stack "$token" "$stack_name" "$dry_run"
            ;;
        remove)
            if [[ -z "$stack_name" ]]; then
                log_error "Stack name required for remove command"
                exit 1
            fi
            local token
            token=$(get_auth_token) || { log_error "Authentication failed"; exit 1; }
            remove_stack "$token" "$stack_name" "$dry_run"
            ;;
        health)
            local token
            token=$(get_auth_token) || { log_error "Authentication failed"; exit 1; }
            check_stack_health "$token" "$stack_name"
            ;;
        validate)
            if [[ -z "$stack_name" ]]; then
                log_error "Stack name required for validate command"
                exit 1
            fi
            validate_stack "$stack_name"
            ;;
        logs)
            if [[ -z "$stack_name" ]]; then
                log_error "Stack name required for logs command"
                exit 1
            fi
            docker compose -p "$stack_name" logs -f
            ;;
        help|--help|-h)
            show_usage
            ;;
        *)
            log_error "Unknown command: $command"
            show_usage
            exit 1
            ;;
    esac
}

# Execute main function with all arguments
main "$@"