#!/usr/bin/env bash

# Copyright (c) 2021-2026 community-scripts ORG
# Author: Jonas Bonno Mikkelsen (JonasBonno)
# License: MIT | https://github.com/community-scripts/DevScripts/raw/main/LICENSE
# Source: https://github.com/turnstonelabs/turnstone

source /dev/stdin <<<"$FUNCTIONS_FILE_PATH"
color
verb_ip6
catch_errors
setting_up_container
network_check
update_os

PG_VERSION="19" setup_postgresql

PG_DB_NAME="turnstone"
PG_DB_USER="turnstone"
setup_postgresql_db

PYTHON_VERSION="3.13" setup_uv

msg_info "Installing Turnstone"
mkdir -p /opt/turnstone/workspace /etc/turnstone

export UV_HTTP_TIMEOUT=300

installed=0
for attempt in $(seq 1 3); do
  if $STD uv tool install --python 3.13 "turnstone[all]"; then
    installed=1
    break
  fi

  if [[ $attempt -lt 3 ]]; then
    msg_warn "Turnstone installation attempt $attempt failed, retrying..."
    sleep 10
  fi
done

if (( ! installed )); then
  msg_error "Failed to install Turnstone"
  exit 1
fi

uv tool list | awk '$1 == "turnstone" {sub(/^v/, "", $2); print $2}' > ~/.turnstone
msg_ok "Installed Turnstone"

msg_info "Configuring Turnstone"
JWT_SECRET="$(openssl rand -hex 32)"

cat <<EOF >/etc/turnstone/config.toml
[auth]
jwt_secret = "$JWT_SECRET"

[database]
backend = "postgresql"
url = "postgresql+psycopg://turnstone:${PG_DB_PASS}@127.0.0.1:5432/turnstone"
EOF

chmod 600 /etc/turnstone/config.toml
msg_ok "Configured Turnstone"

msg_info "Creating Turnstone Console Service"
cat <<'EOF' >/etc/systemd/system/turnstone-console.service
[Unit]
Description=Turnstone Console
After=network-online.target postgresql.service
Wants=network-online.target
Requires=postgresql.service

[Service]
Type=simple
User=root
WorkingDirectory=/opt/turnstone/workspace
Environment=TURNSTONE_CONFIG=/etc/turnstone/config.toml
ExecStart=/root/.local/bin/turnstone-console --host 0.0.0.0 --port 8090
Restart=on-failure
RestartSec=5

[Install]
WantedBy=multi-user.target
EOF
msg_ok "Created Turnstone Console Service"

msg_info "Creating Turnstone Server Service"
cat <<EOF >/etc/systemd/system/turnstone-server.service
[Unit]
Description=Turnstone Server
After=network-online.target postgresql.service turnstone-console.service
Wants=network-online.target
Requires=postgresql.service turnstone-console.service

[Service]
Type=simple
User=root
WorkingDirectory=/opt/turnstone/workspace
Environment=TURNSTONE_CONFIG=/etc/turnstone/config.toml
Environment=TURNSTONE_NODE_ID=$(hostname -s)
Environment=TURNSTONE_ADVERTISE_URL=http://127.0.0.1:8080
Environment=TURNSTONE_CONSOLE_URL=http://127.0.0.1:8090
ExecStart=/root/.local/bin/turnstone-server --host 0.0.0.0 --port 8080
Restart=on-failure
RestartSec=5

[Install]
WantedBy=multi-user.target
EOF
msg_ok "Created Turnstone Server Service"

systemctl daemon-reload
systemctl enable -q --now turnstone-console
systemctl enable -q --now turnstone-server

motd_ssh
customize
cleanup_lxc
