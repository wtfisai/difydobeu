# Docker Registry Configuration for Portainer BE

This guide covers configuring Docker Hub and other container registries in Portainer Business Edition for seamless image management.

## 📋 Overview

The orchestrator automatically configures the following registries:
- **Docker Hub** - Primary public registry with wtfisai account
- **GitHub Container Registry (GHCR)** - Private GitHub packages
- **Local Registry** - Private self-hosted registry

## 🔑 Registry Credentials

### Docker Hub Configuration
```env
# Docker Hub credentials (configured)
DOCKER_HUB_USERNAME=wtfisai
DOCKER_HUB_TOKEN=dckr_pat_F88lxYZc1E-VoIsCh5Ze_r6CyV8
DOCKER_HUB_EMAIL=admin@dobeu.net
```

### Additional Registry Options
```env
# GitHub Container Registry (optional)
GITHUB_TOKEN=your_github_personal_access_token

# Local Registry (optional) 
REGISTRY_USERNAME=admin
REGISTRY_PASSWORD=your_local_registry_password
```

## 🚀 Automatic Configuration

### During Deployment
The production deployment script automatically configures registries:

```bash
# Full deployment with registry setup
./scripts/production-deploy.sh --generate-secrets

# The script will:
# 1. Deploy Portainer BE
# 2. Wait for Portainer to be ready
# 3. Authenticate with Portainer API
# 4. Configure Docker Hub registry
# 5. Configure additional registries if tokens provided
```

### Manual Configuration
```bash
# Configure registries manually after deployment
./scripts/configure-registries.sh

# Test Docker Hub connectivity only
./scripts/configure-registries.sh --test-only

# List configured registries
./scripts/configure-registries.sh --list-only
```

## 📦 Registry Types and Usage

### 1. Docker Hub (docker.io)
- **Purpose**: Public and private images from Docker Hub
- **Authentication**: Username + Personal Access Token
- **Usage**: Pull official images, push to wtfisai namespace
- **Examples**: 
  - `docker pull wtfisai/my-app:latest`
  - `docker push wtfisai/my-app:v1.0.0`

### 2. GitHub Container Registry (ghcr.io)
- **Purpose**: Private packages and GitHub Actions artifacts
- **Authentication**: Username + GitHub Personal Access Token
- **Usage**: Store private application images
- **Examples**:
  - `docker pull ghcr.io/wtfisai/private-app:latest`
  - `docker push ghcr.io/wtfisai/secret-service:v2.1.0`

### 3. Local Registry (registry.dobeu.net)
- **Purpose**: On-premises private image storage
- **Authentication**: Basic auth (admin/password)
- **Usage**: Internal application deployment
- **Examples**:
  - `docker pull registry.dobeu.net/internal-app:latest`
  - `docker push registry.dobeu.net/microservice:dev`

## 🔧 Registry Management in Portainer

### Accessing Registry Settings
1. **Login to Portainer**: https://ptr.dobeu.net
2. **Navigate to Registries**: Left sidebar → Registries
3. **View Configured Registries**: See all connected registries
4. **Test Connectivity**: Use "Test" button for each registry

### Using Registries in Deployments
1. **Create Container**: Go to Containers → Add Container
2. **Image Selection**: Choose from registry dropdown
3. **Authentication**: Automatic using configured credentials
4. **Deploy**: Portainer handles authentication automatically

### Registry Permissions
- **Admin Users**: Full access to all registries
- **Team Members**: Access based on registry permissions
- **Edge Agents**: Inherit registry access from manager node

## 🛠️ Configuration Details

### API Integration
The configuration script uses Portainer's REST API:

```bash
# Authentication
POST /api/auth
{
  "username": "admin",
  "password": "your_admin_password"
}

# Add Docker Hub Registry
POST /api/registries
{
  "name": "Docker Hub (wtfisai)",
  "url": "docker.io",
  "type": 1,
  "authentication": true,
  "username": "wtfisai",
  "password": "dckr_pat_F88lxYZc1E-VoIsCh5Ze_r6CyV8"
}
```

### Registry Type Codes
- **1**: Docker Hub
- **3**: Custom Registry
- **6**: GitHub Container Registry
- **7**: GitLab Container Registry
- **8**: Azure Container Registry
- **9**: ProGet Registry

## 🔐 Security Considerations

### Token Security
- **Docker Hub Token**: Limited to specific permissions
- **GitHub Token**: Scoped to package read/write only
- **Local Registry**: Basic auth with strong passwords
- **All Tokens**: Stored securely in Portainer database

