#!/usr/bin/env bash
_CS_DEFAULT_URL="https://raw.githubusercontent.com/community-scripts/DevScripts/main"
_cs_boot="${COMMUNITY_SCRIPTS_CORE_DIR:-$(dirname "${BASH_SOURCE[0]}")/../../core}/core/build.func"
source "$_cs_boot" 2>/dev/null || source <(curl -fsSL "${COMMUNITY_SCRIPTS_CORE_URL:-https://raw.githubusercontent.com/community-scripts/core/main}/core/build.func")
# Copyright (c) 2021-2026 community-scripts ORG
# Author: Thibaut (Foufou-exe)
# License: MIT | https://github.com/community-scripts/DevScripts/raw/main/LICENSE
# Source: https://developer.hashicorp.com/vault

APP="Vault"
var_tags="${var_tags:-security;secrets}"
var_cpu="${var_cpu:-1}"
var_ram="${var_ram:-1024}"
var_disk="${var_disk:-4}"
var_os="${var_os:-debian}"
var_version="${var_version:-13}"
#var_arm64="${var_arm64:-no}" # unset = ask the user; set yes/no only when verified
var_unprivileged="${var_unprivileged:-1}"

header_info "$APP"
variables
color
catch_errors

function update_script() {
  header_info
  check_container_storage
  check_container_resources

  if [[ ! -f /etc/vault.d/vault.hcl ]]; then
    msg_error "No ${APP} Installation Found!"
    exit
  fi

  msg_info "Checking for Vault Updates"
  $STD apt update
  msg_ok "Checked for Vault Updates"

  if apt list --upgradable 2>/dev/null | grep '^vault/' >/dev/null; then
    msg_info "Updating Vault"
    upgrade_packages_with_retry "vault"
    msg_ok "Updated Vault"

    msg_info "Restarting Service"
    systemctl daemon-reload
    systemctl restart vault
    msg_ok "Restarted Service"
    msg_warn "Vault is sealed after a restart. Unseal it with your unseal keys."
    msg_ok "Updated successfully!"
  else
    msg_ok "Vault is already up to date"
  fi
  exit
}

start
build_container
description

msg_ok "Completed Successfully!\n"
echo -e "${CREATING}${GN}${APP} setup has been successfully initialized!${CL}"
echo -e "${INFO}${YW}Access it using the following URL:${CL}"
echo -e "${GATEWAY}${BGN}https://${IP}:8200${CL}"
echo -e "${INFO}${YW}Initialize Vault in the web UI and keep the unseal keys and root token safe.${CL}"
