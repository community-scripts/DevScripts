#!/usr/bin/env bash

# Copyright (c) 2021-2026 community-scripts ORG
# Author: HandyS11
# License: MIT | https://github.com/community-scripts/DevScripts/raw/main/LICENSE
# Source: https://github.com/siteboon/claudecodeui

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

NODE_VERSION="26" setup_nodejs

AGENT_PACKAGES=()
IFS=',' read -ra AGENTS <<<"${var_cloudcli_agents:-claude}"
for agent in "${AGENTS[@]}"; do
  agent="${agent// /}"
  case "${agent,,}" in
  "") ;;
  claude) AGENT_PACKAGES+=("@anthropic-ai/claude-code") ;;
  codex) AGENT_PACKAGES+=("@openai/codex") ;;
  opencode) AGENT_PACKAGES+=("opencode-ai") ;;
  *)
    msg_error "Unknown AI tool '${agent}' in var_cloudcli_agents. Choose from: claude, codex, opencode."
    exit 1
    ;;
  esac
done
if [[ ${#AGENT_PACKAGES[@]} -eq 0 ]]; then
  msg_error "var_cloudcli_agents lists no AI tool. Choose from: claude, codex, opencode."
  exit 1
fi

msg_info "Installing CloudCLI and AI Tools"
$STD npm install -g @cloudcli-ai/cloudcli "${AGENT_PACKAGES[@]}"
msg_ok "Installed CloudCLI and AI Tools"

msg_info "Creating Service"
cat <<EOF >/etc/systemd/system/cloudcli.service
[Unit]
Description=CloudCLI
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
User=root
WorkingDirectory=/root
# Allows Claude Code's skip-permissions mode as root inside the LXC.
Environment=IS_SANDBOX=1
# Chrome refuses to run as root with its sandbox on: lets the Playwright MCP server launch it.
Environment=PLAYWRIGHT_MCP_SANDBOX=false
Environment=NODE_ENV=production
Environment=PATH=/root/.local/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
ExecStart=/usr/bin/cloudcli start
Restart=on-failure
RestartSec=5

[Install]
WantedBy=multi-user.target
EOF
systemctl enable -q --now cloudcli
msg_ok "Created Service"

motd_ssh
customize
cleanup_lxc
