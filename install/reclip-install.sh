#!/usr/bin/env bash

# Copyright (c) 2021-2026 community-scripts ORG
# Author: Wesley Werneck (uelei)
# License: MIT | https://github.com/community-scripts/DevScripts/raw/main/LICENSE
# Source: https://github.com/averygan/reclip

source /dev/stdin <<<"$FUNCTIONS_FILE_PATH"
color
verb_ip6
catch_errors
setting_up_container
network_check
update_os

setup_ffmpeg
PYTHON_VERSION="3.12" setup_uv
fetch_and_deploy_gh_release "deno" "denoland/deno" "prebuild" "latest" "/usr/local/bin" "deno-$(arch_resolve "x86_64" "aarch64")-unknown-linux-gnu.zip"
fetch_and_deploy_gh_branch "reclip" "averygan/reclip" "main"

msg_info "Installing Reclip"
cd /opt/reclip || exit 1
$STD uv venv --python 3.12 .venv
$STD uv pip install --python .venv/bin/python -r requirements.txt "yt-dlp[default]" gunicorn
mkdir -p /opt/reclip/downloads
cat <<EOF >/etc/reclip.env
HOST=0.0.0.0
PORT=8899
EOF
msg_ok "Installed Reclip"

msg_info "Creating Reclip Service"
# Jobs are stored in memory, so all requests must reach the same worker.
cat <<EOF >/etc/systemd/system/reclip.service
[Unit]
Description=Reclip Media Downloader
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
User=root
WorkingDirectory=/opt/reclip
EnvironmentFile=/etc/reclip.env
Environment=PATH=/opt/reclip/.venv/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
Environment=PYTHONUNBUFFERED=1
Environment=PYTHONDONTWRITEBYTECODE=1
ExecStart=/opt/reclip/.venv/bin/gunicorn --bind \${HOST}:\${PORT} --workers 1 --threads 4 --timeout 600 --access-logfile - app:app
Restart=on-failure
RestartSec=5

[Install]
WantedBy=multi-user.target
EOF
systemctl enable -q --now reclip
msg_ok "Created Reclip Service"

motd_ssh
customize
cleanup_lxc
