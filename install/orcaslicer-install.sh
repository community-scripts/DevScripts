#!/usr/bin/env bash

# Copyright (c) 2021-2026 community-scripts ORG
# Author: Estcool9
# License: MIT | https://github.com/community-scripts/DevScripts/raw/main/LICENSE
# Source: https://github.com/OrcaSlicer/OrcaSlicer

source /dev/stdin <<<"$FUNCTIONS_FILE_PATH"
color
verb_ip6
catch_errors
setting_up_container
network_check
update_os

msg_info "Installing OrcaSlicer dependencies"
$STD apt install -y ca-certificates file libasound2t64 libdbus-1-3 libfontconfig1 \
  libfreetype6 libglib2.0-0 libgl1 libgtk-3-0 libopengl0 libsm6 \
  libwebkit2gtk-4.1-0 libx11-6 libx11-xcb1 libxcb-render0 libxcb1 \
  libxext6 libxfixes3 libxi6 libxrandr2 libxrender1 libxtst6 xauth xz-utils xvfb
msg_ok "Installed OrcaSlicer dependencies"

fetch_and_deploy_gh_release "orcaslicer" "OrcaSlicer/OrcaSlicer" "singlefile" "latest" "/opt/orcaslicer" "OrcaSlicer_Linux_AppImage_Ubuntu2404_$(arch_resolve V aarch64_V)*.AppImage"
install -m 0644 ~/.orcaslicer /opt/orcaslicer/version
mkdir -p /opt/orcaslicer_data /var/lib/orcaslicer/jobs /var/lib/orcaslicer/.config
chmod 700 /opt/orcaslicer_data /var/lib/orcaslicer

msg_info "Extracting OrcaSlicer"
cd /opt/orcaslicer
./orcaslicer --appimage-extract >/dev/null
mv squashfs-root rootfs
msg_ok "Extracted OrcaSlicer"

PYTHON_VERSION="3.13" setup_uv
msg_info "Installing OrcaSlicer MCP dependencies"
$STD uv venv --python 3.13 /opt/orcaslicer/.venv
$STD uv pip install --python /opt/orcaslicer/.venv/bin/python "mcp>=1.20,<2"
msg_ok "Installed OrcaSlicer MCP dependencies"

fetch_and_deploy_gh_release "orcaslicer-mcp" "Estcool9/orcaslicer-mcp" "tarball" "latest" "/opt/orcaslicer-mcp"
install -m 0644 /opt/orcaslicer-mcp/server.py /opt/orcaslicer-mcp/build_profiles.py /opt/orcaslicer/

msg_info "Installing Bambu Lab X1 Carbon profiles"
$STD /opt/orcaslicer/.venv/bin/python /opt/orcaslicer/build_profiles.py "$(cat ~/.orcaslicer)"
msg_ok "Installed Bambu Lab X1 Carbon profiles"

msg_info "Configuring Nextcloud WebDAV"
cat <<EOF >/opt/orcaslicer_data/.env
NC_URL=${var_nextcloud_url:-}
NC_USER=${var_nextcloud_user:-}
NC_PASS=${var_nextcloud_password:-}
NC_INPUT_DIR=${var_nextcloud_input_dir:-STL}
NC_OUTPUT_DIR=${var_nextcloud_output_dir:-3MF_PRET_A_IMPRIMER}
EOF
chmod 600 /opt/orcaslicer_data/.env
unset var_nextcloud_password
msg_ok "Configured Nextcloud WebDAV"

msg_info "Installing OrcaSlicer MCP service"
cat <<'EOF' >/etc/systemd/system/orcaslicer-mcp.service
[Unit]
Description=OrcaSlicer MCP service for Bambu Lab X1 Carbon
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
User=root
WorkingDirectory=/var/lib/orcaslicer
Environment=HOME=/var/lib/orcaslicer
Environment=XDG_CONFIG_HOME=/var/lib/orcaslicer/.config
EnvironmentFile=/opt/orcaslicer_data/.env
ExecStart=/usr/bin/xvfb-run -a /opt/orcaslicer/.venv/bin/python /opt/orcaslicer/server.py
Restart=on-failure
RestartSec=5
TimeoutStopSec=30
NoNewPrivileges=true
PrivateTmp=true
ProtectSystem=full
ProtectHome=true
ReadWritePaths=/var/lib/orcaslicer /opt/orcaslicer_data
UMask=0077

[Install]
WantedBy=multi-user.target
EOF
systemctl daemon-reload
systemctl enable -q --now orcaslicer-mcp
msg_ok "Installed OrcaSlicer MCP service"

motd_ssh
customize
cleanup_lxc
