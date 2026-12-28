#!/usr/bin/env bash
_CS_DEFAULT_URL="https://raw.githubusercontent.com/community-scripts/DevScripts/main"
_cs_boot="${COMMUNITY_SCRIPTS_CORE_DIR:-$(dirname "${BASH_SOURCE[0]}")/../../core}/core/build.func"
source "$_cs_boot" 2>/dev/null || source <(curl -fsSL "${COMMUNITY_SCRIPTS_CORE_URL:-https://raw.githubusercontent.com/community-scripts/core/main}/core/build.func")

# Copyright (c) 2021-2026 community-scripts ORG
# Author: HandyS11
# License: MIT | https://github.com/community-scripts/DevScripts/raw/main/LICENSE
# Source: https://github.com/siteboon/claudecodeui

APP="CloudCLI"
var_tags="${var_tags:-ai;dev-tools}"
var_cpu="${var_cpu:-2}"
var_ram="${var_ram:-4096}"
var_disk="${var_disk:-10}"
var_os="${var_os:-debian}"
var_version="${var_version:-13}"
var_unprivileged="${var_unprivileged:-1}"
#var_arm64="${var_arm64:-no}" # unset = ask the user; set yes/no only when verified
export var_cloudcli_agents="${var_cloudcli_agents:-claude}"

header_info "$APP"
variables
color
catch_errors

var_cloudcli_agents="${var_cloudcli_agents,,}"
IFS=',' read -ra CLOUDCLI_AGENTS <<<"${var_cloudcli_agents// /}"
var_cloudcli_agents=""
for agent in "${CLOUDCLI_AGENTS[@]}"; do
  case "$agent" in
  "") ;;
  claude | codex | opencode) var_cloudcli_agents+="${var_cloudcli_agents:+,}${agent}" ;;
  *)
    msg_error "Unknown AI tool '${agent}' in var_cloudcli_agents. Choose from: claude, codex, opencode."
    exit 1
    ;;
  esac
done
if [[ -z "$var_cloudcli_agents" ]]; then
  msg_error "var_cloudcli_agents lists no AI tool. Choose from: claude, codex, opencode."
  exit 1
fi

function update_script() {
  header_info
  check_container_storage
  check_container_resources

  if [[ ! -d /usr/lib/node_modules/@cloudcli-ai/cloudcli ]]; then
    msg_error "No ${APP} Installation Found!"
    exit
  fi

  CURRENT=$(node -p "require('/usr/lib/node_modules/@cloudcli-ai/cloudcli/package.json').version")
  RELEASE=$(npm view @cloudcli-ai/cloudcli version)
  if [[ "$CURRENT" == "$RELEASE" ]]; then
    msg_ok "No update available: CloudCLI (${CURRENT})"
    exit
  fi

  NODE_VERSION="26" setup_nodejs

  msg_info "Stopping CloudCLI"
  systemctl stop cloudcli
  msg_ok "Stopped CloudCLI"

  msg_info "Updating CloudCLI to ${RELEASE}"
  $STD npm install -g "@cloudcli-ai/cloudcli@${RELEASE}"
  msg_ok "Updated CloudCLI to ${RELEASE}"

  msg_info "Starting CloudCLI"
  systemctl start cloudcli
  msg_ok "Started CloudCLI"
  msg_ok "Updated successfully!"
  exit
}

start
build_container
description

msg_ok "Completed Successfully!\n"
echo -e "${CREATING}${GN}${APP} setup has been successfully initialized!${CL}"
echo -e "${INFO}${YW}Access it using the following URL:${CL}"
echo -e "${GATEWAY}${BGN}http://${IP}:3001${CL}"
