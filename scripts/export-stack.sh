#!/bin/bash

# Portainer Stack Export Script for Server Migration
#
# This script exports all configurations, data, and secrets for transferring
# the entire stack to a new server. It creates a timestamped archive
# containing all necessary files for the migration.
#
# The script exports:
# - Portainer templates
# - Docker configurations (Compose files, .env templates)
# - Encrypted secrets
# - Docker volumes
# - Claude Code configuration
# - System information
#
# It also generates a migration guide and an import script for the new server.
#
# Usage:
#   ./export-stack.sh

set -e

MIGRATION_DIR="/home/jeremyw/server-migration"
TIMESTAMP=$(date +%Y%m%d_%H%M%S)
EXPORT_DIR="$MIGRATION_DIR/exports/export_$TIMESTAMP"

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m'

# log prints a formatted log message.
log() {
    echo -e "${GREEN}[$(date '+%Y-%m-%d %H:%M:%S')]${NC} $1"
}

# warn prints a formatted warning message.
warn() {
    echo -e "${YELLOW}[WARNING]${NC} $1"
}

# error prints a formatted error message and exits the script.
error() {
    echo -e "${RED}[ERROR]${NC} $1"
    exit 1
}

# setup_export_dir creates the directory structure for the export.
setup_export_dir() {
    log "Setting up export directory: $EXPORT_DIR"
    mkdir -p "$EXPORT_DIR"/{configs,data,secrets,docker,scripts,docs}
}

# export_templates exports the Portainer templates.
export_templates() {
    log "Exporting Portainer templates..."
    
    if [ -d "/home/jeremyw/portainer-templates" ]; then
        cp -r /home/jeremyw/portainer-templates "$EXPORT_DIR/configs/"
        log "Portainer templates exported"
    else
        warn "Portainer templates directory not found"
    fi
}

# export_docker_configs exports the Docker Compose files and environment templates.
export_docker_configs() {
    log "Exporting Docker configurations..."
    
    # Docker Compose files
    find /home/jeremyw -name "docker-compose*.yml" -o -name "*.yml" | grep -E "(portainer|dify|monitoring)" | while read file; do
        cp "$file" "$EXPORT_DIR/docker/"
    done
    
    # Environment files (without sensitive data)
    find /home/jeremyw -name ".env.example" -o -name "*.env.template" | while read file; do
        cp "$file" "$EXPORT_DIR/configs/"
    done
    
    log "Docker configurations exported"
}

# export_secrets exports sensitive files (like .env) in an encrypted archive.
# It uses GPG for encryption if available, otherwise falls back to OpenSSL.
export_secrets() {
    log "Exporting secrets..."
    
    # Create encrypted archive of sensitive files
    if command -v gpg >/dev/null 2>&1; then
        # Use GPG encryption if available
        tar -czf - /home/jeremyw/.env* /home/jeremyw/*/.env 2>/dev/null | \
            gpg --symmetric --cipher-algo AES256 --output "$EXPORT_DIR/secrets/secrets.tar.gz.gpg"
        log "Secrets exported with GPG encryption"
    else
        # Use OpenSSL encryption as fallback
        tar -czf - /home/jeremyw/.env* /home/jeremyw/*/.env 2>/dev/null | \
            openssl enc -aes-256-cbc -salt -out "$EXPORT_DIR/secrets/secrets.tar.gz.enc"
        log "Secrets exported with OpenSSL encryption"
    fi
}

# export_vault_data exports the data from the HashiCorp Vault Docker volume.
export_vault_data() {
    log "Checking for Vault data..."
    
    if docker volume inspect secrets-vault_vault_data >/dev/null 2>&1; then
        log "Exporting Vault data..."
        docker run --rm \
            -v secrets-vault_vault_data:/source:ro \
            -v "$EXPORT_DIR/data":/backup \
            alpine:latest \
            tar -czf /backup/vault-data.tar.gz -C /source .
        log "Vault data exported"
    else
        log "No Vault data found"
    fi
}

# export_docker_volumes exports the data from important Docker volumes.
export_docker_volumes() {
    log "Exporting Docker volumes..."
    
    # List of important volumes to backup
    VOLUMES=(
        "portainer_data"
        "grafana_data"
        "prometheus_data"
        "postgres_primary_data"
        "redis_master_data"
        "caddy_data"
    )
    
    for volume in "${VOLUMES[@]}"; do
        if docker volume inspect "$volume" >/dev/null 2>&1; then
            log "Backing up volume: $volume"
            docker run --rm \
                -v "$volume":/source:ro \
                -v "$EXPORT_DIR/data":/backup \
                alpine:latest \
                tar -czf "/backup/volume_${volume}.tar.gz" -C /source .
        else
            warn "Volume $volume not found"
        fi
    done
    
    log "Docker volumes exported"
}

