#!/bin/bash

# =============================================================================
# Portainer Business Edition - Automated Stack Deployment Script
# =============================================================================

set -euo pipefail

# Configuration
PORTAINER_URL="http://localhost:9000"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"
ENV_FILE="$PROJECT_DIR/.env"

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# Logging functions
log_info() { echo -e "${BLUE}[INFO]${NC} $1"; }
log_success() { echo -e "${GREEN}[SUCCESS]${NC} $1"; }
log_warning() { echo -e "${YELLOW}[WARNING]${NC} $1"; }
log_error() { echo -e "${RED}[ERROR]${NC} $1"; }

# Load environment variables
if [[ -f "$ENV_FILE" ]]; then
    source "$ENV_FILE"
    log_info "Loaded environment variables from $ENV_FILE"
else
    log_error "Environment file not found: $ENV_FILE"
    exit 1
fi

# Function to check if Portainer is accessible
check_portainer() {
    log_info "Checking Portainer accessibility..."
    if curl -s -k "${PORTAINER_URL}/api/status" > /dev/null; then
        log_success "Portainer is accessible at ${PORTAINER_URL}"
        return 0
    else
        log_error "Portainer is not accessible at ${PORTAINER_URL}"
        return 1
    fi
}

# Function to authenticate with Portainer
portainer_auth() {
    local username="${1:-admin}"
    local password="$2"
    
    log_info "Authenticating with Portainer..."
    
    local auth_response
    auth_response=$(curl -s -k -X POST "${PORTAINER_URL}/api/auth" \
        -H "Content-Type: application/json" \
        -d "{\"Username\":\"${username}\",\"Password\":\"${password}\"}" 2>/dev/null)
    
    if [[ $? -eq 0 ]] && [[ -n "$auth_response" ]]; then
        local token
        token=$(echo "$auth_response" | jq -r '.jwt // empty' 2>/dev/null)
        
        if [[ -n "$token" && "$token" != "null" ]]; then
            log_success "Authentication successful"
            echo "$token"
            return 0
        else
            log_error "Failed to extract JWT token from response"
            return 1
        fi
    else
        log_error "Authentication failed"
        return 1
    fi
}

# Function to create Docker network if not exists
create_network() {
    local token="$1"
    local network_name="dify_network"
    
    log_info "Creating Docker network: ${network_name}"
    
    # Check if network exists
    local networks_response
    networks_response=$(curl -s -k -X GET "${PORTAINER_URL}/api/endpoints/1/docker/networks" \
        -H "Authorization: Bearer ${token}")
    
    if echo "$networks_response" | jq -e --arg name "$network_name" '.[] | select(.Name == $name)' > /dev/null 2>&1; then
        log_warning "Network ${network_name} already exists"
        return 0
    fi
    
    # Create network
    local create_response
    create_response=$(curl -s -k -X POST "${PORTAINER_URL}/api/endpoints/1/docker/networks/create" \
        -H "Authorization: Bearer ${token}" \
        -H "Content-Type: application/json" \
        -d "{\"Name\":\"${network_name}\",\"Driver\":\"bridge\"}")
    
    if [[ $? -eq 0 ]]; then
        log_success "Network ${network_name} created successfully"
    else
        log_error "Failed to create network ${network_name}"
        return 1
    fi
}

# Function to deploy stack via Portainer API
deploy_stack() {
    local token="$1"
    local stack_name="$2"
    local compose_file="$3"
    local env_vars="$4"
    
    log_info "Deploying stack: ${stack_name}"
    
    if [[ ! -f "$compose_file" ]]; then
        log_error "Compose file not found: $compose_file"
        return 1
    fi
    
    # Base64 encode compose file content
    local compose_content
    compose_content=$(base64 -w0 "$compose_file")
    
    # Create stack payload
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
    response=$(curl -s -k -X POST "${PORTAINER_URL}/api/stacks" \
        -H "Authorization: Bearer ${token}" \
        -H "Content-Type: application/json" \
        -d "$payload")
    
    if [[ $? -eq 0 ]]; then
        local stack_id
        stack_id=$(echo "$response" | jq -r '.Id // empty' 2>/dev/null)
        
        if [[ -n "$stack_id" && "$stack_id" != "null" ]]; then
            log_success "Stack ${stack_name} deployed successfully (ID: ${stack_id})"
            return 0
        else
            log_error "Stack deployment failed: $(echo "$response" | jq -r '.message // .error // "Unknown error"' 2>/dev/null)"
            return 1
        fi
    else
        log_error "Failed to deploy stack ${stack_name}"
        return 1
    fi
}

