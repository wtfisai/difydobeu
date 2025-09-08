#!/bin/bash

# Quick Migration Script - One-command server migration
#
# This script automates the migration of the entire stack to a new server.
# It combines the export, transfer, and import processes into a single command,
# making server migrations fast and reliable.
#
# The script performs the following steps:
# 1. Exports the current configuration and data using `export-stack.sh`.
# 2. Transfers the migration package to the target server via SSH.
# 3. Runs the import script on the target server to restore the stack.
# 4. Verifies the success of the migration.
# 5. Provides post-migration instructions.
#
# Usage:
#   ./quick-migrate.sh <target-server> [target-user] [target-path]
#
# Arguments:
#   <target-server>   The hostname or IP address of the new server.
#   [target-user]     The SSH user for the new server (default: root).
#   [target-path]     The directory on the new server to store migration files (default: /home/migration).

set -e

# Configuration
TARGET_SERVER="${1:-}"
TARGET_USER="${2:-root}"
TARGET_PATH="${3:-/home/migration}"

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

# log prints a formatted log message.
log() {
    echo -e "${GREEN}[$(date '+%H:%M:%S')]${NC} $1"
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

# info prints a formatted informational message.
info() {
    echo -e "${BLUE}[INFO]${NC} $1"
}

# usage displays the script's usage instructions.
usage() {
    cat << EOF
🚀 Quick Migration Script for Portainer Business Edition

Usage: $0 <target-server> [target-user] [target-path]

Examples:
  $0 new-server.example.com                    # SSH as root to /home/migration
  $0 192.168.1.100 ubuntu /home/ubuntu/deploy  # SSH as ubuntu to specific path
  $0 example.com deploy /opt/stacks            # SSH as deploy user

Prerequisites:
  - SSH access to target server
  - Docker installed on target server
  - Sufficient disk space on target server

What this script does:
  1. ✅ Exports current Portainer configuration and data
  2. ✅ Transfers migration package to target server
  3. ✅ Runs import script on target server
  4. ✅ Verifies migration success
  5. ✅ Provides post-migration instructions

EOF
    exit 1
}

# validate_inputs checks that the required command-line arguments are provided.
validate_inputs() {
    if [ -z "$TARGET_SERVER" ]; then
        error "Target server is required"
        usage
    fi
    
    log "Validating migration parameters..."
    log "Target: $TARGET_USER@$TARGET_SERVER:$TARGET_PATH"
}

# test_ssh verifies that an SSH connection can be established with the target server.
test_ssh() {
    log "Testing SSH connectivity to $TARGET_SERVER..."
    
    if ! ssh -o ConnectTimeout=10 -o BatchMode=yes "$TARGET_USER@$TARGET_SERVER" 'exit 0' 2>/dev/null; then
        error "Cannot connect to $TARGET_SERVER as $TARGET_USER"
        echo "Please ensure:"
        echo "  - SSH key authentication is set up"
        echo "  - Target server is accessible"
        echo "  - User has appropriate permissions"
        exit 1
    fi
    
    log "SSH connectivity verified ✅"
}

# check_remote_prereqs checks for necessary dependencies on the target server.
check_remote_prereqs() {
    log "Checking prerequisites on target server..."
    
    ssh "$TARGET_USER@$TARGET_SERVER" << 'EOF'
        set -e
        
        # Check Docker
        if ! command -v docker >/dev/null 2>&1; then
            echo "ERROR: Docker not installed on target server"
            exit 1
        fi
        
        # Check Docker Compose
        if ! docker compose version >/dev/null 2>&1 && ! command -v docker-compose >/dev/null 2>&1; then
            echo "ERROR: Docker Compose not available on target server"
            exit 1
        fi
        
        # Check disk space (require at least 10GB free)
        AVAILABLE_GB=$(df / | awk 'NR==2 {printf "%.0f", $4/1024/1024}')
        if [ "$AVAILABLE_GB" -lt 10 ]; then
            echo "ERROR: Insufficient disk space on target server (${AVAILABLE_GB}GB available, 10GB required)"
            exit 1
        fi
        
        echo "Prerequisites check passed ✅"
        echo "Available disk space: ${AVAILABLE_GB}GB"
        echo "Docker version: $(docker --version)"
        echo "Docker Compose: $(docker compose version 2>/dev/null || docker-compose --version)"
EOF
    
    if [ $? -ne 0 ]; then
        error "Prerequisites check failed on target server"
        exit 1
    fi
    
    log "Target server prerequisites verified ✅"
}

# export_stack runs the export-stack.sh script to create a migration package.
export_stack() {
    log "Starting export process..."
    
    cd "$(dirname "$0")"
    
    if [ ! -f "./export-stack.sh" ]; then
        error "Export script not found. Please run from the scripts directory."
        exit 1
    fi
    
    # Run export
    ./export-stack.sh
    
    # Get the latest export
    EXPORT_FILE=$(ls -t ../exports/migration_*.tar.gz 2>/dev/null | head -1)
    
    if [ -z "$EXPORT_FILE" ] || [ ! -f "$EXPORT_FILE" ]; then
        error "Export failed - no migration file found"
        exit 1
    fi
    
    log "Export completed: $(basename "$EXPORT_FILE")"
    echo "$EXPORT_FILE"
}

# transfer_files copies the migration package to the target server using SCP.
# @param $1: The path to the migration archive file.
transfer_files() {
    local export_file="$1"
    local checksum_file="${export_file}.sha256"
    
    log "Transferring migration package to target server..."
    
    # Create target directory
    ssh "$TARGET_USER@$TARGET_SERVER" "mkdir -p $TARGET_PATH"
    
    # Transfer files with progress
    info "Transferring: $(basename "$export_file")"
    scp -o Compression=yes "$export_file" "$TARGET_USER@$TARGET_SERVER:$TARGET_PATH/"
    
    if [ -f "$checksum_file" ]; then
        scp "$checksum_file" "$TARGET_USER@$TARGET_SERVER:$TARGET_PATH/"
    fi
    
    log "Transfer completed ✅"
}

# run_import executes the import script on the target server via SSH.
# @param $1: The path to the migration archive file.
run_import() {
    local export_file="$1"
    local filename=$(basename "$export_file")
    
    log "Running import on target server..."
    
    ssh "$TARGET_USER@$TARGET_SERVER" << EOF
        set -e
        cd $TARGET_PATH
        
        # Verify checksum if available
        if [ -f "${filename}.sha256" ]; then
            echo "Verifying file integrity..."
            sha256sum -c "${filename}.sha256" || exit 1
            echo "Checksum verified ✅"
        fi
        
        # Extract migration package
        echo "Extracting migration package..."
        tar -xzf "$filename"
        
        # Find extraction directory
        EXTRACT_DIR=\$(tar -tzf "$filename" | head -1 | cut -f1 -d"/")
        
        if [ ! -d "\$EXTRACT_DIR" ]; then
            echo "ERROR: Extraction failed"
            exit 1
        fi
        
        echo "Running import script..."
        cd "\$EXTRACT_DIR/scripts"
        chmod +x import-stack.sh
        ./import-stack.sh
        
        echo "Import completed ✅"
EOF
    
    if [ $? -ne 0 ]; then
        error "Import failed on target server"
        exit 1
    fi
    
    log "Import completed successfully ✅"
}

# verify_migration performs a basic verification of the migration on the target server.
verify_migration() {
    log "Verifying migration on target server..."
    
    ssh "$TARGET_USER@$TARGET_SERVER" << 'EOF'
        set -e
        
        echo "Checking Docker containers..."
        if docker ps >/dev/null 2>&1; then
            CONTAINER_COUNT=$(docker ps -q | wc -l)
            echo "Docker containers running: $CONTAINER_COUNT"
        else
            echo "WARNING: Docker containers not running yet"
        fi
        
        echo "Checking Docker volumes..."
        VOLUME_COUNT=$(docker volume ls -q | wc -l)
        echo "Docker volumes: $VOLUME_COUNT"
        
        echo "Checking configuration files..."
        if [ -d "$HOME/portainer-templates" ]; then
            TEMPLATE_COUNT=$(find "$HOME/portainer-templates" -name "*.yml" | wc -l)
            echo "Template files: $TEMPLATE_COUNT"
        fi
        
        echo "Migration verification completed ✅"
EOF
    
    log "Verification completed ✅"
}

# show_instructions displays detailed instructions for completing the migration.
show_instructions() {
    log "Migration completed successfully! 🎉"
    
    cat << EOF

${GREEN}=== POST-MIGRATION INSTRUCTIONS ===${NC}

${YELLOW}1. Configure Secrets:${NC}
   SSH to target server and decrypt secrets:
   
   ssh $TARGET_USER@$TARGET_SERVER
   cd $TARGET_PATH/export_*/secrets
   
   # Decrypt secrets (you'll be prompted for password)
   gpg --decrypt secrets.tar.gz.gpg | tar -xzf -
   # OR
   openssl enc -aes-256-cbc -d -in secrets.tar.gz.enc | tar -xzf -

${YELLOW}2. Deploy Stacks:${NC}
   cd ~/portainer-templates
   
   # Start with Portainer Business Edition
   docker compose -f portainer-be.yml up -d
   
   # Deploy monitoring stack
   docker compose -f monitoring-stack.yml up -d
   
   # Deploy other stacks as needed

${YELLOW}3. Update DNS Records:${NC}
   Point your domain to the new server IP:
   - A record: @ -> NEW_SERVER_IP
   - A record: * -> NEW_SERVER_IP

${YELLOW}4. Verify Services:${NC}
   - Portainer: https://ptr.dobeu.net
   - Grafana: https://grf.dobeu.net
   - Dify: https://dfy.dobeu.net

${YELLOW}5. Enable Monitoring:${NC}
   Check all services are healthy and alerts are configured.

${GREEN}Migration package location on target server:${NC}
   $TARGET_PATH/

${GREEN}For troubleshooting, check:${NC}
   - Import logs: $TARGET_PATH/export_*/import.log
   - Container logs: docker logs <container_name>
   - System status: docker stats

EOF
}

# cleanup removes local migration files if required.
cleanup() {
    if [ "$CLEANUP_LOCAL" = "true" ]; then
        log "Cleaning up local migration files..."
        # Add cleanup logic here if needed
    fi
}

# main is the primary function of the script.
# It orchestrates the entire migration process.
main() {
    echo "🚀 Starting Quick Migration for Portainer Business Edition"
    echo ""
    
    validate_inputs
    test_ssh
    check_remote_prereqs
    
    EXPORT_FILE=$(export_stack)
    transfer_files "$EXPORT_FILE"
    run_import "$EXPORT_FILE"
    verify_migration
    
    show_instructions
    cleanup
    
    log "Quick migration completed successfully! 🎉"
}

# Handle interrupts
trap 'error "Migration interrupted by user"' INT TERM

# Check if running with arguments
if [ $# -eq 0 ]; then
    usage
fi

# Run main function
main "$@"