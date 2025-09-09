#!/bin/bash

# Portainer Business Edition Setup & Configuration Script
# Automates the initial configuration of Portainer for the Dify Dobeu Orchestrator
#
# Usage: ./scripts/portainer-setup.sh [--reset] [--dry-run]
#
# Author: Dify Dobeu Orchestrator Team
# Version: 1.0.0

set -euo pipefail

# Script configuration
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(dirname "$SCRIPT_DIR")"
ENV_FILE="$PROJECT_ROOT/.env"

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
TEMPLATES_FILE="$PROJECT_ROOT/stacks/templates.json"
LOG_FILE="$PROJECT_ROOT/logs/portainer-setup-$(date +%Y%m%d-%H%M%S).log"

# Flags
DRY_RUN=false
RESET_CONFIG=false
DEBUG=${DEBUG:-false}

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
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

# Parse command line arguments
parse_args() {
    while [[ $# -gt 0 ]]; do
        case $1 in
            --dry-run)
                DRY_RUN=true
                shift
                ;;
            --reset)
                RESET_CONFIG=true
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
            *)
                log_error "Unknown parameter: $1"
                show_usage
                exit 1
                ;;
        esac
    done
}

show_usage() {
    cat << EOF
Portainer Business Edition Setup Script

Usage: $0 [OPTIONS]

OPTIONS:
    --dry-run       Show what would be done without making changes
    --reset         Reset existing Portainer configuration
    --debug         Enable debug output
    -h, --help      Show this help message

DESCRIPTION:
    This script automates the setup and configuration of Portainer Business
    Edition for the Dify Dobeu Orchestrator. It configures:
    
    - Initial admin user and authentication
    - Environment variables and secrets
    - Docker registry credentials
    - Stack templates and deployment settings
    - Monitoring and alerting integration
    - Multi-node cluster configuration (if enabled)

EXAMPLES:
    $0                      # Normal setup
    $0 --dry-run           # Preview changes only
    $0 --reset --dry-run   # Preview reset and reconfiguration

EOF
}

# Utility functions
make_api_request() {
    local method="$1"
    local endpoint="$2"
    local data="$3"
    local token="${4:-}"
    
    local curl_args=(-s -X "$method" "$PORTAINER_API_URL$endpoint")
    
    if [[ -n "$token" ]]; then
        curl_args+=(-H "Authorization: Bearer $token")
    fi
    
    if [[ -n "$data" ]]; then
        curl_args+=(-H "Content-Type: application/json" -d "$data")
    fi
    
    if [[ "$DRY_RUN" == true ]]; then
        log_info "[DRY RUN] Would execute: curl ${curl_args[*]}"
        return 0
    fi
    
    curl "${curl_args[@]}"
}

# Wait for Portainer to be ready
wait_for_portainer() {
    log_info "Waiting for Portainer to be ready..."
    local max_attempts=30
    local attempt=1
    
    while [[ $attempt -le $max_attempts ]]; do
        if curl -s "$PORTAINER_URL/api/system/info" > /dev/null 2>&1; then
            log_success "Portainer is ready"
            return 0
        fi
        
        log_info "Attempt $attempt/$max_attempts - Portainer not ready, waiting 10 seconds..."
        sleep 10
        ((attempt++))
    done
    
    log_error "Portainer failed to become ready after $max_attempts attempts"
    return 1
}

# Initialize Portainer admin user
initialize_admin_user() {
    log_info "Initializing Portainer admin user..."
    
    # Check if already initialized
    local status
    status=$(make_api_request "GET" "/status" "")
    
    if echo "$status" | jq -r '.InitialAdmin' | grep -q "false"; then
        log_info "Admin user already initialized"
        return 0
    fi
    
    # Initialize admin user
    local init_data
    init_data=$(cat << EOF
{
    "Username": "admin",
    "Password": "${PORTAINER_ADMIN_PASSWORD:-admin123!}"
}
EOF
)
    
    local response
    response=$(make_api_request "POST" "/users/admin/init" "$init_data")
    
    if [[ $? -eq 0 ]]; then
        log_success "Admin user initialized successfully"
    else
        log_error "Failed to initialize admin user"
        return 1
    fi
}

# Authenticate and get JWT token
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
    response=$(make_api_request "POST" "/auth" "$auth_data")
    
    if [[ $? -eq 0 ]]; then
        echo "$response" | jq -r '.jwt'
    else
        log_error "Authentication failed"
        return 1
    fi
}

