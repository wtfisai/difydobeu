#!/bin/bash

# Interactive Environment Configuration Script for Dify Dobeu Orchestrator
# This script collects all missing environment variables interactively
# Features:
# - Auto-fills matching variable names when user confirms
# - Smart TOKEN/API key handling with tagging system
# - Previously entered values recall with named tags

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$SCRIPT_DIR"

# Colors
GREEN='\033[0;32m'
BLUE='\033[0;34m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
PURPLE='\033[0;35m'
CYAN='\033[0;36m'
NC='\033[0m'
BOLD='\033[1m'

# Configuration file
ENV_FILE="$PROJECT_ROOT/.env"
ENV_BACKUP="$PROJECT_ROOT/.env.backup.$(date +%Y%m%d_%H%M%S)"

# Variable descriptions and defaults
declare -A VAR_DESCRIPTIONS
declare -A VAR_DEFAULTS
declare -A VAR_CATEGORIES
declare -A COLLECTED_VARS
declare -A VARIABLE_GROUPS
declare -A SAVED_VALUES
declare -A VALUE_TAGS

# Categories
VAR_CATEGORIES[DOMAIN]="General"
VAR_CATEGORIES[ACME_EMAIL]="General"
VAR_CATEGORIES[PORTAINER_LICENSE_KEY]="Portainer"
VAR_CATEGORIES[PORTAINER_LICENSE_KEY_NODE2]="Portainer"
VAR_CATEGORIES[PORTAINER_LICENSE_KEY_NODE3]="Portainer"
VAR_CATEGORIES[POSTGRES_PASSWORD]="Database"
VAR_CATEGORIES[POSTGRES_USER]="Database"
VAR_CATEGORIES[POSTGRES_DB]="Database"
VAR_CATEGORIES[REDIS_PASSWORD]="Database"
VAR_CATEGORIES[OPENAI_API_KEY]="AI APIs"
VAR_CATEGORIES[ANTHROPIC_API_KEY]="AI APIs"
VAR_CATEGORIES[GOOGLE_API_KEY]="AI APIs"
VAR_CATEGORIES[VAULT_ROOT_TOKEN]="Security"
VAR_CATEGORIES[CADDY_ADMIN_PASSWORD]="Security"
VAR_CATEGORIES[GRAFANA_ADMIN_PASSWORD]="Monitoring"
VAR_CATEGORIES[ELASTIC_PASSWORD]="Elastic Stack"
VAR_CATEGORIES[KIBANA_PASSWORD]="Elastic Stack"
VAR_CATEGORIES[DOCKER_HUB_USERNAME]="Registry"
VAR_CATEGORIES[DOCKER_HUB_TOKEN]="Registry"

