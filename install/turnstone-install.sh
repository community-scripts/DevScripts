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
PG_DB_NAME="turnstone" PG_DB_USER="turnstone" setup_postgresql_db

PYTHON_VERSION="3.13" setup_uv

msg_info "Installing Turnstone"
mkdir -p /opt/turnstone/workspace /etc/turnstone
$STD uv tool install --python 3.13 turnstone
uv tool list | awk '$1 == "turnstone" {sub(/^v/, "", $2); print $2}' > ~/.turnstone
msg_ok "Installed Turnstone"

msg_info "Configuring Turnstone"
JWT_SECRET="$(openssl rand -hex 32)"
cat <<EOF2 >/etc/turnstone/config.toml
[auth]
jwt_secret = "$JWT_SECRET"

[database]
backend = "postgresql"
url = "postgresql+psycopg://turnstone:${PG_DB_PASS}@127.0.0.1:5432/turnstone"
EOF2
chmod 600 /etc/turnstone/config.toml
msg_ok "Configured Turnstone"

msg_info "Creating Turnstone Console Service"
cat <<'EOF2' >/etc/systemd/system/turnstone-console.service
[Unit]
Description=Turnstone Console
After=network-online.target postgresql.service
Wants=network-online.target
Requires=postgresql.service

[Service]
Type=simple
WorkingDirectory=/opt/turnstone/workspace
Environment=TURNSTONE_CONFIG=/etc/turnstone/config.toml
ExecStart=/root/.local/bin/turnstone-console --host 0.0.0.0 --port 8090
Restart=on-failure
RestartSec=5

[Install]
WantedBy=multi-user.target
EOF2
systemctl enable -q --now turnstone-console
msg_ok "Created Turnstone Console Service"

msg_info "Creating Turnstone Server Service"
cat <<EOF2 >/etc/systemd/system/turnstone-server.service
[Unit]
Description=Turnstone Server
After=network-online.target postgresql.service turnstone-console.service
Wants=network-online.target
Requires=postgresql.service turnstone-console.service

[Service]
Type=simple
WorkingDirectory=/opt/turnstone/workspace
Environment=TURNSTONE_CONFIG=/etc/turnstone/config.toml
Environment=TURNSTONE_NODE_ID=$(hostname)
Environment=TURNSTONE_ADVERTISE_URL=http://$(hostname):8080
Environment=TURNSTONE_CONSOLE_URL=http://$(hostname):8090
ExecStart=/root/.local/bin/turnstone-server --host 0.0.0.0 --port 8080
Restart=on-failure
RestartSec=5

[Install]
WantedBy=multi-user.target
EOF2
systemctl enable -q --now turnstone-server
msg_ok "Created Turnstone Server Service"

motd_ssh
customize
cleanup_lxc
