#!/usr/bin/env bash

# Copyright (c) 2021-2026 community-scripts ORG
# Author: MickLesk (CanbiZ)
# License: MIT | https://github.com/community-scripts/DevScripts/raw/main/LICENSE
# Source: https://github.com/ClaperCo/Claper

source /dev/stdin <<<"$FUNCTIONS_FILE_PATH"
color
verb_ip6
catch_errors
setting_up_container
network_check
update_os

msg_info "Installing Dependencies"
$STD apt install -y \
  build-essential \
  elixir \
  erlang-dev \
  erlang-inets \
  erlang-os-mon \
  erlang-runtime-tools \
  erlang-syntax-tools \
  erlang-xmerl \
  git \
  ghostscript \
  imagemagick \
  fonts-dejavu \
  fonts-freefont-ttf \
  fonts-liberation \
  fontconfig
$STD apt install -y --no-install-recommends libreoffice-impress
msg_ok "Installed Dependencies"

PG_VERSION="17" setup_postgresql
PG_DB_NAME="claper" PG_DB_USER="claper" PG_DB_CREDS_FILE="/dev/null" setup_postgresql_db
NODE_VERSION="22" setup_nodejs
fetch_and_deploy_gh_release "claper" "ClaperCo/Claper" "tarball"

msg_info "Building Claper"
cd /opt/claper
export MIX_ENV=prod PRESENTATION_STORAGE_DIR=/opt/claper_data
$STD mix local.hex --force
$STD mix local.rebar --force
$STD mix deps.get --only prod
$STD mix deps.compile
$STD mix compile
$STD mix assets.deploy
$STD mix release --overwrite
rm -rf assets/node_modules ~/.npm
msg_ok "Built Claper"

msg_info "Configuring Claper"
ADMIN_PASS=$(random_password)
mkdir -p /opt/claper_data/uploads
cat <<EOF >/opt/claper_data/.env
LANG=C.UTF-8
MIX_ENV=prod
BASE_URL=http://${LOCAL_IP}:4000
PORT=4000
DATABASE_URL=postgres://claper:${PG_DB_PASS}@localhost:5432/claper
SECRET_KEY_BASE=$(random_password 64)
PRESENTATION_STORAGE=local
MAIL_TRANSPORT=local
MAIL_FROM=noreply@claper.local
MAIL_FROM_NAME=Claper
ENABLE_ACCOUNT_CREATION=true
EMAIL_CONFIRMATION=false
CLAPER_ADMIN_EMAIL=admin@claper.co
CLAPER_ADMIN_PASSWORD=${ADMIN_PASS}
EOF
chmod 600 /opt/claper_data/.env
(
  set -a
  source /opt/claper_data/.env
  $STD /opt/claper/_build/prod/rel/claper/bin/claper eval "Claper.Release.migrate(); Claper.Release.seeds(); Ecto.Migrator.with_repo(Claper.Repo, fn repo -> repo.get_by!(Claper.Accounts.User, email: \"admin@claper.co\") |> Claper.Accounts.User.admin_changeset(%{password: \"${ADMIN_PASS}\"}) |> repo.update!() end)"
)
msg_ok "Configured Claper"

msg_info "Creating Service"
cat <<EOF >/etc/systemd/system/claper.service
[Unit]
Description=Claper
After=network.target postgresql.service
Requires=postgresql.service

[Service]
Type=exec
EnvironmentFile=/opt/claper_data/.env
WorkingDirectory=/opt/claper
ExecStartPre=/opt/claper/_build/prod/rel/claper/bin/claper eval "Claper.Release.migrate(); Claper.Release.seeds()"
ExecStart=/opt/claper/_build/prod/rel/claper/bin/claper start
ExecStop=/opt/claper/_build/prod/rel/claper/bin/claper stop
Restart=on-failure
RestartSec=5

[Install]
WantedBy=multi-user.target
EOF
systemctl enable -q --now claper
msg_ok "Created Service"

motd_ssh
customize
cleanup_lxc
