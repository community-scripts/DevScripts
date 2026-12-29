#!/usr/bin/env bash

# Copyright (c) 2021-2026 community-scripts ORG
# Author: iarsslen
# License: MIT | https://github.com/community-scripts/DevScripts/raw/main/LICENSE
# Source: https://github.com/Arsslensoft/Klavidor-Server

source /dev/stdin <<<"$FUNCTIONS_FILE_PATH"
color
verb_ip6
catch_errors
setting_up_container
network_check
update_os

msg_info "Installing Dependencies"
$STD apt install -y nginx
msg_ok "Installed Dependencies"

fetch_and_deploy_gh_release "klavidor-server" "Arsslensoft/Klavidor-Server" "prebuild" "latest" "/opt/klavidor-server" "kemlock-*-$(arch_resolve "x86_64" "aarch64")-unknown-linux-musl.tar.gz"

msg_info "Configuring Klavidor Server"
mkdir -p /opt/klavidor-server/data
chmod 700 /opt/klavidor-server/data
cat <<EOF >/opt/klavidor-server/.env
KEMLOCK_DOMAIN=https://${LOCAL_IP}
KEMLOCK_DATA_FOLDER=/opt/klavidor-server/data
KEMLOCK_ADDRESS=127.0.0.1
KEMLOCK_PORT=8080
KEMLOCK_IP_HEADER=X-Forwarded-For
KEMLOCK_TRUSTED_PROXIES=127.0.0.1
EOF
chmod 600 /opt/klavidor-server/.env
msg_ok "Configured Klavidor Server"

msg_info "Creating Service"
cat <<EOF >/etc/systemd/system/klavidor-server.service
[Unit]
Description=Klavidor Server
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
WorkingDirectory=/opt/klavidor-server
EnvironmentFile=/opt/klavidor-server/.env
ExecStart=/opt/klavidor-server/kemlock-server
Restart=on-failure
RestartSec=5
TimeoutStopSec=70
UMask=0077

[Install]
WantedBy=multi-user.target
EOF
systemctl enable -q --now klavidor-server
msg_ok "Created Service"

msg_info "Configuring Nginx"
create_self_signed_cert "klavidor-server"
cat <<'EOF' >/etc/nginx/sites-available/klavidor-server
map $http_upgrade $connection_upgrade {
    default upgrade;
    ''      close;
}

server {
    listen 80 default_server;
    server_name _;
    return 301 https://$host$request_uri;
}

server {
    listen 443 ssl default_server;
    http2 on;
    server_name _;

    ssl_certificate /etc/ssl/klavidor-server/klavidor-server.crt;
    ssl_certificate_key /etc/ssl/klavidor-server/klavidor-server.key;

    client_max_body_size 1g;

    location / {
        proxy_pass http://127.0.0.1:8080;
        proxy_http_version 1.1;
        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $scheme;
        proxy_set_header Upgrade $http_upgrade;
        proxy_set_header Connection $connection_upgrade;
        proxy_request_buffering off;
        proxy_read_timeout 1h;
        proxy_send_timeout 1h;
    }
}
EOF
nginx_enable_site "klavidor-server"
msg_ok "Configured Nginx"

motd_ssh
customize
cleanup_lxc
