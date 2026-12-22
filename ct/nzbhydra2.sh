#!/usr/bin/env bash
_CS_DEFAULT_URL="https://raw.githubusercontent.com/community-scripts/DevScripts/main"
_cs_boot="${COMMUNITY_SCRIPTS_CORE_DIR:-$(dirname "${BASH_SOURCE[0]}")/../../core}/core/build.func"
source "$_cs_boot" 2>/dev/null || source <(curl -fsSL "${COMMUNITY_SCRIPTS_CORE_URL:-https://raw.githubusercontent.com/community-scripts/core/main}/core/build.func")
# Copyright (c) 2021-2026 community-scripts ORG
# Author: MickLesk (CanbiZ)
# License: MIT | https://github.com/community-scripts/DevScripts/raw/main/LICENSE
# Source: https://github.com/theotherp/nzbhydra2

APP="NZBHydra2"
var_tags="${var_tags:-arr;usenet;indexer}"
var_cpu="${var_cpu:-1}"
var_ram="${var_ram:-1024}"
var_disk="${var_disk:-4}"
var_os="${var_os:-debian}"
var_version="${var_version:-13}"
var_arm64="${var_arm64:-yes}"
var_unprivileged="${var_unprivileged:-1}"
var_testurl="${var_testurl:-https://github.com/community-scripts/DevScripts/issues/2827}"

header_info "$APP"
variables
color
catch_errors

function update_script() {
  header_info
  check_container_storage
  check_container_resources

  if [[ ! -d /opt/nzbhydra2 ]]; then
    msg_error "No ${APP} Installation Found!"
    exit
  fi

  if check_for_gh_release "nzbhydra2" "theotherp/nzbhydra2"; then
    msg_info "Stopping NZBHydra2"
    systemctl stop nzbhydra2
    msg_ok "Stopped NZBHydra2"

    CLEAN_INSTALL=1 fetch_and_deploy_gh_release "nzbhydra2" "theotherp/nzbhydra2" "prebuild" "latest" "/opt/nzbhydra2" "nzbhydra2-*-$(arch_resolve)-linux.zip"
    chmod -R go-w /opt/nzbhydra2

    msg_info "Starting NZBHydra2"
    systemctl start nzbhydra2
    msg_ok "Started NZBHydra2"
    msg_ok "Updated successfully!"
  fi
  exit
}

start
build_container
description

msg_ok "Completed Successfully!\n"
echo -e "${CREATING}${GN}${APP} setup has been successfully initialized!${CL}"
echo -e "${INFO}${YW} Access it using the following URL:${CL}"
echo -e "${TAB}${GATEWAY}${BGN}http://${IP}:5076${CL}"
