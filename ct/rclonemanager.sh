#!/usr/bin/env bash
_CS_DEFAULT_URL="https://raw.githubusercontent.com/community-scripts/DevScripts/main"
_cs_boot="${COMMUNITY_SCRIPTS_CORE_DIR:-$(dirname "${BASH_SOURCE[0]}")/../../core}/core/build.func"
source "$_cs_boot" 2>/dev/null || source <(curl -fsSL "${COMMUNITY_SCRIPTS_CORE_URL:-https://raw.githubusercontent.com/community-scripts/core/main}/core/build.func")
# Copyright (c) 2021-2026 community-scripts ORG
# Author: Jorge-Crespo-Celdran
# License: MIT | https://github.com/community-scripts/DevScripts/raw/main/LICENSE
# Source: https://github.com/Zarestia-Dev/rclone-manager

APP="RClone Manager"
var_tags="${var_tags:-files;sync;backup}"
var_cpu="${var_cpu:-2}"
var_ram="${var_ram:-1024}"
var_disk="${var_disk:-6}"
var_os="${var_os:-debian}"
var_version="${var_version:-13}"
var_unprivileged="${var_unprivileged:-1}"

header_info "$APP"
variables
color
catch_errors

function update_script() {
  header_info
  check_container_storage
  check_container_resources

  if [[ ! -f /etc/systemd/system/rclone-manager-server.service ]]; then
    msg_error "No RClone Manager installation found!"
    exit 1
  fi

  local rc restart=0
  if [[ ! -x /opt/rclone-manager/rclone-manager-server ]] || check_for_gh_release "rclone-manager" "Zarestia-Dev/rclone-manager" "" "" "server-v"; then
    FORCE_UPDATE=1 CLEAN_INSTALL=1 fetch_and_deploy_gh_release "rclone-manager" "Zarestia-Dev/rclone-manager" "prebuild" "latest" "/opt/rclone-manager" "rclone-manager-server-*-linux-$(arch_resolve "x64" "arm64").zip" "server-v" || exit 1
    restart=1
  else
    rc=$?
    ((rc == 1)) || exit "$rc"
  fi
  if [[ ! -x /opt/rclone-engine/rclone ]] || check_for_gh_release "rclone-engine" "rclone/rclone"; then
    FORCE_UPDATE=1 CLEAN_INSTALL=1 fetch_and_deploy_gh_release "rclone-engine" "rclone/rclone" "prebuild" "latest" "/opt/rclone-engine" "rclone-*-linux-$(arch_resolve "amd64" "arm64").zip" || exit 1
    restart=1
  else
    rc=$?
    ((rc == 1)) || exit "$rc"
  fi
  if ((restart)); then
    [[ -x /opt/rclone-manager/rclone-manager-server && -x /opt/rclone-engine/rclone ]] || { msg_error "Deployment did not install the expected executables"; exit 1; }
    safe_service_restart rclone-manager-server || exit 1
  fi
  exit 0
}

start
build_container
description

msg_ok "Completed Successfully!\n"
echo -e "${CREATING}${GN}${APP} setup has been successfully initialized!${CL}"
echo -e "${INFO}${YW}Access it using the following URL:${CL}"
echo -e "${GATEWAY}${BGN}https://${IP}:8080${CL}"
echo -e "${INFO}${YW}Initial login: /etc/default/rclone-manager (inside the container)${CL}"
