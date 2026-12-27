#!/usr/bin/env bash
_CS_DEFAULT_URL="https://raw.githubusercontent.com/community-scripts/DevScripts/main"
_cs_boot="${COMMUNITY_SCRIPTS_CORE_DIR:-$(dirname "${BASH_SOURCE[0]}")/../../core}/core/build.func"
source "$_cs_boot" 2>/dev/null || source <(curl -fsSL "${COMMUNITY_SCRIPTS_CORE_URL:-https://raw.githubusercontent.com/community-scripts/core/main}/core/build.func")
# Copyright (c) 2021-2026 community-scripts ORG
# Author: Andrew Pirone (a-pir1)
# License: MIT | https://github.com/community-scripts/DevScripts/raw/main/LICENSE
# Source: https://code.claude.com/docs | Github: https://github.com/anthropics/claude-code

APP="Claude-Code"
var_tags="${var_tags:-ai;dev-tools}"
var_cpu="${var_cpu:-2}"
var_ram="${var_ram:-4096}"
var_disk="${var_disk:-10}"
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

  if [[ ! -f /etc/apt/sources.list.d/claude-code.sources ]]; then
    msg_error "No ${APP} Installation Found!"
    exit
  fi

  msg_info "Updating Claude Code"
  $STD apt update -o APT::Update::Error-Mode=any
  if ! apt list --upgradable claude-code 2>/dev/null | grep -q '^claude-code/'; then
    msg_ok "Claude Code is already up to date"
    exit
  fi
  $STD apt install -y --only-upgrade claude-code
  msg_ok "Updated Claude Code"
  msg_ok "Updated successfully!"
  exit
}

start
build_container
description

msg_ok "Completed Successfully!\n"
echo -e "${CREATING}${GN}${APP} setup has been successfully initialized!${CL}"
