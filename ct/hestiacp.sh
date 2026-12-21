#!/usr/bin/env bash
_CS_DEFAULT_URL="https://raw.githubusercontent.com/community-scripts/DevScripts/main"
_cs_boot="${COMMUNITY_SCRIPTS_CORE_DIR:-$(dirname "${BASH_SOURCE[0]}")/../../core}/core/build.func"
source "$_cs_boot" 2>/dev/null || source <(curl -fsSL "${COMMUNITY_SCRIPTS_CORE_URL:-https://raw.githubusercontent.com/community-scripts/core/main}/core/build.func")
# Copyright (c) 2021-2026 community-scripts ORG
# Author: ptrinh
# License: MIT | https://github.com/community-scripts/DevScripts/raw/main/LICENSE
# Source: https://hestiacp.com/

APP="HestiaCP"
var_tags="${var_tags:-hosting;webserver;php}"
var_cpu="${var_cpu:-2}"
var_ram="${var_ram:-2048}"
var_disk="${var_disk:-20}"
var_os="${var_os:-debian}"
var_version="${var_version:-13}"
#var_arm64="${var_arm64:-no}" # unset = ask the user; set yes/no only when verified
var_unprivileged="${var_unprivileged:-1}"

export var_hestia_hostname="${var_hestia_hostname:-}"
export var_admin_user="${var_admin_user:-}"
export var_admin_email="${var_admin_email:-}"
export var_admin_pass="${var_admin_pass:-}"

header_info "$APP"
variables
color
catch_errors

function update_script() {
  header_info
  check_container_storage
  check_container_resources

  if [[ ! -d /usr/local/hestia ]]; then
    msg_error "No ${APP} Installation Found!"
    exit
  fi

  $STD apt update
  if ! apt list --upgradable 2>/dev/null | grep -q '/'; then
    msg_ok "No update required. HestiaCP is already up to date"
    exit
  fi

  msg_info "Updating HestiaCP"
  $STD apt -y upgrade
  msg_ok "Updated HestiaCP"
  msg_ok "Updated successfully!"
  exit
}

start
build_container
description

msg_ok "Completed Successfully!\n"
echo -e "${CREATING}${GN}${APP} setup has been successfully initialized!${CL}"
echo -e "${INFO}${YW}Access it using the following URL:${CL}"
echo -e "${GATEWAY}${BGN}https://${IP}:8083${CL}"
echo -e "${INFO}${YW}Admin credentials: ~/hestiacp.creds (inside the container)${CL}"
