#!/usr/bin/env bash
_CS_DEFAULT_URL="https://raw.githubusercontent.com/community-scripts/DevScripts/main"
_cs_boot="${COMMUNITY_SCRIPTS_CORE_DIR:-$(dirname "${BASH_SOURCE[0]}")/../../core}/core/build.func"
source "$_cs_boot" 2>/dev/null || source <(curl -fsSL "${COMMUNITY_SCRIPTS_CORE_URL:-https://raw.githubusercontent.com/community-scripts/core/main}/core/build.func")
# Copyright (c) 2021-2026 community-scripts ORG
# Author: MickLesk (CanbiZ)
# License: MIT | https://github.com/community-scripts/DevScripts/raw/main/LICENSE
# Source: https://github.com/IgnisDa/ryot

APP="Ryot"
var_tags="${var_tags:-media;tracker;fitness}"
var_cpu="${var_cpu:-4}"
var_ram="${var_ram:-4096}"
var_disk="${var_disk:-10}"
var_os="${var_os:-debian}"
var_version="${var_version:-13}"
var_arm64="${var_arm64:-yes}"
var_unprivileged="${var_unprivileged:-1}"
var_testurl="${var_testurl:-https://github.com/community-scripts/DevScripts/issues/2406}"

header_info "$APP"
variables
color
catch_errors

function update_script() {
  header_info
  if [[ -f /etc/systemd/system/ryot-backend.service || -f /etc/systemd/system/ryot-frontend.service ]]; then
    msg_error "Ryot v10 requires a manual upgrade. Follow https://docs.ryot.io/self-hosting/upgrading.html#upgrade-from-v10-to-v11"
    exit 1
  fi
  if [[ ! -f /etc/systemd/system/ryot.service || ! -f /opt/ryot_data/.env ]]; then
    msg_error "No Ryot v11 installation found"
    exit 1
  fi

  check_container_storage
  check_container_resources
  check_for_gh_release "ryot" "IgnisDa/ryot" "" "" "v11." || {
    local status=$?
    [[ $status == 1 ]] && exit 0
    exit "$status"
  }

  local installer
  installer="$(_cs_fetch_text "install/ryot-install.sh")"
  source /dev/stdin update <<<"$installer"
  msg_ok "Ryot updated successfully!"
  exit
}

start
build_container
description

msg_ok "Completed Successfully!\n"
echo -e "${CREATING}${GN}${APP} setup has been successfully initialized!${CL}"
echo -e "${INFO}${YW}Access it using the following URL:${CL}"
echo -e "${GATEWAY}${BGN}http://${IP}:8000${CL}"
