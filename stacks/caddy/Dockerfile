# Multi-stage build for Caddy with Cloudflare DNS plugin
FROM caddy:2-builder AS builder

# Build Caddy with Cloudflare DNS plugin
RUN xcaddy build \
    --with github.com/caddy-dns/cloudflare

# Production stage
FROM caddy:2-alpine

# Copy custom built Caddy binary
COPY --from=builder /usr/bin/caddy /usr/bin/caddy

# Add ca-certificates for SSL
RUN apk add --no-cache ca-certificates

# Create non-root user for security
RUN addgroup -g 1000 caddy && \
    adduser -D -s /bin/sh -u 1000 -G caddy caddy

# Create necessary directories
RUN mkdir -p /var/log/caddy && \
    chown -R caddy:caddy /var/log/caddy && \
    mkdir -p /data /config && \
    chown -R caddy:caddy /data /config

# Switch to non-root user
USER caddy

# Health check
HEALTHCHECK --interval=30s --timeout=10s --start-period=5s --retries=3 \
  CMD caddy version || exit 1

# Default command
CMD ["caddy", "run", "--config", "/etc/caddy/Caddyfile", "--adapter", "caddyfile"]