# Descriptions
VAR_DESCRIPTIONS[DOMAIN]="Primary domain for your deployment (e.g., dobeu.net)"
VAR_DESCRIPTIONS[ACME_EMAIL]="Email for Let's Encrypt SSL certificates"
VAR_DESCRIPTIONS[PORTAINER_LICENSE_KEY]="Portainer Business Edition license key (node 1)"
VAR_DESCRIPTIONS[PORTAINER_LICENSE_KEY_NODE2]="Portainer BE license key for node 2"
VAR_DESCRIPTIONS[PORTAINER_LICENSE_KEY_NODE3]="Portainer BE license key for node 3"
VAR_DESCRIPTIONS[POSTGRES_PASSWORD]="PostgreSQL database password"
VAR_DESCRIPTIONS[POSTGRES_USER]="PostgreSQL username"
VAR_DESCRIPTIONS[POSTGRES_DB]="PostgreSQL database name"
VAR_DESCRIPTIONS[REDIS_PASSWORD]="Redis cache password"
VAR_DESCRIPTIONS[OPENAI_API_KEY]="OpenAI API key for GPT models"
VAR_DESCRIPTIONS[ANTHROPIC_API_KEY]="Anthropic API key for Claude models"
VAR_DESCRIPTIONS[GOOGLE_API_KEY]="Google API key for Gemini/PaLM models"
VAR_DESCRIPTIONS[VAULT_ROOT_TOKEN]="HashiCorp Vault root token"
VAR_DESCRIPTIONS[CADDY_ADMIN_PASSWORD]="Caddy admin interface password"
VAR_DESCRIPTIONS[GRAFANA_ADMIN_PASSWORD]="Grafana admin password"
VAR_DESCRIPTIONS[ELASTIC_PASSWORD]="Elasticsearch password"
VAR_DESCRIPTIONS[KIBANA_PASSWORD]="Kibana password"
VAR_DESCRIPTIONS[DOCKER_HUB_USERNAME]="Docker Hub username"
VAR_DESCRIPTIONS[DOCKER_HUB_TOKEN]="Docker Hub access token"
VAR_DESCRIPTIONS[WEAVIATE_API_KEY]="Weaviate vector database API key"
VAR_DESCRIPTIONS[SECRET_KEY]="Application secret key for encryption"
VAR_DESCRIPTIONS[INIT_PASSWORD]="Initial admin password"
VAR_DESCRIPTIONS[CLOUDFLARE_API_TOKEN]="Cloudflare API token for DNS"
VAR_DESCRIPTIONS[S3_ACCESS_KEY]="AWS S3 or compatible access key"
VAR_DESCRIPTIONS[S3_SECRET_KEY]="AWS S3 or compatible secret key"
VAR_DESCRIPTIONS[S3_BUCKET]="S3 bucket name for backups"
VAR_DESCRIPTIONS[BACKUP_ENCRYPTION_KEY]="Encryption key for backups"
VAR_DESCRIPTIONS[REPLICATION_PASSWORD]="PostgreSQL replication password"
VAR_DESCRIPTIONS[POSTGRES_REPLICATION_PASSWORD]="PostgreSQL replication password"
VAR_DESCRIPTIONS[LDAP_ADMIN_PASSWORD]="LDAP admin password"
VAR_DESCRIPTIONS[SMTP_HOST]="SMTP server hostname"
VAR_DESCRIPTIONS[SMTP_PORT]="SMTP server port"
VAR_DESCRIPTIONS[SMTP_USER]="SMTP username"
VAR_DESCRIPTIONS[SMTP_PASSWORD]="SMTP password"
VAR_DESCRIPTIONS[EMAIL_SMTP_HOST]="Email SMTP server hostname"
VAR_DESCRIPTIONS[EMAIL_SMTP_PORT]="Email SMTP server port"
VAR_DESCRIPTIONS[EMAIL_SMTP_USERNAME]="Email SMTP username"
VAR_DESCRIPTIONS[EMAIL_SMTP_PASSWORD]="Email SMTP password"
VAR_DESCRIPTIONS[SLACK_WEBHOOK_URL]="Slack webhook URL for notifications"
VAR_DESCRIPTIONS[TEAMS_WEBHOOK_URL]="Microsoft Teams webhook URL"
VAR_DESCRIPTIONS[DISCORD_WEBHOOK_URL]="Discord webhook URL"
VAR_DESCRIPTIONS[COST_DB_PASSWORD]="Cost optimizer database password"
VAR_DESCRIPTIONS[GRAFANA_DB_PASSWORD]="Grafana database password"
VAR_DESCRIPTIONS[KIBANA_ENCRYPTION_KEY]="Kibana encryption key"
VAR_DESCRIPTIONS[OPENROUTER_API_KEY]="OpenRouter API key"
VAR_DESCRIPTIONS[TOGETHER_API_KEY]="Together AI API key"
VAR_DESCRIPTIONS[REPLICATE_API_KEY]="Replicate API key"
VAR_DESCRIPTIONS[COHERE_API_KEY]="Cohere API key"

# Defaults
VAR_DEFAULTS[DOMAIN]="dobeu.net"
VAR_DEFAULTS[POSTGRES_USER]="postgres"
VAR_DEFAULTS[POSTGRES_DB]="dify"
VAR_DEFAULTS[SMTP_PORT]="587"
VAR_DEFAULTS[EMAIL_SMTP_PORT]="587"
VAR_DEFAULTS[S3_BUCKET]="dify-backups"

banner() {
    echo -e "${PURPLE}${BOLD}"
    cat << 'EOF'
╔══════════════════════════════════════════════════════════════╗
║           DIFY DOBEU ORCHESTRATOR - ENV CONFIGURATOR        ║
║                Interactive Configuration Wizard              ║
║            With Smart Auto-fill & Token Management           ║
╚══════════════════════════════════════════════════════════════╝
EOF
    echo -e "${NC}"
}

log() { echo -e "${GREEN}[$(date '+%H:%M:%S')]${NC} $1"; }
info() { echo -e "${BLUE}[INFO]${NC} $1"; }
warn() { echo -e "${YELLOW}[WARN]${NC} $1"; }
error() { echo -e "${RED}[ERROR]${NC} $1"; exit 1; }

