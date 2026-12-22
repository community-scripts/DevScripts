#!/usr/bin/env bash
_CS_DEFAULT_URL="https://raw.githubusercontent.com/community-scripts/DevScripts/main"
_cs_boot="${COMMUNITY_SCRIPTS_CORE_DIR:-$(dirname "${BASH_SOURCE[0]}")/../../core}/core/build.func"
source "$_cs_boot" 2>/dev/null || source <(curl -fsSL "${COMMUNITY_SCRIPTS_CORE_URL:-https://raw.githubusercontent.com/community-scripts/core/main}/core/build.func")
# Copyright (c) 2021-2026 community-scripts ORG
# Author: MickLesk (CanbiZ)
# License: MIT | https://github.com/community-scripts/DevScripts/raw/main/LICENSE
# Source: https://github.com/frappe/crm

APP="Frappe-CRM"
var_tags="${var_tags:-crm;business;frappe}"
var_cpu="${var_cpu:-2}"
var_ram="${var_ram:-6144}"
var_disk="${var_disk:-15}"
var_os="${var_os:-debian}"
var_version="${var_version:-13}"
#var_arm64="${var_arm64:-no}" # unset = ask the user; set yes/no only when verified
var_unprivileged="${var_unprivileged:-1}"
var_testurl="${var_testurl:-https://github.com/community-scripts/DevScripts/issues/2831}"

export var_crm_site="${var_crm_site:-}"

header_info "$APP"
variables
color
catch_errors

function update_script() {
  header_info
  check_container_storage
  check_container_resources

  if [[ ! -d /opt/frappe-bench/apps/crm ]]; then
    msg_error "No ${APP} Installation Found!"
    exit
  fi

  if check_for_gh_release "pdfkiln" "pdfkiln/pdfkiln"; then
    fetch_and_deploy_gh_release "pdfkiln" "pdfkiln/pdfkiln" "binary" "latest" "" "pdfkiln_*_$(arch_resolve).deb"
  fi

  if check_for_gh_release "frappe-crm" "frappe/crm" "" "" "v16."; then
    NODE_VERSION="24" NODE_MODULE="yarn" setup_nodejs

    msg_info "Stopping Frappe CRM"
    $STD supervisorctl stop frappe-bench-web: frappe-bench-workers:
    msg_ok "Stopped Frappe CRM"

    msg_info "Updating Frappe CRM to ${CHECK_UPDATE_RELEASE}"
    $STD sudo -u frappe bash -c "cd /opt/frappe-bench/apps/crm && git fetch --depth 1 upstream tag ${CHECK_UPDATE_RELEASE} && git checkout -f ${CHECK_UPDATE_RELEASE}"
    $STD sudo -u frappe bash -c 'export PATH="$HOME/.local/bin:$PATH"; cd /opt/frappe-bench && bench update --reset --apps frappe'
    rm -rf /home/frappe/.cache/uv /home/frappe/.cache/yarn
    echo "${CHECK_UPDATE_RELEASE#v}" >~/.frappe-crm
    msg_ok "Updated Frappe CRM to ${CHECK_UPDATE_RELEASE}"

    msg_info "Starting Frappe CRM"
    $STD supervisorctl start all
    msg_ok "Started Frappe CRM"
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
echo -e "${GATEWAY}${BGN}http://${IP}/crm${CL}"
echo -e "${INFO}${YW}Login: Administrator / ADMIN_PASSWORD in /opt/frappe-bench/.env (inside the container)${CL}"
