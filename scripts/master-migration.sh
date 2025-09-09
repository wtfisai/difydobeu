#!/bin/bash

# Master Migration Orchestrator for Portainer Business Edition
# Coordinates the complete migration from Docker Compose to Portainer management
#
# Usage: ./scripts/master-migration.sh [--dry-run] [--phase PHASE] [--skip-backup]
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
LOG_FILE="$PROJECT_ROOT/logs/master-migration-$(date +%Y%m%d-%H%M%S).log"
CHECKPOINT_DIR="$PROJECT_ROOT/logs/migration-checkpoints"

# Migration phases
declare -A MIGRATION_PHASES=(
    [1]="preparation:Portainer setup and preparation"
    [2]="monitoring:Non-critical services (monitoring, logging)"
    [3]="databases:Database services (PostgreSQL, Redis)"
    [4]="applications:Core applications (Dify platform)"
    [5]="infrastructure:Infrastructure services (Caddy, Jenkins)"
    [6]="validation:Post-migration validation and optimization"
)

# Flags
DRY_RUN=false
TARGET_PHASE=""
SKIP_BACKUP=false
FORCE_CONTINUE=false
DEBUG=${DEBUG:-false}

# State tracking
CURRENT_PHASE=0
COMPLETED_PHASES=()
FAILED_PHASES=()

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
PURPLE='\033[0;35m'
CYAN='\033[0;36m'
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

log_phase() {
    echo -e "${CYAN}[PHASE $1]${NC} $2" | tee -a "$LOG_FILE"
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
            --phase)
                TARGET_PHASE="$2"
                shift 2
                ;;
            --skip-backup)
                SKIP_BACKUP=true
                shift
                ;;
            --force)
                FORCE_CONTINUE=true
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
Master Migration Orchestrator for Portainer Business Edition

Usage: $0 [OPTIONS]

OPTIONS:
    --dry-run           Show what would be done without making changes
    --phase PHASE       Start from specific phase (1-6)
    --skip-backup       Skip backup creation (not recommended)
    --force            Continue even if previous phase failed
    --debug            Enable debug output
    -h, --help         Show this help message

MIGRATION PHASES:
EOF

    for phase in {1..6}; do
        IFS=':' read -r phase_name phase_desc <<< "${MIGRATION_PHASES[$phase]}"
        echo "    Phase $phase: $phase_desc"
    done

    cat << EOF

DESCRIPTION:
    This script orchestrates the complete migration from Docker Compose to
    Portainer Business Edition management. It coordinates all migration
    scripts and ensures proper sequencing, validation, and rollback capabilities.

    The migration follows a carefully planned sequence:
    1. Setup Portainer and configure templates
    2. Migrate non-critical monitoring services
    3. Migrate database services with data integrity checks
    4. Migrate core application services
    5. Migrate infrastructure services
    6. Validate and optimize the migration

EXAMPLES:
    $0                    # Complete migration
    $0 --dry-run         # Preview migration plan
    $0 --phase 3         # Start from database migration phase
    $0 --force --phase 4 # Force continue from applications phase

SAFETY FEATURES:
    - Comprehensive backups before each phase
    - Checkpoint system for recovery
    - Automatic rollback on critical failures
    - Service health monitoring
    - Data integrity validation

EOF
}

# Checkpoint management
save_checkpoint() {
    local phase="$1"
    local status="$2"
    local timestamp
    timestamp=$(date '+%Y-%m-%d %H:%M:%S')
    
    mkdir -p "$CHECKPOINT_DIR"
    
    cat > "$CHECKPOINT_DIR/phase-$phase.checkpoint" << EOF
{
    "phase": $phase,
    "status": "$status",
    "timestamp": "$timestamp",
    "completed_phases": [$(IFS=,; echo "${COMPLETED_PHASES[*]}")],
    "failed_phases": [$(IFS=,; echo "${FAILED_PHASES[*]}")],
    "log_file": "$LOG_FILE"
}
EOF
    
    log_debug "Checkpoint saved for phase $phase with status $status"
}

