#!/usr/bin/env bash

# Copyright (c) 2021-2026 community-scripts ORG
# Author: Alexander Saynisch (ComictypX)
# License: MIT | https://github.com/community-scripts/DevScripts/raw/main/LICENSE
# Source: https://www.smtp2graph.com/ | Github: https://github.com/SMTP2Graph/SMTP2Graph

source /dev/stdin <<<"$FUNCTIONS_FILE_PATH"
color
verb_ip6
catch_errors
setting_up_container
network_check
update_os

fetch_and_deploy_gh_release "smtp2graph" "SMTP2Graph/SMTP2Graph" "prebuild" "latest" "/opt/smtp2graph" "smtp2graph-linux-$(arch_resolve "x64" "arm64").zip"
install -m 0755 "/opt/smtp2graph/smtp2graph-linux-$(arch_resolve "x64" "arm64")" /opt/smtp2graph/smtp2graph

msg_info "Creating SMTP2Graph Data Directories"
install -d -o root -g root -m 0700 /opt/smtp2graph_data /opt/smtp2graph_data/state
msg_ok "Created SMTP2Graph Data Directories"

msg_info "Creating SMTP2Graph Configuration"
if [[ ! -e /opt/smtp2graph_data/config.yml ]]; then
  cat <<'CONFIG' >/opt/smtp2graph_data/config.yml
mode: full
send:
  appReg:
    tenant: "REPLACE_TENANT_ID"
    id: "REPLACE_CLIENT_ID"
    secret: "REPLACE_CLIENT_SECRET"
  retryLimit: 10
  retryInterval: 5
receive:
  port: 25
  listenAddress: "127.0.0.1"
  ipWhitelist:
    - "127.0.0.1"
  allowedFrom:
    - "REPLACE_ALLOWED_SENDER@example.invalid"
  requireAuth: true
  allowInsecureAuth: false
  users:
    - username: "relay"
      password: "REPLACE_SMTP_PASSWORD"
  # Without both TLS files, SMTP2Graph permits plaintext authentication.
  # tlsKeyPath: /opt/smtp2graph_data/server.key
  # tlsCertPath: /opt/smtp2graph_data/server.crt
  # secure: false # STARTTLS
CONFIG
fi
chown root:root /opt/smtp2graph_data/config.yml
chmod 0600 /opt/smtp2graph_data/config.yml
msg_ok "Created SMTP2Graph Configuration"

msg_info "Creating SMTP2Graph Service"
cat <<'UNIT' >/etc/systemd/system/smtp2graph.service
[Unit]
Description=SMTP2Graph - SMTP to Microsoft Graph relay
Wants=network-online.target
After=network-online.target
ConditionFileNotEmpty=/opt/smtp2graph_data/config.yml

[Service]
Type=simple
User=root
WorkingDirectory=/opt/smtp2graph_data/state
ExecCondition=:/bin/sh -c 'grep -q "REPLACE_" /opt/smtp2graph_data/config.yml; test "$?" -eq 1'
ExecStart=/opt/smtp2graph/smtp2graph --baseDir=/opt/smtp2graph_data/state --config=/opt/smtp2graph_data/config.yml
Restart=on-failure
RestartSec=5
UMask=0077
CapabilityBoundingSet=CAP_NET_BIND_SERVICE
NoNewPrivileges=true
ProtectSystem=strict
ProtectHome=true
ReadWritePaths=/opt/smtp2graph_data/state
PrivateTmp=true

[Install]
WantedBy=multi-user.target
UNIT
msg_ok "Created SMTP2Graph Service (disabled until configured)"

if is_service_running postfix.service || is_service_enabled postfix.service; then
  msg_info "Freeing port 25 for SMTP2Graph"
  $STD systemctl disable --now postfix.service
  msg_ok "Stopped and disabled Postfix for SMTP2Graph"
fi

motd_ssh
customize
cleanup_lxc
