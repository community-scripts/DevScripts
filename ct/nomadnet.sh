#!/usr/bin/env bash
_CS_DEFAULT_URL="https://raw.githubusercontent.com/community-scripts/DevScripts/main"
_cs_boot="${COMMUNITY_SCRIPTS_CORE_DIR:-$(dirname "${BASH_SOURCE[0]}")/../../core}/core/build.func"
source "$_cs_boot" 2>/dev/null || source <(curl -fsSL "${COMMUNITY_SCRIPTS_CORE_URL:-https://raw.githubusercontent.com/community-scripts/core/main}/core/build.func")
# Copyright (c) 2021-2026 community-scripts ORG
# Author: anacletoTM
# License: MIT | https://github.com/community-scripts/DevScripts/raw/main/LICENSE
# Source: https://github.com/markqvist/NomadNet

APP="NomadNet"
var_tags="${var_tags:-reticulum;messaging}"
var_cpu="${var_cpu:-1}"
var_ram="${var_ram:-512}"
var_disk="${var_disk:-4}"
var_os="${var_os:-debian}"
var_version="${var_version:-13}"
#var_arm64="${var_arm64:-no}" # arm64 has not been tested
var_unprivileged="${var_unprivileged:-1}"
var_testurl="${var_testurl:-https://github.com/community-scripts/DevScripts/issues/2808}"

header_info "$APP"
variables
color
catch_errors

function update_script() {
  header_info
  check_container_storage
  check_container_resources

  if [[ ! -d /opt/nomadnet ]]; then
    msg_error "No NomadNet Installation Found!"
    exit 1
  fi

  if check_for_gh_release "nomadnet" "markqvist/NomadNet"; then
    msg_info "Stopping NomadNet"
    systemctl stop nomadnet
    msg_ok "Stopped NomadNet"

    CLEAN_INSTALL=1 fetch_and_deploy_gh_release "nomadnet" "markqvist/NomadNet" "tarball" "$CHECK_UPDATE_RELEASE"
    PYTHON_VERSION="3.13" setup_uv

    msg_info "Updating NomadNet"
    cd /opt/nomadnet
    $STD uv venv --python 3.13 .venv
    $STD uv pip install --python .venv/bin/python .
    msg_ok "Updated NomadNet"

    msg_info "Starting NomadNet"
    if [[ -f /etc/systemd/system/nomadnet.service ]] && ! grep -qxF 'Environment=PYTHONUNBUFFERED=1' /etc/systemd/system/nomadnet.service; then
      sed -i '/^\[Service\]$/a Environment=PYTHONUNBUFFERED=1' /etc/systemd/system/nomadnet.service
    fi
    systemctl daemon-reload
    safe_service_restart nomadnet
    msg_ok "Started NomadNet"
    msg_ok "Updated NomadNet successfully!"
  fi
  exit
}

start
build_container
description

msg_ok "Completed Successfully!\n"
echo -e "${CREATING}${GN}NomadNet setup has been successfully initialized!${CL}"
echo -e "${INFO}${YW}Browse the announced NomadNet node with a Reticulum-connected NomadNet client.${CL}"
echo -e "${INFO}${YW}Node address: journalctl -u nomadnet | grep 'ready for incoming connections'${CL}"
