#!/usr/bin/env bash

# Copyright (c) 2021-2026 community-scripts ORG
# Author: ptrinh
# License: MIT | https://github.com/community-scripts/DevScripts/raw/main/LICENSE
# Source: https://hestiacp.com/

source /dev/stdin <<<"$FUNCTIONS_FILE_PATH"
color
verb_ip6
catch_errors
setting_up_container
network_check
update_os

var_hestia_hostname="${var_hestia_hostname:-$(hostname).home.arpa}"
if [[ ! "$var_hestia_hostname" =~ ^([[:alnum:]]([-[:alnum:]]*[[:alnum:]])?\.){2,}[[:alpha:]]{2,}$ ]]; then
  msg_warn "Invalid hostname '${var_hestia_hostname}' (HestiaCP needs a name like panel.example.com), using $(hostname).home.arpa"
  var_hestia_hostname="$(hostname).home.arpa"
fi
var_admin_user="${var_admin_user:-admin}"
if [[ ! "$var_admin_user" =~ ^[[:alnum:]][-._[:alnum:]]{0,28}[[:alnum:]]$ ]] || getent passwd "$var_admin_user" >/dev/null; then
  msg_warn "Invalid or existing admin user '${var_admin_user}', using admin"
  var_admin_user="admin"
fi
var_admin_email="${var_admin_email:-admin@example.com}"
if [[ ! "$var_admin_email" =~ ^[A-Za-z0-9._%+-]+@[[:alnum:].-]+\.[A-Za-z]{2,63}$ ]]; then
  msg_warn "Invalid admin email '${var_admin_email}', using admin@example.com"
  var_admin_email="admin@example.com"
fi
var_admin_pass="${var_admin_pass:-$(random_password 20)}"

confirm_external_installer "https://hestiacp.com/" "https://raw.githubusercontent.com/hestiacp/hestiacp/release/install/hst-install-debian.sh"

msg_info "Installing HestiaCP"
$STD apt purge -y postfix exim4 exim4-base exim4-config exim4-daemon-light
curl_with_retry "https://raw.githubusercontent.com/hestiacp/hestiacp/release/install/hst-install-debian.sh" /tmp/hst-install-debian.sh
$STD bash /tmp/hst-install-debian.sh \
  --interactive no \
  --hostname "$var_hestia_hostname" \
  --email "$var_admin_email" \
  --username "$var_admin_user" \
  --password "$var_admin_pass"
rm -f /tmp/hst-install-debian.sh
cat <<EOF >~/hestiacp.creds
HestiaCP Admin
URL: https://${LOCAL_IP}:8083
Username: ${var_admin_user}
Password: ${var_admin_pass}
EOF
chmod 600 ~/hestiacp.creds
msg_ok "Installed HestiaCP"

motd_ssh
customize
cleanup_lxc