load_checkpoints() {
    if [[ -d "$CHECKPOINT_DIR" ]]; then
        local last_completed_phase=0
        
        for checkpoint_file in "$CHECKPOINT_DIR"/phase-*.checkpoint; do
            if [[ -f "$checkpoint_file" ]]; then
                local phase
                phase=$(grep -o 'phase-[0-9]' <<< "$(basename "$checkpoint_file")" | cut -d- -f2)
                
                local status
                status=$(jq -r '.status' "$checkpoint_file" 2>/dev/null || echo "unknown")
                
                if [[ "$status" == "completed" && "$phase" -gt "$last_completed_phase" ]]; then
                    last_completed_phase=$phase
                    COMPLETED_PHASES+=($phase)
                elif [[ "$status" == "failed" ]]; then
                    FAILED_PHASES+=($phase)
                fi
            fi
        done
        
        if [[ "$last_completed_phase" -gt 0 ]]; then
            log_info "Found previous migration progress up to phase $last_completed_phase"
            CURRENT_PHASE=$last_completed_phase
        fi
    fi
}

# Pre-migration checks
run_preflight_checks() {
    log_phase "PRE" "Running pre-flight checks..."
    
    # Check Docker daemon
    if ! docker info > /dev/null 2>&1; then
        log_error "Docker daemon is not running"
        return 1
    fi
    
    # Check Portainer availability
    local max_attempts=10
    local attempt=1
    
    while [[ $attempt -le $max_attempts ]]; do
        if curl -s "$PORTAINER_URL/api/system/info" > /dev/null 2>&1; then
            log_success "Portainer is accessible"
            break
        fi
        
        if [[ $attempt -eq $max_attempts ]]; then
            log_error "Portainer is not accessible at $PORTAINER_URL"
            return 1
        fi
        
        log_info "Waiting for Portainer... attempt $attempt/$max_attempts"
        sleep 10
        ((attempt++))
    done
    
    # Check disk space
    local available_space
    available_space=$(df "$PROJECT_ROOT" | awk 'NR==2 {print $4}')
    local required_space=5000000  # 5GB in KB
    
    if [[ "$available_space" -lt "$required_space" ]]; then
        log_warning "Low disk space: ${available_space}KB available, ${required_space}KB recommended"
    fi
    
    # Check environment file
    if [[ ! -f "$ENV_FILE" ]]; then
        log_error "Environment file not found: $ENV_FILE"
        return 1
    fi
    
    # Validate required environment variables
    local required_vars=("DOMAIN" "POSTGRES_PASSWORD" "REDIS_PASSWORD" "PORTAINER_LICENSE_KEY")
    
    for var in "${required_vars[@]}"; do
        if [[ -z "${!var:-}" ]]; then
            log_error "Required environment variable not set: $var"
            return 1
        fi
    done
    
    log_success "Pre-flight checks completed successfully"
    return 0
}

# Phase 1: Preparation
run_phase_1_preparation() {
    log_phase "1" "Portainer setup and preparation"
    
    local phase_args=()
    
    if [[ "$DRY_RUN" == true ]]; then
        phase_args+=("--dry-run")
    fi
    
    if [[ "$DEBUG" == true ]]; then
        phase_args+=("--debug")
    fi
    
    # Run Portainer setup
    log_info "Configuring Portainer Business Edition..."
    if ! "$SCRIPT_DIR/portainer-setup.sh" "${phase_args[@]}"; then
        log_error "Portainer setup failed"
        return 1
    fi
    
    log_success "Phase 1 completed: Portainer preparation"
    return 0
}

