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

if [[ -z "${var_reticulum_mode:-}" ]]; then
  if [[ -n "${var_reticulum_peer_host:-}" || -n "${var_reticulum_peer_port:-}" ]]; then
    var_reticulum_mode="tcp"
  else
    var_reticulum_mode=$(prompt_select "NomadNet connectivity: local (LAN discovery), tcp (one peer), both (LAN and TCP):" 1 60 "local" "tcp" "both")
  fi
fi
case "$var_reticulum_mode" in
local | tcp | both) ;;
*)
  msg_error "NomadNet Reticulum mode must be local, tcp or both."
  exit 1
  ;;
esac

if [[ "$var_reticulum_mode" != "local" ]]; then
  var_reticulum_peer_host=$(prompt_input_required "NomadNet Reticulum TCP peer hostname or IPv4 address:" "__REQUIRED__" 120 "var_reticulum_peer_host")
  var_reticulum_peer_port=$(prompt_input_required "NomadNet Reticulum TCP peer port:" "0" 120 "var_reticulum_peer_port")
  if [[ ${#var_reticulum_peer_host} -gt 253 ]] || [[ ! "$var_reticulum_peer_host" =~ ^([a-zA-Z0-9]([a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?\.)*[a-zA-Z0-9]([a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?$ ]]; then
    msg_error "NomadNet requires a valid Reticulum TCP peer hostname or IPv4 address."
    exit 1
  fi
  if [[ "$var_reticulum_peer_host" =~ ^[0-9.]+$ ]] && [[ ! "$var_reticulum_peer_host" =~ ^((25[0-5]|2[0-4][0-9]|1[0-9]{2}|[1-9]?[0-9])\.){3}(25[0-5]|2[0-4][0-9]|1[0-9]{2}|[1-9]?[0-9])$ ]]; then
    msg_error "NomadNet requires a valid IPv4 address for a numeric Reticulum TCP peer."
    exit 1
  fi
  if [[ ! "$var_reticulum_peer_port" =~ ^[0-9]{1,5}$ ]] || ((10#$var_reticulum_peer_port < 1 || 10#$var_reticulum_peer_port > 65535)); then
    msg_error "NomadNet requires a Reticulum TCP peer port from 1 to 65535."
    exit 1
  fi
  var_reticulum_peer_port=$((10#$var_reticulum_peer_port))
fi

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
{
  cat <<EOF
[reticulum]
enable_transport = no
share_instance = no

[interfaces]
EOF
  if [[ "$var_reticulum_mode" == "local" || "$var_reticulum_mode" == "both" ]]; then
    cat <<EOF
  [[Local Interface]]
    type = AutoInterface
    enabled = yes
EOF
  fi
  if [[ "$var_reticulum_mode" == "tcp" || "$var_reticulum_mode" == "both" ]]; then
    cat <<EOF
  [[TCP Peer]]
    type = TCPClientInterface
    enabled = yes
    target_host = ${var_reticulum_peer_host}
    target_port = ${var_reticulum_peer_port}
EOF
  fi
} >/opt/nomadnet_data/reticulum/config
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
