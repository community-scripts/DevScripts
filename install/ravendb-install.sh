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
  if [[ -z "${LOCAL_IP:-}" ]]; then
    msg_error "RavenDB needs the container IP for its certificate"
    exit 1
  fi
  ensure_dependencies openssl || exit 1
  ravendb_name="$(hostname -s 2>/dev/null || true)"
  ravendb_name="${ravendb_name//[^A-Za-z0-9.-]/}"
  ravendb_name="${ravendb_name:0:64}"
  [[ -n "$ravendb_name" ]] || ravendb_name="ravendb"
  ravendb_cert_pass="$(random_password)"
  mkdir -p /etc/ravendb/security
  $STD openssl req -x509 -newkey rsa:4096 -sha256 -days 825 -nodes \
    -keyout /etc/ravendb/security/server.key \
    -out /etc/ravendb/security/server.crt \
    -subj "/CN=${ravendb_name}" \
    -addext "subjectAltName=DNS:${ravendb_name},DNS:localhost,IP:127.0.0.1,IP:${LOCAL_IP}" \
    -addext "basicConstraints=critical,CA:TRUE" \
    -addext "keyUsage=critical,digitalSignature,keyEncipherment,keyCertSign" \
    -addext "extendedKeyUsage=serverAuth,clientAuth" || {
    msg_error "Failed to create the RavenDB certificate"
    exit 1
  }
  $STD openssl pkcs12 -export \
    -out /etc/ravendb/security/server.pfx \
    -inkey /etc/ravendb/security/server.key \
    -in /etc/ravendb/security/server.crt \
    -passout "pass:${ravendb_cert_pass}" || {
    msg_error "Failed to export the RavenDB certificate"
    exit 1
  }
  mkdir -p /usr/local/share/ca-certificates
  cp /etc/ravendb/security/server.crt /usr/local/share/ca-certificates/ravendb.crt
  $STD update-ca-certificates || {
    msg_error "Failed to trust the RavenDB certificate"
    exit 1
  }
  cat <<EOF >/etc/ravendb/settings.json
{
  "ServerUrl": "https://0.0.0.0:8080",
  "ServerUrl.Tcp": "tcp://0.0.0.0:38888",
  "PublicServerUrl": "https://${LOCAL_IP}:8080",
  "PublicServerUrl.Tcp": "tcp://${LOCAL_IP}:38888",
  "Setup.Mode": "None",
  "License.Eula.Accepted": true,
  "Security.Certificate.Path": "/etc/ravendb/security/server.pfx",
  "Security.Certificate.Password": "${ravendb_cert_pass}"
}
EOF
  chown root:root /etc/ravendb/security/server.key /etc/ravendb/security/server.crt
  chown root:ravendb /etc/ravendb/security/server.pfx /etc/ravendb/settings.json
  chmod 600 /etc/ravendb/security/server.key
  chmod 644 /etc/ravendb/security/server.crt
  chmod 640 /etc/ravendb/security/server.pfx
  chmod 660 /etc/ravendb/settings.json
  ravendb_setup=1
fi
msg_ok "Configured RavenDB"

msg_info "Starting RavenDB"
systemctl enable -q --now ravendb
if ! systemctl is-active --quiet ravendb; then
  msg_error "RavenDB is not running"
  exit 1
fi
msg_ok "Started RavenDB"

if [[ "${ravendb_setup:-0}" -eq 1 ]]; then
  msg_info "Creating the RavenDB admin certificate"
  $STD openssl pkcs12 -in /etc/ravendb/security/server.pfx \
    -out /etc/ravendb/security/server.pem -clcerts \
    -passin "pass:${ravendb_cert_pass}" \
    -passout "pass:${ravendb_cert_pass}" || {
    msg_error "Failed to read the RavenDB server certificate"
    exit 1
  }
  chmod 600 /etc/ravendb/security/server.pem
  ravendb_admin_rc=1
  for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15; do
    if curl -fsSk --max-time 10 \
      --cert "/etc/ravendb/security/server.pem:${ravendb_cert_pass}" \
      -H "Content-Type: application/json" \
      -d "{\"Name\":\"admin\",\"SecurityClearance\":\"ClusterAdmin\",\"Password\":\"${ravendb_cert_pass}\"}" \
      -o /root/ravendb-admin.zip \
      "https://127.0.0.1:8080/admin/certificates"; then
      ravendb_admin_rc=0
      break
    fi
    sleep 2
  done
  if [[ "$ravendb_admin_rc" -ne 0 ]]; then
    msg_error "Failed to create the RavenDB admin certificate"
    exit 1
  fi
  ensure_dependencies unzip || exit 1
  mkdir -p /root/ravendb-admin
  unzip -qo /root/ravendb-admin.zip -d /root/ravendb-admin
  ravendb_admin_pfx=$(find /root/ravendb-admin -type f -name '*.pfx' -print -quit)
  if [[ -z "$ravendb_admin_pfx" ]]; then
    msg_error "RavenDB did not return an admin certificate"
    exit 1
  fi
  install -m 600 "$ravendb_admin_pfx" /root/ravendb-admin.pfx
  rm -rf /root/ravendb-admin /root/ravendb-admin.zip /etc/ravendb/security/server.pem
  msg_ok "Created the RavenDB admin certificate"
fi

systemctl reset-failed proxmox-regenerate-snakeoil.service &>/dev/null || true

motd_ssh
customize
cleanup_lxc
