#!/usr/bin/env bash
_CS_DEFAULT_URL="https://raw.githubusercontent.com/community-scripts/DevScripts/main"
_cs_boot="${COMMUNITY_SCRIPTS_CORE_DIR:-$(dirname "${BASH_SOURCE[0]}")/../../core}/core/build.func"
source "$_cs_boot" 2>/dev/null || source <(curl -fsSL "${COMMUNITY_SCRIPTS_CORE_URL:-https://raw.githubusercontent.com/community-scripts/core/main}/core/build.func")
# Copyright (c) 2021-2026 community-scripts ORG
# Author: Nico Wiedemann (EarMaster)
# License: MIT | https://github.com/community-scripts/DevScripts/raw/main/LICENSE
# Source: https://github.com/sbs20/scanservjs

APP="scanservjs"
var_tags="${var_tags:-scanner;ocr;document}"
var_cpu="${var_cpu:-1}"
var_ram="${var_ram:-1024}"
var_disk="${var_disk:-4}"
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

  if [[ ! -d /usr/lib/scanservjs ]]; then
    msg_error "No scanservjs Installation Found!"
    exit
  fi

  if check_for_gh_release "scanservjs" "sbs20/scanservjs"; then
    msg_info "Stopping scanservjs"
    systemctl stop scanservjs
    msg_ok "Stopped scanservjs"

    DPKG_FORCE_CONFOLD=1 fetch_and_deploy_gh_release "scanservjs" "sbs20/scanservjs" "binary"

    msg_info "Starting scanservjs"
    systemctl unmask -q scanservjs
    systemctl enable -q --now scanservjs
    msg_ok "Started scanservjs"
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
echo -e "${GATEWAY}${BGN}http://${IP}:8080${CL}"
