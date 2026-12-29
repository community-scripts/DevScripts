#!/usr/bin/env bash
_CS_DEFAULT_URL="https://raw.githubusercontent.com/community-scripts/DevScripts/main"
_cs_boot="${COMMUNITY_SCRIPTS_CORE_DIR:-$(dirname "${BASH_SOURCE[0]}")/../../core}/core/build.func"
source "$_cs_boot" 2>/dev/null || source <(curl -fsSL "${COMMUNITY_SCRIPTS_CORE_URL:-https://raw.githubusercontent.com/community-scripts/core/main}/core/build.func")
# Copyright (c) 2021-2026 community-scripts ORG
# Author: MickLesk (CanbiZ)
# License: MIT | https://github.com/community-scripts/DevScripts/raw/main/LICENSE
# Source: https://github.com/IgnisDa/ryot

APP="Ryot"
var_tags="${var_tags:-media;tracker;fitness}"
var_cpu="${var_cpu:-4}"
var_ram="${var_ram:-4096}"
var_disk="${var_disk:-10}"
var_os="${var_os:-debian}"
var_version="${var_version:-13}"
var_arm64="${var_arm64:-yes}"
var_unprivileged="${var_unprivileged:-1}"
var_testurl="${var_testurl:-https://github.com/community-scripts/DevScripts/issues/2406}"

header_info "$APP"
variables
color
catch_errors

function update_script() {
  header_info
  check_container_storage
  check_container_resources

  if [[ ! -f /opt/ryot_data/.env ]]; then
    msg_error "No Ryot configuration found in /opt/ryot_data"
    exit 1
  fi

  local ryot_action=update installer
  if [[ -f /etc/systemd/system/ryot-backend.service ]]; then
    msg_warn "Ryot v11 converts the database and moves S3 files. Apply all v10 migrations, finish imports and check your provider keys first."
    msg_warn "https://docs.ryot.io/self-hosting/upgrading.html#upgrade-from-v10-to-v11"
    if ! prompt_confirm "Have you backed up the v10 database and any S3 files and are you ready to migrate Ryot to v11?" "n"; then
      msg_warn "Ryot upgrade cancelled"
      exit 0
    fi
    ryot_action=migrate
  elif [[ ! -f /etc/systemd/system/ryot.service ]]; then
    msg_error "No Ryot installation found"
    exit 1
  else
    check_for_gh_release "ryot" "IgnisDa/ryot" "" "" "v11." || {
      local status=$?
      [[ $status == 1 ]] && exit 0
      exit "$status"
    }
  fi

  installer="$(_cs_fetch_text "install/ryot-install.sh")"
  source /dev/stdin "$ryot_action" <<<"$installer"
  msg_ok "Ryot updated successfully!"
  exit
}

start
build_container
description

msg_ok "Completed Successfully!\n"
echo -e "${CREATING}${GN}${APP} setup has been successfully initialized!${CL}"
echo -e "${INFO}${YW}Access it using the following URL:${CL}"
echo -e "${GATEWAY}${BGN}http://${IP}:8000${CL}"
