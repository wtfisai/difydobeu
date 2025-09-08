#!/bin/sh
# Certificate expiration monitoring script for Caddy SSL certificates

set -e

CADDY_DATA_DIR="/caddy-data"
METRICS_FILE="/var/lib/node_exporter/textfile_collector/caddy_certificates.prom"

# Create metrics directory if it doesn't exist
mkdir -p "$(dirname "$METRICS_FILE")"

# Initialize metrics file
echo "# HELP caddy_certificate_expiry_seconds Certificate expiry time in seconds since Unix epoch" > "$METRICS_FILE"
echo "# TYPE caddy_certificate_expiry_seconds gauge" >> "$METRICS_FILE"

# Find certificate files and extract expiry information
if [ -d "$CADDY_DATA_DIR" ]; then
    find "$CADDY_DATA_DIR" -name "*.crt" -o -name "*.pem" | while read -r cert_file; do
        if [ -f "$cert_file" ]; then
            # Extract domain from certificate
            domain=$(openssl x509 -in "$cert_file" -noout -subject 2>/dev/null | sed -n 's/.*CN=\([^,]*\).*/\1/p' || echo "unknown")
            
            # Get certificate expiry date in seconds since epoch
            expiry=$(openssl x509 -in "$cert_file" -noout -enddate 2>/dev/null | cut -d= -f2 | xargs -I {} date -d "{}" +%s 2>/dev/null || echo "0")
            
            if [ "$expiry" != "0" ] && [ -n "$domain" ]; then
                echo "caddy_certificate_expiry_seconds{domain=\"$domain\"} $expiry" >> "$METRICS_FILE"
            fi
        fi
    done
fi

# Add timestamp
echo "# Last updated: $(date)" >> "$METRICS_FILE"