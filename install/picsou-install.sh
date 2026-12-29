#!/usr/bin/env bash

# Copyright (c) 2021-2026 community-scripts ORG
# Author: HandyS11
# License: MIT | https://github.com/community-scripts/DevScripts/raw/main/LICENSE
# Source: https://github.com/Picsou-Finance/picsou-finance

source /dev/stdin <<<"$FUNCTIONS_FILE_PATH"
color
verb_ip6
catch_errors
setting_up_container
network_check
update_os

download_gpg_key "https://packages.mozilla.org/apt/repo-signing-key.gpg" "/etc/apt/keyrings/packages.mozilla.org.gpg"
verify_gpg_fingerprint "/etc/apt/keyrings/packages.mozilla.org.gpg" "35BAA0B33E9EB396F59CA838C0BA5CE6DC6315A3"
setup_deb822_repo "mozilla" "/etc/apt/keyrings/packages.mozilla.org.gpg" "https://packages.mozilla.org/apt" "mozilla" "main"

msg_info "Installing Dependencies"
$STD apt install -y \
  at-spi2-core \
  build-essential \
  dbus \
  firefox \
  fonts-dejavu \
  fonts-liberation \
  gir1.2-atspi-2.0 \
  matchbox-window-manager \
  python3-gi \
  tigervnc-standalone-server \
  xvfb
msg_ok "Installed Dependencies"

PG_VERSION="16" setup_postgresql
PG_DB_NAME="picsou" PG_DB_USER="picsou" setup_postgresql_db
RUST_PROFILE="minimal" setup_rust
NODE_VERSION="24" NODE_MODULE="bun" setup_nodejs
PYTHON_VERSION="3.12" setup_uv
fetch_and_deploy_gh_release "picsou" "Picsou-Finance/picsou-finance" "tarball"

msg_info "Building Picsou"
cd /opt/picsou/frontend
$STD bun install --frozen-lockfile
$STD bun run build
cd /opt/picsou/backend-rs
CARGO_PROFILE_RELEASE_CODEGEN_UNITS=16 $STD cargo build --release --locked --bin picsou
cp target/release/picsou /opt/picsou/picsou
rm -rf /opt/picsou/backend-rs/target /opt/picsou/frontend/node_modules
msg_ok "Built Picsou"

msg_info "Setting up Bank Sidecars"
$STD uv venv --clear --python 3.12 /opt/picsou-sidecars/chromium
$STD uv venv --clear --python 3.12 /opt/picsou-sidecars/camoufox
$STD uv venv --clear --python 3.12 /opt/picsou-sidecars/python
$STD uv pip install --python /opt/picsou-sidecars/chromium/bin/python -r /opt/picsou/services/base/requirements.txt -r /opt/picsou/services/base/requirements-chromium.txt
$STD uv pip install --python /opt/picsou-sidecars/camoufox/bin/python -r /opt/picsou/services/base/requirements.txt -r /opt/picsou/services/base/targets/camoufox/requirements.txt
$STD uv pip install --python /opt/picsou-sidecars/python/bin/python -r /opt/picsou/services/base/requirements.txt
PLAYWRIGHT_BROWSERS_PATH=/opt/picsou-sidecars/ms-playwright $STD /opt/picsou-sidecars/chromium/bin/playwright install --with-deps --only-shell chromium
$STD /opt/picsou-sidecars/camoufox/bin/playwright install-deps firefox
XDG_CACHE_HOME=/opt/picsou-sidecars/cache $STD /opt/picsou-sidecars/camoufox/bin/python /opt/picsou/services/base/pin_camoufox.py
msg_ok "Set up Bank Sidecars"

