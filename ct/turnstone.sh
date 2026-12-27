#!/usr/bin/env bash
_CS_DEFAULT_URL="https://raw.githubusercontent.com/community-scripts/DevScripts/main"
_cs_boot="${COMMUNITY_SCRIPTS_CORE_DIR:-$(dirname "${BASH_SOURCE[0]}")/../../core}/core/build.func"
source "$_cs_boot" 2>/dev/null || source <(curl -fsSL "${COMMUNITY_SCRIPTS_CORE_URL:-https://raw.githubusercontent.com/community-scripts/core/main}/core/build.func")
# Copyright (c) 2021-2026 community-scripts ORG
# Author: Jonas Bonno Mikkelsen (JonasBonno)
# License: MIT | https://github.com/community-scripts/DevScripts/raw/main/LICENSE
# Source: https://github.com/turnstonelabs/turnstone

APP="Turnstone"
var_tags="${var_tags:-ai;automation;agents}"
var_cpu="${var_cpu:-2}"
var_ram="${var_ram:-2048}"
var_disk="${var_disk:-5}"
var_os="${var_os:-debian}"
var_version="${var_version:-13}"
var_unprivileged="${var_unprivileged:-1}"
#var_arm64="${var_arm64:-no}" # arm64 has not been tested

header_info "$APP"
variables
color
catch_errors

function update_script() {
  header_info
  check_container_storage
  check_container_resources

  if [[ ! -x /root/.local/bin/turnstone-server || ! -x /root/.local/bin/turnstone-console ]]; then
    msg_error "No Turnstone Installation Found!"
    exit 1
  fi

  msg_info "Updating Turnstone via uv"
  PYTHON_VERSION="3.13" setup_uv

  updated=0
  for attempt in $(seq 1 3); do
    if $STD uv tool install --force --python 3.13 "turnstone[all]"; then
      updated=1
      break
    fi

    if [[ $attempt -lt 3 ]]; then
      msg_warn "Turnstone update attempt $attempt failed, retrying..."
      sleep 10
    fi
  done

  if (( ! updated )); then
    msg_error "Turnstone update failed!"
    exit 1
  fi

  uv tool list | awk '$1 == "turnstone" {sub(/^v/, "", $2); print $2}' > ~/.turnstone
  msg_ok "Updated Turnstone"

  msg_info "Restarting Turnstone Services"
  systemctl restart turnstone-console turnstone-server
  msg_ok "Restarted Turnstone Services"

  msg_ok "Updated successfully!"
  exit
}

start
build_container
description

msg_ok "Completed Successfully!\n"
echo -e "${CREATING}${GN}Turnstone setup has been successfully initialized!${CL}"
echo -e "${INFO}${YW}Turnstone Console (Web UI):${CL}"
echo -e "${GATEWAY}${BGN}http://${IP}:8090${CL}"
echo
echo -e "${INFO}${YW}Turnstone Server (API):${CL}"
echo -e "${GATEWAY}${BGN}http://${IP}:8080${CL}"
