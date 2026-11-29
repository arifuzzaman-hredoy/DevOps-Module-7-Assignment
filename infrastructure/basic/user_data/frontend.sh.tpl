#!/bin/bash
set -euxo pipefail

# ---------------------------------------------------------------------------
# Frontend tier (public subnet): Nginx serves the UI and proxies /api/
# to the backend instance in the private subnet.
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

        # Only the application tier can be reached from here.
        location /api/ {
            proxy_pass http://${backend_ip}:8080;
            proxy_http_version 1.1;
            proxy_set_header Host $host;
            proxy_set_header X-Real-IP $remote_addr;
            proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
            proxy_connect_timeout 5s;
            proxy_read_timeout 30s;
        }
    }
}
NGINXEOF

nginx -t
systemctl enable nginx
systemctl restart nginx
