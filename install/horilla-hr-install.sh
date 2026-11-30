#!/usr/bin/env bash

# Copyright (c) 2021-2026 community-scripts ORG
# Author: Community Contributor
# License: MIT | https://github.com/community-scripts/DevScripts/raw/main/LICENSE
# Source: https://github.com/horilla-opensource/horilla

source /dev/stdin <<<"$FUNCTIONS_FILE_PATH"
color
verb_ip6
catch_errors
setting_up_container
network_check
update_os

msg_info "Installing Dependencies"
$STD apt install -y \
  gettext \
  libcairo2
msg_ok "Installed Dependencies"

PG_VERSION="17" setup_postgresql
PG_DB_NAME="horilla" PG_DB_USER="horilla" PG_DB_CREDS_FILE="/dev/null" setup_postgresql_db
PYTHON_VERSION="3.13" setup_uv

fetch_and_deploy_gh_release "horilla" "horilla-opensource/horilla" "tarball"

msg_info "Installing Horilla HR"
$STD uv venv --python 3.13 /opt/horilla/.venv
$STD uv pip install --python /opt/horilla/.venv/bin/python -r /opt/horilla/requirements.txt
msg_ok "Installed Horilla HR"

msg_info "Configuring Horilla HR"
cat <<EOF >/opt/horilla/.env
DJANGO_SETTINGS_MODULE=horilla.settings
SECRET_KEY=$(random_password 50)
DEBUG=False
ALLOWED_HOSTS=localhost,127.0.0.1,${LOCAL_IP}
CSRF_TRUSTED_ORIGINS=http://${LOCAL_IP}:8000
SECURE_SSL_REDIRECT=False
TIME_ZONE=UTC
DATABASE_URL=postgres://${PG_DB_USER}:${PG_DB_PASS}@localhost:5432/${PG_DB_NAME}
DB_INIT_PASSWORD=$(random_password)
EOF
chmod 600 /opt/horilla/.env
cd /opt/horilla
set -a && source /opt/horilla/.env && set +a
$STD /opt/horilla/.venv/bin/python manage.py compilemessages
$STD /opt/horilla/.venv/bin/python manage.py collectstatic --noinput
$STD /opt/horilla/.venv/bin/python manage.py migrate --noinput
msg_ok "Configured Horilla HR"

msg_info "Creating Services"
cat <<EOF >/etc/systemd/system/horilla.service
[Unit]
Description=Horilla HR
After=network.target postgresql.service
Wants=postgresql.service

[Service]
Type=simple
WorkingDirectory=/opt/horilla
EnvironmentFile=/opt/horilla/.env
ExecStart=/opt/horilla/.venv/bin/gunicorn horilla.wsgi:application --bind 0.0.0.0:8000
Restart=on-failure
RestartSec=5

[Install]
WantedBy=multi-user.target
EOF
cat <<EOF >/etc/systemd/system/horilla-scheduler.service
[Unit]
Description=Horilla HR Scheduler
After=network.target horilla.service
Wants=horilla.service

[Service]
Type=simple
WorkingDirectory=/opt/horilla
EnvironmentFile=/opt/horilla/.env
ExecStart=/opt/horilla/.venv/bin/python manage.py run_scheduler
Restart=on-failure
RestartSec=5

[Install]
WantedBy=multi-user.target
EOF
systemctl enable -q --now horilla horilla-scheduler
msg_ok "Created Services"

motd_ssh
customize
cleanup_lxc
