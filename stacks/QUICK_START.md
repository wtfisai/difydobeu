# Quick Start Guide - Portainer Business Edition Templates

## 🚀 Deploy Portainer Business Edition in 3 Steps

### Step 1: Prepare Environment
```bash
cd ~/portainer-templates
cp .env.example .env
nano .env  # Configure your settings
```

**Required changes in .env:**
```env
PORTAINER_LICENSE_KEY=your_actual_license_key
GRAFANA_ADMIN_PASSWORD=your_secure_password
POSTGRES_PASSWORD=your_db_password
```

### Step 2: Deploy Portainer
```bash
docker compose -f portainer-be.yml up -d
```

### Step 3: Access & Configure
1. Open browser: `http://localhost:9000`
2. Create admin account
3. Enter your license key
4. Go to **App Templates** → **Custom Templates**
5. Add template URL: `file:///home/jeremyw/portainer-templates/templates.json`

## 🎯 Deploy Your First Stack

1. In Portainer, go to **App Templates**
2. Select any template (e.g., "Complete Monitoring Stack")
3. Configure environment variables
4. Click **Deploy**

## 📱 Available Templates

| Template | Use Case | Ports | Resources |
|----------|----------|-------|-----------|
| **Portainer BE** | Docker Management | 9000, 9443 | 0.5-2 CPU, 512MB-2GB |
| **GitLab CE** | Git + CI/CD | 80, 443, 2222 | 2-4 CPU, 4-8GB |
| **Jenkins** | CI/CD Pipeline | 8080, 50000 | 1-2 CPU, 2-4GB |
| **Monitoring Stack** | Prometheus + Grafana | 3000, 9090 | 2-4 CPU, 4-8GB |
| **PostgreSQL HA** | Database Cluster | 5432, 5433 | 2-4 CPU, 2-8GB |
| **Redis Cluster** | Cache + Sessions | 6379-6381 | 1-3 CPU, 1-6GB |
| **NGINX LB** | Load Balancer | 80, 443 | 0.5-2 CPU, 256MB-1GB |
| **Elasticsearch** | Search + Analytics | 9200-9202 | 3-6 CPU, 3-12GB |
| **Kafka Cluster** | Message Streaming | 9092-9094 | 3-6 CPU, 3-6GB |

## 🔧 Common Commands

```bash
# Check stack status
docker compose -f <stack>.yml ps

# View logs
docker compose -f <stack>.yml logs -f

# Stop stack
docker compose -f <stack>.yml down

# Update stack
docker compose -f <stack>.yml pull
docker compose -f <stack>.yml up -d

# Remove stack and volumes
docker compose -f <stack>.yml down -v
```

## 🚨 Troubleshooting

### Permission Issues
```bash
sudo usermod -aG docker $USER
sudo chmod 666 /var/run/docker.sock
# Then logout and login again
```

### Port Conflicts
```bash
# Check what's using a port
sudo lsof -i :9000
# Or modify the port in .env file
```

### Memory Issues
```bash
# Check available memory
free -h
# Adjust memory limits in compose files if needed
```

## 🔒 Security Best Practices

1. **Change all default passwords** in `.env` file
2. **Use strong passwords** (minimum 12 characters)
3. **Enable SSL/TLS** for production deployments
4. **Set up firewall rules** to restrict access
5. **Regular backups** of volumes and configurations
6. **Keep images updated** with latest security patches

## 📚 Next Steps

- **Monitoring**: Deploy the monitoring stack first for system observability
- **Backups**: Set up automated backups for critical data
- **SSL**: Configure SSL certificates for external access
- **Networking**: Review network security and access controls
- **Scaling**: Consider Docker Swarm for multi-node deployments

## 🆘 Need Help?

- **Validate config**: Run `./deploy-test.sh`
- **Check logs**: `docker logs <container_name>`
- **System resources**: `docker system df`
- **Network issues**: `docker network ls`
- **Volume issues**: `docker volume ls`