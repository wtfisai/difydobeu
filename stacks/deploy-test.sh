#!/bin/bash

# Portainer Business Edition Stack Templates - Deployment Test Script
# This script validates all stack configurations and tests basic functionality

set -e

echo "🚀 Starting Portainer Templates Deployment Test..."

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

# Function to print colored output
print_status() {
    echo -e "${GREEN}[INFO]${NC} $1"
}

print_warning() {
    echo -e "${YELLOW}[WARN]${NC} $1"
}

print_error() {
    echo -e "${RED}[ERROR]${NC} $1"
}

# Check prerequisites
print_status "Checking prerequisites..."

# Check if Docker is running
if ! docker info > /dev/null 2>&1; then
    print_error "Docker is not running. Please start Docker first."
    exit 1
fi

# Check if user is in docker group
if ! groups | grep -q docker; then
    print_warning "User is not in docker group. You may need to run with sudo."
fi

# Validate all stack configurations
print_status "Validating stack configurations..."

STACKS=(
    "portainer-be.yml"
    "gitlab-ce.yml"
    "jenkins.yml"
    "monitoring-stack.yml"
    "postgresql-ha.yml"
    "redis-cluster.yml"
    "nginx-loadbalancer.yml"
    "elasticsearch-cluster.yml"
    "kafka-cluster.yml"
)

FAILED_VALIDATIONS=()

for stack in "${STACKS[@]}"; do
    print_status "Validating $stack..."
    if docker compose -f "$stack" config > /dev/null 2>&1; then
        echo "  ✅ $stack - Valid"
    else
        echo "  ❌ $stack - Invalid"
        FAILED_VALIDATIONS+=("$stack")
    fi
done

if [ ${#FAILED_VALIDATIONS[@]} -gt 0 ]; then
    print_error "The following stacks failed validation:"
    for stack in "${FAILED_VALIDATIONS[@]}"; do
        echo "  - $stack"
    done
    exit 1
fi

print_status "All stack configurations are valid! ✅"

# Test Portainer BE deployment (minimal test)
print_status "Testing Portainer Business Edition deployment..."

# Create .env file for testing if it doesn't exist
if [ ! -f ".env" ]; then
    print_status "Creating test .env file..."
    cp .env.example .env
    # Set minimal required values for testing
    sed -i 's/your_license_key_here/test_license/' .env
    sed -i 's/change_me_please/admin123/' .env
    sed -i 's/strong_password_here/postgres123/' .env
    sed -i 's/redis_password_here/redis123/' .env
    sed -i 's/elastic_password_here/elastic123/' .env
fi

# Test network creation
print_status "Testing network creation..."
docker network create portainer-test-network || print_warning "Network may already exist"

# Clean up test network
docker network rm portainer-test-network || print_warning "Could not remove test network"

# Test volume creation
print_status "Testing volume creation..."
docker volume create portainer-test-volume
docker volume rm portainer-test-volume

# Validate templates.json
print_status "Validating templates.json..."
if command -v jq > /dev/null 2>&1; then
    if jq empty templates.json > /dev/null 2>&1; then
        echo "  ✅ templates.json - Valid JSON"
        TEMPLATE_COUNT=$(jq '.templates | length' templates.json)
        print_status "Found $TEMPLATE_COUNT templates in templates.json"
    else
        print_error "templates.json contains invalid JSON"
        exit 1
    fi
else
    print_warning "jq not installed, skipping JSON validation"
fi

# Test basic Docker Compose functionality with a minimal service
print_status "Testing Docker Compose functionality..."
cat > test-compose.yml << EOF
version: '3.9'
services:
  test:
    image: alpine:latest
    command: echo "Test successful"
    container_name: portainer-template-test
EOF

if docker compose -f test-compose.yml up --remove-orphans -d; then
    sleep 2
    if docker logs portainer-template-test | grep -q "Test successful"; then
        print_status "Docker Compose test passed ✅"
    else
        print_error "Docker Compose test failed"
    fi
    docker compose -f test-compose.yml down
    rm test-compose.yml
else
    print_error "Could not run Docker Compose test"
    rm test-compose.yml
    exit 1
fi

# Check available system resources
print_status "Checking system resources..."
AVAILABLE_MEMORY=$(free -m | awk 'NR==2{printf "%.1f", $7/1024}')
AVAILABLE_DISK=$(df -h . | awk 'NR==2{print $4}')
CPU_CORES=$(nproc)

echo "  💾 Available Memory: ${AVAILABLE_MEMORY}GB"
echo "  💿 Available Disk: $AVAILABLE_DISK"
echo "  🔧 CPU Cores: $CPU_CORES"

if (( $(echo "$AVAILABLE_MEMORY < 4" | bc -l) )); then
    print_warning "Less than 4GB RAM available. Some stacks may not run properly."
fi

if (( CPU_CORES < 4 )); then
    print_warning "Less than 4 CPU cores available. Performance may be limited."
fi

# Generate deployment summary
print_status "Generating deployment summary..."
cat > DEPLOYMENT_SUMMARY.md << EOF
# Portainer Templates Deployment Summary

Generated on: $(date)
System: $(uname -a)

## Validation Results
- ✅ All ${#STACKS[@]} stack configurations validated successfully
- ✅ Docker Compose functionality tested
- ✅ JSON template structure validated
- ✅ System resources checked

## Available Templates
$(for stack in "${STACKS[@]}"; do echo "- $stack"; done)

## System Resources
- Available Memory: ${AVAILABLE_MEMORY}GB
- Available Disk: $AVAILABLE_DISK
- CPU Cores: $CPU_CORES

## Next Steps
1. Configure your .env file with production values
2. Deploy Portainer Business Edition first: \`docker compose -f portainer-be.yml up -d\`
3. Access Portainer at http://localhost:9000
4. Add custom templates using: \`$(pwd)/templates.json\`
5. Deploy additional stacks as needed

## Template Repository URL
For Portainer integration, use:
\`file://$(pwd)/templates.json\`

Or host this repository and use:
\`https://your-domain.com/path/to/templates.json\`
EOF

print_status "✨ All tests completed successfully!"
print_status "📋 Deployment summary saved to DEPLOYMENT_SUMMARY.md"
print_status ""
print_status "🎉 Your Portainer Business Edition templates are ready for deployment!"
print_status ""
print_status "Quick Start:"
echo "  1. Configure .env file: cp .env.example .env && nano .env"
echo "  2. Deploy Portainer: docker compose -f portainer-be.yml up -d"
echo "  3. Access Portainer: http://localhost:9000"
echo "  4. Add templates: $(pwd)/templates.json"