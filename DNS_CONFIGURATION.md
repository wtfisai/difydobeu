# DNS Configuration for Dify Dobeu Orchestrator

## Overview
This document provides the complete DNS configuration requirements for deploying the Dify Dobeu Orchestrator platform on server IP: 45.77.109.53 with domain: dobeu.net

## Required DNS A Records

Configure the following A records at your DNS provider/webservice host:

```dns
# Primary Application Services
dfy.dobeu.net      A    45.77.109.53    # Dify LLM Platform (main application)
api.dobeu.net      A    45.77.109.53    # Dify API Endpoints
dobeu.net          A    45.77.109.53    # Root domain (redirects to dfy.dobeu.net)
www.dobeu.net      A    45.77.109.53    # WWW subdomain (redirects to dfy.dobeu.net)

# Container Management
ptr.dobeu.net      A    45.77.109.53    # Portainer Business Edition

# Monitoring & Observability
grf.dobeu.net      A    45.77.109.53    # Grafana Dashboard
prm.dobeu.net      A    45.77.109.53    # Prometheus Metrics
alerts.dobeu.net   A    45.77.109.53    # AlertManager Interface

# Database Management
pga.dobeu.net      A    45.77.109.53    # pgAdmin Database Management
rdb.dobeu.net      A    45.77.109.53    # Redis Commander

# Development & CI/CD
git.dobeu.net      A    45.77.109.53    # GitLab Repository
jnk.dobeu.net      A    45.77.109.53    # Jenkins CI/CD

# Analytics & Search
kbn.dobeu.net      A    45.77.109.53    # Kibana Analytics
kfk.dobeu.net      A    45.77.109.53    # Kafka UI

# Security & Infrastructure
vault.dobeu.net    A    45.77.109.53    # HashiCorp Vault
ca.dobeu.net       A    45.77.109.53    # Certificate Authority

# Cost Management & Optimization
cost.dobeu.net     A    45.77.109.53    # Cost Analytics API
costdb.dobeu.net   A    45.77.109.53    # Cost Analytics Dashboard
router.dobeu.net   A    45.77.109.53    # AI Model Router Service
ide.dobeu.net      A    45.77.109.53    # IDE Integration Service
```

## Subdomain Service Mapping

| Service | Subdomain | Internal Port | Purpose |
|---------|-----------|---------------|---------|
| Dify Platform | dfy.dobeu.net | 3000 | Main Dify LLM application interface |
| Dify API | api.dobeu.net | 5001 | Dify REST API endpoints |
| Portainer BE | ptr.dobeu.net | 9000 | Container management interface |
| Grafana | grf.dobeu.net | 3000 | Main monitoring dashboard |
| Prometheus | prm.dobeu.net | 9090 | Metrics collection interface |
| pgAdmin | pga.dobeu.net | 5050 | PostgreSQL database management |
| Redis Commander | rdb.dobeu.net | 8081 | Redis database management |
| GitLab CE | git.dobeu.net | 80 | Source code repository |
| Jenkins | jnk.dobeu.net | 8080 | CI/CD pipeline management |
| Kibana | kbn.dobeu.net | 5601 | Elasticsearch analytics |
| Kafka UI | kfk.dobeu.net | 8080 | Kafka cluster management |
| HashiCorp Vault | vault.dobeu.net | 8200 | Secrets management |
| Cost Manager API | cost.dobeu.net | 8090 | Cost optimization API |
| Cost Dashboard | costdb.dobeu.net | 3010 | Cost analytics Grafana instance |
| Model Router | router.dobeu.net | 8091 | AI model routing service |
| IDE Integration | ide.dobeu.net | 3011 | IDE cost feedback service |
| AlertManager | alerts.dobeu.net | 9094 | Cost alertmanager interface |
| Certificate Authority | ca.dobeu.net | - | Certificate management interface |

## SSL Certificate Configuration

### Primary Certificate Strategy
- **Wildcard Certificate**: `*.dobeu.net` for all subdomains
- **Root Certificate**: `dobeu.net` for root domain
- **Email**: jeremyw@dobeu.net (for Let's Encrypt notifications)
- **Challenge Method**: DNS-01 challenge (recommended for wildcard)

### Certificate Management
- **Provider**: Let's Encrypt via Caddy automatic HTTPS
- **Auto-Renewal**: Enabled (60 days before expiration)
- **Storage**: Docker volume `caddy_data:/data`
- **Monitoring**: Certificate expiration alerts via Prometheus

### DNS Provider Requirements
For DNS-01 challenge (wildcard certificates):
- **Cloudflare API Token**: Required for automated DNS challenges
- **Alternative**: HTTP-01 challenge available for individual domain certificates

## DNS Propagation Notes

1. **Timing**: Allow 24-48 hours for full DNS propagation
2. **Testing**: Use `dig subdomain.dobeu.net` to verify DNS resolution
3. **Certificate Issuance**: First SSL request may take 5-10 minutes
4. **Validation**: All subdomains must resolve before certificate generation

## Firewall Requirements

Ensure the following ports are open on server 45.77.109.53:

```bash
# HTTP/HTTPS Traffic
80/tcp    # HTTP (redirects to HTTPS)
443/tcp   # HTTPS (SSL termination)
443/udp   # HTTP/3 support

# SSH Access
22/tcp    # SSH for server management

# Optional: Direct service access during setup
9000/tcp  # Portainer (temporary, remove after SSL setup)
```

## Verification Commands

After DNS configuration, verify with:

```bash
# Test DNS resolution
dig dfy.dobeu.net
dig ptr.dobeu.net
dig grf.dobeu.net

# Test HTTP connectivity
curl -I http://45.77.109.53
curl -I http://dobeu.net

# Test SSL certificates (after deployment)
curl -I https://dfy.dobeu.net
curl -I https://ptr.dobeu.net
openssl s_client -connect dfy.dobeu.net:443 -servername dfy.dobeu.net
```

## Troubleshooting

### DNS Issues
- **Propagation Delays**: Use different DNS servers to test (8.8.8.8, 1.1.1.1)
- **Cache Issues**: Clear local DNS cache or use incognito browsing
- **TTL Settings**: Lower TTL before changes, restore after propagation

### SSL Issues
- **Rate Limits**: Let's Encrypt has rate limits (5 certificates per 7 days per domain)
- **Challenge Failures**: Ensure DNS records resolve before certificate requests
- **Firewall Blocks**: Verify ports 80 and 443 are accessible

### Service Access Issues
- **503 Errors**: Check if services are running with `docker ps`
- **Connection Refused**: Verify internal service ports match configuration
- **Timeout Issues**: Check server firewall and security groups

## Next Steps

1. Configure all A records at your DNS provider
2. Wait for DNS propagation (test with `dig` commands)
3. Proceed with Phase 2 core services deployment
4. Caddy will automatically obtain SSL certificates during first HTTPS request

## Security Considerations

- **HTTPS Only**: All services configured to redirect HTTP to HTTPS
- **HSTS Enabled**: HTTP Strict Transport Security headers
- **CSP Headers**: Content Security Policy for XSS protection
- **Certificate Monitoring**: Automated alerts for certificate expiration