# Configure Portainer settings
configure_portainer_settings() {
    local token="$1"
    log_info "Configuring Portainer settings..."
    
    local settings_data
    settings_data=$(cat << EOF
{
    "templatesURL": "https://raw.githubusercontent.com/portainer/templates/master/templates-2.0.json",
    "logoURL": "${PORTAINER_LOGO_URL:-}",
    "blackListedLabels": [],
    "authenticationMethod": 1,
    "internalAuthSettings": {
        "requiredPasswordLength": 12
    },
    "ldapSettings": {
        "readerDN": "",
        "password": "",
        "url": "${LDAP_URL:-}",
        "tlsConfig": {
            "tls": false,
            "tlsSkipVerify": false
        },
        "startTLS": false,
        "searchSettings": [
            {
                "baseDN": "${LDAP_BASE_DN:-}",
                "filter": "(objectClass=person)",
                "username": "uid"
            }
        ],
        "groupSearchSettings": [
            {
                "groupBaseDN": "${LDAP_GROUP_BASE_DN:-}",
                "groupFilter": "(objectClass=groupOfNames)",
                "groupAttribute": "member"
            }
        ],
        "autoCreateUsers": true
    },
    "oauthSettings": {
        "clientID": "${OAUTH_CLIENT_ID:-}",
        "clientSecret": "${OAUTH_CLIENT_SECRET:-}",
        "authorizationURI": "${OAUTH_AUTH_URI:-}",
        "accessTokenURI": "${OAUTH_TOKEN_URI:-}",
        "resourceURI": "${OAUTH_RESOURCE_URI:-}",
        "redirectURI": "${OAUTH_REDIRECT_URI:-}",
        "userIdentifier": "login",
        "scopes": "user:email",
        "oidcSettings": {
            "enabled": false
        }
    },
    "featureFlagSettings": {
        "enableHostManagementFeatures": ${PORTAINER_ENABLE_HOST_MGMT:-true}
    },
    "snapshotInterval": "${PORTAINER_SNAPSHOT_INTERVAL:-5m}",
    "enableTelemetry": false,
    "helpURL": "https://docs.portainer.io",
    "userSessionTimeout": "${PORTAINER_SESSION_TIMEOUT:-8h}"
}
EOF
)
    
    local response
    response=$(make_api_request "PUT" "/settings" "$settings_data" "$token")
    
    if [[ $? -eq 0 ]]; then
        log_success "Portainer settings configured successfully"
    else
        log_error "Failed to configure Portainer settings"
        return 1
    fi
}

# Configure Docker registries
configure_docker_registries() {
    local token="$1"
    log_info "Configuring Docker registries..."
    
    # Docker Hub registry
    if [[ -n "${DOCKER_HUB_USERNAME:-}" && -n "${DOCKER_HUB_TOKEN:-}" ]]; then
        local registry_data
        registry_data=$(cat << EOF
{
    "name": "Docker Hub",
    "type": 1,
    "URL": "docker.io",
    "authentication": true,
    "username": "${DOCKER_HUB_USERNAME}",
    "password": "${DOCKER_HUB_TOKEN}"
}
EOF
)
        
        local response
        response=$(make_api_request "POST" "/registries" "$registry_data" "$token")
        
        if [[ $? -eq 0 ]]; then
            log_success "Docker Hub registry configured"
        else
            log_warning "Failed to configure Docker Hub registry"
        fi
    fi
    
    # GitHub Container Registry
    if [[ -n "${GITHUB_TOKEN:-}" ]]; then
        local github_registry_data
        github_registry_data=$(cat << EOF
{
    "name": "GitHub Container Registry",
    "type": 1,
    "URL": "ghcr.io",
    "authentication": true,
    "username": "${GITHUB_USERNAME:-}",
    "password": "${GITHUB_TOKEN}"
}
EOF
)
        
        local response
        response=$(make_api_request "POST" "/registries" "$github_registry_data" "$token")
        
        if [[ $? -eq 0 ]]; then
            log_success "GitHub Container Registry configured"
        else
            log_warning "Failed to configure GitHub Container Registry"
        fi
    fi
}

# Upload custom templates
upload_templates() {
    local token="$1"
    log_info "Uploading custom templates..."
    
    if [[ ! -f "$TEMPLATES_FILE" ]]; then
        log_warning "Templates file not found at $TEMPLATES_FILE"
        return 1
    fi
    
    # Read templates file and update settings
    local templates_content
    templates_content=$(cat "$TEMPLATES_FILE" | jq -c '.')
    
    local settings_update
    settings_update=$(cat << EOF
{
    "templatesURL": "file:///templates.json"
}
EOF
)
    
    # In a real implementation, you'd upload the file or use a URL
    # For now, we'll set it to use the local templates
    log_info "Templates configuration prepared (manual upload required)"
    log_info "Copy $TEMPLATES_FILE to Portainer's templates directory"
}

# Configure environment variables
configure_environment() {
    local token="$1"
    log_info "Configuring environment variables..."
    
    # Create environment groups
    local env_groups=(
        "production:Production Environment"
        "staging:Staging Environment"
        "development:Development Environment"
    )
    
    for group_info in "${env_groups[@]}"; do
        IFS=':' read -r group_name group_desc <<< "$group_info"
        
        local group_data
        group_data=$(cat << EOF
{
    "name": "$group_name",
    "description": "$group_desc",
    "variables": [
        {
            "name": "DOMAIN",
            "value": "${DOMAIN:-localhost}"
        },
        {
            "name": "DEPLOYMENT_PROFILE",
            "value": "${DEPLOYMENT_PROFILE:-production}"
        },
        {
            "name": "TZ",
            "value": "${TZ:-UTC}"
        }
    ]
}
EOF
)
        
        local response
        response=$(make_api_request "POST" "/custom_templates/environment" "$group_data" "$token")
        
        if [[ $? -eq 0 ]]; then
            log_success "Environment group '$group_name' created"
        else
            log_warning "Failed to create environment group '$group_name'"
        fi
    done
}

