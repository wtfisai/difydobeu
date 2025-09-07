# DNS Configuration for dobeu.net Domain

## DNS Records Required

| Type | Name | Target/Value | TTL | Service | GUI |
|------|------|-------------|-----|---------|-----|
| A | @ | `YOUR_SERVER_IP` | 300 | Root Domain | - |
| A | * | `YOUR_SERVER_IP` | 300 | Wildcard Subdomains | - |
| CNAME | www | dobeu.net | 300 | WWW Redirect | - |

## Subdomain Mappings

### 3-Character Subdomain Rules
- **Maximum**: 3 characters
- **Format**: Alphanumeric, must start with letter  
- **Prohibited**: No offensive terms or slurs
- **SSL**: Automatic via Caddy + Let's Encrypt

| Subdomain | Full Domain | Service | GUI Description | Port | Stack |
|-----------|-------------|---------|----------------|------|-------|
| **dfy** | dfy.dobeu.net | Dify LLM Platform | AI Development Platform | 443 | dify-platform |
| **api** | api.dobeu.net | Dify API | LLM API Endpoints | 443 | dify-platform |
| **ptr** | ptr.dobeu.net | Portainer BE | Container Management | 443 | portainer-be |
| **grf** | grf.dobeu.net | Grafana | Monitoring Dashboard | 443 | monitoring-stack |
| **prm** | prm.dobeu.net | Prometheus | Metrics Database | 443 | monitoring-stack |
| **jnk** | jnk.dobeu.net | Jenkins | CI/CD Pipeline | 443 | jenkins |
| **git** | git.dobeu.net | GitLab CE | Git Repository | 443 | gitlab-ce |
| **rdb** | rdb.dobeu.net | Redis Commander | Cache Management | 443 | redis-cluster |
| **pga** | pga.dobeu.net | pgAdmin | PostgreSQL Admin | 443 | postgresql-ha |
| **kfk** | kfk.dobeu.net | Kafka UI | Message Queue UI | 443 | kafka-cluster |
| **elk** | elk.dobeu.net | Kibana | Elasticsearch Dashboard | 443 | elasticsearch-cluster |

## DNS Provider Configuration

### Cloudflare (Recommended)
```bash
# A Record for root domain
Type: A
Name: @  
Content: YOUR_SERVER_IP
TTL: Auto

# Wildcard A Record for all subdomains
Type: A
Name: *
Content: YOUR_SERVER_IP
TTL: Auto

# Enable SSL/TLS Full (Strict) mode
SSL/TLS > Overview > Full (strict)

# Create API Token for DNS challenges
API Tokens > Custom Token > Zone:Zone:Read, Zone:DNS:Edit
```

### Namecheap Configuration
```bash
# Advanced DNS Settings
Type: A Record
Host: @
Value: YOUR_SERVER_IP
TTL: 300

Type: A Record  
Host: *
Value: YOUR_SERVER_IP
TTL: 300

Type: CNAME
Host: www
Value: dobeu.net
TTL: 300
```

### Route 53 (AWS) Configuration
```bash
# Hosted Zone Records
Type: A
Name: dobeu.net
Value: YOUR_SERVER_IP
TTL: 300

Type: A
Name: *.dobeu.net  
Value: YOUR_SERVER_IP
TTL: 300
```

## SSL Certificate Configuration

### Automatic SSL (Caddy)
- **Provider**: Let's Encrypt
- **Renewal**: Automatic every 60 days
- **Protocol**: HTTP/3 (QUIC) enabled
- **Security**: HSTS, Content Security Policy

### Manual DNS Challenge (for Wildcard)
```bash
# Environment variables for DNS challenge
CLOUDFLARE_API_TOKEN=your_api_token_here
DNS_PROVIDER=cloudflare

# Deploy DNS challenge helper
docker compose --profile dns-setup up dns-challenge
```

## Health Check Endpoints

| Subdomain | Health Check URL | Expected Response |
|-----------|------------------|-------------------|
| dfy.dobeu.net | `/health` | 200 OK |
| api.dobeu.net | `/health` | 200 OK |
| ptr.dobeu.net | `/api/system/info` | 200 OK |
| grf.dobeu.net | `/api/health` | 200 OK |
| prm.dobeu.net | `/api/v1/query?query=up` | 200 OK |

## Security Configuration

### Headers Applied
- **HSTS**: `max-age=31536000; includeSubDomains; preload`
- **Content-Type-Options**: `nosniff`
- **Frame-Options**: `DENY`
- **XSS-Protection**: `1; mode=block`
- **Referrer-Policy**: `strict-origin-when-cross-origin`

### Rate Limiting
- **Global**: 100 requests/minute per IP
- **API Endpoints**: 50 requests/minute per IP
- **Admin Interfaces**: 10 requests/minute per IP

## DNS Propagation Check

```bash
# Check DNS propagation
dig dfy.dobeu.net
dig api.dobeu.net
dig ptr.dobeu.net

# Check SSL certificate
curl -I https://dfy.dobeu.net
openssl s_client -connect dfy.dobeu.net:443 -servername dfy.dobeu.net

# Test all subdomains
curl -I https://grf.dobeu.net
curl -I https://prm.dobeu.net
curl -I https://jnk.dobeu.net
```

## Backup DNS Records

### Secondary DNS (Optional)
Consider using a secondary DNS provider for redundancy:
- **Primary**: Cloudflare
- **Secondary**: Route 53 or Namecheap

### DNS Record Export
```bash
# Export current DNS records
dig dobeu.net ANY > dns-backup.txt
dig *.dobeu.net ANY >> dns-backup.txt
```

## Troubleshooting

### Common Issues
1. **DNS Not Resolving**: Check propagation with multiple tools
2. **SSL Certificate Errors**: Verify DNS points to correct IP
3. **Subdomain Not Working**: Check wildcard record exists
4. **Rate Limiting**: Monitor Caddy logs for blocked requests

### Debug Commands
```bash
# Check Caddy configuration
docker exec caddy-ssl-proxy caddy validate --config /etc/caddy/Caddyfile

# View SSL certificates
docker exec caddy-ssl-proxy caddy list-certificates

# Check logs
docker logs caddy-ssl-proxy
docker logs -f caddy-ssl-proxy | grep ERROR
```