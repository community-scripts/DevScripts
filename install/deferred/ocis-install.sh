#!/usr/bin/env bash

# Copyright (c) 2021-2026 community-scripts ORG
# Author: MickLesk (CanbiZ)
# License: MIT | https://github.com/community-scripts/DevScripts/raw/main/LICENSE
# Source: https://doc.owncloud.com/ocis/ | Github: https://github.com/owncloud/ocis

source /dev/stdin <<<"$FUNCTIONS_FILE_PATH"
color
verb_ip6
catch_errors
setting_up_container
network_check
update_os

msg_info "Installing Dependencies"
$STD apt-get install -y \
  build-essential \
  make \
  git
msg_ok "Installed Dependencies"

## WIP - only protoype with git call

setup_go
NODE_VERSION="24" NODE_MODULE="pnpm" setup_nodejs

msg_info "Setup ocis"
cd /opt
git clone https://github.com/owncloud/ocis
cd /opt/ocis
make generate
make -C ocis build
#./ocis/bin/ocis init
#IDM_CREATE_DEMO_USERS=true ./ocis/bin/ocis server
msg_ok "Setup ocis"

motd_ssh
customize

msg_info "Cleaning up"
$STD apt-get -y autoremove
$STD apt-get -y autoclean
msg_ok "Cleaned"
