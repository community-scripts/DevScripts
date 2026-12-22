#!/usr/bin/env bash
_CS_DEFAULT_URL="https://raw.githubusercontent.com/community-scripts/DevScripts/main"
_cs_boot="${COMMUNITY_SCRIPTS_CORE_DIR:-$(dirname "${BASH_SOURCE[0]}")/../../core}/core/build.func"
source "$_cs_boot" 2>/dev/null || source <(curl -fsSL "${COMMUNITY_SCRIPTS_CORE_URL:-https://raw.githubusercontent.com/community-scripts/core/main}/core/build.func")
# Copyright (c) 2021-2026 community-scripts ORG
# Author: Alexander Saynisch (ComictypX)
# License: MIT | https://github.com/community-scripts/DevScripts/raw/main/LICENSE
# Source: https://www.smtp2graph.com/ | Github: https://github.com/SMTP2Graph/SMTP2Graph

APP="SMTP2Graph"
var_tags="${var_tags:-mail;relay}"
var_cpu="${var_cpu:-1}"
var_ram="${var_ram:-512}"
var_disk="${var_disk:-8}"
var_os="${var_os:-debian}"
var_version="${var_version:-13}"
var_unprivileged="${var_unprivileged:-1}"
#var_arm64="${var_arm64:-no}" # unset = ask the user; set yes/no only when verified

header_info "$APP"
variables
color
catch_errors

function update_script() {
  header_info
  check_container_storage
  check_container_resources

  if [[ ! -x /opt/smtp2graph/smtp2graph || ! -f /etc/systemd/system/smtp2graph.service ]]; then
    msg_error "No SMTP2Graph installation found"
    exit 1
  fi

  if check_for_gh_release "smtp2graph" "SMTP2Graph/SMTP2Graph"; then
    fetch_and_deploy_gh_release "smtp2graph" "SMTP2Graph/SMTP2Graph" "prebuild" "latest" "/opt/smtp2graph" "smtp2graph-linux-$(arch_resolve "x64" "arm64").zip"
    install -m 0755 "/opt/smtp2graph/smtp2graph-linux-$(arch_resolve "x64" "arm64")" /opt/smtp2graph/smtp2graph.new

    local was_active=0
    if is_service_running smtp2graph; then
      was_active=1
      msg_info "Stopping SMTP2Graph"
      systemctl stop smtp2graph
      msg_ok "Stopped SMTP2Graph"
    fi

    msg_info "Updating SMTP2Graph Binary"
    mv -f /opt/smtp2graph/smtp2graph.new /opt/smtp2graph/smtp2graph
    msg_ok "Updated SMTP2Graph Binary"

    if ((was_active)); then
      msg_info "Starting SMTP2Graph"
      systemctl start smtp2graph
      msg_ok "Started SMTP2Graph"
    fi
    msg_ok "Updated SMTP2Graph successfully!"
  fi
  exit
}

start
build_container
description

msg_ok "Completed Successfully!\n"
echo -e "${CREATING}${GN}SMTP2Graph setup has been successfully initialized!${CL}"
echo -e "${INFO}${YW}SMTP2Graph configuration: /opt/smtp2graph_data/config.yml${CL}"
echo -e "${GATEWAY}${BGN}SMTP2Graph default endpoint: 127.0.0.1:25 (service disabled)${CL}"
