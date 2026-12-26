#!/usr/bin/env bash

# Copyright (c) 2021-2026 community-scripts ORG
# Author: Martin Tonnier (mtonnie)
# License: MIT | https://github.com/community-scripts/DevScripts/raw/main/LICENSE
# Source: https://github.com/OpenKNX/suite

source /dev/stdin <<<"$FUNCTIONS_FILE_PATH"
color
verb_ip6
catch_errors
setting_up_container
network_check
update_os

msg_info "Installing Dependencies"
#$STD apt install -y \
#  dependency1 \
#  dependency2
#msg_ok "Installed Dependencies"

NODE_VERSION="24" setup_nodejs

fetch_and_deploy_gh_release "OpenKNX-Suite" "OpenKNX/suite" "tarball"

msg_info "Setting up Application"
cd /opt/openknx-suite
$STD npm ci
$STD npm run build
msg_ok "Set up Application"

msg_info "Creating Service"
cat <<EOF >/etc/systemd/system/openknx-suite.service
[Unit]
Description=OpenKNX Suite Service
After=network.target

[Service]
Type=simple
User=root
WorkingDirectory=/opt/openknx-suite
ExecStart=/usr/bin/node /opt/openknx-suite/app/start.mjs --data /opt/openknx-suite/data
Restart=on-failure
RestartSec=5

[Install]
WantedBy=multi-user.target
EOF
systemctl enable -q --now openknx-suite
msg_ok "Created Service"

motd_ssh
customize
cleanup_lxc
