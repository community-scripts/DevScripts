#!/usr/bin/env bash

# Copyright (c) 2021-2026 community-scripts ORG
# Author: MickLesk (CanbiZ)
# License: MIT | https://github.com/community-scripts/DevScripts/raw/main/LICENSE
# Source: https://github.com/chibisafe/chibisafe

source /dev/stdin <<<"$FUNCTIONS_FILE_PATH"
color
verb_ip6
catch_errors
setting_up_container
network_check
update_os

var_admin_pass="${var_admin_pass:-$(random_password)}"
var_public_origin="${var_public_origin:-https://${LOCAL_IP}}"
if ((${#var_admin_pass} < 12)); then
  msg_error "var_admin_pass needs at least 12 characters"
  exit 64
fi
if [[ ! "$var_public_origin" =~ ^https://[^/]+$ ]]; then
  msg_error "var_public_origin must be an HTTPS address without a path, such as https://files.example.com"
  exit 64
fi

msg_info "Installing Dependencies"
$STD apt install -y \
  nginx \
  libimage-exiftool-perl
msg_ok "Installed Dependencies"

setup_ffmpeg
fetch_and_deploy_gh_release "chibisafe" "chibisafe/chibisafe" "tarball"
NODE_VERSION="26" NODE_MODULE="pnpm@$(jq -r '.packageManager | split("@")[1]' /opt/chibisafe/package.json)" setup_nodejs

msg_info "Building Chibisafe"
cd /opt/chibisafe
export CI=true VP_GIT_HOOKS=0 VITE_BASE_API_URL="" NITRO_PRESET=node-server
$STD pnpm install --frozen-lockfile
$STD pnpm --filter @chibisafe/frontend build
install -D apps/api/scripts/migrate-v6.ts apps/api/src/migration/v6.ts
msg_ok "Built Chibisafe"

msg_info "Configuring Chibisafe"
mkdir -p /opt/chibisafe_data/{database,uploads}
ln -sfn /opt/chibisafe_data/uploads /opt/chibisafe/uploads
cat <<EOF >/opt/chibisafe_data/.env
NODE_ENV=production
PUBLIC_ORIGIN=${var_public_origin}
TRUSTED_ORIGINS=${var_public_origin}
JWT_SECRET=$(openssl rand -hex 32)
INSTANCE_ADMIN_USERNAME=admin
INSTANCE_ADMIN_PASSWORD=${var_admin_pass}
DATABASE_FILE=/opt/chibisafe_data/database/local.db
TSX_TSCONFIG_PATH=/opt/chibisafe/apps/api/tsconfig.runtime.json
API_HOST=127.0.0.1
API_PORT=3001
TRUST_PROXY=loopback
BASE_API_URL=http://127.0.0.1:3001
NITRO_HOST=0.0.0.0
NITRO_PORT=24424
FRONTEND_TRUST_PROXY_HOPS=1
EOF
chmod 600 /opt/chibisafe_data/.env
msg_ok "Configured Chibisafe"

msg_info "Creating Services"
cat <<EOF >/etc/systemd/system/chibisafe-backend.service
[Unit]
Description=Chibisafe Backend
After=network.target

[Service]
Type=simple
WorkingDirectory=/opt/chibisafe/apps/api
EnvironmentFile=/opt/chibisafe_data/.env
ExecStartPre=/usr/bin/node --import=tsx src/db/migrate.ts
ExecStart=/usr/bin/node --import=tsx src/main.ts
Restart=on-failure
RestartSec=5

[Install]
WantedBy=multi-user.target
EOF
cat <<EOF >/etc/systemd/system/chibisafe-frontend.service
[Unit]
Description=Chibisafe Frontend
After=network.target chibisafe-backend.service

[Service]
Type=simple
WorkingDirectory=/opt/chibisafe/apps/frontend
EnvironmentFile=/opt/chibisafe_data/.env
UnsetEnvironment=JWT_SECRET INSTANCE_ADMIN_USERNAME INSTANCE_ADMIN_PASSWORD
ExecStart=/usr/bin/node .output/server/index.mjs
Restart=on-failure
RestartSec=5

[Install]
WantedBy=multi-user.target
EOF
systemctl enable -q --now chibisafe-backend chibisafe-frontend
msg_ok "Created Services"

msg_info "Configuring Nginx"
create_self_signed_cert "chibisafe"
cat <<'EOF' >/etc/nginx/sites-available/chibisafe
server {
    listen 80 default_server;
    server_name _;
    return 301 https://$host$request_uri;
}

server {
    listen 443 ssl default_server;
    http2 on;
    server_name _;

    ssl_certificate /etc/ssl/chibisafe/chibisafe.crt;
    ssl_certificate_key /etc/ssl/chibisafe/chibisafe.key;

    client_max_body_size 0;
    proxy_request_buffering off;
    proxy_buffering off;
    proxy_http_version 1.1;
    proxy_set_header Host $http_host;
    proxy_set_header X-Real-IP $remote_addr;
    proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
    proxy_set_header X-Forwarded-Proto $scheme;
    proxy_read_timeout 3600s;
    proxy_send_timeout 3600s;

    location / {
        proxy_pass http://127.0.0.1:24424;
    }
}
EOF
nginx_enable_site "chibisafe"
msg_ok "Configured Nginx"

motd_ssh
customize
cleanup_lxc