# Load existing .env file
load_existing_env() {
    if [ -f "$ENV_FILE" ]; then
        # Backup existing file
        cp "$ENV_FILE" "$ENV_BACKUP"
        info "Backed up existing .env to: $(basename $ENV_BACKUP)"
        
        # Source it to get existing values
        set -a
        source "$ENV_FILE"
        set +a
    fi
}

# Get all required variables from repository
get_required_vars() {
    find "$PROJECT_ROOT" -type f \( -name "*.yml" -o -name "*.yaml" -o -name "*.sh" \) \
        -exec grep -ho '\${[A-Z_][A-Z0-9_]*' {} \; | \
        sed 's/\${//g' | sed 's/[}:].*//g' | sort -u
}

# Generate secure password
generate_password() {
    openssl rand -base64 32 | tr -d "=+/" | cut -c1-25
}

# Extract base name from variable (e.g., POSTGRES_PASSWORD -> POSTGRES_PASSWORD)
get_base_name() {
    local var_name="$1"
    # For variables ending with _NODE2, _NODE3, etc, extract base
    echo "$var_name" | sed -E 's/(_NODE[0-9]+|_[0-9]+)$//'
}

# Check if variable is a token/api key type
is_token_type() {
    local var_name="$1"
    [[ "$var_name" =~ (TOKEN|API_KEY|OAUTH|PAT|SECRET_KEY|ACCESS_KEY) ]]
}

# Find all variables with the same base name
find_matching_vars() {
    local base_name="$1"
    local matches=()
    
    for var in "${REQUIRED_VARS[@]}"; do
        if [[ "$var" == "$base_name"* ]]; then
            matches+=("$var")
        fi
    done
    
    echo "${matches[@]}"
}

