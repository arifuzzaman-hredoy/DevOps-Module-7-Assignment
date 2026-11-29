#!/bin/bash
set -euxo pipefail

# ---------------------------------------------------------------------------
# Frontend tier (private subnets): Nginx serves the static UI.
# The ALB routes /api/* straight to the backend target group, so Nginx does
# not proxy API traffic in this architecture.
# ---------------------------------------------------------------------------
dnf install -y nginx

mkdir -p /usr/share/nginx/html
cat > /usr/share/nginx/html/index.html <<'HTMLEOF'
${index_html}
HTMLEOF

cat > /etc/nginx/nginx.conf <<'NGINXEOF'
user nginx;
worker_processes auto;
error_log /var/log/nginx/error.log notice;
pid /run/nginx.pid;

events {
    worker_connections 1024;
}

http {
    include /etc/nginx/mime.types;
    default_type application/octet-stream;

    log_format main '$remote_addr - $remote_user [$time_local] "$request" '
                    '$status $body_bytes_sent "$http_referer" '
                    '"$http_user_agent"';
    access_log /var/log/nginx/access.log main;

    sendfile on;
    keepalive_timeout 65;

    server {
        listen 80 default_server;
        server_name _;
        root /usr/share/nginx/html;
        index index.html;

        location / {
            try_files $uri $uri/ /index.html;
        }

        # Used by the frontend target group health check.
        location = /health {
            access_log off;
            add_header Content-Type text/plain;
            return 200 'ok';
        }
    }
}
NGINXEOF

nginx -t
systemctl enable nginx
systemctl restart nginx