# export_claude_config exports the configuration for the Claude Code assistant.
# It avoids exporting sensitive information like API keys.
export_claude_config() {
    log "Exporting Claude Code configuration..."
    
    if [ -d "/home/jeremyw/.claude" ]; then
        # Copy configuration without sensitive data
        mkdir -p "$EXPORT_DIR/configs/claude"
        cp -r /home/jeremyw/.claude/agents "$EXPORT_DIR/configs/claude/"
        cp /home/jeremyw/.claude/CLAUDE.md "$EXPORT_DIR/configs/claude/" 2>/dev/null || true
        cp /home/jeremyw/.claude/settings.local.json "$EXPORT_DIR/configs/claude/" 2>/dev/null || true
        
        # Export MCP configuration (without API keys)
        if [ -f "/home/jeremyw/.claude/.env-mcp" ]; then
            # Create template without sensitive values
            grep -E '^[A-Z_]+=.*$' /home/jeremyw/.claude/.env-mcp | \
                sed 's/=.*$/=REPLACE_ME/' > "$EXPORT_DIR/configs/claude/.env-mcp.template"
        fi
        
        log "Claude Code configuration exported"
    fi
}

# export_system_info gathers and exports information about the current system.
export_system_info() {
    log "Exporting system information..."
    
    cat > "$EXPORT_DIR/docs/system-info.txt" << EOF
# System Information Export
Generated on: $(date)
Hostname: $(hostname)
OS: $(uname -a)
Docker Version: $(docker --version)
Docker Compose Version: $(docker compose version)

# Network Information
$(ip addr show | grep -E "(inet|ether)")

# Disk Usage
$(df -h)

# Memory Information
$(free -h)

# Running Containers
$(docker ps --format "table {{.Names}}\t{{.Image}}\t{{.Status}}\t{{.Ports}}")

# Docker Networks
$(docker network ls)

# Docker Volumes
$(docker volume ls)
EOF
    
    log "System information exported"
}

# create_migration_scripts generates an import script for the new server.
create_migration_scripts() {
    log "Creating migration scripts..."
    
    # Import script for new server
    cat > "$EXPORT_DIR/scripts/import-stack.sh" << 'EOF'
#!/bin/bash

# Portainer Stack Import Script
# Imports configurations and data on new server

set -e

IMPORT_DIR="$(dirname "$0")/.."
LOG_FILE="$IMPORT_DIR/import.log"

log() {
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] $1" | tee -a "$LOG_FILE"
}

error() {
    echo "[ERROR] $1" | tee -a "$LOG_FILE"
    exit 1
}

# Prerequisites check
check_prerequisites() {
    log "Checking prerequisites..."
    
    command -v docker >/dev/null || error "Docker not installed"
    command -v docker-compose >/dev/null || docker compose version >/dev/null || error "Docker Compose not installed"
    
    log "Prerequisites check passed"
}

# Import Docker volumes
import_volumes() {
    log "Importing Docker volumes..."
    
    for archive in "$IMPORT_DIR"/data/volume_*.tar.gz; do
        if [ -f "$archive" ]; then
            volume_name=$(basename "$archive" .tar.gz | sed 's/volume_//')
            log "Importing volume: $volume_name"
            
            docker volume create "$volume_name"
            docker run --rm \
                -v "$volume_name":/target \
                -v "$archive":/backup.tar.gz:ro \
                alpine:latest \
                tar -xzf /backup.tar.gz -C /target
        fi
    done
}

# Import configurations
import_configs() {
    log "Importing configurations..."
    
    if [ -d "$IMPORT_DIR/configs/portainer-templates" ]; then
        mkdir -p ~/portainer-templates
        cp -r "$IMPORT_DIR/configs/portainer-templates/"* ~/portainer-templates/
        log "Portainer templates imported"
    fi
    
    if [ -d "$IMPORT_DIR/configs/claude" ]; then
        mkdir -p ~/.claude
        cp -r "$IMPORT_DIR/configs/claude/"* ~/.claude/
        log "Claude Code configuration imported"
    fi
}

# Import secrets (requires decryption password)
import_secrets() {
    log "Importing secrets..."
    echo "IMPORTANT: You need to decrypt and configure secrets manually"
    echo "Encrypted secrets are in: $IMPORT_DIR/secrets/"
    echo "Example decryption:"
    echo "  gpg --decrypt $IMPORT_DIR/secrets/secrets.tar.gz.gpg | tar -xzf -"
    echo "  openssl enc -aes-256-cbc -d -in $IMPORT_DIR/secrets/secrets.tar.gz.enc | tar -xzf -"
}

