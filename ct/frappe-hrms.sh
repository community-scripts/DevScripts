#!/usr/bin/env bash
_CS_DEFAULT_URL="https://raw.githubusercontent.com/community-scripts/DevScripts/main"
_cs_boot="${COMMUNITY_SCRIPTS_CORE_DIR:-$(dirname "${BASH_SOURCE[0]}")/../../core}/core/build.func"
source "$_cs_boot" 2>/dev/null || source <(curl -fsSL "${COMMUNITY_SCRIPTS_CORE_URL:-https://raw.githubusercontent.com/community-scripts/core/main}/core/build.func")

# Copyright (c) 2021-2026 community-scripts ORG
# Author: Davor Ornik (davorornik)
# License: MIT | https://github.com/community-scripts/DevScripts/raw/main/LICENSE
# Source: https://github.com/frappe/hrms

APP="Frappe-HRMS"
var_tags="${var_tags:-hr;business;erp;frappe}"
var_cpu="${var_cpu:-4}"
var_ram="${var_ram:-8192}"
var_disk="${var_disk:-20}"
var_os="${var_os:-debian}"
var_version="${var_version:-13}"
var_arm64="${var_arm64:-yes}"
var_unprivileged="${var_unprivileged:-1}"
var_testurl="${var_testurl:-https://github.com/community-scripts/DevScripts/issues/2777}"

export var_hrms_site="${var_hrms_site:-}"

header_info "$APP"
variables
color
catch_errors

function update_script() {
  header_info
  check_container_storage
  check_container_resources

  if [[ ! -d /opt/frappe-bench ]]; then
    msg_error "No ${APP} Installation Found!"
    exit
  fi

  if check_for_gh_release "pdfkiln" "pdfkiln/pdfkiln"; then
    fetch_and_deploy_gh_release "pdfkiln" "pdfkiln/pdfkiln" "binary" "latest" "" "pdfkiln_*_$(arch_resolve).deb"
  fi

  if check_for_gh_release "hrms" "frappe/hrms" "" "" "v16."; then
    NODE_VERSION="24" NODE_MODULE="yarn" setup_nodejs

    msg_info "Stopping Frappe HRMS"
    $STD supervisorctl stop frappe-bench-web: frappe-bench-workers:
    msg_ok "Stopped Frappe HRMS"

    msg_info "Updating Frappe HRMS"
    $STD sudo -u frappe bash -c 'export PATH="$HOME/.local/bin:$PATH"; cd /opt/frappe-bench && bench update --reset'
    echo "${CHECK_UPDATE_RELEASE#v}" >~/.hrms
    msg_ok "Updated Frappe HRMS"

    msg_info "Starting Frappe HRMS"
    $STD supervisorctl start all
    msg_ok "Started Frappe HRMS"
    msg_ok "Updated successfully!"
  fi
  exit
}

start
build_container
description

msg_ok "Completed Successfully!\n"
echo -e "${CREATING}${GN}${APP} setup has been successfully initialized!${CL}"
echo -e "${INFO}${YW}Access it using the following URL:${CL}"
echo -e "${GATEWAY}${BGN}http://${IP}${CL}"
echo -e "${INFO}${YW}Login: Administrator / ADMIN_PASSWORD in /opt/frappe-bench/.env (inside the container)${CL}"