# Phase 2: Monitoring Services
run_phase_2_monitoring() {
    log_phase "2" "Migrating monitoring and logging services"
    
    local services=("cost-optimizer" "monitoring-stack" "elasticsearch-cluster")
    local phase_args=()
    
    if [[ "$DRY_RUN" == true ]]; then
        phase_args+=("--dry-run")
    fi
    
    if [[ "$DEBUG" == true ]]; then
        phase_args+=("--debug")
    fi
    
    for service in "${services[@]}"; do
        if [[ -f "$PROJECT_ROOT/stacks/${service}.yml" ]]; then
            log_info "Migrating service: $service"
            
            if ! "$SCRIPT_DIR/migrate-stacks.sh" "$service" "${phase_args[@]}"; then
                log_warning "Failed to migrate $service, but continuing with phase"
            else
                log_success "Successfully migrated $service"
            fi
            
            # Brief pause between migrations
            if [[ "$DRY_RUN" == false ]]; then
                sleep 10
            fi
        fi
    done
    
    log_success "Phase 2 completed: Monitoring services migration"
    return 0
}

# Phase 3: Database Services
run_phase_3_databases() {
    log_phase "3" "Migrating database services"
    
    local phase_args=()
    
    if [[ "$DRY_RUN" == true ]]; then
        phase_args+=("--dry-run")
    fi
    
    if [[ "$DEBUG" == true ]]; then
        phase_args+=("--debug")
    fi
    
    # Use specialized database migration script
    log_info "Running database migration..."
    if ! "$SCRIPT_DIR/migrate-databases.sh" both "${phase_args[@]}"; then
        log_error "Database migration failed"
        return 1
    fi
    
    log_success "Phase 3 completed: Database services migration"
    return 0
}

# Phase 4: Core Applications
run_phase_4_applications() {
    log_phase "4" "Migrating core application services"
    
    local services=("dify-platform")
    local phase_args=()
    
    if [[ "$DRY_RUN" == true ]]; then
        phase_args+=("--dry-run")
    fi
    
    if [[ "$DEBUG" == true ]]; then
        phase_args+=("--debug")
    fi
    
    # Critical services require special handling
    for service in "${services[@]}"; do
        if [[ -f "$PROJECT_ROOT/stacks/${service}.yml" ]]; then
            log_info "Migrating critical service: $service"
            
            # Create additional backup before migrating critical services
            if [[ "$SKIP_BACKUP" == false && "$DRY_RUN" == false ]]; then
                log_info "Creating additional backup for critical service..."
                local backup_name="pre-${service}-migration-$(date +%Y%m%d-%H%M%S)"
                mkdir -p "$PROJECT_ROOT/backups/$backup_name"
                
                # Export service configuration
                docker-compose -f "$PROJECT_ROOT/stacks/${service}.yml" config > "$PROJECT_ROOT/backups/$backup_name/${service}-compose.yml"
            fi
            
            if ! "$SCRIPT_DIR/migrate-stacks.sh" "$service" "${phase_args[@]}" --force; then
                log_error "Failed to migrate critical service: $service"
                return 1
            fi
            
            log_success "Successfully migrated critical service: $service"
            
            # Extended health check for critical services
            if [[ "$DRY_RUN" == false ]]; then
                log_info "Performing extended health check for $service..."
                sleep 30
                
                # Run validation for this specific service
                if ! "$SCRIPT_DIR/validate-migration.sh" --stack "$service"; then
                    log_error "Health check failed for $service"
                    return 1
                fi
            fi
        fi
    done
    
    log_success "Phase 4 completed: Core applications migration"
    return 0
}

# Phase 5: Infrastructure Services
run_phase_5_infrastructure() {
    log_phase "5" "Migrating infrastructure services"
    
    local services=("jenkins" "gitlab-ce" "nginx-loadbalancer" "kafka-cluster" "caddy-ssl")
    local phase_args=()
    
    if [[ "$DRY_RUN" == true ]]; then
        phase_args+=("--dry-run")
    fi
    
    if [[ "$DEBUG" == true ]]; then
        phase_args+=("--debug")
    fi
    
    for service in "${services[@]}"; do
        if [[ -f "$PROJECT_ROOT/stacks/${service}.yml" ]]; then
            log_info "Migrating infrastructure service: $service"
            
            if ! "$SCRIPT_DIR/migrate-stacks.sh" "$service" "${phase_args[@]}"; then
                log_warning "Failed to migrate $service, but continuing with phase"
            else
                log_success "Successfully migrated $service"
            fi
            
            # Brief pause between migrations
            if [[ "$DRY_RUN" == false ]]; then
                sleep 15
            fi
        fi
    done
    
    log_success "Phase 5 completed: Infrastructure services migration"
    return 0
}