# Show previously saved values menu
show_saved_values_menu() {
    local var_name="$1"
    local selected_value=""
    local selected_tag=""
    
    if [ ${#VALUE_TAGS[@]} -eq 0 ]; then
        return 1
    fi
    
    echo -e "\n${CYAN}Previously saved values:${NC}"
    local index=1
    declare -a tag_array
    declare -a value_array
    
    for tag in "${!VALUE_TAGS[@]}"; do
        tag_array[$index]="$tag"
        value_array[$index]="${VALUE_TAGS[$tag]}"
        # Show truncated value for security
        local display_value="${VALUE_TAGS[$tag]:0:10}...${VALUE_TAGS[$tag]: -5}"
        echo -e "  ${YELLOW}$index)${NC} $tag: $display_value"
        ((index++))
    done
    
    echo -e "  ${GREEN}$index)${NC} Enter new value"
    
    read -p "Select option (1-$index): " choice
    
    if [[ "$choice" -ge 1 && "$choice" -lt "$index" ]]; then
        selected_tag="${tag_array[$choice]}"
        selected_value="${value_array[$choice]}"
        export "$var_name=$selected_value"
        COLLECTED_VARS["$var_name"]="$selected_value"
        echo -e "${GREEN}Using saved value from: $selected_tag${NC}"
        return 0
    else
        return 1
    fi
}

# Prompt for auto-fill confirmation
prompt_autofill() {
    local var_name="$1"
    local base_name=$(get_base_name "$var_name")
    local matching_vars=($(find_matching_vars "$base_name"))
    
    if [ ${#matching_vars[@]} -gt 1 ]; then
        echo -e "\n${YELLOW}Found ${#matching_vars[@]} variables with similar names:${NC}"
        for match_var in "${matching_vars[@]}"; do
            if [ "$match_var" != "$var_name" ]; then
                echo "  - $match_var"
            fi
        done
        
        read -p "Auto-fill all with the same value? (y/n): " -n 1 -r
        echo
        
        if [[ $REPLY =~ ^[Yy]$ ]]; then
            return 0
        fi
    fi
    return 1
}

# Prompt for a variable with smart handling
prompt_for_var() {
    local var_name="$1"
    local current_value="${!var_name}"
    local description="${VAR_DESCRIPTIONS[$var_name]:-'Configuration value'}"
    local default="${VAR_DEFAULTS[$var_name]}"
    local category="${VAR_CATEGORIES[$var_name]:-'Other'}"
    
    # Check if this variable was already collected via auto-fill
    if [ -n "${COLLECTED_VARS[$var_name]}" ]; then
        echo -e "${GREEN}✓${NC} $var_name (auto-filled)"
        return
    fi
    
    # Skip if already has a non-placeholder value
    if [[ -n "$current_value" && ! "$current_value" =~ (your_|_here|CHANGE_ME|placeholder) ]]; then
        return
    fi
    
    echo -e "\n${CYAN}[$category]${NC} ${BOLD}$var_name${NC}"
    echo -e "  ${description}"
    
    # Check if this is a token type and offer saved values
    if is_token_type "$var_name" && [ ${#VALUE_TAGS[@]} -gt 0 ]; then
        if show_saved_values_menu "$var_name"; then
            # Check for auto-fill after selecting saved value
            if prompt_autofill "$var_name"; then
                local matching_vars=($(find_matching_vars $(get_base_name "$var_name")))
                for match_var in "${matching_vars[@]}"; do
                    if [ "$match_var" != "$var_name" ]; then
                        COLLECTED_VARS["$match_var"]="${COLLECTED_VARS[$var_name]}"
                    fi
                done
            fi
            return
        fi
    fi
    
    # Special handling for passwords and tokens
    if [[ "$var_name" =~ (PASSWORD|TOKEN|KEY|SECRET) ]]; then
        if [[ -z "$current_value" || "$current_value" =~ (your_|_here|CHANGE_ME|placeholder) ]]; then
            local generated=$(generate_password)
            echo -e "  ${YELLOW}Generated secure value: $generated${NC}"
            read -p "  Press Enter to use generated, or type custom value: " user_input
            
            if [ -z "$user_input" ]; then
                export "$var_name=$generated"
                COLLECTED_VARS["$var_name"]="$generated"
                local final_value="$generated"
            else
                export "$var_name=$user_input"
                COLLECTED_VARS["$var_name"]="$user_input"
                local final_value="$user_input"
            fi
            
            # For token types, offer to save with a tag
            if is_token_type "$var_name"; then
                read -p "  Save this value with a tag name (or press Enter to skip): " tag_name
                if [ -n "$tag_name" ]; then
                    VALUE_TAGS["$tag_name"]="$final_value"
                    echo -e "  ${GREEN}Saved as: $tag_name${NC}"
                fi
            fi
            
            # Check for auto-fill for similar variables
            if prompt_autofill "$var_name"; then
                local matching_vars=($(find_matching_vars $(get_base_name "$var_name")))
                for match_var in "${matching_vars[@]}"; do
                    if [ "$match_var" != "$var_name" ]; then
                        COLLECTED_VARS["$match_var"]="$final_value"
                        export "$match_var=$final_value"
                    fi
                done
            fi
        fi
    else
        # Regular variables
        local prompt_text="  Enter value"
        if [ -n "$default" ]; then
            prompt_text="$prompt_text [default: $default]"
        elif [ -n "$current_value" ]; then
            prompt_text="$prompt_text [current: $current_value]"
        fi
        prompt_text="$prompt_text: "
        
        read -p "$prompt_text" user_input
        
        if [ -z "$user_input" ]; then
            if [ -n "$default" ]; then
                export "$var_name=$default"
                COLLECTED_VARS["$var_name"]="$default"
                local final_value="$default"
            elif [ -n "$current_value" ]; then
                COLLECTED_VARS["$var_name"]="$current_value"
                local final_value="$current_value"
            fi
        else
            export "$var_name=$user_input"
            COLLECTED_VARS["$var_name"]="$user_input"
            local final_value="$user_input"
        fi
        
        # Check for auto-fill for similar named variables
        local base_name=$(get_base_name "$var_name")
        local matching_vars=($(find_matching_vars "$base_name"))
        
        if [ ${#matching_vars[@]} -gt 1 ]; then
            echo -e "\n${YELLOW}Found similar variables:${NC}"
            for match_var in "${matching_vars[@]}"; do
                if [ "$match_var" != "$var_name" ] && [ -z "${COLLECTED_VARS[$match_var]}" ]; then
                    echo "  - $match_var"
                fi
            done
            
            read -p "Auto-fill all with same value? (y/n): " -n 1 -r
            echo
            
            if [[ $REPLY =~ ^[Yy]$ ]]; then
                for match_var in "${matching_vars[@]}"; do
                    if [ "$match_var" != "$var_name" ]; then
                        COLLECTED_VARS["$match_var"]="$final_value"
                        export "$match_var=$final_value"
                    fi
                done
                echo -e "${GREEN}Auto-filled ${#matching_vars[@]} variables${NC}"
            fi
        fi
    fi
}

# Main configuration process
main() {
    banner
    
    log "Starting interactive environment configuration..."
    
    # Load existing environment
    load_existing_env
    
    # Get all required variables
    info "Scanning repository for required environment variables..."
    readarray -t REQUIRED_VARS < <(get_required_vars)
    
    echo -e "\n${BOLD}Found ${#REQUIRED_VARS[@]} environment variables in use${NC}"
    
    # Categorize and count missing
    local missing_count=0
    
    for var in "${REQUIRED_VARS[@]}"; do
        current="${!var}"
        if [[ -z "$current" || "$current" =~ (your_|_here|CHANGE_ME|placeholder) ]]; then
            ((missing_count++))
        fi
    done
    
    if [ $missing_count -eq 0 ]; then
        log "✅ All environment variables are configured!"
        exit 0
    fi
    
    echo -e "${YELLOW}${BOLD}Need to configure $missing_count variables${NC}\n"
    echo -e "${CYAN}Features:${NC}"
    echo -e "  • Auto-fill matching variable names"
    echo -e "  • Save and reuse TOKEN/API values with tags"
    echo -e "  • Generated secure passwords"
    echo -e "  • Smart grouping by service\n"
    
    read -p "Ready to start? (y/n): " -n 1 -r
    echo
    if [[ ! $REPLY =~ ^[Yy]$ ]]; then
        info "Configuration cancelled"
        exit 0
    fi
    
    # Group variables by category
    declare -A CATEGORIES_LIST
    for var in "${REQUIRED_VARS[@]}"; do
        category="${VAR_CATEGORIES[$var]:-Other}"
        CATEGORIES_LIST["$category"]+="$var "
    done
    
    # Collect values for each category
    for category in "General" "Portainer" "Database" "AI APIs" "Security" "Registry" "Monitoring" "Elastic Stack" "Other"; do
        if [ -n "${CATEGORIES_LIST[$category]}" ]; then
            echo -e "\n${PURPLE}━━━━━ $category Configuration ━━━━━${NC}"
            
            for var in ${CATEGORIES_LIST[$category]}; do
                prompt_for_var "$var"
            done
        fi
    done
    
    # Write the new .env file
    echo -e "\n${GREEN}${BOLD}Writing configuration to .env file...${NC}"
    
    # Start with header
    cat > "$ENV_FILE" << EOF
# Dify Dobeu Orchestrator Environment Configuration
# Generated by configure-env.sh
# Date: $(date)

EOF
    
    # Write each category
    for category in "General" "Portainer" "Database" "AI APIs" "Security" "Registry" "Monitoring" "Elastic Stack" "Other"; do
        if [ -n "${CATEGORIES_LIST[$category]}" ]; then
            echo -e "\n# === $category ===" >> "$ENV_FILE"
            
            for var in ${CATEGORIES_LIST[$category]}; do
                if [ -n "${COLLECTED_VARS[$var]}" ]; then
                    echo "$var=${COLLECTED_VARS[$var]}" >> "$ENV_FILE"
                elif [ -n "${!var}" ]; then
                    echo "$var=${!var}" >> "$ENV_FILE"
                fi
            done
        fi
    done
    
    # Add any remaining variables that weren't categorized
    echo -e "\n# === Additional Variables ===" >> "$ENV_FILE"
    for var in "${REQUIRED_VARS[@]}"; do
        if [ -n "${COLLECTED_VARS[$var]}" ] && ! grep -q "^$var=" "$ENV_FILE"; then
            echo "$var=${COLLECTED_VARS[$var]}" >> "$ENV_FILE"
        elif [ -n "${!var}" ] && ! grep -q "^$var=" "$ENV_FILE"; then
            echo "$var=${!var}" >> "$ENV_FILE"
        fi
    done
    
    log "✅ Configuration complete!"
    echo
    info "Configuration saved to: $ENV_FILE"
    info "Backup saved to: $(basename $ENV_BACKUP)"
    echo
    echo -e "${GREEN}${BOLD}Summary:${NC}"
    echo "  • Configured: $missing_count variables"
    echo "  • Auto-filled: $(grep -c '=' "$ENV_FILE" 2>/dev/null || echo 0) total values"
    if [ ${#VALUE_TAGS[@]} -gt 0 ]; then
        echo "  • Saved tags: ${#VALUE_TAGS[@]} reusable values"
    fi
    echo
    echo -e "${GREEN}${BOLD}Next steps:${NC}"
    echo "  1. Review the .env file: cat .env | less"
    echo "  2. Run initialization: ./init"
    echo "  3. Deploy the platform: ./scripts/deploy.sh production"
    echo
}

# Execute main function
main "$@"