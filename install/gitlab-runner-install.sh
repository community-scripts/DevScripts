#!/usr/bin/env bash

# Copyright (c) 2021-2026 community-scripts ORG
# Author: David Kuder (darknesshyper)
# License: MIT | https://github.com/community-scripts/DevScripts/raw/main/LICENSE
# Source: https://gitlab.com/gitlab-org/gitlab-runner

source /dev/stdin <<<"$FUNCTIONS_FILE_PATH"
color
verb_ip6
catch_errors
setting_up_container
network_check
update_os

if [[ -z "${var_gitlab_url:-}" ]]; then
  read -r -p "${TAB3}GitLab instance URL (default: https://gitlab.com): " var_gitlab_url || true
fi
var_gitlab_url="${var_gitlab_url:-https://gitlab.com}"

if [[ -z "${var_gitlab_runner_token:-}" ]]; then
  read -r -p "${TAB3}GitLab Runner authentication token (glrt-...): " var_gitlab_runner_token || true
fi
if [[ -z "${var_gitlab_runner_token:-}" ]]; then
  msg_error "No GitLab Runner authentication token provided. Cannot continue."
  exit 64
fi

msg_info "Installing Dependencies"
$STD apt install -y git
msg_ok "Installed Dependencies"

setup_deb822_repo \
  "gitlab-runner" \
  "https://packages.gitlab.com/runner/gitlab-runner/gpgkey" \
  "https://packages.gitlab.com/runner/gitlab-runner/debian" \
  "$(get_os_info codename)" \
  "main"

msg_info "Installing GitLab Runner"
$STD apt install -y gitlab-runner
msg_ok "Installed GitLab Runner"

msg_info "Registering GitLab Runner"
if $STD gitlab-runner register \
  --non-interactive \
  --url "$var_gitlab_url" \
  --token "$var_gitlab_runner_token" \
  --executor "shell"; then
  systemctl restart gitlab-runner
  msg_ok "Registered GitLab Runner"
else
  msg_warn "GitLab Runner registration failed, run 'gitlab-runner register' inside the container"
fi

motd_ssh
customize
cleanup_lxc
