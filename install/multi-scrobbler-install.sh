#!/usr/bin/env bash

# Copyright (c) 2021-2026 community-scripts ORG
# Author: MickLesk (CanbiZ)
# License: MIT | https://github.com/community-scripts/DevScripts/raw/main/LICENSE
# Source: https://github.com/FoxxMD/multi-scrobbler

source /dev/stdin <<<"$FUNCTIONS_FILE_PATH"
color
verb_ip6
catch_errors
setting_up_container
network_check
update_os

NODE_VERSION="24" setup_nodejs
fetch_and_deploy_gh_release "multi-scrobbler" "FoxxMD/multi-scrobbler" "tarball"

msg_info "Building Multi-Scrobbler"
cd /opt/multi-scrobbler
$STD npm ci --no-audit
$STD npm run docs:install
NODE_ENV=production $STD npm run build:frontend
NODE_ENV=production $STD npm run docs:build
$STD npm prune --omit=dev --no-audit
rm -rf docsite/node_modules
msg_ok "Built Multi-Scrobbler"

msg_info "Configuring Multi-Scrobbler"
mkdir -p /opt/multi-scrobbler_data/logs
cat <<EOF >/opt/multi-scrobbler_data/.env
NODE_ENV=production
PORT=9078
CONFIG_DIR=/opt/multi-scrobbler_data
DATA_DIR=/opt/multi-scrobbler_data
LOGS_DIR=/opt/multi-scrobbler_data/logs
ADMIN_SETUP_USER=admin
ADMIN_SETUP_PW=$(random_password)
EOF
chmod 600 /opt/multi-scrobbler_data/.env
cat <<EOF >/opt/multi-scrobbler_data/config.json
{
  "sources": [],
  "clients": []
}
EOF
msg_ok "Configured Multi-Scrobbler"

msg_info "Creating Service"
cat <<EOF >/etc/systemd/system/multi-scrobbler.service
[Unit]
Description=Multi-Scrobbler
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
WorkingDirectory=/opt/multi-scrobbler
EnvironmentFile=/opt/multi-scrobbler_data/.env
ExecStart=/usr/bin/node /opt/multi-scrobbler/src/backend/index.ts
Restart=on-failure
RestartSec=5

[Install]
WantedBy=multi-user.target
EOF
systemctl enable -q --now multi-scrobbler
msg_ok "Created Service"

motd_ssh
customize
cleanup_lxc
