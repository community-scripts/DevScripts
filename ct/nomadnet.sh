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

export var_reticulum_mode="${var_reticulum_mode:-}"
export var_reticulum_peer_host="${var_reticulum_peer_host:-}"
export var_reticulum_peer_port="${var_reticulum_peer_port:-}"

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

if [[ -z "${var_reticulum_mode:-}" ]]; then
  if [[ -n "${var_reticulum_peer_host:-}" || -n "${var_reticulum_peer_port:-}" ]]; then
    var_reticulum_mode="tcp"
  else
    var_reticulum_mode=$(prompt_select "NomadNet connectivity: local (LAN discovery), tcp (one peer), both (LAN and TCP):" 1 60 "local" "tcp" "both")
  fi
fi
case "$var_reticulum_mode" in
local | tcp | both) ;;
*)
  msg_error "NomadNet Reticulum mode must be local, tcp or both."
  exit 1
  ;;
esac

if [[ "$var_reticulum_mode" != "local" ]]; then
  var_reticulum_peer_host=$(prompt_input_required "NomadNet Reticulum TCP peer hostname or IPv4 address:" "__REQUIRED__" 120 "var_reticulum_peer_host")
  var_reticulum_peer_port=$(prompt_input_required "NomadNet Reticulum TCP peer port:" "0" 120 "var_reticulum_peer_port")
  if [[ ${#var_reticulum_peer_host} -gt 253 ]] || [[ ! "$var_reticulum_peer_host" =~ ^([a-zA-Z0-9]([a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?\.)*[a-zA-Z0-9]([a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?$ ]]; then
    msg_error "NomadNet requires a valid Reticulum TCP peer hostname or IPv4 address."
    exit 1
  fi
  if [[ "$var_reticulum_peer_host" =~ ^[0-9.]+$ ]] && [[ ! "$var_reticulum_peer_host" =~ ^((25[0-5]|2[0-4][0-9]|1[0-9]{2}|[1-9]?[0-9])\.){3}(25[0-5]|2[0-4][0-9]|1[0-9]{2}|[1-9]?[0-9])$ ]]; then
    msg_error "NomadNet requires a valid IPv4 address for a numeric Reticulum TCP peer."
    exit 1
  fi
  if [[ ! "$var_reticulum_peer_port" =~ ^[0-9]{1,5}$ ]] || ((10#$var_reticulum_peer_port < 1 || 10#$var_reticulum_peer_port > 65535)); then
    msg_error "NomadNet requires a Reticulum TCP peer port from 1 to 65535."
    exit 1
  fi
fi

build_container
description

msg_ok "Completed Successfully!\n"
echo -e "${CREATING}${GN}NomadNet setup has been successfully initialized!${CL}"
echo -e "${INFO}${YW}Browse the announced NomadNet node with a Reticulum-connected NomadNet client.${CL}"
echo -e "${INFO}${YW}Node address: journalctl -u nomadnet | grep 'ready for incoming connections'${CL}"
