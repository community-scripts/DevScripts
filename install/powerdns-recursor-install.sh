#!/usr/bin/env bash

# Copyright (c) 2021-2026 community-scripts ORG
# Author: Jan Wiebe Klijnsma (jwklijnsma)
# License: MIT | https://github.com/community-scripts/DevScripts/raw/main/LICENSE
# Source: https://www.powerdns.com/recursor

source /dev/stdin <<<"$FUNCTIONS_FILE_PATH"
color
verb_ip6
catch_errors
setting_up_container
network_check
update_os

var_allow_from="${var_allow_from:-auto}"
if [[ "$var_allow_from" == "custom" ]]; then
  read -rp "${TAB3}Allowed IP ranges, space or comma separated (e.g. 10.0.0.0/8 192.168.1.0/24): " var_allow_from
  var_allow_from="${var_allow_from:-auto}"
fi

if [[ "$var_allow_from" == "auto" ]]; then
  msg_info "Detecting Local Subnets"
  var_allow_from=$(
    ip -4 route show | awk '$1 ~ /\// && $0 !~ / via / {print $1}'
    ip -6 route show 2>/dev/null | awk '$1 ~ /\// && $1 !~ /^fe80/ && $0 !~ / via / {print $1}' || true
  )
  var_allow_from=$(echo "$var_allow_from" | sort -u | xargs)
  if [[ -z "$var_allow_from" ]]; then
    var_allow_from="10.0.0.0/8 172.16.0.0/12 192.168.0.0/16 fc00::/7"
    msg_warn "No local subnet found, allowing all private ranges instead"
  fi
  msg_ok "Detected Local Subnets: ${var_allow_from}"
fi

var_allow_from="${var_allow_from//,/ }"
for range in $var_allow_from; do
  if [[ ! "$range" =~ ^!?[0-9A-Fa-f.:]+(/[0-9]{1,3})?$ ]]; then
    msg_error "Invalid IP range: ${range}"
    exit 1
  fi
done

setup_deb_based() {
  setup_deb822_repo \
    "pdns" \
    "https://repo.powerdns.com/FD380FBB-pub.asc" \
    "http://repo.powerdns.com/$(get_os_info id)" \
    "$(get_os_info codename)-rec-54"

  cat <<EOF >/etc/apt/preferences.d/rec-54
Package: pdns-*
Pin: origin repo.powerdns.com
Pin-Priority: 600
EOF

  msg_info "Installing PowerDNS Recursor"
  $STD apt install -y pdns-recursor
  msg_ok "Installed PowerDNS Recursor"

  if systemctl is-active -q systemd-resolved; then
    msg_info "Disabling systemd-resolved Stub Listener"
    mkdir -p /etc/systemd/resolved.conf.d
    cat <<EOF >/etc/systemd/resolved.conf.d/pdns-recursor.conf
[Resolve]
DNSStubListener=no
EOF
    if [[ "$(readlink /etc/resolv.conf)" == *stub-resolv.conf ]]; then
      ln -sf /run/systemd/resolve/resolv.conf /etc/resolv.conf
    fi
    systemctl restart systemd-resolved
    msg_ok "Disabled systemd-resolved Stub Listener"
  fi

  msg_info "Configuring PowerDNS Recursor"
  mkdir -p /etc/powerdns/recursor.d
  cat <<EOF >/etc/powerdns/recursor.yml
incoming:
  listen:
    - 0.0.0.0
$([[ "$(cat /proc/sys/net/ipv6/conf/lo/disable_ipv6 2>/dev/null)" == "0" ]] && echo "    - '::'")
  allow_from:
    - 127.0.0.0/8
    - '::1/128'
$(printf "    - '%s'\n" $var_allow_from)
dnssec:
  validation: process
recursor:
  include_dir: /etc/powerdns/recursor.d
EOF
  systemctl enable -q pdns-recursor
  systemctl restart pdns-recursor
  msg_ok "Configured PowerDNS Recursor"
}

setup_alpine() {
  msg_info "Installing PowerDNS Recursor"
  $STD apk add --no-cache pdns-recursor pdns-recursor-openrc
  msg_ok "Installed PowerDNS Recursor"

  msg_info "Configuring PowerDNS Recursor"
  mkdir -p /etc/pdns/recursor.d
  cat <<EOF >/etc/pdns/recursor.yml
incoming:
  listen:
    - 0.0.0.0
$([[ "$(cat /proc/sys/net/ipv6/conf/lo/disable_ipv6 2>/dev/null)" == "0" ]] && echo "    - '::'")
  allow_from:
    - 127.0.0.0/8
    - '::1/128'
$(printf "    - '%s'\n" $var_allow_from)
dnssec:
  validation: process
recursor:
  daemon: true
  setgid: recursor
  setuid: recursor
  include_dir: /etc/pdns/recursor.d
EOF
  $STD rc-update add pdns-recursor default
  $STD rc-service pdns-recursor start
  msg_ok "Configured PowerDNS Recursor"
}

run_os_setup

motd_ssh
customize
cleanup_lxc
