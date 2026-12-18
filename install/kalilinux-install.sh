#!/usr/bin/env bash

# Copyright (c) 2021-2026 community-scripts ORG
# Author: MickLesk (CanbiZ)
# License: MIT | https://github.com/community-scripts/DevScripts/raw/main/LICENSE
# Source: https://www.kali.org/

source /dev/stdin <<<"$FUNCTIONS_FILE_PATH"
color
verb_ip6
catch_errors
setting_up_container
network_check
update_os

msg_info "Installing Base Dependencies"
$STD apt install -y curl wget ca-certificates procps
msg_ok "Installed Base Dependencies"

msg_info "Installing Kali Linux Top 10 Tools"
$STD apt install -y kali-tools-top10
msg_ok "Installed Kali Linux Top 10 Tools"

motd_ssh
customize
cleanup_lxc
