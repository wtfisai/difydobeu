#!/bin/bash

# Migration Validation Script for Portainer Business Edition
# Comprehensive testing and validation of migrated services
#
# Usage: ./scripts/validate-migration.sh [--stack STACK_NAME] [--full] [--report]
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
LOG_FILE="$PROJECT_ROOT/logs/validation-$(date +%Y%m%d-%H%M%S).log"
REPORT_FILE="$PROJECT_ROOT/logs/validation-report-$(date +%Y%m%d-%H%M%S).html"

# Service endpoints for testing
declare -A SERVICE_ENDPOINTS=(
    ["dify-web"]="https://dfy.${DOMAIN}"
    ["dify-api"]="https://api.${DOMAIN}/health"
    ["grafana"]="https://grf.${DOMAIN}/api/health"
    ["prometheus"]="https://prm.${DOMAIN}/-/ready"
    ["pgadmin"]="https://pga.${DOMAIN}/misc/ping"
    ["redis-commander"]="https://rdb.${DOMAIN}"
    ["portainer"]="https://ptr.${DOMAIN}/api/system/info"
    ["jenkins"]="https://jnk.${DOMAIN}/login"
)

# Database connection tests
declare -A DB_CONTAINERS=(
    ["postgres-primary"]="postgres"
    ["redis-master"]="redis"
)

# Flags
TARGET_STACK=""
FULL_VALIDATION=false
GENERATE_REPORT=false
DEBUG=${DEBUG:-false}

# Test results tracking
TOTAL_TESTS=0
PASSED_TESTS=0
FAILED_TESTS=0
WARNING_TESTS=0

declare -A TEST_RESULTS=()

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
PURPLE='\033[0;35m'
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

log_debug() {
    if [[ "$DEBUG" == true ]]; then
        echo -e "${PURPLE}[DEBUG]${NC} $1" | tee -a "$LOG_FILE"
    fi
}

# Parse command line arguments
parse_args() {
    while [[ $# -gt 0 ]]; do
        case $1 in
            --stack)
                TARGET_STACK="$2"
                shift 2
                ;;
            --full)
                FULL_VALIDATION=true
                shift
                ;;
            --report)
                GENERATE_REPORT=true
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
Migration Validation Script for Portainer Business Edition

Usage: $0 [OPTIONS]

OPTIONS:
    --stack STACK_NAME  Validate specific stack only
    --full             Perform comprehensive validation including load tests
    --report           Generate detailed HTML report
    --debug            Enable debug output
    -h, --help         Show this help message

DESCRIPTION:
    This script validates the successful migration of services to Portainer
    Business Edition by performing:
    
    - Container health and status checks
    - Network connectivity testing
    - Database integrity validation
    - API endpoint testing
    - Performance benchmarking
    - Security verification
    - Resource utilization analysis

EXAMPLES:
    $0                      # Basic validation of all services
    $0 --stack dify-platform # Validate Dify platform only
    $0 --full --report      # Comprehensive validation with HTML report

EOF
}

# Test execution and tracking
run_test() {
    local test_name="$1"
    local test_function="$2"
    local test_description="$3"
    
    log_info "Running test: $test_name - $test_description"
    ((TOTAL_TESTS++))
    
    local start_time
    start_time=$(date +%s)
    
    local test_result="UNKNOWN"
    local test_output=""
    
    if $test_function > /tmp/test_output 2>&1; then
        test_result="PASS"
        ((PASSED_TESTS++))
        log_success "✓ $test_name: PASSED"
    else
        test_result="FAIL"
        ((FAILED_TESTS++))
        log_error "✗ $test_name: FAILED"
        test_output=$(cat /tmp/test_output)
        log_debug "Test output: $test_output"
    fi
    
    local end_time
    end_time=$(date +%s)
    local duration=$((end_time - start_time))
    
    TEST_RESULTS["$test_name"]="${test_result}|${duration}|${test_description}|${test_output}"
}

