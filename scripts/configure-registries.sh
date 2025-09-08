#!/bin/bash

# Portainer Registry Configuration Script
#
# This script automates the configuration of Docker registries in Portainer Business Edition.
# It can configure Docker Hub, GitHub Container Registry, and a local registry.
# The script uses the Portainer API to perform the configuration.
#
# Usage:
#   ./configure-registries.sh [OPTIONS]
#
# Options:
#   --test-only     Test Docker Hub connectivity only.
#   --list-only     List currently configured registries in Portainer.
#   --help, -h      Show this help message.
#
# The script reads configuration from the .env file in the project root.

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(dirname "$SCRIPT_DIR")"

# Colors for logging
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
RED='\033[0;31m'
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

# wait_for_portainer waits for the Portainer API to be available.
#
# It polls the Portainer /api/system/info endpoint until it gets a successful response.
#
# @param $1: The URL of the Portainer instance (default: "http://localhost:9000").
wait_for_portainer() {
    local portainer_url=${1:-"http://localhost:9000"}
    local max_attempts=60
    local attempt=1
    
    log "Waiting for Portainer to be ready at $portainer_url..."
    
    while [ $attempt -le $max_attempts ]; do
        if curl -s --connect-timeout 5 "$portainer_url/api/system/info" >/dev/null 2>&1; then
            info "Portainer is ready! ✅"
            return 0
        fi
        
        echo -n "."
        sleep 5
        attempt=$((attempt + 1))
    done
    
    error "Portainer failed to start within $(($max_attempts * 5)) seconds"
}

# get_auth_token authenticates with the Portainer API and returns a JWT token.
#
# @param $1: The URL of the Portainer instance (default: "http://localhost:9000").
# @param $2: The admin username (default: "admin").
# @param $3: The admin password.
get_auth_token() {
    local portainer_url=${1:-"http://localhost:9000"}
    local username=${2:-"admin"}
    local password=${3}
    
    if [ -z "$password" ]; then
        error "Admin password is required"
    fi
    
    log "Authenticating with Portainer..."
    
    local response=$(curl -s -X POST \
        -H "Content-Type: application/json" \
        -d "{\"username\":\"$username\",\"password\":\"$password\"}" \
        "$portainer_url/api/auth")
    
    if [ $? -ne 0 ]; then
        error "Failed to authenticate with Portainer"
    fi
    
    local token=$(echo "$response" | jq -r '.jwt // empty')
    
    if [ -z "$token" ] || [ "$token" = "null" ]; then
        error "Failed to obtain authentication token. Check username/password."
    fi
    
    echo "$token"
}

# configure_docker_hub configures the Docker Hub registry in Portainer.
#
# @param $1: The URL of the Portainer instance.
# @param $2: The Portainer authentication token.
# @param $3: The Docker Hub username.
# @param $4: The Docker Hub access token.
# @param $5: The Docker Hub email address.
configure_docker_hub() {
    local portainer_url=$1
    local auth_token=$2
    local username=$3
    local token=$4
    local email=$5
    
    log "Configuring Docker Hub registry..."
    
    local registry_data=$(cat << EOF
{
  "name": "Docker Hub (${username})",
  "url": "docker.io",
  "type": 1,
  "authentication": true,
  "username": "${username}",
  "password": "${token}",
  "baseURL": "",
  "management": true,
  "gitlab": {
    "projectId": 0,
    "instanceUrl": ""
  },
  "ecr": {
    "region": ""
  },
  "quay": {
    "useOrganisationName": false,
    "organisationName": ""
  },
  "registryAccesses": {}
}
EOF
)

    local response=$(curl -s -X POST \
        -H "Authorization: Bearer $auth_token" \
        -H "Content-Type: application/json" \
        -d "$registry_data" \
        "$portainer_url/api/registries")
    
    if echo "$response" | jq -e '.Id' >/dev/null 2>&1; then
        local registry_id=$(echo "$response" | jq -r '.Id')
        info "Docker Hub registry configured successfully! ID: $registry_id ✅"
        return 0
    else
        local error_msg=$(echo "$response" | jq -r '.message // .err // "Unknown error"')
        if [[ "$error_msg" == *"already exists"* ]]; then
            info "Docker Hub registry already exists ✅"
            return 0
        else
            error "Failed to configure Docker Hub registry: $error_msg"
        fi
    fi
}

