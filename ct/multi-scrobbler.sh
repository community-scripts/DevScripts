#!/usr/bin/env bash
_CS_DEFAULT_URL="https://raw.githubusercontent.com/community-scripts/DevScripts/main"
_cs_boot="${COMMUNITY_SCRIPTS_CORE_DIR:-$(dirname "${BASH_SOURCE[0]}")/../../core}/core/build.func"
source "$_cs_boot" 2>/dev/null || source <(curl -fsSL "${COMMUNITY_SCRIPTS_CORE_URL:-https://raw.githubusercontent.com/community-scripts/core/main}/core/build.func")
# Copyright (c) 2021-2026 community-scripts ORG
# Author: MickLesk (CanbiZ)
# License: MIT | https://github.com/community-scripts/DevScripts/raw/main/LICENSE
# Source: https://github.com/FoxxMD/multi-scrobbler

APP="Multi-Scrobbler"
var_tags="${var_tags:-music;scrobbler}"
var_cpu="${var_cpu:-2}"
var_ram="${var_ram:-4096}"
var_disk="${var_disk:-6}"
var_os="${var_os:-debian}"
var_version="${var_version:-13}"
var_arm64="${var_arm64:-yes}"
var_unprivileged="${var_unprivileged:-1}"
var_testurl="${var_testurl:-https://github.com/community-scripts/DevScripts/issues/2830}"

header_info "$APP"
variables
color
catch_errors

function update_script() {
  header_info
  check_container_storage
  check_container_resources

  if [[ ! -d /opt/multi-scrobbler ]]; then
    msg_error "No ${APP} Installation Found!"
    exit
  fi

  if check_for_gh_release "multi-scrobbler" "FoxxMD/multi-scrobbler"; then
    msg_info "Stopping Multi-Scrobbler"
    systemctl stop multi-scrobbler
    msg_ok "Stopped Multi-Scrobbler"

    NODE_VERSION="24" setup_nodejs
    CLEAN_INSTALL=1 fetch_and_deploy_gh_release "multi-scrobbler" "FoxxMD/multi-scrobbler" "tarball"

    msg_info "Building Multi-Scrobbler"
    cd /opt/multi-scrobbler
    $STD npm ci --no-audit
    $STD npm run docs:install
    NODE_ENV=production $STD npm run build:frontend
    NODE_ENV=production $STD npm run docs:build
    $STD npm prune --omit=dev --no-audit
    rm -rf docsite/node_modules
    msg_ok "Built Multi-Scrobbler"

    msg_info "Starting Multi-Scrobbler"
    systemctl start multi-scrobbler
    msg_ok "Started Multi-Scrobbler"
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
echo -e "${GATEWAY}${BGN}http://${IP}:9078${CL}"
echo -e "${INFO}${YW}Admin password: ADMIN_SETUP_PW in /opt/multi-scrobbler_data/.env${CL}"
