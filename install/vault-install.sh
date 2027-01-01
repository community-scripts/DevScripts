#!/usr/bin/env bash

# Copyright (c) 2021-2026 community-scripts ORG
# Author: Thibaut (Foufou-exe)
# License: MIT | https://github.com/community-scripts/DevScripts/raw/main/LICENSE
# Source: https://developer.hashicorp.com/vault

source /dev/stdin <<<"$FUNCTIONS_FILE_PATH"
color
verb_ip6
catch_errors
setting_up_container
network_check
update_os

setup_deb822_repo \
  "hashicorp" \
  "https://apt.releases.hashicorp.com/gpg" \
  "https://apt.releases.hashicorp.com" \
  "$(get_os_info codename)" \
  "main"

msg_info "Installing Vault"
$STD apt install -y vault
msg_ok "Installed Vault"

create_self_signed_cert "vault"

msg_info "Configuring Vault"
chown -R vault:vault /etc/ssl/vault
cat <<EOF >/etc/vault.d/vault.hcl
ui            = true
disable_mlock = true
api_addr      = "https://${LOCAL_IP}:8200"

storage "file" {
  path = "/opt/vault/data"
}

listener "tcp" {
  address       = "0.0.0.0:8200"
  tls_cert_file = "/etc/ssl/vault/vault.crt"
  tls_key_file  = "/etc/ssl/vault/vault.key"
}
EOF
cat <<EOF >/etc/profile.d/vault.sh
export VAULT_ADDR=https://127.0.0.1:8200
export VAULT_CACERT=/etc/ssl/vault/vault.crt
EOF
systemctl enable -q --now vault
msg_ok "Configured Vault"

motd_ssh
customize
cleanup_lxc