# configure_github_registry configures the GitHub Container Registry in Portainer.
#
# @param $1: The URL of the Portainer instance.
# @param $2: The Portainer authentication token.
# @param $3: The GitHub username.
# @param $4: The GitHub Personal Access Token.
configure_github_registry() {
    local portainer_url=$1
    local auth_token=$2
    local username=$3
    local gh_token=$4
    
    if [ -z "$gh_token" ]; then
        warn "GitHub token not provided, skipping GHCR configuration"
        return 0
    fi
    
    log "Configuring GitHub Container Registry..."
    
    local registry_data=$(cat << EOF
{
  "name": "GitHub Container Registry (${username})",
  "url": "ghcr.io",
  "type": 6,
  "authentication": true,
  "username": "${username}",
  "password": "${gh_token}",
  "baseURL": "",
  "management": true,
  "gitlab": {
    "projectId": 0,
    "instanceUrl": ""
  },
  "ecr": {
    "region": ""
  },
  "quay": {
    "useOrganisationName": false,
    "organisationName": ""
  },
  "registryAccesses": {}
}
EOF
)

    local response=$(curl -s -X POST \
        -H "Authorization: Bearer $auth_token" \
        -H "Content-Type: application/json" \
        -d "$registry_data" \
        "$portainer_url/api/registries")
    
    if echo "$response" | jq -e '.Id' >/dev/null 2>&1; then
        local registry_id=$(echo "$response" | jq -r '.Id')
        info "GitHub Container Registry configured successfully! ID: $registry_id ✅"
    else
        local error_msg=$(echo "$response" | jq -r '.message // .err // "Unknown error"')
        if [[ "$error_msg" == *"already exists"* ]]; then
            info "GitHub Container Registry already exists ✅"
        else
            warn "Failed to configure GitHub Container Registry: $error_msg"
        fi
    fi
}

# configure_local_registry configures a local Docker registry in Portainer.
#
# @param $1: The URL of the Portainer instance.
# @param $2: The Portainer authentication token.
# @param $3: The domain name for the local registry.
# @param $4: The username for the local registry (default: "admin").
# @param $5: The password for the local registry.
configure_local_registry() {
    local portainer_url=$1
    local auth_token=$2
    local domain=$3
    local username=${4:-"admin"}
    local password=$5
    
    if [ -z "$password" ]; then
        warn "Local registry password not provided, skipping local registry configuration"
        return 0
    fi
    
    log "Configuring local registry..."
    
    local registry_data=$(cat << EOF
{
  "name": "Local Registry",
  "url": "registry.${domain}:5000",
  "type": 3,
  "authentication": true,
  "username": "${username}",
  "password": "${password}",
  "baseURL": "",
  "management": true,
  "gitlab": {
    "projectId": 0,
    "instanceUrl": ""
  },
  "ecr": {
    "region": ""
  },
  "quay": {
    "useOrganisationName": false,
    "organisationName": ""
  },
  "registryAccesses": {}
}
EOF
)

    local response=$(curl -s -X POST \
        -H "Authorization: Bearer $auth_token" \
        -H "Content-Type: application/json" \
        -d "$registry_data" \
        "$portainer_url/api/registries")
    
    if echo "$response" | jq -e '.Id' >/dev/null 2>&1; then
        local registry_id=$(echo "$response" | jq -r '.Id')
        info "Local registry configured successfully! ID: $registry_id ✅"
    else
        local error_msg=$(echo "$response" | jq -r '.message // .err // "Unknown error"')
        if [[ "$error_msg" == *"already exists"* ]]; then
            info "Local registry already exists ✅"
        else
            warn "Failed to configure local registry: $error_msg"
        fi
    fi
}

# list_registries lists all configured registries in Portainer.
#
# @param $1: The URL of the Portainer instance.
# @param $2: The Portainer authentication token.
list_registries() {
    local portainer_url=$1
    local auth_token=$2
    
    log "Listing configured registries..."
    
    local response=$(curl -s -X GET \
        -H "Authorization: Bearer $auth_token" \
        "$portainer_url/api/registries")
    
    if [ $? -eq 0 ] && echo "$response" | jq -e '. | type == "array"' >/dev/null 2>&1; then
        echo "$response" | jq -r '.[] | "  - \(.Name) (\(.URL)) - Type: \(.Type)"'
    else
        warn "Failed to list registries"
    fi
}

# test_registry tests the connectivity to Docker Hub.
#
# It performs a 'docker login' and a 'docker pull' to verify the credentials.
#
# @param $1: The URL of the registry (not used, hardcoded to hub.docker.com).
# @param $2: The Docker Hub username.
# @param $3: The Docker Hub access token.
test_registry() {
    local registry_url=$1
    local username=$2
    local token=$3
    
    log "Testing Docker Hub connectivity..."
    
    # Test Docker Hub authentication
    local auth_response=$(echo "$token" | docker login --username "$username" --password-stdin hub.docker.com 2>&1)
    
    if [ $? -eq 0 ]; then
        info "Docker Hub authentication successful ✅"
        
        # Test image pull
        if docker pull hello-world >/dev/null 2>&1; then
            info "Docker Hub image pull test successful ✅"
            docker rmi hello-world >/dev/null 2>&1
        else
            warn "Docker Hub image pull test failed"
        fi
        
        docker logout hub.docker.com >/dev/null 2>&1
    else
        error "Docker Hub authentication failed: $auth_response"
    fi
}