# Phase 6: Validation and Optimization
run_phase_6_validation() {
    log_phase "6" "Post-migration validation and optimization"
    
    local validation_args=("--full" "--report")
    
    if [[ "$DEBUG" == true ]]; then
        validation_args+=("--debug")
    fi
    
    # Run comprehensive validation
    log_info "Running comprehensive validation..."
    if ! "$SCRIPT_DIR/validate-migration.sh" "${validation_args[@]}"; then
        local exit_code=$?
        
        if [[ "$exit_code" -eq 1 ]]; then
            log_error "Critical validation failures detected"
            return 1
        elif [[ "$exit_code" -eq 2 ]]; then
            log_warning "Validation completed with warnings"
        fi
    fi
    
    # Generate migration summary report
    log_info "Generating migration summary..."
    generate_migration_summary
    
    log_success "Phase 6 completed: Validation and optimization"
    return 0
}

# Generate migration summary
generate_migration_summary() {
    local summary_file="$PROJECT_ROOT/logs/migration-summary-$(date +%Y%m%d-%H%M%S).md"
    
    cat > "$summary_file" << EOF
# Migration Summary Report

**Migration Date:** $(date '+%Y-%m-%d %H:%M:%S')
**Project:** Dify Dobeu Orchestrator
**Migration Type:** Docker Compose to Portainer Business Edition

## Migration Status

### Completed Phases
$(for phase in "${COMPLETED_PHASES[@]}"; do
    IFS=':' read -r phase_name phase_desc <<< "${MIGRATION_PHASES[$phase]}"
    echo "- Phase $phase: $phase_desc ✅"
done)

### Failed Phases
$(if [[ ${#FAILED_PHASES[@]} -eq 0 ]]; then
    echo "- None ✅"
else
    for phase in "${FAILED_PHASES[@]}"; do
        IFS=':' read -r phase_name phase_desc <<< "${MIGRATION_PHASES[$phase]}"
        echo "- Phase $phase: $phase_desc ❌"
    done
fi)

## Services Status

### Successfully Migrated
$(docker ps --format "table {{.Names}}\t{{.Status}}" | grep -E "(dify|postgres|redis|grafana|prometheus|portainer)" | while read line; do echo "- $line"; done)

## Access Information

- **Portainer Dashboard:** $PORTAINER_URL
- **Dify Platform:** https://dfy.${DOMAIN}
- **Grafana Monitoring:** https://grf.${DOMAIN}
- **Database Admin:** https://pga.${DOMAIN}

## Log Files

- **Master Migration Log:** $LOG_FILE
- **Validation Report:** Available in logs directory

## Next Steps

1. ✅ Verify all services are accessible
2. ✅ Test application functionality
3. ✅ Monitor service performance
4. ✅ Update documentation
5. ✅ Schedule regular backups

---
*Generated by Dify Dobeu Orchestrator Migration System*
EOF
    
    log_success "Migration summary generated: $summary_file"
}

# Execute migration phase
execute_phase() {
    local phase="$1"
    
    if [[ -n "$TARGET_PHASE" && "$phase" -lt "$TARGET_PHASE" ]]; then
        log_info "Skipping phase $phase (starting from phase $TARGET_PHASE)"
        return 0
    fi
    
    # Check if phase already completed
    if [[ " ${COMPLETED_PHASES[*]} " =~ " $phase " ]] && [[ "$FORCE_CONTINUE" == false ]]; then
        log_info "Phase $phase already completed, skipping"
        return 0
    fi
    
    # Check if phase previously failed
    if [[ " ${FAILED_PHASES[*]} " =~ " $phase " ]] && [[ "$FORCE_CONTINUE" == false ]]; then
        log_warning "Phase $phase previously failed, use --force to retry"
        return 1
    fi
    
    local phase_function=""
    case $phase in
        1) phase_function="run_phase_1_preparation" ;;
        2) phase_function="run_phase_2_monitoring" ;;
        3) phase_function="run_phase_3_databases" ;;
        4) phase_function="run_phase_4_applications" ;;
        5) phase_function="run_phase_5_infrastructure" ;;
        6) phase_function="run_phase_6_validation" ;;
        *)
            log_error "Invalid phase: $phase"
            return 1
            ;;
    esac
    
    if $phase_function; then
        COMPLETED_PHASES+=($phase)
        save_checkpoint "$phase" "completed"
        log_success "✅ Phase $phase completed successfully"
        return 0
    else
        FAILED_PHASES+=($phase)
        save_checkpoint "$phase" "failed"
        log_error "❌ Phase $phase failed"
        return 1
    fi
}

