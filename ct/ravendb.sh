#!/usr/bin/env bash
_CS_DEFAULT_URL="https://raw.githubusercontent.com/community-scripts/DevScripts/main"
_cs_boot="${COMMUNITY_SCRIPTS_CORE_DIR:-$(dirname "${BASH_SOURCE[0]}")/../../core}/core/build.func"
source "$_cs_boot" 2>/dev/null || source <(curl -fsSL "${COMMUNITY_SCRIPTS_CORE_URL:-https://raw.githubusercontent.com/community-scripts/core/main}/core/build.func")
# Copyright (c) 2021-2026 community-scripts ORG
# Author: DashNY
# License: MIT | https://github.com/community-scripts/DevScripts/raw/main/LICENSE
# Source: https://ravendb.net/

APP="RavenDB"
var_tags="${var_tags:-database}"
var_cpu="${var_cpu:-2}"
var_ram="${var_ram:-2048}"
var_disk="${var_disk:-8}"
var_os="${var_os:-ubuntu}"
var_version="${var_version:-24.04}"
var_unprivileged="${var_unprivileged:-1}"
#var_arm64="${var_arm64:-no}" # unset = ask the user; set yes/no only when verified

export var_unsecured_access="${var_unsecured_access:-}"

header_info "$APP"
variables
color
catch_errors

function update_script() {
  header_info
  check_container_storage
  check_container_resources

  if ! dpkg -s ravendb &>/dev/null; then
    msg_error "No RavenDB Installation Found!"
    exit
  fi

  msg_info "Checking for a RavenDB update"
  case "$(arch_resolve)" in
    amd64) ravendb_url="https://hibernatingrhinos.com/downloads/RavenDB%20for%20Ubuntu%2024.04%20x64%20DEB/latest" ;;
    arm64) ravendb_url="https://hibernatingrhinos.com/downloads/RavenDB%20for%20Ubuntu%2024.04%20ARM64%20DEB/latest" ;;
    *)
      msg_error "Unsupported architecture: $(arch_resolve)"
      exit
      ;;
  esac
  ravendb_effective=$(curl -fsSL -o /dev/null -w '%{url_effective}' -L --max-redirs 5 "$ravendb_url") || {
    msg_error "Failed to resolve the RavenDB download"
    exit
  }
  ravendb_deb=$(basename "${ravendb_effective%%\?*}")
  if [[ ! "$ravendb_deb" =~ ^ravendb_(.+)_ubuntu\.24\.04_(amd64|arm64)\.deb$ ]]; then
    msg_error "Unexpected RavenDB package name: ${ravendb_deb}"
    exit
  fi
  ravendb_latest="${BASH_REMATCH[1]}"
  if [[ "${BASH_REMATCH[2]}" != "$(arch_resolve)" ]]; then
    msg_error "RavenDB package architecture is ${BASH_REMATCH[2]}, expected $(arch_resolve)"
    exit
  fi
  ravendb_installed=$(dpkg-query -W -f='${Version}' ravendb)
  if [[ "$(printf '%s\n%s\n' "$ravendb_installed" "$ravendb_latest" | sort -V | tail -n1)" == "$ravendb_installed" ]]; then
    msg_ok "No update required. RavenDB is already at ${ravendb_installed}"
    exit
  fi
  msg_ok "RavenDB ${ravendb_latest} is available"

  cat <<'EOF' >/etc/apt/apt.conf.d/99-ravendb-confold
Dpkg::Options {
  "--force-confdef";
  "--force-confold";
};
EOF
  ravendb_fetch_rc=0
  fetch_and_deploy_from_url "$ravendb_effective" "" || ravendb_fetch_rc=$?
  rm -f /etc/apt/apt.conf.d/99-ravendb-confold
  [[ "$ravendb_fetch_rc" -eq 0 ]] || exit "$ravendb_fetch_rc"

  msg_info "Checking RavenDB"
  if ! systemctl is-active --quiet ravendb; then
    systemctl restart ravendb
  fi
  if ! systemctl is-active --quiet ravendb; then
    msg_error "RavenDB is not running"
    exit
  fi
  msg_ok "RavenDB is running"
  msg_ok "Updated successfully!"
  exit
}

start
build_container
description

msg_ok "Completed Successfully!\n"
echo -e "${CREATING}${GN}${APP} setup has been successfully initialized!${CL}"
echo -e "${INFO}${YW}Access it using the following URL:${CL}"
echo -e "${GATEWAY}${BGN}http://${IP}:8080${CL}"
echo -e "${INFO}${YW}TCP port 38888 is used for subscriptions and cluster traffic.${CL}"
