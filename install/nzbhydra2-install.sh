#!/usr/bin/env bash

# Copyright (c) 2021-2026 community-scripts ORG
# Author: MickLesk (CanbiZ)
# License: MIT | https://github.com/community-scripts/DevScripts/raw/main/LICENSE
# Source: https://github.com/theotherp/nzbhydra2

source /dev/stdin <<<"$FUNCTIONS_FILE_PATH"
color
verb_ip6
catch_errors
setting_up_container
network_check
update_os

msg_info "Installing Dependencies"
$STD apt install -y \
  python3 \
  libfreetype6
msg_ok "Installed Dependencies"

fetch_and_deploy_gh_release "nzbhydra2" "theotherp/nzbhydra2" "prebuild" "latest" "/opt/nzbhydra2" "nzbhydra2-*-$(arch_resolve)-linux.zip"
chmod -R go-w /opt/nzbhydra2
mkdir -p /opt/nzbhydra2_data

msg_info "Creating Service"
cat <<EOF >/etc/systemd/system/nzbhydra2.service
[Unit]
Description=NZBHydra2
After=network.target

[Service]
Type=simple
User=root
WorkingDirectory=/opt/nzbhydra2
ExecStart=/usr/bin/python3 /opt/nzbhydra2/nzbhydra2wrapperPy3.py --nobrowser --nocolors --datafolder /opt/nzbhydra2_data
Restart=on-failure
RestartSec=5
TimeoutStopSec=120

[Install]
WantedBy=multi-user.target
EOF
systemctl enable -q --now nzbhydra2
msg_ok "Created Service"

motd_ssh
customize
cleanup_lxc