# Function to wait for stack health
wait_for_stack_health() {
    local token="$1"
    local stack_name="$2"
    local timeout="${3:-300}"
    
    log_info "Waiting for stack ${stack_name} to become healthy..."
    
    local elapsed=0
    while [[ $elapsed -lt $timeout ]]; do
        local stacks_response
        stacks_response=$(curl -s -k -X GET "${PORTAINER_URL}/api/stacks" \
            -H "Authorization: Bearer ${token}")
        
        if [[ $? -eq 0 ]]; then
            local stack_status
            stack_status=$(echo "$stacks_response" | jq -r --arg name "$stack_name" '.[] | select(.Name == $name) | .Status // empty' 2>/dev/null)
            
            if [[ "$stack_status" == "1" ]]; then
                log_success "Stack ${stack_name} is healthy"
                return 0
            fi
        fi
        
        sleep 10
        elapsed=$((elapsed + 10))
        echo -n "."
    done
    
    echo
    log_warning "Stack ${stack_name} health check timed out after ${timeout}s"
    return 1
}

# Main deployment function
main() {
    log_info "Starting Portainer-managed deployment..."
    
    # Check prerequisites
    check_portainer || exit 1
    
    # Get authentication credentials
    local username="${PORTAINER_ADMIN_USER:-admin}"
    local password
    
    if [[ -n "${PORTAINER_ADMIN_PASSWORD:-}" ]]; then
        password="$PORTAINER_ADMIN_PASSWORD"
    else
        read -s -p "Enter Portainer admin password: " password
        echo
    fi
    
    # Authenticate
    local token
    token=$(portainer_auth "$username" "$password") || exit 1
    
    # Create network
    create_network "$token" || exit 1
    
    # Define stack deployments
    declare -A stacks=(
        ["postgresql-cluster"]="$PROJECT_DIR/portainer-stacks/postgresql-cluster.yml"
        ["redis-cluster"]="$PROJECT_DIR/portainer-stacks/redis-cluster.yml"
        ["dify-platform"]="$PROJECT_DIR/portainer-stacks/dify-complete.yml"
        ["monitoring-complete"]="$PROJECT_DIR/portainer-stacks/monitoring-complete.yml"
    )
    
    # Deploy stacks in order
    for stack_name in "postgresql-cluster" "redis-cluster" "dify-platform" "monitoring-complete"; do
        local compose_file="${stacks[$stack_name]}"
        
        # Prepare environment variables for this stack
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
            "dify-platform")
                env_vars=$(jq -n \
                    --arg secret_key "${SECRET_KEY:-}" \
                    --arg init_pass "${INIT_PASSWORD:-}" \
                    --arg pg_pass "${POSTGRES_PASSWORD:-}" \
                    --arg redis_pass "${REDIS_PASSWORD:-}" \
                    --arg weaviate_key "${WEAVIATE_API_KEY:-}" \
                    --arg code_key "${CODE_EXECUTION_API_KEY:-dify-sandbox}" \
                    '[
                        {name: "SECRET_KEY", value: $secret_key},
                        {name: "INIT_PASSWORD", value: $init_pass},
                        {name: "POSTGRES_PASSWORD", value: $pg_pass},
                        {name: "REDIS_PASSWORD", value: $redis_pass},
                        {name: "WEAVIATE_API_KEY", value: $weaviate_key},
                        {name: "CODE_EXECUTION_API_KEY", value: $code_key}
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
        
        # Deploy stack
        if deploy_stack "$token" "$stack_name" "$compose_file" "$env_vars"; then
            # Wait for stack to be healthy before proceeding
            wait_for_stack_health "$token" "$stack_name" 120
        else
            log_error "Failed to deploy stack: $stack_name"
            exit 1
        fi
        
        log_info "Waiting 30 seconds before next stack deployment..."
        sleep 30
    done
    
    log_success "All stacks deployed successfully!"
    log_info "Access your services:"
    log_info "  - Portainer:      https://ptr.dobeu.net"
    log_info "  - Dify Platform:  https://dfy.dobeu.net"
    log_info "  - Grafana:        https://grf.dobeu.net"
    log_info "  - pgAdmin:        https://pga.dobeu.net"
    log_info "  - Redis Commander: https://rdb.dobeu.net"
}

# Run main function
main "$@"