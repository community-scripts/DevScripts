#!/usr/bin/env bash

# community-scripts ORG | CrowdSec Web UI Addon Installer
# Copyright (c) 2021-2026 community-scripts ORG
# Author: jwklijnsma (Jan Wiebe Klijnsma)
# License: MIT | https://github.com/community-scripts/DevScripts/raw/main/LICENSE
# Source: https://github.com/TheDuffman85/crowdsec-web-ui

if command -v curl >/dev/null 2>&1; then
  source <(curl -fsSL ${COMMUNITY_SCRIPTS_CORE_URL:-https://raw.githubusercontent.com/community-scripts/core/main}/core/core.func)
  load_functions
elif command -v wget >/dev/null 2>&1; then
  source <(wget -qO- ${COMMUNITY_SCRIPTS_CORE_URL:-https://raw.githubusercontent.com/community-scripts/core/main}/core/core.func)
  load_functions
fi
source <(curl -fsSL ${COMMUNITY_SCRIPTS_CORE_URL:-https://raw.githubusercontent.com/community-scripts/core/main}/lib/tools.func)

color
catch_errors

APP="CrowdSec Web UI"
APP_TYPE="tools"
APP_DIR="/opt/crowdsec-web-ui"
DATA_DIR="/opt/crowdsec-web-ui_data"
ENV_FILE="/opt/crowdsec-web-ui.env"
SERVICE="crowdsec-web-ui"
MACHINE="crowdsec-web-ui"
REPO="TheDuffman85/crowdsec-web-ui"
DEFAULT_PORT=3000

header_info "$APP"

if ! command -v cscli >/dev/null || ! systemctl is-active --quiet crowdsec; then
  msg_error "CrowdSec is not installed or not running. Install CrowdSec first, then run this addon inside the same LXC or VM."
  exit 1
fi

if ! grep -q -Ei 'debian|ubuntu' /etc/os-release; then
  msg_error "Unsupported OS. This addon supports only Debian or Ubuntu."
  exit 1
fi

MEM_MB=$(awk '/MemTotal/ {printf "%.0f", $2/1024}' /proc/meminfo)
if ((MEM_MB < 2048)); then
  msg_error "Insufficient memory: ${MEM_MB} MB detected. At least 2048 MB RAM is required to build CrowdSec Web UI."
  exit 1
fi

IP=$(hostname -I | awk '{print $1}')
LAPI_PORT=$(awk '/^ *listen_uri:/ {print $2}' /etc/crowdsec/config.yaml 2>/dev/null | tr -d '"' | awk -F: '{print $NF}')
LAPI_PORT="${LAPI_PORT:-8080}"

function is_installed() {
  [[ -d "$APP_DIR" ]] && systemctl is-active --quiet "$SERVICE"
}

function build_crowdsec_web_ui() {
  cd "$APP_DIR" || exit 1
  $STD pnpm install --frozen-lockfile
  $STD pnpm run geocoder:data
  $STD pnpm run build
  $STD pnpm prune --prod
}

function install_ui() {
  read -r -p "Port for ${APP} [${DEFAULT_PORT}]: " PORT
  PORT="${PORT//[[:space:]]/}"
  PORT="${PORT:-$DEFAULT_PORT}"
  if ! [[ "$PORT" =~ ^[0-9]+$ ]] || ((PORT < 1 || PORT > 65535)); then
    msg_error "Invalid port: ${PORT}"
    exit 1
  fi

  msg_info "Installing dependencies"
  $STD apt-get install -y build-essential python3 make g++ openssl
  msg_ok "Installed dependencies"

  NODE_VERSION="24" NODE_MODULE="pnpm@^12" setup_nodejs
  fetch_and_deploy_gh_release "crowdsec-web-ui" "$REPO" "tarball"

  msg_info "Building ${APP}"
  build_crowdsec_web_ui
  msg_ok "Built ${APP}"

  msg_info "Registering ${APP} at the CrowdSec LAPI"
  CS_PASSWORD=$(openssl rand -hex 24)
  cscli machines delete "$MACHINE" &>/dev/null || true
  $STD cscli machines add "$MACHINE" --password "$CS_PASSWORD" -f /dev/null
  msg_ok "Registered machine ${MACHINE}"

  msg_info "Configuring ${APP}"
  mkdir -p "$DATA_DIR"
  cat <<EOF >"$ENV_FILE"
NODE_ENV=production
CONFIG_SERVER_PORT=${PORT}
CONFIG_STORAGE_DATA_DIR=${DATA_DIR}
CONFIG_INSTANCE_LAPI_URL=http://127.0.0.1:${LAPI_PORT}
CONFIG_INSTANCE_LAPI_AUTH_USERNAME=${MACHINE}
CONFIG_INSTANCE_LAPI_AUTH_PASSWORD=${CS_PASSWORD}
EOF
  chmod 600 "$ENV_FILE"

  cat <<EOF >/etc/systemd/system/${SERVICE}.service
[Unit]
Description=${APP}
After=network.target crowdsec.service
Wants=crowdsec.service

[Service]
Type=simple
User=root
WorkingDirectory=${APP_DIR}
EnvironmentFile=${ENV_FILE}
ExecStart=/usr/bin/node ${APP_DIR}/dist/server/index.js
Restart=always
RestartSec=5

[Install]
WantedBy=multi-user.target
EOF

  systemctl enable -q --now "$SERVICE"
  msg_ok "${APP} installed at http://${IP}:${PORT}"
}

function uninstall_ui() {
  msg_info "Stopping ${APP}"
  systemctl disable -q --now "$SERVICE"
  rm -f "/etc/systemd/system/${SERVICE}.service"
  systemctl daemon-reload

  msg_info "Removing files"
  cscli machines delete "$MACHINE" &>/dev/null || true
  rm -rf "$APP_DIR" "$DATA_DIR" "$ENV_FILE"
  msg_ok "${APP} uninstalled"
}

function update_ui() {
  if check_for_gh_release "crowdsec-web-ui" "$REPO"; then
    msg_info "Stopping ${APP}"
    systemctl stop "$SERVICE"
    msg_ok "Stopped ${APP}"

    NODE_VERSION="24" NODE_MODULE="pnpm@^12" setup_nodejs
    CLEAN_INSTALL=1 fetch_and_deploy_gh_release "crowdsec-web-ui" "$REPO" "tarball"

    msg_info "Building ${APP}"
    build_crowdsec_web_ui
    msg_ok "Built ${APP}"

    systemctl start "$SERVICE"
    msg_ok "${APP} updated"
  else
    msg_ok "${APP} is already up-to-date"
  fi
}

if is_installed; then
  read -r -p "Update (1), Uninstall (2), Cancel (3) [1/2/3]: " action
  action="${action//[[:space:]]/}"
  case "$action" in
  1) update_ui ;;
  2) uninstall_ui ;;
  3) msg_info "Cancelled" ;;
  *) msg_error "Invalid input" ;;
  esac
else
  read -r -p "Install ${APP}? (y/n): " answer
  answer="${answer//[[:space:]]/}"
  [[ "${answer,,}" =~ ^(y|yes)$ ]] && install_ui || msg_info "Installation skipped"
fi
