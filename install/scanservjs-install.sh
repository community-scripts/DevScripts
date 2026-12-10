#!/usr/bin/env bash

# Copyright (c) 2021-2026 community-scripts ORG
# Author: Nico Wiedemann (EarMaster)
# License: MIT | https://github.com/community-scripts/DevScripts/raw/main/LICENSE
# Source: https://github.com/sbs20/scanservjs

source /dev/stdin <<<"$FUNCTIONS_FILE_PATH"
color
verb_ip6
catch_errors
setting_up_container
network_check
update_os

msg_info "Installing Dependencies"
$STD apt install -y \
  imagemagick \
  ipp-usb \
  sane-airscan \
  sane-utils \
  tesseract-ocr
msg_ok "Installed Dependencies"

NODE_VERSION="22" setup_nodejs

fetch_and_deploy_gh_release "scanservjs" "sbs20/scanservjs" "binary"

msg_info "Starting scanservjs"
systemctl unmask -q scanservjs
systemctl enable -q --now scanservjs
msg_ok "Started scanservjs"

motd_ssh
customize
cleanup_lxc
