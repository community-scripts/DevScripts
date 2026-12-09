#!/usr/bin/env bash
_CS_DEFAULT_URL="https://raw.githubusercontent.com/community-scripts/DevScripts/main"
_cs_boot="${COMMUNITY_SCRIPTS_CORE_DIR:-$(dirname "${BASH_SOURCE[0]}")/../../core}/core/build.func"
source "$_cs_boot" 2>/dev/null || source <(curl -fsSL "${COMMUNITY_SCRIPTS_CORE_URL:-https://raw.githubusercontent.com/community-scripts/core/main}/core/build.func")
# Copyright (c) 2021-2026 community-scripts ORG
# Author: Duncan Roosma (droosma)
# License: MIT | https://github.com/community-scripts/DevScripts/raw/main/LICENSE
# Source: https://github.com/omnigent-ai/omnigent

APP="Omnigent"
var_tags="${var_tags:-ai;agents;coding}"
var_cpu="${var_cpu:-2}"
var_ram="${var_ram:-4096}"
var_disk="${var_disk:-10}"
var_os="${var_os:-debian}"
var_version="${var_version:-13}"
#var_arm64="${var_arm64:-yes}"
var_unprivileged="${var_unprivileged:-1}"

export var_omnigent_admin_password="${var_omnigent_admin_password:-}"
export var_omnigent_runner="${var_omnigent_runner:-}"

header_info "$APP"
variables
color
catch_errors

function update_script() {
  header_info
  check_container_storage
  check_container_resources

  if [[ ! -d /opt/omnigent ]]; then
    msg_error "No ${APP} Installation Found!"
    exit
  fi

  if check_for_gh_release "omnigent-server" "omnigent-ai/omnigent"; then
    msg_info "Stopping Omnigent"
    systemctl stop omnigent-host omnigent-server
    msg_ok "Stopped Omnigent"

    PYTHON_VERSION="3.12" setup_uv

    msg_info "Updating Omnigent"
    $STD uv pip install --python /opt/omnigent/.venv/bin/python "omnigent==${CHECK_UPDATE_RELEASE#v}"
    if systemctl is-enabled -q omnigent-host; then
      $STD npm install -g @anthropic-ai/claude-code@latest @openai/codex@latest
    fi
    cat <<EOF >~/.omnigent-server
${CHECK_UPDATE_RELEASE#v}
EOF
    msg_ok "Updated Omnigent"

    msg_info "Starting Omnigent"
    systemctl start omnigent-server
    if systemctl is-enabled -q omnigent-host; then
      systemctl start omnigent-host
    fi
    msg_ok "Started Omnigent"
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
echo -e "${GATEWAY}${BGN}http://${IP}:8000${CL}"
echo -e "${INFO}${YW}Log in as admin with the password from /opt/omnigent_data/.env${CL}"