msg_info "Configuring Picsou"
mkdir -p /opt/picsou_data/{keys,revolut-profiles,amex-profiles}
cat <<EOF >/opt/picsou_data/.env
SPRING_PROFILES_ACTIVE=prod
SPRING_DATASOURCE_URL=jdbc:postgresql://127.0.0.1:5432/picsou
SPRING_DATASOURCE_USERNAME=picsou
SPRING_DATASOURCE_PASSWORD=${PG_DB_PASS}
PICSOU_SECRETS_DIR=/opt/picsou_data/.secrets
ENABLEBANKING_PRIVATE_KEY_PATH=/opt/picsou_data/keys/enablebanking-private.pem
SPA_LOCATION=/opt/picsou/frontend/dist
APP_NATIVE_SIDECARS=true
APP_SIDECAR_API_KEY=$(openssl rand -hex 32)
APP_STARTUP_SYNC_ENABLED=false
APP_VERSION=$(cat ~/.picsou)
EOF
chmod 600 /opt/picsou_data/.env
msg_ok "Configured Picsou"

msg_info "Creating Services"
native=$(sed -n '/^pub const NATIVE_SIDECAR_SERVICES/,/^];/s/^ *"\(.*\)",$/\1/p' /opt/picsou/backend-rs/src/config.rs)
while IFS=$'\t' read -r name var _ url; do
  [[ -f /opt/picsou/services/${name}/Dockerfile ]] || continue
  base=$(sed -n 's/^ARG SIDECAR_BASE=picsou-sidecar-//p' /opt/picsou/services/${name}/Dockerfile)
  grep -qx "$name" <<<"$native" && continue
  [[ -f /opt/picsou/services/${name}/requirements.txt ]] && $STD uv pip install --python /opt/picsou-sidecars/${base}/bin/python -r /opt/picsou/services/${name}/requirements.txt
  launcher=""
  [[ "$base" == "camoufox" ]] && launcher="/bin/sh /opt/picsou/services/base/entrypoint.sh "
  cat <<EOF >/etc/systemd/system/picsou-${name}.service
[Unit]
Description=Picsou ${name} sidecar
After=network.target

[Service]
Type=simple
WorkingDirectory=/opt/picsou/services/${name}
EnvironmentFile=/opt/picsou_data/.env
Environment=PYTHONPATH=/opt/picsou/services/base
Environment=PICSOU_SIDECAR_BASE=sidecar-${base}
Environment=PLAYWRIGHT_BROWSERS_PATH=/opt/picsou-sidecars/ms-playwright
Environment=XDG_CACHE_HOME=/opt/picsou-sidecars/cache
Environment=REVOLUT_PROFILES_DIR=/opt/picsou_data/revolut-profiles
Environment=AMEX_PROFILES_DIR=/opt/picsou_data/amex-profiles
BindReadOnlyPaths=-/opt/picsou/services/${name}/firefox-policies.json:/etc/firefox/policies/policies.json
Environment=XVFB_DISPLAY=:${url##*:}
Environment=XVFB_SCREEN=$(sed -n 's/.*XVFB_SCREEN=\([0-9x]*\).*/\1/p' /opt/picsou/services/${name}/Dockerfile)
ExecStart=${launcher}/opt/picsou-sidecars/${base}/bin/uvicorn main:app --host 127.0.0.1 --port ${url##*:} --timeout-keep-alive 65
Restart=on-failure
RestartSec=5

[Install]
WantedBy=multi-user.target
EOF
  cat <<EOF >>/opt/picsou_data/.env
${var}=http://127.0.0.1:${url##*:}
EOF
done </opt/picsou/backend-rs/src/sidecars.tsv
systemctl enable -q --now /etc/systemd/system/picsou-*-auth.service
cat <<EOF >/etc/systemd/system/picsou.service
[Unit]
Description=Picsou
After=network.target postgresql.service
Requires=postgresql.service

[Service]
Type=simple
WorkingDirectory=/opt/picsou_data
EnvironmentFile=/opt/picsou_data/.env
ExecStart=/opt/picsou/picsou
Restart=on-failure
RestartSec=5

[Install]
WantedBy=multi-user.target
EOF
systemctl enable -q --now picsou
msg_ok "Created Services"

motd_ssh
customize
cleanup_lxc