# main is the primary function of the script.
#
# It orchestrates the process of waiting for Portainer, authenticating,
# and configuring the various registries.
main() {
    cd "$PROJECT_ROOT"
    
    # Check if .env file exists
    if [ ! -f ".env" ]; then
        error ".env file not found. Please copy from .env.example and configure."
    fi
    
    # Source environment variables
    set -a
    source .env
    set +a
    
    # Validate required variables
    if [ -z "$DOCKER_HUB_USERNAME" ] || [ -z "$DOCKER_HUB_TOKEN" ]; then
        error "DOCKER_HUB_USERNAME and DOCKER_HUB_TOKEN must be set in .env file"
    fi
    
    if [ -z "$GRAFANA_ADMIN_PASSWORD" ]; then
        error "GRAFANA_ADMIN_PASSWORD must be set in .env file (used as initial Portainer admin password)"
    fi
    
    # Configuration
    PORTAINER_URL="http://localhost:9000"
    PORTAINER_USERNAME="admin"
    PORTAINER_PASSWORD="$GRAFANA_ADMIN_PASSWORD"  # Using same password as Grafana for simplicity
    
    info "Starting Portainer registry configuration..."
    info "Docker Hub Username: $DOCKER_HUB_USERNAME"
    info "Domain: ${DOMAIN:-dobeu.net}"
    
    # Wait for Portainer to be ready
    wait_for_portainer "$PORTAINER_URL"
    
    # Get authentication token
    local auth_token=$(get_auth_token "$PORTAINER_URL" "$PORTAINER_USERNAME" "$PORTAINER_PASSWORD")
    
    if [ -z "$auth_token" ]; then
        error "Failed to authenticate with Portainer"
    fi
    
    # Test Docker Hub connectivity first
    test_registry "hub.docker.com" "$DOCKER_HUB_USERNAME" "$DOCKER_HUB_TOKEN"
    
    # Configure registries
    configure_docker_hub "$PORTAINER_URL" "$auth_token" "$DOCKER_HUB_USERNAME" "$DOCKER_HUB_TOKEN" "${DOCKER_HUB_EMAIL:-admin@dobeu.net}"
    configure_github_registry "$PORTAINER_URL" "$auth_token" "$DOCKER_HUB_USERNAME" "${GITHUB_TOKEN:-}"
    configure_local_registry "$PORTAINER_URL" "$auth_token" "${DOMAIN:-dobeu.net}" "${REGISTRY_USERNAME:-admin}" "${REGISTRY_PASSWORD:-}"
    
    # List all configured registries
    info "Configured registries:"
    list_registries "$PORTAINER_URL" "$auth_token"
    
    log "Registry configuration completed! 🎉"
    
    info "You can now:"
    info "  1. Access Portainer at http://localhost:9000"
    info "  2. Navigate to Registries section"  
    info "  3. Use configured registries for image deployment"
    info "  4. Pull/push images using the wtfisai Docker Hub account"
}

# Handle script arguments
case "${1:-}" in
    --test-only)
        cd "$PROJECT_ROOT"
        set -a
        source .env
        set +a
        test_registry "hub.docker.com" "$DOCKER_HUB_USERNAME" "$DOCKER_HUB_TOKEN"
        ;;
    --list-only)
        cd "$PROJECT_ROOT"
        set -a  
        source .env
        set +a
        wait_for_portainer "http://localhost:9000"
        auth_token=$(get_auth_token "http://localhost:9000" "admin" "$GRAFANA_ADMIN_PASSWORD")
        list_registries "http://localhost:9000" "$auth_token"
        ;;
    --help|-h)
        cat << EOF
Registry Configuration Script for Portainer BE

Usage: $0 [OPTIONS]

Options:
  --test-only     Test Docker Hub connectivity only
  --list-only     List configured registries only  
  --help          Show this help message

Examples:
  $0                    # Configure all registries
  $0 --test-only       # Test Docker Hub authentication
  $0 --list-only       # List existing registries

EOF
        exit 0
        ;;
    "")
        main
        ;;
    *)
        error "Unknown option: $1. Use --help for usage information."
        ;;
esac