# Portainer Business Edition Stack Templates

This repository contains production-ready Docker Compose stack templates optimized for Portainer Business Edition deployment.

## Features

- **Production-Ready**: All stacks are configured with health checks, resource limits, and proper networking
- **Security-First**: TLS/SSL enabled where applicable, authentication configured, and secure defaults
- **Monitoring Integration**: Built-in monitoring endpoints and Prometheus metrics
- **High Availability**: Clustering and replication support for critical services
- **Easy Deployment**: One-click deployment through Portainer's stack composer

## Available Templates

### Infrastructure & Management
- **Portainer Business Edition**: Enterprise Docker management with agent
- **NGINX Load Balancer**: Reverse proxy with SSL termination and monitoring
- **Complete Monitoring Stack**: Prometheus, Grafana, AlertManager, Loki

### CI/CD & Development
- **GitLab Community Edition**: Complete Git repository with CI/CD runner
- **Jenkins with Docker-in-Docker**: CI/CD automation with containerized builds

### Databases & Storage
- **PostgreSQL High Availability**: Primary/replica setup with pgAdmin and backups
- **Redis Cluster with Sentinel**: Master/slave replication with automatic failover
- **Elasticsearch Cluster**: 3-node ELK stack with security and Kibana

### Messaging & Streaming
- **Kafka Cluster**: 3-broker Kafka with Zookeeper ensemble and management UI

## Quick Start

### Method 1: Direct Portainer Integration

1. In Portainer, go to **App Templates** → **Custom Templates**
2. Add template URL: `https://raw.githubusercontent.com/your-org/portainer-templates/main/templates.json`
3. Browse and deploy any template with one click

### Method 2: Manual Stack Deployment

1. Clone this repository or download individual YAML files
2. Copy `.env.example` to `.env` and configure your environment variables
3. In Portainer, go to **Stacks** → **Add Stack**
4. Upload the desired YAML file or paste its contents
5. Configure environment variables as needed
6. Deploy the stack

## Configuration

Each template includes:
- **Environment Variables**: Customizable through Portainer's UI or `.env` files
- **Health Checks**: Automatic service health monitoring
- **Resource Limits**: CPU and memory constraints for production use
- **Named Volumes**: Persistent data storage
- **Custom Networks**: Isolated networking for security

### Required Environment Variables

Copy `.env.example` to `.env` and update the following critical variables:

```bash
# Security - CHANGE THESE
POSTGRES_PASSWORD=your_strong_password
REDIS_PASSWORD=your_redis_password
ELASTIC_PASSWORD=your_elastic_password
GRAFANA_ADMIN_PASSWORD=your_grafana_password

# Licensing
PORTAINER_LICENSE_KEY=your_portainer_business_license

# Networking
GITLAB_HOSTNAME=your-gitlab-domain.com
NGINX_HTTP_PORT=80
NGINX_HTTPS_PORT=443
```

## Production Deployment Checklist

### Security
- [ ] Change all default passwords
- [ ] Configure SSL/TLS certificates
- [ ] Set up proper firewall rules
- [ ] Enable authentication where required
- [ ] Review and customize security settings

### Monitoring
- [ ] Configure Prometheus targets
- [ ] Set up Grafana dashboards
- [ ] Configure AlertManager notifications
- [ ] Test health check endpoints

### Backup & Recovery
- [ ] Set up automated backups
- [ ] Test restore procedures
- [ ] Configure backup retention policies
- [ ] Document recovery processes

### High Availability
- [ ] Deploy across multiple nodes (if using Docker Swarm)
- [ ] Configure load balancing
- [ ] Test failover scenarios
- [ ] Monitor cluster health

## Network Architecture

Each stack uses dedicated networks to ensure isolation:

- `portainer_network` (172.25.0.0/24) - Portainer management
- `gitlab_network` (172.26.0.0/24) - GitLab and runners
- `jenkins_network` (172.27.0.0/24) - Jenkins and agents
- `monitoring_network` (172.28.0.0/24) - Monitoring stack
- `postgres_network` (172.29.0.0/24) - PostgreSQL cluster
- `redis_network` (172.30.0.0/24) - Redis cluster
- `nginx_network` (172.31.0.0/24) - Load balancer
- `elastic_network` (172.33.0.0/24) - Elasticsearch cluster
- `kafka_network` (172.34.0.0/24) - Kafka cluster

## Resource Requirements

### Minimum System Requirements
- **CPU**: 4 cores
- **RAM**: 8GB
- **Storage**: 100GB SSD
- **Network**: 1Gbps

### Recommended for Production
- **CPU**: 8+ cores
- **RAM**: 16GB+
- **Storage**: 500GB+ NVMe SSD
- **Network**: 10Gbps

### Per-Stack Resource Usage

| Stack | CPU | Memory | Storage |
|-------|-----|--------|---------|
| Portainer BE | 0.5-2 CPU | 512MB-2GB | 10GB |
| GitLab CE | 2-4 CPU | 4GB-8GB | 50GB |
| Jenkins | 1-2 CPU | 2GB-4GB | 20GB |
| Monitoring | 2-4 CPU | 4GB-8GB | 100GB |
| PostgreSQL HA | 2-4 CPU | 2GB-8GB | Variable |
| Redis Cluster | 1-3 CPU | 1GB-6GB | 10GB |
| Elasticsearch | 3-6 CPU | 3GB-12GB | 200GB |
| Kafka Cluster | 3-6 CPU | 3GB-6GB | 100GB |

## Troubleshooting

### Common Issues

1. **Permission Denied Errors**
   ```bash
   sudo usermod -aG docker $USER
   sudo chmod 666 /var/run/docker.sock
   ```

2. **Port Conflicts**
   - Check `docker ps` for conflicting ports
   - Modify port mappings in `.env` file

3. **Memory Issues**
   - Increase Docker memory limits
   - Adjust service memory constraints in compose files

4. **SSL Certificate Issues**
   - Ensure proper DNS configuration
   - Check Certbot logs for renewal failures

### Log Access

View container logs through Portainer UI or CLI:
```bash
docker logs <container_name>
docker-compose logs -f <service_name>
```

### Health Check Status

Monitor service health:
```bash
docker ps --filter "health=unhealthy"
curl http://localhost:<port>/health
```

## Support

- **Documentation**: See individual stack README files
- **Issues**: Report problems via GitHub issues
- **Community**: Join our Discord/Slack channel

## License

This project is licensed under the MIT License - see the LICENSE file for details.

## Contributing

1. Fork the repository
2. Create a feature branch
3. Test your changes thoroughly
4. Submit a pull request

## Changelog

### v1.0.0
- Initial release with 9 production-ready stack templates
- Portainer Business Edition integration
- Complete documentation and examples