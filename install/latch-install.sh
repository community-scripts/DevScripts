#!/usr/bin/env bash

# Copyright (c) 2021-2026 community-scripts ORG
# Author: FusionBitSoft
# License: MIT | https://github.com/community-scripts/DevScripts/raw/main/LICENSE
# Source: https://github.com/FusionBitSoft/latch

source /dev/stdin <<<"$FUNCTIONS_FILE_PATH"
color
verb_ip6
catch_errors
setting_up_container
network_check
update_os

msg_info "Installing Dependencies"
$STD apt-get install -y ca-certificates curl
msg_ok "Installed Dependencies"

msg_info "Installing Latch"
mkdir -p /opt/latch /var/lib/latch
ARCH="$(dpkg --print-architecture)"
RELEASE=$(curl -fsSL https://api.github.com/repos/FusionBitSoft/latch/releases/latest | grep '"tag_name":' | sed -E 's/.*"([^"]+)".*/\1/' | sed 's/^v//')
curl -fsSL "https://github.com/FusionBitSoft/latch/releases/download/v${RELEASE}/fusionbit-linux-${ARCH}" -o /opt/latch/latch-server
chmod +x /opt/latch/latch-server
echo "${RELEASE}" >/opt/latch_version.txt
msg_ok "Installed Latch v${RELEASE}"

msg_info "Creating Service"
cat <<EOF >/etc/systemd/system/latch.service
[Unit]
Description=Latch Local AI Memory & /v1 Proxy Server
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
WorkingDirectory=/var/lib/latch
ExecStart=/opt/latch/latch-server -host 0.0.0.0 -port 8105 -no-local
Restart=on-failure
RestartSec=3

[Install]
WantedBy=multi-user.target
EOF
systemctl enable -q --now latch
msg_ok "Created Service"

motd_ssh
customize

msg_info "Cleaning up"
$STD apt-get -y autoremove
$STD apt-get -y autoclean
msg_ok "Cleaned"