### Network Security
- **SSL/TLS**: All registry connections use HTTPS
- **Firewall**: Local registry protected by network rules
- **VPN Access**: Consider VPN for production registries
- **Token Rotation**: Regularly rotate access tokens

### Access Control
```yaml
Registry Access Policies:
  Docker Hub:
    - Pull: All users
    - Push: Admin + CI/CD only
  
  GitHub Registry:
    - Pull: Team members
    - Push: Developers + CI/CD
  
  Local Registry:
    - Pull: All authenticated users
    - Push: Admin + specific teams
```

## 📊 Monitoring and Logging

### Registry Health Checks
```bash
# Check Docker Hub connectivity
curl -u "wtfisai:$DOCKER_HUB_TOKEN" https://hub.docker.com/v2/

# Check GitHub Container Registry
curl -H "Authorization: Bearer $GITHUB_TOKEN" https://ghcr.io/v2/

# Check local registry  
curl -u "admin:$REGISTRY_PASSWORD" https://registry.dobeu.net/v2/
```

### Usage Monitoring
- **Portainer Logs**: View registry authentication attempts
- **Docker Logs**: Monitor image pull/push activities
- **Registry Metrics**: Track storage usage and bandwidth
- **Audit Logs**: Review registry access patterns

## 🚨 Troubleshooting

### Common Issues

#### Docker Hub Authentication Failed
```bash
# Verify credentials
echo "$DOCKER_HUB_TOKEN" | docker login --username "$DOCKER_HUB_USERNAME" --password-stdin hub.docker.com

# Check token permissions
curl -u "$DOCKER_HUB_USERNAME:$DOCKER_HUB_TOKEN" https://hub.docker.com/v2/user/
```

#### Registry Not Appearing in Portainer
```bash
# Check Portainer logs
docker logs portainer-manager | grep -i registry

# Verify API response
curl -H "Authorization: Bearer $TOKEN" http://localhost:9000/api/registries

# Reconfigure registry
./scripts/configure-registries.sh
```

#### Image Pull Failures
```bash
# Test registry connectivity
./scripts/configure-registries.sh --test-only

# Check registry status in Portainer
curl -H "Authorization: Bearer $TOKEN" \
  http://localhost:9000/api/registries/{registry_id}/repositories

# Verify image exists
docker search wtfisai/image-name
```

### Recovery Procedures

#### Registry Reconfiguration
```bash
# Remove existing registry configuration
# (Done through Portainer UI: Registries → Delete)

# Reconfigure all registries
./scripts/configure-registries.sh

# Verify configuration
./scripts/configure-registries.sh --list-only
```

#### Token Renewal
```bash
# Update .env file with new tokens
nano .env

# Restart Portainer to pick up new environment
docker compose restart portainer-manager

# Reconfigure registries with new tokens
./scripts/configure-registries.sh
```

## 📞 Support

### Registry Support Contacts
- **Docker Hub**: [Docker Support](https://support.docker.com)
- **GitHub Registry**: [GitHub Support](https://support.github.com)
- **Portainer Issues**: Check [Portainer Documentation](https://docs.portainer.io)

### Useful Commands
```bash
# Test all registry connections
./scripts/configure-registries.sh --test-only

# List configured registries
./scripts/configure-registries.sh --list-only

# Full registry reconfiguration
./scripts/configure-registries.sh

# Check Portainer registry API
curl -H "Authorization: Bearer $TOKEN" \
  http://localhost:9000/api/registries | jq '.[].Name'
```

## 🔄 Automation

### CI/CD Integration
```yaml
# Example GitHub Actions workflow
name: Deploy to Portainer
on:
  push:
    branches: [main]

jobs:
  deploy:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      
      - name: Build and Push to Registry
        run: |
          echo "${{ secrets.DOCKER_HUB_TOKEN }}" | docker login -u wtfisai --password-stdin
          docker build -t wtfisai/my-app:${{ github.sha }} .
          docker push wtfisai/my-app:${{ github.sha }}
      
      - name: Deploy via Portainer API
        run: |
          # Use Portainer API to deploy updated image
          curl -X POST -H "Authorization: Bearer ${{ secrets.PORTAINER_TOKEN }}" \
            -d '{"image": "wtfisai/my-app:${{ github.sha }}"}' \
            https://ptr.dobeu.net/api/containers/create
```

### Automated Registry Sync
```bash
#!/bin/bash
# Sync images between registries
docker pull wtfisai/app:latest
docker tag wtfisai/app:latest ghcr.io/wtfisai/app:latest  
docker push ghcr.io/wtfisai/app:latest
```