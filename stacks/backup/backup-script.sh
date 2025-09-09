#!/bin/bash

# Unified Backup Script for Portainer Business Edition Stacks
# Supports cross-platform deployment with automated rotation

set -e

# Configuration
BACKUP_DIR=${BACKUP_DIR:-/backups}
RETENTION_DAYS=${BACKUP_RETENTION_DAYS:-7}
TIMESTAMP=$(date +%Y%m%d_%H%M%S)
LOG_FILE="$BACKUP_DIR/backup.log"

# Ensure backup directory exists
mkdir -p "$BACKUP_DIR"

# Logging function
log() {
    echo "$(date '+%Y-%m-%d %H:%M:%S') - $1" | tee -a "$LOG_FILE"
}

log "Starting backup process..."

# PostgreSQL Backup
if [ -n "$POSTGRES_HOST" ] && [ -n "$POSTGRES_DB" ]; then
    log "Backing up PostgreSQL database: $POSTGRES_DB"
    
    PGPASSWORD="$POSTGRES_PASSWORD" pg_dump \
        -h "$POSTGRES_HOST" \
        -U "$POSTGRES_USER" \
        -d "$POSTGRES_DB" \
        --no-password \
        --format=custom \
        --compress=9 \
        --verbose > "$BACKUP_DIR/postgres_${POSTGRES_DB}_${TIMESTAMP}.sql.gz"
    
    if [ $? -eq 0 ]; then
        log "PostgreSQL backup completed successfully"
    else
        log "ERROR: PostgreSQL backup failed"
        exit 1
    fi
fi

# Redis Backup
if [ -n "$REDIS_HOST" ]; then
    log "Backing up Redis data"
    
    # Create Redis backup using BGSAVE
    redis-cli -h "$REDIS_HOST" -a "$REDIS_PASSWORD" BGSAVE
    sleep 5  # Wait for background save to complete
    
    # Copy the RDB file if it exists
    if redis-cli -h "$REDIS_HOST" -a "$REDIS_PASSWORD" --rdb "$BACKUP_DIR/redis_${TIMESTAMP}.rdb"; then
        log "Redis backup completed successfully"
    else
        log "ERROR: Redis backup failed"
    fi
fi

# Application Storage Backup (Dify files, uploads, etc.)
if [ -d "/app/storage" ]; then
    log "Backing up application storage"
    
    tar -czf "$BACKUP_DIR/storage_${TIMESTAMP}.tar.gz" \
        -C /app storage/ \
        --exclude='*.tmp' \
        --exclude='cache/*' \
        --exclude='logs/*'
    
    if [ $? -eq 0 ]; then
        log "Application storage backup completed successfully"
    else
        log "ERROR: Application storage backup failed"
    fi
fi

# Weaviate Vector Database Backup
if [ -n "$WEAVIATE_HOST" ] && [ -n "$WEAVIATE_API_KEY" ]; then
    log "Backing up Weaviate vector database"
    
    # Create Weaviate backup using REST API
    curl -X POST \
        "http://$WEAVIATE_HOST:8080/v1/backups/filesystem" \
        -H "Authorization: Bearer $WEAVIATE_API_KEY" \
        -H "Content-Type: application/json" \
        -d "{\"id\": \"backup_$TIMESTAMP\"}" > /dev/null 2>&1
    
    if [ $? -eq 0 ]; then
        log "Weaviate backup initiated successfully"
    else
        log "WARNING: Weaviate backup failed or not available"
    fi
fi

# Docker Volume Backup for Critical Data
if command -v docker >/dev/null 2>&1; then
    log "Backing up Docker volumes"
    
    # List of critical volumes to backup
    VOLUMES=(
        "portainer_data"
        "grafana_data" 
        "prometheus_data"
        "postgres_primary_data"
        "jenkins_home"
    )
    
    for volume in "${VOLUMES[@]}"; do
        if docker volume inspect "$volume" >/dev/null 2>&1; then
            log "Backing up volume: $volume"
            
            docker run --rm \
                -v "$volume":/data:ro \
                -v "$BACKUP_DIR":/backup \
                alpine:latest \
                tar -czf "/backup/volume_${volume}_${TIMESTAMP}.tar.gz" -C /data .
            
            if [ $? -eq 0 ]; then
                log "Volume $volume backup completed"
            else
                log "ERROR: Volume $volume backup failed"
            fi
        fi
    done
fi

# Configuration Backup
if [ -d "/etc/docker/compose" ] || [ -d "/opt/portainer-templates" ]; then
    log "Backing up configuration files"
    
    tar -czf "$BACKUP_DIR/configs_${TIMESTAMP}.tar.gz" \
        /etc/docker/compose/ \
        /opt/portainer-templates/ \
        /home/*/portainer-templates/ \
        2>/dev/null || true
    
    log "Configuration backup completed"
fi

# Cleanup old backups
log "Cleaning up backups older than $RETENTION_DAYS days"

find "$BACKUP_DIR" -name "*.sql.gz" -type f -mtime +$RETENTION_DAYS -delete
find "$BACKUP_DIR" -name "*.rdb" -type f -mtime +$RETENTION_DAYS -delete
find "$BACKUP_DIR" -name "*.tar.gz" -type f -mtime +$RETENTION_DAYS -delete

# Generate backup report
BACKUP_SIZE=$(du -sh "$BACKUP_DIR" | cut -f1)
BACKUP_COUNT=$(find "$BACKUP_DIR" -name "*${TIMESTAMP}*" -type f | wc -l)

log "Backup process completed"
log "Total backups created: $BACKUP_COUNT"
log "Backup directory size: $BACKUP_SIZE"

# Send backup notification (if configured)
if [ -n "$BACKUP_WEBHOOK_URL" ]; then
    curl -X POST "$BACKUP_WEBHOOK_URL" \
        -H "Content-Type: application/json" \
        -d "{
            \"text\": \"Backup completed successfully\",
            \"timestamp\": \"$TIMESTAMP\",
            \"backup_count\": $BACKUP_COUNT,
            \"backup_size\": \"$BACKUP_SIZE\"
        }" >/dev/null 2>&1
fi

log "Backup script finished"