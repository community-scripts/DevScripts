#!/usr/bin/env bash
_CS_DEFAULT_URL="https://raw.githubusercontent.com/community-scripts/DevScripts/main"
_cs_boot="${COMMUNITY_SCRIPTS_CORE_DIR:-$(dirname "${BASH_SOURCE[0]}")/../../core}/core/build.func"
source "$_cs_boot" 2>/dev/null || source <(curl -fsSL "${COMMUNITY_SCRIPTS_CORE_URL:-https://raw.githubusercontent.com/community-scripts/core/main}/core/build.func")
# Copyright (c) 2021-2026 community-scripts ORG
# Author: MickLesk (CanbiZ)
# License: MIT | https://github.com/community-scripts/DevScripts/raw/main/LICENSE
# Source: https://github.com/ClaperCo/Claper

APP="Claper"
var_tags="${var_tags:-presentation;education}"
var_cpu="${var_cpu:-2}"
var_ram="${var_ram:-2048}"
var_disk="${var_disk:-6}"
var_os="${var_os:-debian}"
var_version="${var_version:-13}"
#var_arm64="${var_arm64:-no}" # unset = ask the user; set yes/no only when verified
var_unprivileged="${var_unprivileged:-1}"
var_testurl="${var_testurl:-https://github.com/community-scripts/DevScripts/issues/2779}"

header_info "$APP"
variables
color
catch_errors

function update_script() {
  header_info
  check_container_storage
  check_container_resources

  if [[ ! -d /opt/claper ]]; then
    msg_error "No ${APP} Installation Found!"
    exit
  fi

  if check_for_gh_release "claper" "ClaperCo/Claper"; then
    msg_info "Stopping Claper"
    systemctl stop claper
    msg_ok "Stopped Claper"

    NODE_VERSION="22" setup_nodejs
    CLEAN_INSTALL=1 fetch_and_deploy_gh_release "claper" "ClaperCo/Claper" "tarball"

    msg_info "Building Claper"
    cd /opt/claper
    export MIX_ENV=prod PRESENTATION_STORAGE_DIR=/opt/claper_data
    $STD mix local.hex --force
    $STD mix local.rebar --force
    $STD mix deps.get --only prod
    $STD mix deps.compile
    $STD mix compile
    $STD mix assets.deploy
    $STD mix release --overwrite
    rm -rf assets/node_modules ~/.npm
    msg_ok "Built Claper"

    msg_info "Starting Claper"
    systemctl start claper
    msg_ok "Started Claper"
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
echo -e "${GATEWAY}${BGN}http://${IP}:4000${CL}"
echo -e "${INFO}${YW}Admin credentials are stored in /opt/claper_data/.env${CL}"
