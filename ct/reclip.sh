#!/usr/bin/env bash
_CS_DEFAULT_URL="https://raw.githubusercontent.com/community-scripts/DevScripts/main"
_cs_boot="${COMMUNITY_SCRIPTS_CORE_DIR:-$(dirname "${BASH_SOURCE[0]}")/../../core}/core/build.func"
source "$_cs_boot" 2>/dev/null || source <(curl -fsSL "${COMMUNITY_SCRIPTS_CORE_URL:-https://raw.githubusercontent.com/community-scripts/core/main}/core/build.func")
# Copyright (c) 2021-2026 community-scripts ORG
# Author: Wesley Werneck (uelei)
# License: MIT | https://github.com/community-scripts/DevScripts/raw/main/LICENSE
# Source: https://github.com/averygan/reclip

APP="Reclip"
var_tags="${var_tags:-media;downloader;youtube}"
var_cpu="${var_cpu:-2}"
var_ram="${var_ram:-1024}"
var_disk="${var_disk:-8}"
var_os="${var_os:-debian}"
var_version="${var_version:-13}"
var_arm64="${var_arm64:-yes}"
var_unprivileged="${var_unprivileged:-1}"

header_info "$APP"
variables
color
catch_errors

function update_script() {
  header_info
  check_container_storage
  check_container_resources

  if [[ ! -f /opt/reclip/app.py ]]; then
    msg_error "No ${APP} Installation Found!"
    exit 1
  fi

  local branch_update=false branch_status=0
  if check_for_gh_branch "reclip" "averygan/reclip" "main"; then
    branch_update=true
  else
    branch_status=$?
    [[ "$branch_status" -eq 1 ]] || exit "$branch_status"
  fi

  PYTHON_VERSION="3.12" setup_uv
  fetch_and_deploy_gh_release "deno" "denoland/deno" "prebuild" "latest" "/usr/local/bin" "deno-$(arch_resolve "x86_64" "aarch64")-unknown-linux-gnu.zip"

  msg_info "Stopping Reclip"
  systemctl stop reclip
  msg_ok "Stopped Reclip"

  if [[ "$branch_update" == true ]]; then
    CLEAN_INSTALL=1 CLEAN_INSTALL_KEEP="downloads" fetch_and_deploy_gh_branch "reclip" "averygan/reclip" "main"
  fi

  # Extractors need updates even when Reclip has no new commits.
  msg_info "Updating Reclip Dependencies"
  cd /opt/reclip || exit 1
  $STD uv venv --clear --python 3.12 .venv
  $STD uv pip install --python .venv/bin/python --upgrade -r requirements.txt "yt-dlp[default]" gunicorn
  msg_ok "Updated Reclip Dependencies"

  if grep -q '^User=reclip$' /etc/systemd/system/reclip.service; then
    msg_info "Updating Reclip Service"
    sed -i -e 's/^User=reclip$/User=root/' -e '/^Group=reclip$/d' /etc/systemd/system/reclip.service
    systemctl daemon-reload
    msg_ok "Updated Reclip Service"
  fi

  msg_info "Starting Reclip"
  systemctl start reclip
  msg_ok "Started Reclip"
  msg_ok "Updated successfully!"
  exit
}

start
build_container
description

msg_ok "Completed successfully!\n"
echo -e "${CREATING}${GN}${APP} setup has been successfully initialized!${CL}"
echo -e "${INFO}${YW}Access it using the following URL:${CL}"
echo -e "${GATEWAY}${BGN}http://${IP}:8899${CL}"