# Setup monitoring integration
setup_monitoring() {
    local token="$1"
    log_info "Setting up monitoring integration..."
    
    # Configure webhook notifications for Portainer events
    if [[ -n "${WEBHOOK_URL:-}" ]]; then
        local webhook_data
        webhook_data=$(cat << EOF
{
    "resourceID": "",
    "token": "",
    "endpointURL": "${WEBHOOK_URL}",
    "name": "Stack Events Webhook"
}
EOF
)
        
        # Note: Webhook creation endpoint may vary by Portainer version
        log_info "Webhook configuration prepared for manual setup"
    fi
    
    # Enable audit logging
    log_info "Audit logging should be enabled in Portainer Business Edition by default"
}

# Configure team and user management
configure_teams() {
    local token="$1"
    log_info "Configuring teams and users..."
    
    # Create teams
    local teams=(
        "administrators:Full system access"
        "developers:Development environment access"
        "operators:Production monitoring access"
    )
    
    for team_info in "${teams[@]}"; do
        IFS=':' read -r team_name team_desc <<< "$team_info"
        
        local team_data
        team_data=$(cat << EOF
{
    "name": "$team_name",
    "description": "$team_desc"
}
EOF
)
        
        local response
        response=$(make_api_request "POST" "/teams" "$team_data" "$token")
        
        if [[ $? -eq 0 ]]; then
            log_success "Team '$team_name' created"
        else
            log_warning "Failed to create team '$team_name'"
        fi
    done
}

# Validate configuration
validate_setup() {
    local token="$1"
    log_info "Validating Portainer configuration..."
    
    # Test API connectivity
    local info_response
    info_response=$(make_api_request "GET" "/system/info" "" "$token")
    
    if [[ $? -eq 0 ]]; then
        local portainer_version
        portainer_version=$(echo "$info_response" | jq -r '.version')
        log_success "Portainer API accessible, version: $portainer_version"
    else
        log_error "Failed to access Portainer API"
        return 1
    fi
    
    # Validate license
    local license_response
    license_response=$(make_api_request "GET" "/licenses" "" "$token")
    
    if [[ $? -eq 0 ]]; then
        local license_valid
        license_valid=$(echo "$license_response" | jq -r '.[0].valid // false')
        
        if [[ "$license_valid" == "true" ]]; then
            log_success "Portainer Business Edition license is valid"
        else
            log_warning "Portainer license validation failed"
        fi
    fi
    
    # Check endpoints
    local endpoints_response
    endpoints_response=$(make_api_request "GET" "/endpoints" "" "$token")
    
    if [[ $? -eq 0 ]]; then
        local endpoint_count
        endpoint_count=$(echo "$endpoints_response" | jq '. | length')
        log_success "Found $endpoint_count Docker endpoint(s)"
    fi
}

# Main execution function
main() {
    # Create log directory
    mkdir -p "$(dirname "$LOG_FILE")"
    
    log_info "Starting Portainer Business Edition setup..."
    log_info "Project root: $PROJECT_ROOT"
    log_info "Portainer URL: $PORTAINER_URL"
    log_info "Dry run: $DRY_RUN"
    log_info "Reset config: $RESET_CONFIG"
    
    # Wait for Portainer to be available
    if ! wait_for_portainer; then
        log_error "Portainer is not available"
        exit 1
    fi
    
    # Initialize admin user
    if ! initialize_admin_user; then
        log_error "Failed to initialize admin user"
        exit 1
    fi
    
    # Get authentication token
    local auth_token
    auth_token=$(get_auth_token)
    
    if [[ -z "$auth_token" ]]; then
        log_error "Failed to get authentication token"
        exit 1
    fi
    
    log_success "Authentication successful"
    
    # Configure Portainer
    configure_portainer_settings "$auth_token"
    configure_docker_registries "$auth_token"
    upload_templates "$auth_token"
    configure_environment "$auth_token"
    setup_monitoring "$auth_token"
    configure_teams "$auth_token"
    
    # Validate setup
    if ! validate_setup "$auth_token"; then
        log_error "Setup validation failed"
        exit 1
    fi
    
    log_success "Portainer Business Edition setup completed successfully!"
    log_info "Access Portainer at: $PORTAINER_URL"
    log_info "Admin username: admin"
    log_info "Log file: $LOG_FILE"
    
    # Display next steps
    cat << EOF

Next Steps:
1. Access Portainer at $PORTAINER_URL
2. Review configuration settings
3. Upload custom templates if needed
4. Begin stack migration using: ./scripts/migrate-stacks.sh
5. Monitor services during migration

EOF
}

# Script entry point
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    parse_args "$@"
    main
fi