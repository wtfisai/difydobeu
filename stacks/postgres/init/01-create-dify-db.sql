-- Initialize Dify Database
-- This script creates the necessary database and user for Dify platform

-- Create the Dify database
CREATE DATABASE dify;

-- Create additional databases for services if needed
CREATE DATABASE dify_worker;
CREATE DATABASE dify_api;

-- Grant permissions to postgres user (which will be used by Dify)
GRANT ALL PRIVILEGES ON DATABASE dify TO postgres;
GRANT ALL PRIVILEGES ON DATABASE dify_worker TO postgres;
GRANT ALL PRIVILEGES ON DATABASE dify_api TO postgres;

-- Create replication user if not exists
DO $$ 
BEGIN
    IF NOT EXISTS (SELECT FROM pg_catalog.pg_roles WHERE rolname = 'replicator') THEN
        CREATE ROLE replicator WITH REPLICATION PASSWORD '${POSTGRES_REPLICATION_PASSWORD}';
    END IF;
END $$;

-- Set up extensions for Dify (commonly needed)
\c dify;
CREATE EXTENSION IF NOT EXISTS "uuid-ossp";
CREATE EXTENSION IF NOT EXISTS "pg_trgm";
CREATE EXTENSION IF NOT EXISTS "btree_gin";

\c dify_worker;
CREATE EXTENSION IF NOT EXISTS "uuid-ossp";

\c dify_api;
CREATE EXTENSION IF NOT EXISTS "uuid-ossp";

-- Create basic performance monitoring views
\c postgres;
CREATE OR REPLACE VIEW pg_stat_replication_summary AS
SELECT 
    application_name,
    client_addr,
    state,
    sync_state,
    pg_size_pretty(pg_wal_lsn_diff(pg_current_wal_lsn(), flush_lsn)) AS flush_lag_size
FROM pg_stat_replication;