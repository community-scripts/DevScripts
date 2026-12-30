#!/usr/bin/env bash
_CS_DEFAULT_URL="https://raw.githubusercontent.com/community-scripts/DevScripts/main"
_cs_boot="${COMMUNITY_SCRIPTS_CORE_DIR:-$(dirname "${BASH_SOURCE[0]}")/../../core}/core/build.func"
source "$_cs_boot" 2>/dev/null || source <(curl -fsSL "${COMMUNITY_SCRIPTS_CORE_URL:-https://raw.githubusercontent.com/community-scripts/core/main}/core/build.func")
# Copyright (c) 2021-2026 community-scripts ORG
# Author: Luuk Domhof (ExpLuuk)
# License: MIT | https://github.com/community-scripts/DevScripts/raw/main/LICENSE
# Source: https://github.com/clockworklabs/SpacetimeDB

APP="Spacetime"
var_tags="${var_tags:-database;realtime;wasm}"
var_cpu="${var_cpu:-2}"
var_ram="${var_ram:-2048}"
var_disk="${var_disk:-8}"
var_os="${var_os:-debian}"
var_version="${var_version:-13}"
#var_arm64="${var_arm64:-no}" # unset = ask the user; set yes/no only when verified
var_unprivileged="${var_unprivileged:-1}"

header_info "$APP"
variables
color
catch_errors

function update_script() {
  header_info
  check_container_storage
  check_container_resources

  if [[ ! -d /opt/spacetime ]]; then
    msg_error "No Spacetime Installation Found!"
    exit
  fi

  if check_for_gh_release "spacetime" "clockworklabs/SpacetimeDB"; then
    msg_info "Stopping Spacetime"
    systemctl stop spacetime
    msg_ok "Stopped Spacetime"

    CLEAN_INSTALL=1 fetch_and_deploy_gh_release "spacetime" "clockworklabs/SpacetimeDB" "prebuild" "latest" "/opt/spacetime" "spacetime-$(arch_resolve "x86_64" "aarch64")-unknown-linux-gnu.tar.gz"

    msg_info "Starting Spacetime"
    systemctl start spacetime
    msg_ok "Started Spacetime"
    msg_ok "Updated successfully!"
  fi
  exit
}

start
build_container
description

msg_ok "Completed Successfully!\n"
echo -e "${CREATING}${GN}Spacetime setup has been successfully initialized!${CL}"
echo -e "${INFO}${YW}Check the health endpoint using the following URL:${CL}"
echo -e "${GATEWAY}${BGN}http://${IP}:3000/v1/health${CL}"
echo -e "${INFO}${YW}Connect CLI and SDK clients to http://${IP}:3000${CL}"
