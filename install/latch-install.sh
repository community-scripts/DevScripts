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

mkdir -p /var/lib/latch
fetch_and_deploy_gh_release "latch" "FusionBitSoft/latch" "singlefile" "latest" "/opt/latch" "fusionbit-linux-$(arch_resolve)"

msg_info "Creating Service"
cat <<EOF >/etc/systemd/system/latch.service
[Unit]
Description=Latch Local AI Memory & /v1 Proxy Server
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
WorkingDirectory=/var/lib/latch
ExecStart=/opt/latch/latch -host 0.0.0.0 -port 8105 -no-local
Restart=on-failure
RestartSec=3

[Install]
WantedBy=multi-user.target
EOF
systemctl enable -q --now latch
msg_ok "Created Service"

motd_ssh
customize
cleanup_lxc