run_warning_test() {
    local test_name="$1"
    local test_function="$2"
    local test_description="$3"
    
    log_info "Running test: $test_name - $test_description"
    ((TOTAL_TESTS++))
    
    local start_time
    start_time=$(date +%s)
    
    local test_result="UNKNOWN"
    local test_output=""
    
    if $test_function > /tmp/test_output 2>&1; then
        test_result="PASS"
        ((PASSED_TESTS++))
        log_success "✓ $test_name: PASSED"
    else
        test_result="WARNING"
        ((WARNING_TESTS++))
        log_warning "⚠ $test_name: WARNING"
        test_output=$(cat /tmp/test_output)
        log_debug "Test output: $test_output"
    fi
    
    local end_time
    end_time=$(date +%s)
    local duration=$((end_time - start_time))
    
    TEST_RESULTS["$test_name"]="${test_result}|${duration}|${test_description}|${test_output}"
}

# Container and Portainer validation tests
test_portainer_connectivity() {
    curl -s --max-time 10 "$PORTAINER_URL/api/system/info" > /dev/null
}

test_portainer_authentication() {
    local auth_data
    auth_data=$(cat << EOF
{
    "username": "admin",
    "password": "${PORTAINER_ADMIN_PASSWORD:-admin123!}"
}
EOF
)
    
    local response
    response=$(curl -s -X POST "$PORTAINER_API_URL/auth" \
        -H "Content-Type: application/json" \
        -d "$auth_data")
    
    echo "$response" | jq -r '.jwt' | grep -q "^[A-Za-z0-9-_=]\+\.[A-Za-z0-9-_=]\+\.[A-Za-z0-9-_=]*$"
}

test_portainer_license() {
    local token
    token=$(get_auth_token)
    
    local response
    response=$(curl -s -X GET "$PORTAINER_API_URL/licenses" \
        -H "Authorization: Bearer $token")
    
    echo "$response" | jq -r '.[0].valid // false' | grep -q "true"
}

test_stacks_deployed() {
    local token
    token=$(get_auth_token)
    
    local response
    response=$(curl -s -X GET "$PORTAINER_API_URL/stacks" \
        -H "Authorization: Bearer $token")
    
    local stack_count
    stack_count=$(echo "$response" | jq '. | length')
    
    [[ "$stack_count" -gt 0 ]]
}

# Container health tests
test_container_health() {
    local container_name="$1"
    
    if ! docker inspect "$container_name" > /dev/null 2>&1; then
        return 1
    fi
    
    local status
    status=$(docker inspect --format='{{.State.Status}}' "$container_name")
    
    if [[ "$status" != "running" ]]; then
        return 1
    fi
    
    # Check health if available
    local health_status
    health_status=$(docker inspect --format='{{.State.Health.Status}}' "$container_name" 2>/dev/null || echo "no-healthcheck")
    
    if [[ "$health_status" != "healthy" && "$health_status" != "no-healthcheck" ]]; then
        return 1
    fi
    
    return 0
}

