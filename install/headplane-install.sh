#!/usr/bin/env bash

# Copyright (c) 2021-2026 community-scripts ORG
# Author: Thibaut (Foufou-exe)
# License: MIT | https://github.com/community-scripts/DevScripts/raw/main/LICENSE
# Source: https://github.com/tale/headplane

source /dev/stdin <<<"$FUNCTIONS_FILE_PATH"
color
verb_ip6
catch_errors
setting_up_container
network_check
update_os

var_headscale_url=$(prompt_input_required "Headscale URL (HTTP endpoint, not gRPC):" "http://headscale:8080" 60 "var_headscale_url")

fetch_and_deploy_gh_release "headplane" "tale/headplane" "tarball"
NODE_VERSION="24" NODE_MODULE="pnpm@$(grep -oP '"packageManager": "pnpm@\K[0-9.]+' /opt/headplane/package.json)" setup_nodejs

msg_info "Building Headplane"
cd /opt/headplane
$STD ./build.sh --app
msg_ok "Built Headplane"

msg_info "Configuring Headplane"
mkdir -p /etc/headplane /var/lib/headplane
cat <<EOF >/etc/headplane/config.yaml
server:
  host: "0.0.0.0"
  port: 3000
  base_url: "http://${LOCAL_IP}:3000"
  cookie_secret: "$(random_password 32)"
  cookie_secure: false
  data_path: "/var/lib/headplane"

headscale:
  url: "${var_headscale_url}"
EOF
chmod 600 /etc/headplane/config.yaml
msg_ok "Configured Headplane"

if [[ "$var_headscale_url" == "http://headscale:8080" ]]; then
  msg_warn "Headscale URL not set. Edit /etc/headplane/config.yaml, then run: systemctl restart headplane"
fi

msg_info "Creating Service"
cat <<EOF >/etc/systemd/system/headplane.service
[Unit]
Description=Headplane Service
After=network.target

[Service]
Type=simple
User=root
WorkingDirectory=/opt/headplane
Environment=HEADPLANE_CONFIG_PATH=/etc/headplane/config.yaml
ExecStart=/usr/bin/node /opt/headplane/build/server/index.js
Restart=on-failure
RestartSec=5

[Install]
WantedBy=multi-user.target
EOF
systemctl enable -q --now headplane
msg_ok "Created Service"

motd_ssh
customize
cleanup_lxc
