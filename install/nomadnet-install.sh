#!/usr/bin/env bash

# Copyright (c) 2021-2026 community-scripts ORG
# Author: anacletoTM
# License: MIT | https://github.com/community-scripts/DevScripts/raw/main/LICENSE
# Source: https://github.com/markqvist/NomadNet

source /dev/stdin <<<"$FUNCTIONS_FILE_PATH"
color
verb_ip6
catch_errors
setting_up_container
network_check
update_os

fetch_and_deploy_gh_release "nomadnet" "markqvist/NomadNet" "tarball"
PYTHON_VERSION="3.13" setup_uv

msg_info "Installing NomadNet"
cd /opt/nomadnet
$STD uv venv --python 3.13 .venv
$STD uv pip install --python .venv/bin/python .
msg_ok "Installed NomadNet"

msg_info "Configuring NomadNet"
mkdir -p /opt/nomadnet_data/{nomadnet/storage/{pages,files},reticulum}
chmod 700 /opt/nomadnet_data
cat <<'EOF' >/opt/nomadnet_data/reticulum/config
[reticulum]
enable_transport = no
share_instance = no

[interfaces]
  [[Local Interface]]
    type = AutoInterface
    enabled = yes
EOF
cat <<EOF >/opt/nomadnet_data/nomadnet/config
[logging]
loglevel = 6
destination = console

[client]
enable_client = no
announce_at_start = no
periodic_lxmf_sync = no
try_propagation_on_send_fail = no

[node]
enable_node = yes
node_name = NomadNet Node
disable_propagation = yes
announce_at_start = yes
announce_interval = 360
EOF
cat <<'EOF' >/opt/nomadnet_data/nomadnet/storage/pages/index.mu
>NomadNet Node

Welcome to this NomadNet node.

This static Micron page is served over Reticulum.
EOF
chmod 600 /opt/nomadnet_data/{reticulum/config,nomadnet/config,nomadnet/storage/pages/index.mu}
msg_ok "Configured NomadNet"

msg_info "Creating NomadNet Service"
cat <<EOF >/etc/systemd/system/nomadnet.service
[Unit]
Description=NomadNet Page Hosting
Wants=network-online.target
After=network-online.target

[Service]
Environment=PYTHONUNBUFFERED=1
Type=simple
User=root
WorkingDirectory=/opt/nomadnet_data
ExecStart=/opt/nomadnet/.venv/bin/nomadnet --daemon --console --config /opt/nomadnet_data/nomadnet --rnsconfig /opt/nomadnet_data/reticulum
UMask=0077
KillSignal=SIGINT
Restart=on-failure
RestartSec=5

[Install]
WantedBy=multi-user.target
EOF
systemctl enable -q nomadnet
safe_service_restart nomadnet
msg_ok "Created NomadNet Service"

motd_ssh
customize
cleanup_lxc
