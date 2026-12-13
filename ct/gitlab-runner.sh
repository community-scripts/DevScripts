#!/usr/bin/env bash
_CS_DEFAULT_URL="https://raw.githubusercontent.com/community-scripts/DevScripts/main"
_cs_boot="${COMMUNITY_SCRIPTS_CORE_DIR:-$(dirname "${BASH_SOURCE[0]}")/../../core}/core/build.func"
source "$_cs_boot" 2>/dev/null || source <(curl -fsSL "${COMMUNITY_SCRIPTS_CORE_URL:-https://raw.githubusercontent.com/community-scripts/core/main}/core/build.func")

# Copyright (c) 2021-2026 community-scripts ORG
# Author: David Kuder (darknesshyper)
# License: MIT | https://github.com/community-scripts/DevScripts/raw/main/LICENSE
# Source: https://gitlab.com/gitlab-org/gitlab-runner

APP="GitLab-Runner"
var_tags="${var_tags:-ci;gitlab}"
var_cpu="${var_cpu:-2}"
var_ram="${var_ram:-2048}"
var_disk="${var_disk:-8}"
var_os="${var_os:-debian}"
var_version="${var_version:-13}"
#var_arm64="${var_arm64:-no}" # unset = ask the user; set yes/no only when verified
var_unprivileged="${var_unprivileged:-1}"

export var_gitlab_url="${var_gitlab_url:-}"
export var_gitlab_runner_token="${var_gitlab_runner_token:-}"

header_info "$APP"
variables
color
catch_errors

function update_script() {
  header_info
  check_container_storage
  check_container_resources

  if [[ ! -f /etc/gitlab-runner/config.toml ]]; then
    msg_error "No ${APP} Installation Found!"
    exit
  fi

  msg_info "Updating GitLab Runner"
  $STD apt update
  $STD apt install -y gitlab-runner
  msg_ok "Updated GitLab Runner"

  msg_info "Restarting GitLab Runner"
  systemctl restart gitlab-runner
  msg_ok "Restarted GitLab Runner"
  msg_ok "Updated successfully!"
  exit
}

if [[ -n "${mode:-}" && -z "${var_gitlab_runner_token:-}" ]]; then
  msg_error "var_gitlab_runner_token is required for unattended GitLab Runner installs."
  exit 64
fi

start
build_container
description

msg_ok "Completed Successfully!\n"
echo -e "${CREATING}${GN}${APP} setup has been successfully initialized!${CL}"
echo -e "${INFO}${YW}Check your GitLab instance under Settings > CI/CD > Runners for the new runner.${CL}"
