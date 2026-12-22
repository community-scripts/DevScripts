#!/usr/bin/env bash

# Copyright (c) 2021-2026 community-scripts ORG
# Author: MickLesk (CanbiZ)
# License: MIT | https://github.com/community-scripts/DevScripts/raw/main/LICENSE
# Source: https://github.com/ggml-org/llama.cpp

source /dev/stdin <<<"$FUNCTIONS_FILE_PATH"
color
verb_ip6
catch_errors
setting_up_container
network_check
update_os

msg_info "Installing Dependencies"
$STD apt install -y \
  libgomp1 \
  libvulkan1 \
  mesa-vulkan-drivers
msg_ok "Installed Dependencies"

setup_hwaccel

GH_INCLUDE_PRERELEASE=1 fetch_and_deploy_gh_release "llama-cpp" "ggml-org/llama.cpp" "prebuild" "latest" "/opt/llama-cpp" "llama-*-bin-ubuntu-vulkan-$(arch_resolve "x64" "arm64").tar.gz" "b"

msg_info "Configuring llama.cpp"
mkdir -p /opt/llama-cpp_data/{models,cache}
cat <<EOF >/opt/llama-cpp_data/.env
LLAMA_ARG_HOST=0.0.0.0
LLAMA_ARG_PORT=9931
LLAMA_API_KEY=${var_api_key:-$(random_password 32)}
LLAMA_ARG_MODELS_DIR=/opt/llama-cpp_data/models
LLAMA_CACHE=/opt/llama-cpp_data/cache
EOF
chmod 600 /opt/llama-cpp_data/.env
msg_ok "Configured llama.cpp"

msg_info "Creating Service"
cat <<EOF >/etc/systemd/system/llama-cpp.service
[Unit]
Description=llama.cpp Server
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
WorkingDirectory=/opt/llama-cpp_data
EnvironmentFile=/opt/llama-cpp_data/.env
ExecStart=/opt/llama-cpp/llama-server
Restart=on-failure
RestartSec=5

[Install]
WantedBy=multi-user.target
EOF
systemctl enable -q --now llama-cpp
msg_ok "Created Service"

motd_ssh
customize
cleanup_lxc