# Deploy stacks
deploy_stacks() {
    log "Ready to deploy stacks..."
    echo "After configuring secrets, run:"
    echo "  cd ~/portainer-templates"
    echo "  docker compose -f portainer-be.yml up -d"
    echo "  # Then deploy other stacks as needed"
}

# Main execution
main() {
    log "Starting import process..."
    check_prerequisites
    import_volumes
    import_configs
    import_secrets
    deploy_stacks
    log "Import process completed"
}

main
EOF

    chmod +x "$EXPORT_DIR/scripts/import-stack.sh"
    
    log "Migration scripts created"
}

# create_documentation generates a markdown guide for the migration process.
create_documentation() {
    log "Creating migration documentation..."
    
    cat > "$EXPORT_DIR/docs/MIGRATION_GUIDE.md" << 'EOF'
# Portainer Stack Migration Guide

## Overview
This export contains all necessary files to migrate your Portainer Business Edition setup to a new server.

## Contents
- `configs/` - Configuration files and templates
- `data/` - Docker volume backups
- `secrets/` - Encrypted environment files and secrets
- `docker/` - Docker Compose files
- `scripts/` - Migration scripts
- `docs/` - Documentation and system information

## Migration Steps

### 1. Prerequisites on New Server
- Install Docker and Docker Compose
- Ensure user has sudo privileges
- Install required tools: git, curl, openssl

### 2. Transfer Files
```bash
# Copy the entire export directory to new server
scp -r export_* user@new-server:/home/user/migration/
```

### 3. Run Import Script
```bash
cd /home/user/migration/export_*/scripts
chmod +x import-stack.sh
./import-stack.sh
```

### 4. Configure Secrets
1. Decrypt secrets archive:
   - GPG: `gpg --decrypt ../secrets/secrets.tar.gz.gpg | tar -xzf -`
   - OpenSSL: `openssl enc -aes-256-cbc -d -in ../secrets/secrets.tar.gz.enc | tar -xzf -`

2. Review and update environment files
3. Configure DNS and SSL certificates
4. Update domain names and IP addresses

### 5. Deploy Stacks
```bash
cd ~/portainer-templates

# Deploy Portainer first
docker compose -f portainer-be.yml up -d

# Deploy monitoring
docker compose -f monitoring-stack.yml up -d

# Deploy other stacks as needed
```

### 6. Post-Migration Checklist
- [ ] Verify all containers are running
- [ ] Check SSL certificates
- [ ] Test subdomain access
- [ ] Verify backups are working
- [ ] Update monitoring alerts
- [ ] Test failover procedures

## Troubleshooting
- Check logs: `docker logs <container-name>`
- Verify networking: `docker network ls`
- Check volumes: `docker volume ls`
- System resources: `docker stats`

## Security Notes
- Change all default passwords
- Regenerate SSL certificates
- Update API keys and tokens
- Review firewall rules
- Enable monitoring and alerting
EOF

    log "Migration documentation created"
}

# create_archive creates a compressed tarball of the entire export directory.
create_archive() {
    log "Creating migration archive..."
    
    cd "$MIGRATION_DIR/exports"
    tar -czf "migration_${TIMESTAMP}.tar.gz" "export_${TIMESTAMP}"
    
    # Create checksums
    sha256sum "migration_${TIMESTAMP}.tar.gz" > "migration_${TIMESTAMP}.sha256"
    
    log "Migration archive created: migration_${TIMESTAMP}.tar.gz"
    log "Checksum file: migration_${TIMESTAMP}.sha256"
    
    # Display summary
    echo ""
    echo "=== MIGRATION EXPORT SUMMARY ==="
    echo "Export directory: $EXPORT_DIR"
    echo "Archive file: migration_${TIMESTAMP}.tar.gz"
    echo "Total size: $(du -sh migration_${TIMESTAMP}.tar.gz | cut -f1)"
    echo ""
    echo "Transfer command:"
    echo "scp migration_${TIMESTAMP}.tar.gz* user@new-server:/home/user/"
    echo ""
    echo "Extract command on new server:"
    echo "tar -xzf migration_${TIMESTAMP}.tar.gz"
}

# main is the primary function of the script.
# It orchestrates the entire export process.
main() {
    log "Starting Portainer stack export..."
    
    setup_export_dir
    export_templates
    export_docker_configs
    export_secrets
    export_vault_data
    export_docker_volumes
    export_claude_config
    export_system_info
    create_migration_scripts
    create_documentation
    create_archive
    
    log "Export completed successfully!"
}

# Run main function
main