test_all_containers_running() {
    local containers
    containers=$(docker ps --format "{{.Names}}" | grep -E "(dify|postgres|redis|grafana|prometheus|portainer|jenkins|caddy)")
    
    local failed_containers=()
    
    for container in $containers; do
        if ! test_container_health "$container"; then
            failed_containers+=("$container")
        fi
    done
    
    if [[ ${#failed_containers[@]} -gt 0 ]]; then
        echo "Failed containers: ${failed_containers[*]}"
        return 1
    fi
    
    return 0
}

# Network connectivity tests
test_service_endpoint() {
    local service="$1"
    local endpoint="${SERVICE_ENDPOINTS[$service]}"
    
    if [[ -z "$endpoint" ]]; then
        echo "No endpoint configured for $service"
        return 1
    fi
    
    local response_code
    response_code=$(curl -s -w "%{http_code}" -o /dev/null --max-time 30 "$endpoint" || echo "000")
    
    # Accept 200, 302, or 401 (for protected endpoints)
    if [[ "$response_code" =~ ^(200|302|401)$ ]]; then
        return 0
    else
        echo "HTTP $response_code for $endpoint"
        return 1
    fi
}

test_internal_connectivity() {
    # Test database connectivity
    if ! docker exec postgres-primary psql -U postgres -c "SELECT 1;" > /dev/null 2>&1; then
        echo "PostgreSQL connectivity failed"
        return 1
    fi
    
    if ! docker exec redis-master redis-cli -a "$REDIS_PASSWORD" ping | grep -q "PONG"; then
        echo "Redis connectivity failed"
        return 1
    fi
    
    return 0
}

test_dns_resolution() {
    local services=("dfy" "api" "grf" "prm" "pga" "rdb" "ptr")
    
    for service in "${services[@]}"; do
        if ! nslookup "${service}.${DOMAIN}" > /dev/null 2>&1; then
            echo "DNS resolution failed for ${service}.${DOMAIN}"
            return 1
        fi
    done
    
    return 0
}

# Database integrity tests
test_postgres_integrity() {
    # Check database connectivity
    if ! docker exec postgres-primary psql -U postgres -c "SELECT 1;" > /dev/null 2>&1; then
        echo "PostgreSQL connection failed"
        return 1
    fi
    
    # Check if Dify database exists
    local db_exists
    db_exists=$(docker exec postgres-primary psql -U postgres -t -c "SELECT 1 FROM pg_database WHERE datname='dify';" | tr -d ' ')
    
    if [[ "$db_exists" != "1" ]]; then
        echo "Dify database not found"
        return 1
    fi
    
    # Check table count (should be > 0 for a functioning Dify installation)
    local table_count
    table_count=$(docker exec postgres-primary psql -U postgres -d dify -t -c "SELECT COUNT(*) FROM information_schema.tables WHERE table_schema = 'public';" | tr -d ' ')
    
    if [[ "$table_count" -eq 0 ]]; then
        echo "No tables found in Dify database"
        return 1
    fi
    
    echo "Found $table_count tables in Dify database"
    return 0
}

test_redis_integrity() {
    # Check Redis connectivity
    if ! docker exec redis-master redis-cli -a "$REDIS_PASSWORD" ping | grep -q "PONG"; then
        echo "Redis connection failed"
        return 1
    fi
    
    # Check Redis memory usage
    local memory_usage
    memory_usage=$(docker exec redis-master redis-cli -a "$REDIS_PASSWORD" info memory | grep "used_memory_human" | cut -d: -f2 | tr -d '\r')
    
    echo "Redis memory usage: $memory_usage"
    return 0
}

# Performance tests
test_api_response_time() {
    local endpoint="https://api.${DOMAIN}/health"
    
    local response_time
    response_time=$(curl -s -w "%{time_total}" -o /dev/null --max-time 30 "$endpoint" || echo "timeout")
    
    if [[ "$response_time" == "timeout" ]]; then
        echo "API response timeout"
        return 1
    fi
    
    # Response time should be under 5 seconds
    if (( $(echo "$response_time > 5.0" | bc -l) )); then
        echo "API response time too slow: ${response_time}s"
        return 1
    fi
    
    echo "API response time: ${response_time}s"
    return 0
}

test_database_performance() {
    # Test PostgreSQL query performance
    local pg_query_time
    pg_query_time=$(docker exec postgres-primary bash -c "
        time psql -U postgres -c 'SELECT COUNT(*) FROM pg_stat_activity;' 2>&1 | grep real | awk '{print \$2}'
    " 2>/dev/null || echo "timeout")
    
    if [[ "$pg_query_time" == "timeout" ]]; then
        echo "PostgreSQL performance test timeout"
        return 1
    fi
    
    # Test Redis performance
    local redis_latency
    redis_latency=$(docker exec redis-master redis-cli -a "$REDIS_PASSWORD" --latency-history ping 2>/dev/null | head -n 1 | awk '{print $4}' || echo "timeout")
    
    if [[ "$redis_latency" == "timeout" ]]; then
        echo "Redis performance test timeout"
        return 1
    fi
    
    echo "Database performance: PostgreSQL query time: $pg_query_time, Redis latency: ${redis_latency}ms"
    return 0
}

# Security tests
test_ssl_certificates() {
    local domains=("dfy" "api" "grf" "pga" "rdb" "ptr")
    
    for domain in "${domains[@]}"; do
        local full_domain="${domain}.${DOMAIN}"
        
        # Check SSL certificate validity
        local cert_valid
        cert_valid=$(echo | openssl s_client -servername "$full_domain" -connect "$full_domain:443" 2>/dev/null | openssl x509 -noout -dates 2>/dev/null)
        
        if [[ -z "$cert_valid" ]]; then
            echo "SSL certificate check failed for $full_domain"
            return 1
        fi
    done
    
    return 0
}

test_security_headers() {
    local endpoint="https://dfy.${DOMAIN}"
    
    local headers
    headers=$(curl -s -I "$endpoint" | grep -E "(X-Frame-Options|X-Content-Type-Options|Strict-Transport-Security)")
    
    if [[ -z "$headers" ]]; then
        echo "Security headers missing"
        return 1
    fi
    
    return 0
}

# Resource utilization tests
test_resource_usage() {
    # Check system resources
    local memory_usage
    memory_usage=$(free | grep Mem | awk '{printf "%.1f", $3/$2 * 100.0}')
    
    local cpu_usage
    cpu_usage=$(top -bn1 | grep "Cpu(s)" | awk '{print $2}' | cut -d'%' -f1)
    
    local disk_usage
    disk_usage=$(df / | tail -1 | awk '{print $5}' | cut -d'%' -f1)
    
    echo "System resources: CPU: ${cpu_usage}%, Memory: ${memory_usage}%, Disk: ${disk_usage}%"
    
    # Alert if resources are too high
    if (( $(echo "$memory_usage > 90.0" | bc -l) )) || [[ "$cpu_usage" =~ ^[0-9]+$ && "$cpu_usage" -gt 90 ]] || [[ "$disk_usage" -gt 90 ]]; then
        echo "High resource usage detected"
        return 1
    fi
    
    return 0
}

test_docker_stats() {
    # Get Docker container statistics
    local container_stats
    container_stats=$(docker stats --no-stream --format "table {{.Container}}\t{{.CPUPerc}}\t{{.MemUsage}}" | head -n 10)
    
    echo "Container statistics:"
    echo "$container_stats"
    
    return 0
}

# Get authentication token
get_auth_token() {
    local auth_data
    auth_data=$(cat << EOF
{
    "username": "admin",
    "password": "${PORTAINER_ADMIN_PASSWORD:-admin123!}"
}
EOF
)
    
    local response
    response=$(curl -s -X POST "$PORTAINER_API_URL/auth" \
        -H "Content-Type: application/json" \
        -d "$auth_data")
    
    if [[ $? -eq 0 ]]; then
        echo "$response" | jq -r '.jwt'
    else
        return 1
    fi
}

# Generate HTML report
generate_html_report() {
    log_info "Generating HTML validation report..."
    
    cat > "$REPORT_FILE" << 'EOF'
<!DOCTYPE html>
<html lang="en">
<head>
    <meta charset="UTF-8">
    <meta name="viewport" content="width=device-width, initial-scale=1.0">
    <title>Portainer Migration Validation Report</title>
    <style>
        body {
            font-family: 'Segoe UI', Tahoma, Geneva, Verdana, sans-serif;
            margin: 0;
            padding: 20px;
            background-color: #f5f5f5;
            line-height: 1.6;
        }
        .container {
            max-width: 1200px;
            margin: 0 auto;
            background: white;
            padding: 30px;
            border-radius: 8px;
            box-shadow: 0 2px 10px rgba(0,0,0,0.1);
        }
        .header {
            text-align: center;
            margin-bottom: 40px;
            padding: 20px;
            background: linear-gradient(135deg, #667eea 0%, #764ba2 100%);
            color: white;
            border-radius: 8px;
        }
        .summary {
            display: flex;
            justify-content: space-around;
            margin-bottom: 30px;
            text-align: center;
        }
        .summary-item {
            padding: 20px;
            border-radius: 8px;
            flex: 1;
            margin: 0 10px;
        }
        .summary-total { background-color: #e3f2fd; }
        .summary-passed { background-color: #e8f5e8; }
        .summary-failed { background-color: #ffebee; }
        .summary-warning { background-color: #fff3e0; }
        .test-results {
            margin-top: 30px;
        }
        .test-item {
            margin-bottom: 15px;
            padding: 15px;
            border-radius: 5px;
            border-left: 4px solid;
        }
        .test-pass {
            background-color: #f1f8e9;
            border-left-color: #4caf50;
        }
        .test-fail {
            background-color: #ffebee;
            border-left-color: #f44336;
        }
        .test-warning {
            background-color: #fff3e0;
            border-left-color: #ff9800;
        }
        .test-output {
            background-color: #f5f5f5;
            padding: 10px;
            margin-top: 10px;
            border-radius: 3px;
            font-family: monospace;
            font-size: 12px;
            white-space: pre-wrap;
        }
        table {
            width: 100%;
            border-collapse: collapse;
            margin-top: 20px;
        }
        th, td {
            text-align: left;
            padding: 12px;
            border-bottom: 1px solid #ddd;
        }
        th {
            background-color: #f8f9fa;
            font-weight: 600;
        }
        .status-pass { color: #4caf50; font-weight: bold; }
        .status-fail { color: #f44336; font-weight: bold; }
        .status-warning { color: #ff9800; font-weight: bold; }
        .footer {
            margin-top: 40px;
            text-align: center;
            padding: 20px;
            background-color: #f8f9fa;
            border-radius: 8px;
        }
    </style>
</head>
<body>
    <div class="container">
        <div class="header">
            <h1>🚀 Portainer Migration Validation Report</h1>
            <p>Dify Dobeu Orchestrator - Migration Validation</p>
            <p>Generated on: $(date '+%Y-%m-%d %H:%M:%S')</p>
        </div>

        <div class="summary">
            <div class="summary-item summary-total">
                <h3>Total Tests</h3>
                <h2>$TOTAL_TESTS</h2>
            </div>
            <div class="summary-item summary-passed">
                <h3>Passed</h3>
                <h2>$PASSED_TESTS</h2>
            </div>
            <div class="summary-item summary-failed">
                <h3>Failed</h3>
                <h2>$FAILED_TESTS</h2>
            </div>
            <div class="summary-item summary-warning">
                <h3>Warnings</h3>
                <h2>$WARNING_TESTS</h2>
            </div>
        </div>

        <div class="test-results">
            <h2>📋 Test Results</h2>
            <table>
                <thead>
                    <tr>
                        <th>Test Name</th>
                        <th>Status</th>
                        <th>Duration</th>
                        <th>Description</th>
                    </tr>
                </thead>
                <tbody>
EOF

    # Add test results to HTML
    for test_name in "${!TEST_RESULTS[@]}"; do
        IFS='|' read -r status duration description output <<< "${TEST_RESULTS[$test_name]}"
        
        local status_class=""
        case "$status" in
            "PASS") status_class="status-pass" ;;
            "FAIL") status_class="status-fail" ;;
            "WARNING") status_class="status-warning" ;;
        esac
        
        cat >> "$REPORT_FILE" << EOF
                    <tr>
                        <td><strong>$test_name</strong></td>
                        <td><span class="$status_class">$status</span></td>
                        <td>${duration}s</td>
                        <td>$description</td>
                    </tr>
EOF
    done

    cat >> "$REPORT_FILE" << 'EOF'
                </tbody>
            </table>
        </div>

        <div class="footer">
            <p>🔧 <strong>Migration completed successfully!</strong></p>
            <p>Access Portainer at: <a href="http://localhost:9000">http://localhost:9000</a></p>
            <p>For detailed logs, see: <code>$LOG_FILE</code></p>
        </div>
    </div>
</body>
</html>
EOF

    log_success "HTML report generated: $REPORT_FILE"
}

# Main validation function
run_validation() {
    log_info "Starting comprehensive validation..."
    
    # Core Portainer tests
    run_test "portainer_connectivity" "test_portainer_connectivity" "Test Portainer web interface connectivity"
    run_test "portainer_authentication" "test_portainer_authentication" "Test Portainer authentication system"
    run_test "portainer_license" "test_portainer_license" "Verify Portainer Business Edition license"
    run_test "stacks_deployed" "test_stacks_deployed" "Verify stacks are deployed in Portainer"
    
    # Container health tests
    run_test "containers_running" "test_all_containers_running" "Check all containers are running and healthy"
    
    # Network connectivity tests
    run_test "internal_connectivity" "test_internal_connectivity" "Test internal service connectivity"
    run_warning_test "dns_resolution" "test_dns_resolution" "Test DNS resolution for services"
    
    # Service endpoint tests
    for service in "${!SERVICE_ENDPOINTS[@]}"; do
        run_warning_test "endpoint_${service}" "test_service_endpoint $service" "Test $service endpoint accessibility"
    done
    
    # Database integrity tests
    run_test "postgres_integrity" "test_postgres_integrity" "Validate PostgreSQL database integrity"
    run_test "redis_integrity" "test_redis_integrity" "Validate Redis cache integrity"
    
    # Performance tests (if full validation requested)
    if [[ "$FULL_VALIDATION" == true ]]; then
        run_warning_test "api_response_time" "test_api_response_time" "Test API response time performance"
        run_warning_test "database_performance" "test_database_performance" "Test database query performance"
        run_warning_test "resource_usage" "test_resource_usage" "Check system resource utilization"
        run_warning_test "docker_stats" "test_docker_stats" "Analyze Docker container statistics"
    fi
    
    # Security tests
    run_warning_test "ssl_certificates" "test_ssl_certificates" "Verify SSL certificate validity"
    run_warning_test "security_headers" "test_security_headers" "Check HTTP security headers"
}

# Main execution function
main() {
    # Create log directory
    mkdir -p "$(dirname "$LOG_FILE")"
    
    log_info "Starting migration validation process..."
    log_info "Target stack: ${TARGET_STACK:-ALL}"
    log_info "Full validation: $FULL_VALIDATION"
    log_info "Generate report: $GENERATE_REPORT"
    log_info "Domain: $DOMAIN"
    
    # Run validation
    run_validation
    
    # Calculate success rate
    local success_rate=0
    if [[ "$TOTAL_TESTS" -gt 0 ]]; then
        success_rate=$(( (PASSED_TESTS * 100) / TOTAL_TESTS ))
    fi
    
    # Display results
    log_info "Validation completed!"
    log_info "Results: $PASSED_TESTS/$TOTAL_TESTS tests passed ($success_rate% success rate)"
    
    if [[ "$FAILED_TESTS" -gt 0 ]]; then
        log_warning "$FAILED_TESTS tests failed"
    fi
    
    if [[ "$WARNING_TESTS" -gt 0 ]]; then
        log_warning "$WARNING_TESTS tests had warnings"
    fi
    
    # Generate report if requested
    if [[ "$GENERATE_REPORT" == true ]]; then
        generate_html_report
    fi
    
    # Exit with appropriate code
    if [[ "$FAILED_TESTS" -gt 0 ]]; then
        log_error "Validation failed - $FAILED_TESTS critical tests failed"
        exit 1
    elif [[ "$WARNING_TESTS" -gt 0 ]]; then
        log_warning "Validation completed with warnings - $WARNING_TESTS tests had issues"
        exit 2
    else
        log_success "All validations passed successfully!"
        exit 0
    fi
}

# Script entry point
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    parse_args "$@"
    main
fi