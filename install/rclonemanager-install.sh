#!/usr/bin/env bash

# Copyright (c) 2021-2026 community-scripts ORG
# Author: Jorge-Crespo-Celdran
# License: MIT | https://github.com/community-scripts/DevScripts/raw/main/LICENSE
# Source: https://github.com/Zarestia-Dev/rclone-manager

source /dev/stdin <<<"$FUNCTIONS_FILE_PATH"
color
verb_ip6
catch_errors
setting_up_container
network_check
update_os

msg_info "Installing Dependencies"
$STD apt install -y libdbus-1-3 unzip
msg_ok "Installed Dependencies"

fetch_and_deploy_gh_release "rclone-manager" "Zarestia-Dev/rclone-manager" "prebuild" "latest" "/opt/rclone-manager" "rclone-manager-server-*-linux-$(arch_resolve "x64" "arm64").zip" "server-v"
fetch_and_deploy_gh_release "rclone-engine" "rclone/rclone" "prebuild" "latest" "/opt/rclone-engine" "rclone-*-linux-$(arch_resolve "amd64" "arm64").zip"

msg_info "Configuring RClone Manager"
# Use Debian's existing web-service account; file jobs must not run as root.
install -d -m 0750 -o www-data -g www-data /opt/rclone-manager_data
install -d -m 0700 -o www-data -g www-data /opt/rclone-manager_data/{config,cache,logs}
if [[ ! -f /etc/default/rclone-manager ]]; then
  (umask 077; cat <<EOF >/etc/default/rclone-manager
RCLONE_MANAGER_USER=admin
RCLONE_MANAGER_PASS=$(random_password 24)
RCLONE_MANAGER_SECRET=$(random_password 40)
EOF
  )
fi
create_self_signed_cert "rclone-manager"
chgrp www-data /etc/ssl/rclone-manager/rclone-manager.key
chmod 0640 /etc/ssl/rclone-manager/rclone-manager.key
msg_ok "Configured RClone Manager"

msg_info "Creating Service"
cat <<'EOF' >/etc/systemd/system/rclone-manager-server.service
[Unit]
Description=RClone Manager Server
Wants=network-online.target
After=network-online.target

[Service]
User=www-data
Group=www-data
WorkingDirectory=/opt/rclone-manager_data
EnvironmentFile=/etc/default/rclone-manager
Environment=HOME=/opt/rclone-manager_data
Environment=PATH=/opt/rclone-engine:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin
Environment=RCLONE_CONFIG=/opt/rclone-manager_data/config/rclone.conf
ExecStart=/opt/rclone-manager/rclone-manager-server --host 0.0.0.0 --port 8080 --data-dir /opt/rclone-manager_data --cache-dir /opt/rclone-manager_data/cache --logs-dir /opt/rclone-manager_data/logs --tls-cert /etc/ssl/rclone-manager/rclone-manager.crt --tls-key /etc/ssl/rclone-manager/rclone-manager.key
NoNewPrivileges=yes
ProtectSystem=strict
ProtectHome=yes
PrivateTmp=yes
ReadWritePaths=/opt/rclone-manager_data
UMask=0077
Restart=on-failure
RestartSec=5

[Install]
WantedBy=multi-user.target
EOF
systemctl enable -q --now rclone-manager-server
msg_ok "Created Service"

motd_ssh
customize
cleanup_lxc
