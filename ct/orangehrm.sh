#!/usr/bin/env bash
_CS_DEFAULT_URL="https://raw.githubusercontent.com/community-scripts/DevScripts/main"
_cs_boot="${COMMUNITY_SCRIPTS_CORE_DIR:-$(dirname "${BASH_SOURCE[0]}")/../../core}/core/build.func"
source "$_cs_boot" 2>/dev/null || source <(curl -fsSL "${COMMUNITY_SCRIPTS_CORE_URL:-https://raw.githubusercontent.com/community-scripts/core/main}/core/build.func")

# Copyright (c) 2021-2026 community-scripts ORG
# Author: Community Contributor
# License: MIT | https://github.com/community-scripts/DevScripts/raw/main/LICENSE
# Source: https://github.com/orangehrm/orangehrm

APP="OrangeHRM"
var_tags="${var_tags:-hr;business;erp;php}"
var_cpu="${var_cpu:-2}"
var_ram="${var_ram:-2048}"
var_disk="${var_disk:-10}"
var_os="${var_os:-debian}"
var_version="${var_version:-13}"
var_arm64="${var_arm64:-yes}"
var_unprivileged="${var_unprivileged:-1}"

header_info "$APP"
variables
color
catch_errors

function update_script() {
  header_info
  check_container_storage
  check_container_resources

  if [[ ! -d /opt/orangehrm ]]; then
    msg_error "No ${APP} Installation Found!"
    exit
  fi

  if check_for_gh_release "orangehrm" "orangehrm/orangehrm"; then
    create_backup /opt/orangehrm/lib/confs/Conf.php

    CLEAN_INSTALL=1 fetch_and_deploy_gh_release "orangehrm" "orangehrm/orangehrm" "prebuild" "latest" "/opt/orangehrm-release" "orangehrm-*.zip"
    rm -rf /opt/orangehrm
    mv /opt/orangehrm-release/orangehrm-*/ /opt/orangehrm
    rm -rf /opt/orangehrm-release

    restore_backup
    chown -R www-data:www-data /opt/orangehrm
    msg_ok "Updated successfully!"
  fi
  exit
}

start
build_container
description

msg_ok "Completed Successfully!\n"
echo -e "${CREATING}${GN}${APP} setup has been successfully initialized!${CL}"
echo -e "${INFO}${YW}Open the web installer at the following URL and use the database details from /opt/orangehrm.env:${CL}"
echo -e "${GATEWAY}${BGN}http://${IP}/installer${CL}"
