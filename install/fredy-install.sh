#!/usr/bin/env bash

# Copyright (c) 2021-2026 community-scripts ORG
# Author: David Kuder (darknesshyper)
# License: MIT | https://github.com/community-scripts/DevScripts/raw/main/LICENSE
# Source: https://github.com/orangecoding/fredy

source /dev/stdin <<<"$FUNCTIONS_FILE_PATH"
color
verb_ip6
catch_errors
setting_up_container
network_check
update_os

msg_info "Installing Dependencies"
$STD apt install -y \
  xz-utils \
  libatomic1 \
  libasound2t64 \
  libatk-bridge2.0-0t64 \
  libatk1.0-0t64 \
  libcups2t64 \
  libdbus-1-3 \
  libdrm2 \
  libegl1 \
  libgbm1 \
  libgtk-3-0t64 \
  libnspr4 \
  libnss3 \
  libx11-xcb1 \
  libxcomposite1 \
  libxdamage1 \
  libxrandr2 \
  xdg-utils \
  fonts-liberation \
  fonts-noto-color-emoji \
  fonts-freefont-ttf \
  fonts-unifont \
  fonts-ipafont-gothic \
  fonts-wqy-zenhei \
  fonts-tlwg-loma-otf \
  python3 \
  make \
  g++
msg_ok "Installed Dependencies"

NODE_VERSION="24" NODE_MODULE="yarn" setup_nodejs

fetch_and_deploy_gh_release "fredy" "orangecoding/fredy" "tarball"

msg_info "Setting up Application"
cd /opt/fredy
$STD yarn --frozen-lockfile
$STD yarn build:frontend
msg_ok "Set up Application"

msg_info "Creating Service"
cat <<EOF >/etc/systemd/system/fredy.service
[Unit]
Description=Fredy Service
After=network.target

[Service]
Type=simple
User=root
WorkingDirectory=/opt/fredy
ExecStart=/usr/bin/yarn run start:backend
Restart=on-failure
RestartSec=5

[Install]
WantedBy=multi-user.target
EOF
systemctl enable -q --now fredy
msg_ok "Created Service"

motd_ssh
customize
cleanup_lxc
