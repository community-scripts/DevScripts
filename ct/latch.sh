#!/usr/bin/env bash
_CS_DEFAULT_URL="https://raw.githubusercontent.com/community-scripts/DevScripts/main"
_cs_boot="${COMMUNITY_SCRIPTS_CORE_DIR:-$(dirname "${BASH_SOURCE[0]}")/../../core}/core/build.func"
source "$_cs_boot" 2>/dev/null || source <(curl -fsSL "${COMMUNITY_SCRIPTS_CORE_URL:-https://raw.githubusercontent.com/community-scripts/core/main}/core/build.func")
# Copyright (c) 2021-2026 community-scripts ORG
# Author: FusionBitSoft
# License: MIT | https://github.com/community-scripts/DevScripts/raw/main/LICENSE
# Source: https://github.com/FusionBitSoft/latch

APP="Latch"
var_tags="${var_tags:-ai;memory;proxy}"
var_cpu="${var_cpu:-1}"
var_ram="${var_ram:-512}"
var_disk="${var_disk:-2}"
var_os="${var_os:-debian}"
var_version="${var_version:-12}"
var_unprivileged="${var_unprivileged:-1}"

header_info "$APP"
variables
color
catch_errors

function update_script() {
  header_info
  check_container_storage
  check_container_resources
  if [[ ! -f /opt/latch/latch-server ]]; then
    msg_error "No ${APP} installation found!"
    exit
  fi

  RELEASE=$(curl -fsSL https://api.github.com/repos/FusionBitSoft/latch/releases/latest | grep '"tag_name":' | sed -E 's/.*"([^"]+)".*/\1/' | sed 's/^v//')
  if [[ -z "${RELEASE}" ]]; then
    msg_error "Could not determine latest ${APP} release from GitHub."
    exit
  fi

  if [[ ! -f /opt/latch_version.txt ]] || [[ "${RELEASE}" != "$(cat /opt/latch_version.txt)" ]]; then
    msg_info "Stopping ${APP}"
    systemctl stop latch
    msg_ok "Stopped ${APP}"

    msg_info "Updating ${APP} to v${RELEASE}"
    ARCH="$(dpkg --print-architecture)"
    TMP_BIN="$(mktemp /opt/latch/latch-server.new.XXXXXX)"
    curl -fsSL "https://github.com/FusionBitSoft/latch/releases/download/v${RELEASE}/fusionbit-linux-${ARCH}" -o "${TMP_BIN}"
    chmod +x "${TMP_BIN}"
    mv -f "${TMP_BIN}" /opt/latch/latch-server
    echo "${RELEASE}" >/opt/latch_version.txt
    msg_ok "Updated ${APP} to v${RELEASE}"

    msg_info "Starting ${APP}"
    systemctl start latch
    msg_ok "Started ${APP}"
    msg_ok "Updated Successfully"
  else
    msg_ok "No update required. ${APP} is already at v${RELEASE}"
  fi
  exit
}

start
build_container
description

msg_ok "Completed Successfully!\n"
echo -e "${CREATING}${GN}${APP} setup has been successfully initialized!${CL}"
echo -e "${INFO}${YW} Access it using the following URL:${CL}"
echo -e "${TAB}${GATEWAY}${BGN}http://${IP}:8105${CL}"
