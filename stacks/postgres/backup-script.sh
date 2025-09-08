#!/bin/bash
# PostgreSQL Backup Script for Docker Environment

set -e

# Configuration
DB_HOST=${POSTGRES_HOST:-postgres-primary}
DB_PORT=${POSTGRES_PORT:-5432}
DB_USER=${POSTGRES_USER:-postgres}
DB_NAME=${POSTGRES_DB:-postgres}
BACKUP_DIR="/backups"
RETENTION_DAYS=${BACKUP_RETENTION_DAYS:-7}

# Create backup directory if it doesn't exist
mkdir -p "$BACKUP_DIR"

# Generate timestamp
TIMESTAMP=$(date +"%Y%m%d_%H%M%S")

# Create backup filename
BACKUP_FILE="$BACKUP_DIR/postgresql_backup_$TIMESTAMP.sql"

echo "Starting PostgreSQL backup..."
echo "Host: $DB_HOST"
echo "Database: $DB_NAME"
echo "Backup file: $BACKUP_FILE"

# Perform the backup
export PGPASSWORD="$POSTGRES_PASSWORD"
pg_dump -h "$DB_HOST" -p "$DB_PORT" -U "$DB_USER" -d "$DB_NAME" \
  --verbose --clean --no-owner --no-privileges \
  --format=custom --compress=9 > "$BACKUP_FILE.custom"

# Also create a plain SQL backup for easier restoration
pg_dump -h "$DB_HOST" -p "$DB_PORT" -U "$DB_USER" -d "$DB_NAME" \
  --verbose --clean --no-owner --no-privileges > "$BACKUP_FILE"

# Compress the plain SQL backup
gzip "$BACKUP_FILE"

echo "Backup completed successfully!"
echo "Files created:"
echo "  - $BACKUP_FILE.custom (custom format)"  
echo "  - $BACKUP_FILE.gz (compressed SQL)"

# Clean up old backups
echo "Cleaning up backups older than $RETENTION_DAYS days..."
find "$BACKUP_DIR" -name "postgresql_backup_*.sql.gz" -mtime +$RETENTION_DAYS -delete
find "$BACKUP_DIR" -name "postgresql_backup_*.sql.custom" -mtime +$RETENTION_DAYS -delete

# Show remaining backups
echo "Remaining backups:"
ls -la "$BACKUP_DIR"/postgresql_backup_* || echo "No backups found"

echo "Backup script completed!"