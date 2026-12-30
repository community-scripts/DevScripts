#!/usr/bin/env bash

# Copyright (c) 2021-2026 community-scripts ORG
# Author: Luuk Domhof (ExpLuuk)
# License: MIT | https://github.com/community-scripts/DevScripts/raw/main/LICENSE
# Source: https://github.com/clockworklabs/SpacetimeDB

source /dev/stdin <<<"$FUNCTIONS_FILE_PATH"
color
verb_ip6
catch_errors
setting_up_container
network_check
update_os

fetch_and_deploy_gh_release "spacetime" "clockworklabs/SpacetimeDB" "prebuild" "latest" "/opt/spacetime" "spacetime-$(arch_resolve "x86_64" "aarch64")-unknown-linux-gnu.tar.gz"

msg_info "Configuring Spacetime"
mkdir -p /opt/spacetime_data/keys
chmod 700 /opt/spacetime_data/keys
ln -sf /opt/spacetime/spacetimedb-cli /usr/local/bin/spacetime
ln -sf /opt/spacetime/spacetimedb-standalone /usr/local/bin/spacetimedb-standalone
msg_ok "Configured Spacetime"

msg_info "Creating Service"
cat <<EOF >/etc/systemd/system/spacetime.service
[Unit]
Description=Spacetime Standalone Server
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
User=root
WorkingDirectory=/opt/spacetime_data
ExecStart=/opt/spacetime/spacetimedb-standalone start --data-dir /opt/spacetime_data --jwt-pub-key-path /opt/spacetime_data/keys/id_ecdsa.pub --jwt-priv-key-path /opt/spacetime_data/keys/id_ecdsa --listen-addr 0.0.0.0:3000 --non-interactive
Restart=on-failure
RestartSec=5

[Install]
WantedBy=multi-user.target
EOF
systemctl enable -q --now spacetime
msg_ok "Created Service"

motd_ssh
customize
cleanup_lxc
