#!/usr/bin/env bash
_CS_DEFAULT_URL="https://raw.githubusercontent.com/community-scripts/DevScripts/main"
_cs_boot="${COMMUNITY_SCRIPTS_CORE_DIR:-$(dirname "${BASH_SOURCE[0]}")/../../core}/core/build.func"
source "$_cs_boot" 2>/dev/null || source <(curl -fsSL "${COMMUNITY_SCRIPTS_CORE_URL:-https://raw.githubusercontent.com/community-scripts/core/main}/core/build.func")
# Copyright (c) 2021-2026 community-scripts ORG
# Author: Aleks1688
# License: MIT | https://github.com/community-scripts/DevScripts/raw/main/LICENSE
# Source: https://www.retroarch.com/

APP="RetroArch"
var_tags="${var_tags:-games;media}"
var_cpu="${var_cpu:-4}"
var_ram="${var_ram:-4096}"
var_disk="${var_disk:-32}"
var_os="${var_os:-ubuntu}"
var_version="${var_version:-24.04}"
var_unprivileged="${var_unprivileged:-0}"
var_gpu="${var_gpu:-yes}"

header_info "$APP"
variables
color
catch_errors

function update_script() {
  header_info
  if [[ ! -d /opt/retroarch ]]; then
    msg_error "No ${APP} Installation Found!"
    exit
  fi
  msg_info "Updating RetroArch (buildbot stable)"
  latest=$(get_latest_github_release "libretro/RetroArch" 2>/dev/null) || latest=""
  latest="${latest#v}"
  cd /tmp || exit 0
  rm -rf /tmp/ra /tmp/squashfs-root
  if [ -n "$latest" ] && curl -fsSL -o RetroArch.7z "https://buildbot.libretro.com/stable/${latest}/linux/x86_64/RetroArch.7z" 2>/dev/null; then
    7z x RetroArch.7z -y -o/tmp/ra >/dev/null 2>&1 || true
    app=$(find /tmp/ra -name '*.AppImage' 2>/dev/null | head -1)
    if [ -n "$app" ]; then
      chmod +x "$app" 2>/dev/null || true
      ( cd /tmp && "$app" --appimage-extract >/dev/null 2>&1 ) || true
      if [ -d /tmp/squashfs-root ]; then
        rm -rf /opt/retroarch && mv /tmp/squashfs-root /opt/retroarch
        chown -R retro:retro /opt/retroarch
      fi
    fi
  fi
  msg_ok "Updated RetroArch"
  systemctl restart retro-ra retro-sunshine 2>/dev/null || true
  msg_ok "Updated successfully!"
  exit
}

start
build_container
description

msg_ok "Completed Successfully!\n"
echo -e "${INFO}${YW}Sunshine Web UI (create admin login, then pair Moonlight):${CL}"
echo -e "${GATEWAY}${BGN}https://${IP}:47990${CL}"