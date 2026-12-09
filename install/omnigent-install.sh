#!/usr/bin/env bash

# Copyright (c) 2021-2026 community-scripts ORG
# Author: Duncan Roosma (droosma)
# License: MIT | https://github.com/community-scripts/DevScripts/raw/main/LICENSE
# Source: https://github.com/omnigent-ai/omnigent

source /dev/stdin <<<"$FUNCTIONS_FILE_PATH"
color
verb_ip6
catch_errors
setting_up_container
network_check
update_os

msg_info "Installing Dependencies"
$STD apt install -y \
  git \
  tmux \
  bubblewrap
msg_ok "Installed Dependencies"

PYTHON_VERSION="3.12" setup_uv
check_for_gh_release "omnigent-server" "omnigent-ai/omnigent" "${var_appversion:-}"

msg_info "Installing Omnigent ${CHECK_UPDATE_RELEASE#v}"
$STD uv venv --python 3.12 /opt/omnigent/.venv
$STD uv pip install --python /opt/omnigent/.venv/bin/python "omnigent==${CHECK_UPDATE_RELEASE#v}"
ln -sf /opt/omnigent/.venv/bin/omnigent /usr/local/bin/omnigent
cat <<EOF >~/.omnigent-server
${CHECK_UPDATE_RELEASE#v}
EOF
msg_ok "Installed Omnigent ${CHECK_UPDATE_RELEASE#v}"

msg_info "Configuring Omnigent"
ADMIN_PASS="${var_omnigent_admin_password:-$(random_password)}"
mkdir -p /opt/omnigent_data
cat <<EOF >/opt/omnigent_data/.env
OMNIGENT_ACCOUNTS_BASE_URL=http://${LOCAL_IP}:8000
OMNIGENT_ACCOUNTS_COOKIE_SECRET=$(openssl rand -hex 32)
OMNIGENT_ACCOUNTS_INIT_ADMIN_USERNAME=admin
OMNIGENT_ACCOUNTS_INIT_ADMIN_PASSWORD=${ADMIN_PASS}
OMNIGENT_GRANT_MAX_LIFETIME_DAYS=365
OMNIGENT_LOG_TO_STDERR=1
OMNIGENT_DISABLE_TELEMETRY=1
DO_NOT_TRACK=1
EOF
chmod 600 /opt/omnigent_data/.env
msg_ok "Configured Omnigent"

msg_info "Creating Services"
cat <<EOF >/etc/systemd/system/omnigent-server.service
[Unit]
Description=Omnigent Server
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
User=root
WorkingDirectory=/opt/omnigent_data
EnvironmentFile=/opt/omnigent_data/.env
ExecStart=/opt/omnigent/.venv/bin/omnigent server --host 0.0.0.0 --port 8000 --no-open \\
  --database-uri sqlite:////opt/omnigent_data/chat.db --artifact-location /opt/omnigent_data/artifacts
Restart=on-failure
RestartSec=5

[Install]
WantedBy=multi-user.target
EOF
cat <<EOF >/etc/systemd/system/omnigent-host.service
[Unit]
Description=Omnigent Host
After=omnigent-server.service
Wants=omnigent-server.service

[Service]
Type=simple
User=root
WorkingDirectory=/root
Environment=OMNIGENT_LOG_TO_STDERR=1
Environment=OMNIGENT_DISABLE_TELEMETRY=1
Environment=DO_NOT_TRACK=1
Environment=IS_SANDBOX=1
ExecStart=/opt/omnigent/.venv/bin/omnigent host --server http://127.0.0.1:8000 --non-interactive --no-open
Restart=on-failure
RestartPreventExitStatus=78
RestartSec=10

[Install]
WantedBy=multi-user.target
EOF
systemctl enable -q --now omnigent-server
msg_ok "Created Services"

if [[ "${var_omnigent_runner:-yes}" == "yes" ]]; then
  NODE_VERSION="24" NODE_MODULE="@anthropic-ai/claude-code,@openai/codex" setup_nodejs

  msg_info "Connecting Omnigent Host"
  $STD curl -fsS --retry 30 --retry-all-errors --retry-delay 2 http://127.0.0.1:8000/health
  $STD omnigent login http://127.0.0.1:8000 <<EOF
admin
${ADMIN_PASS}
EOF
  systemctl enable -q --now omnigent-host
  msg_ok "Connected Omnigent Host"
fi

motd_ssh
customize
cleanup_lxc