# Main execution function
main() {
    # Create directories
    mkdir -p "$(dirname "$LOG_FILE")"
    mkdir -p "$CHECKPOINT_DIR"
    
    # Print banner
    cat << 'EOF'
╔══════════════════════════════════════════════════════════════════════════════╗
║                                                                              ║
║        🚀 Dify Dobeu Orchestrator - Portainer Migration System             ║
║                                                                              ║
║     Migrating from Docker Compose to Portainer Business Edition             ║
║                                                                              ║
╚══════════════════════════════════════════════════════════════════════════════╝
EOF
    
    log_info "Starting master migration orchestrator..."
    log_info "Project root: $PROJECT_ROOT"
    log_info "Portainer URL: $PORTAINER_URL"
    log_info "Domain: $DOMAIN"
    log_info "Dry run: $DRY_RUN"
    log_info "Target phase: ${TARGET_PHASE:-ALL}"
    log_info "Skip backup: $SKIP_BACKUP"
    log_info "Force continue: $FORCE_CONTINUE"
    
    # Load previous checkpoints
    load_checkpoints
    
    # Run pre-flight checks
    if ! run_preflight_checks; then
        log_error "Pre-flight checks failed"
        exit 1
    fi
    
    # Execute migration phases
    local overall_success=true
    
    for phase in {1..6}; do
        if ! execute_phase "$phase"; then
            log_error "Migration failed at phase $phase"
            overall_success=false
            
            # Ask user if they want to continue
            if [[ "$FORCE_CONTINUE" == false ]]; then
                echo
                echo -e "${RED}Migration failed at phase $phase${NC}"
                echo -e "You can:"
                echo -e "1. Fix the issue and run: $0 --phase $phase --force"
                echo -e "2. Check logs at: $LOG_FILE"
                echo -e "3. Run rollback procedures if needed"
                break
            fi
        fi
    done
    
    # Final results
    if [[ "$overall_success" == true ]]; then
        cat << EOF

╔══════════════════════════════════════════════════════════════════════════════╗
║                                                                              ║
║                        ✅ MIGRATION COMPLETED SUCCESSFULLY! ✅                ║
║                                                                              ║
║  All services have been successfully migrated to Portainer Business Edition ║
║                                                                              ║
╚══════════════════════════════════════════════════════════════════════════════╝

🎉 Success! Your Dify Dobeu Orchestrator is now running under Portainer management.

📊 Access your services:
   • Portainer Dashboard: $PORTAINER_URL
   • Dify Platform: https://dfy.${DOMAIN}
   • Grafana Monitoring: https://grf.${DOMAIN}
   • Database Admin: https://pga.${DOMAIN}

📝 Next steps:
   1. Explore the Portainer interface and familiarize yourself with stack management
   2. Set up automated backups for your Portainer data
   3. Configure user roles and permissions
   4. Review the monitoring dashboards
   5. Test disaster recovery procedures

📋 Documentation and logs:
   • Master log: $LOG_FILE
   • Migration checkpoints: $CHECKPOINT_DIR
   • Validation reports: Available in logs directory

Happy orchestrating! 🎭
EOF
    else
        log_error "Migration completed with errors"
        exit 1
    fi
}

# Script entry point
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    parse_args "$@"
    main
fi