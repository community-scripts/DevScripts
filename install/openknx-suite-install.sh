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

NODE_VERSION="24" setup_nodejs
fetch_and_deploy_gh_release "openknx-suite" "OpenKNX/suite" "tarball" "2026-12-23-0941"

msg_info "Setting up Application"
cd /opt/openknx-suite
$STD npm ci
$STD node scripts/shared/build.js suite
msg_ok "Set up Application"

msg_info "Configuring OpenKNX-Suite"
OPENKNX_PWD="$(random_password)"
cat <<EOF >~/openknx-suite.creds
OpenKNX Suite Password: $OPENKNX_PWD
EOF
cat <<EOF >/opt/openknx-suite.env
NODE_ENV=production
OPENKNX_PASSWORD="${OPENKNX_PWD}"
EOF
chmod 600 /opt/openknx-suite.env
msg_ok "Configured OpenKNX-Suite"

msg_info "Creating Service"
cat <<EOF >/etc/systemd/system/openknx-suite.service
[Unit]
Description=OpenKNX-Suite
Wants=network-online.target
After=network-online.target

[Service]
Type=simple
User=root
WorkingDirectory=/opt/openknx-suite
EnvironmentFile=/opt/openknx-suite.env
ExecStart=/usr/bin/node build/suite/start.mjs --data /opt/openknx-suite_data
Restart=on-failure
RestartSec=5

[Install]
WantedBy=multi-user.target
EOF
systemctl enable -q --now openknx-suite
msg_ok "Created Services"

motd_ssh
customize
cleanup_lxc
