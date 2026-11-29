#!/usr/bin/env bash
_CS_DEFAULT_URL="https://raw.githubusercontent.com/community-scripts/DevScripts/main"
_cs_boot="${COMMUNITY_SCRIPTS_CORE_DIR:-$(dirname "${BASH_SOURCE[0]}")/../../core}/core/build.func"
source "$_cs_boot" 2>/dev/null || source <(curl -fsSL "${COMMUNITY_SCRIPTS_CORE_URL:-https://raw.githubusercontent.com/community-scripts/core/main}/core/build.func")

# Copyright (c) 2021-2026 community-scripts ORG
# Author: Jan Wiebe Klijnsma (jwklijnsma)
# License: MIT | https://github.com/community-scripts/DevScripts/raw/main/LICENSE
# Source: https://www.powerdns.com/recursor

APP="PowerDNS-Recursor"
var_tags="${var_tags:-dns;resolver}"
var_cpu="${var_cpu:-1}"
if [[ -z "${var_os:-}" ]] && command -v pveversion >/dev/null 2>&1; then
  var_os=$(msg_menu "Choose the container OS" \
    "debian" "Debian 13" \
    "ubuntu" "Ubuntu 26.04 LTS" \
    "alpine" "Alpine (smaller footprint)")
fi
var_os="${var_os:-debian}"

if [[ "$var_os" == "alpine" ]]; then
  var_ram="${var_ram:-256}"
  var_disk="${var_disk:-1}"
  var_version="${var_version:-3.24}"
elif [[ "$var_os" == "ubuntu" ]]; then
  var_ram="${var_ram:-512}"
  var_disk="${var_disk:-2}"
  var_version="${var_version:-26.04}"
else
  var_ram="${var_ram:-512}"
  var_disk="${var_disk:-2}"
  var_version="${var_version:-13}"
fi
var_unprivileged="${var_unprivileged:-1}"
#var_arm64="${var_arm64:-no}" # unset = ask the user; set yes/no only when verified
if [[ -z "${var_allow_from:-}" ]] && command -v pveversion >/dev/null 2>&1; then
  var_allow_from=$(msg_menu "Which clients may query the resolver" \
    "auto" "Auto-detect the container's subnet(s)" \
    "custom" "Enter the allowed IP ranges yourself")
fi
export var_allow_from="${var_allow_from:-auto}"

header_info "$APP"
variables
color
catch_errors

update_deb_based() {
  apt_update_safe
  if ! apt list --upgradable 2>/dev/null | grep -q '^pdns-recursor/'; then
    msg_ok "PowerDNS Recursor is already up to date"
    exit
  fi

  msg_info "Updating PowerDNS Recursor"
  upgrade_packages_with_retry pdns-recursor
  systemctl restart pdns-recursor
  msg_ok "Updated PowerDNS Recursor"
}

update_alpine() {
  msg_info "Updating PowerDNS Recursor"
  $STD apk -U upgrade pdns-recursor
  $STD rc-service pdns-recursor restart
  msg_ok "Updated PowerDNS Recursor"
}

function update_script() {
  header_info
  check_container_storage
  check_container_resources

  if [[ ! -f /etc/powerdns/recursor.yml && ! -f /etc/pdns/recursor.yml ]]; then
    msg_error "No PowerDNS Recursor Installation Found!"
    exit
  fi

  run_os_update
  msg_ok "Updated successfully!"
  exit
}

start
build_container
description

msg_ok "Completed Successfully!\n"
echo -e "${CREATING}${GN}${APP} setup has been successfully initialized!${CL}"
echo -e "${INFO}${YW}Point your clients' DNS at port 53:${CL}"
echo -e "${GATEWAY}${BGN}${IP}:53${CL}"
