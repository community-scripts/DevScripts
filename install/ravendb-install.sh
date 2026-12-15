#!/usr/bin/env bash

# Copyright (c) 2021-2026 community-scripts ORG
# Author: DashNY
# License: MIT | https://github.com/community-scripts/DevScripts/raw/main/LICENSE
# Source: https://ravendb.net/

source /dev/stdin <<<"$FUNCTIONS_FILE_PATH"
color
verb_ip6
catch_errors
setting_up_container
network_check
update_os

case "${var_unsecured_access:-PrivateNetwork}" in
  PrivateNetwork | PublicNetwork | Local) ;;
  *)
    msg_error "var_unsecured_access must be PrivateNetwork, PublicNetwork, or Local"
    exit 1
    ;;
esac

msg_info "Checking the RavenDB package"
case "$(arch_resolve)" in
  amd64) ravendb_url="https://hibernatingrhinos.com/downloads/RavenDB%20for%20Ubuntu%2024.04%20x64%20DEB/latest" ;;
  arm64) ravendb_url="https://hibernatingrhinos.com/downloads/RavenDB%20for%20Ubuntu%2024.04%20ARM64%20DEB/latest" ;;
  *)
    msg_error "Unsupported architecture: $(arch_resolve)"
    exit 1
    ;;
esac
ravendb_effective=$(curl -fsSL -o /dev/null -w '%{url_effective}' -L --max-redirs 5 "$ravendb_url") || {
  msg_error "Failed to resolve the RavenDB download"
  exit 1
}
ravendb_deb=$(basename "${ravendb_effective%%\?*}")
if [[ ! "$ravendb_deb" =~ ^ravendb_(.+)_ubuntu\.24\.04_(amd64|arm64)\.deb$ ]]; then
  msg_error "Unexpected RavenDB package name: ${ravendb_deb}"
  exit 1
fi
ravendb_version="${BASH_REMATCH[1]}"
if [[ "${BASH_REMATCH[2]}" != "$(arch_resolve)" ]]; then
  msg_error "RavenDB package architecture is ${BASH_REMATCH[2]}, expected $(arch_resolve)"
  exit 1
fi
msg_ok "Found RavenDB ${ravendb_version}"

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

msg_info "Configuring RavenDB"
systemctl stop ravendb || true
if [[ ! -f /etc/ravendb/settings.json ]] || grep -q '"Setup.Mode"[[:space:]]*:[[:space:]]*"Initial"' /etc/ravendb/settings.json; then
  cat <<EOF >/etc/ravendb/settings.json
{
  "ServerUrl": "http://0.0.0.0:8080",
  "ServerUrl.Tcp": "tcp://0.0.0.0:38888",
  "Setup.Mode": "None",
  "Security.UnsecuredAccessAllowed": "${var_unsecured_access:-PrivateNetwork}",
  "License.Eula.Accepted": true
}
EOF
  chown root:ravendb /etc/ravendb/settings.json
  chmod 660 /etc/ravendb/settings.json
fi
msg_ok "Configured RavenDB"

msg_info "Starting RavenDB"
systemctl enable -q --now ravendb
msg_ok "Started RavenDB"

motd_ssh
customize
cleanup_lxc
