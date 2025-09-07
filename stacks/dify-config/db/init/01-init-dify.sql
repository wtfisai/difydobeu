-- Dify Platform Database Initialization
-- This script creates the necessary extensions and initial setup for Dify

-- Enable required PostgreSQL extensions
CREATE EXTENSION IF NOT EXISTS vector;
CREATE EXTENSION IF NOT EXISTS "uuid-ossp";
CREATE EXTENSION IF NOT EXISTS pg_trgm;
CREATE EXTENSION IF NOT EXISTS btree_gin;

-- Create additional database if needed (uncomment if required)
-- CREATE DATABASE dify_staging;
-- CREATE DATABASE dify_test;

-- Create roles for different access levels
DO
$do$
BEGIN
   IF NOT EXISTS (SELECT FROM pg_catalog.pg_roles WHERE rolname = 'dify_readonly') THEN
      CREATE ROLE dify_readonly;
   END IF;
END
$do$;

DO
$do$
BEGIN
   IF NOT EXISTS (SELECT FROM pg_catalog.pg_roles WHERE rolname = 'dify_readwrite') THEN
      CREATE ROLE dify_readwrite;
   END IF;
END
$do$;

-- Grant permissions
GRANT CONNECT ON DATABASE dify TO dify_readonly;
GRANT CONNECT ON DATABASE dify TO dify_readwrite;
GRANT USAGE ON SCHEMA public TO dify_readonly;
GRANT USAGE ON SCHEMA public TO dify_readwrite;
GRANT SELECT ON ALL TABLES IN SCHEMA public TO dify_readonly;
GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA public TO dify_readwrite;
GRANT USAGE ON ALL SEQUENCES IN SCHEMA public TO dify_readwrite;

-- Set default privileges for future objects
ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT SELECT ON TABLES TO dify_readonly;
ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT SELECT, INSERT, UPDATE, DELETE ON TABLES TO dify_readwrite;
ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT USAGE ON SEQUENCES TO dify_readwrite;

-- Optimize PostgreSQL settings for Dify workload
-- These will be suggestions for postgresql.conf
/*
Recommended PostgreSQL configuration for Dify:

# Memory settings
shared_buffers = 256MB
effective_cache_size = 1GB
work_mem = 16MB
maintenance_work_mem = 64MB

# Checkpoint settings
checkpoint_completion_target = 0.8
wal_buffers = 16MB
max_wal_size = 1GB
min_wal_size = 80MB

# Connection settings
max_connections = 200

# Logging
log_statement = 'mod'
log_min_duration_statement = 1000

# Performance
random_page_cost = 1.1
effective_io_concurrency = 200
*/

-- Create indexes that Dify commonly uses
-- Note: These will be created by Dify migrations, but having them here as reference

-- Common query patterns for text search
-- CREATE INDEX CONCURRENTLY IF NOT EXISTS idx_documents_content_gin ON documents USING gin(to_tsvector('english', content));

-- Vector similarity search indexes (created by pgvector)
-- CREATE INDEX CONCURRENTLY IF NOT EXISTS idx_embeddings_vector ON embeddings USING ivfflat (vector) WITH (lists = 100);

COMMIT;