#!/usr/bin/env bash

# Copyright (c) 2021-2026 community-scripts ORG
# Author: Andrew Pirone (a-pir1)
# License: MIT | https://github.com/community-scripts/DevScripts/raw/main/LICENSE
# Source: https://code.claude.com/docs | Github: https://github.com/anthropics/claude-code

source /dev/stdin <<<"$FUNCTIONS_FILE_PATH"
color
verb_ip6
catch_errors
setting_up_container
network_check
update_os

msg_info "Installing Dependencies"
$STD apt install -y git
msg_ok "Installed Dependencies"

msg_info "Installing Claude Code"
download_gpg_key "https://downloads.claude.ai/keys/claude-code.asc" "/usr/share/keyrings/claude-code.gpg" "dearmor"
verify_gpg_fingerprint "/usr/share/keyrings/claude-code.gpg" "31DDDE24DDFAB679F42D7BD2BAA929FF1A7ECACE"
setup_deb822_repo \
  "claude-code" \
  "/usr/share/keyrings/claude-code.gpg" \
  "https://downloads.claude.ai/claude-code/apt/stable" \
  "stable" \
  "main"
$STD apt install -y claude-code
msg_ok "Installed Claude Code"

motd_ssh
customize
cleanup_lxc
