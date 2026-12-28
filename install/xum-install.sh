#!/usr/bin/env bash

# Copyright (c) 2021-2026 community-scripts ORG
# Author: <your-name> (<your-github-user>)
# License: MIT | https://github.com/community-scripts/DevScripts/raw/main/LICENSE
# Source: https://github.com/coder/xum

source /dev/stdin <<<"$FUNCTIONS_FILE_PATH"
color
verb_ip6
catch_errors
setting_up_container
network_check
update_os

msg_info "Installing Dependencies"
$STD apt install -y \
  xvfb \
  xauth \
  fuse3 \
  libfuse2t64 \
  openssl \
  libnspr4 \
  libnss3 \
  libatk1.0-0t64 \
  libatk-bridge2.0-0t64 \
  libcups2t64 \
  libdrm2 \
  libgtk-3-0t64 \
  libgbm1 \
  libx11-xcb1 \
  libxcomposite1 \
  libxdamage1 \
  libxrandr2 \
  libxfixes3 \
  libpango-1.0-0 \
  libcairo2 \
  libxkbcommon0 \
  libasound2t64
msg_ok "Installed Dependencies"

fetch_and_deploy_gh_release "xum" "coder/xum" "singlefile" "latest" "/opt/xum" \
  "xum-*-$(arch_resolve "x86_64" "arm64")-linux.AppImage"

msg_info "Setting up Xum"
echo "XUM_SERVER_AUTH_TOKEN=$(openssl rand -hex 24)" >/root/xum.creds
chmod 600 /root/xum.creds
msg_ok "Set up Xum"

msg_info "Creating Service"
cat <<EOF >/etc/systemd/system/xum.service
[Unit]
Description=Xum Server
After=network.target

[Service]
Type=simple
User=root
WorkingDirectory=/root
Environment=HOME=/root
Environment=ELECTRON_DISABLE_SANDBOX=1
EnvironmentFile=/root/xum.creds
ExecStart=/usr/bin/xvfb-run -a /opt/xum/xum server --host 0.0.0.0 --port 3000
Restart=on-failure
RestartSec=5

[Install]
WantedBy=multi-user.target
EOF
systemctl enable -q --now xum
msg_ok "Created Service"

motd_ssh
customize
cleanup_lxc
