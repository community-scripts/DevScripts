#!/usr/bin/env bash
_CS_DEFAULT_URL="https://raw.githubusercontent.com/community-scripts/DevScripts/main"
_cs_boot="${COMMUNITY_SCRIPTS_CORE_DIR:-$(dirname "${BASH_SOURCE[0]}")/../../core}/core/build.func"
source "$_cs_boot" 2>/dev/null || source <(curl -fsSL "${COMMUNITY_SCRIPTS_CORE_URL:-https://raw.githubusercontent.com/community-scripts/core/main}/core/build.func")
# Copyright (c) 2021-2026 community-scripts ORG
# Author: HandyS11
# License: MIT | https://github.com/community-scripts/DevScripts/raw/main/LICENSE
# Source: https://github.com/Picsou-Finance/picsou-finance

APP="Picsou"
var_tags="${var_tags:-finance;budget}"
var_cpu="${var_cpu:-2}"
var_ram="${var_ram:-5120}"
var_disk="${var_disk:-10}"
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

  if [[ ! -d /opt/picsou ]]; then
    msg_error "No ${APP} Installation Found!"
    exit
  fi

  if check_for_gh_release "picsou" "Picsou-Finance/picsou-finance"; then
    msg_info "Stopping Picsou"
    systemctl stop picsou 'picsou-*-auth.service'
    msg_ok "Stopped Picsou"

    CLEAN_INSTALL=1 fetch_and_deploy_gh_release "picsou" "Picsou-Finance/picsou-finance" "tarball"
    RUST_PROFILE="minimal" setup_rust
    NODE_VERSION="24" NODE_MODULE="bun" setup_nodejs
    PYTHON_VERSION="3.12" setup_uv

    if [[ ! -f /etc/apt/sources.list.d/mozilla.sources ]]; then
      download_gpg_key "https://packages.mozilla.org/apt/repo-signing-key.gpg" "/etc/apt/keyrings/packages.mozilla.org.gpg"
      verify_gpg_fingerprint "/etc/apt/keyrings/packages.mozilla.org.gpg" "35BAA0B33E9EB396F59CA838C0BA5CE6DC6315A3"
      setup_deb822_repo "mozilla" "/etc/apt/keyrings/packages.mozilla.org.gpg" "https://packages.mozilla.org/apt" "mozilla" "main"
    fi
    ensure_dependencies at-spi2-core dbus firefox fonts-dejavu fonts-liberation gir1.2-atspi-2.0 matchbox-window-manager python3-gi tigervnc-standalone-server

    msg_info "Building Picsou"
    cd /opt/picsou/frontend
    $STD bun install --frozen-lockfile
    $STD bun run build
    cd /opt/picsou/backend-rs
    CARGO_PROFILE_RELEASE_CODEGEN_UNITS=16 $STD cargo build --release --locked --bin picsou
    cp target/release/picsou /opt/picsou/picsou
    rm -rf /opt/picsou/backend-rs/target /opt/picsou/frontend/node_modules
    sed -i "s/^APP_VERSION=.*/APP_VERSION=$(cat ~/.picsou)/" /opt/picsou_data/.env
    msg_ok "Built Picsou"

    msg_info "Updating Bank Sidecars"
    $STD uv venv --clear --python 3.12 /opt/picsou-sidecars/chromium
    $STD uv venv --clear --python 3.12 /opt/picsou-sidecars/camoufox
    $STD uv venv --clear --python 3.12 /opt/picsou-sidecars/python
    $STD uv pip install --python /opt/picsou-sidecars/chromium/bin/python -r /opt/picsou/services/base/requirements.txt -r /opt/picsou/services/base/requirements-chromium.txt
    $STD uv pip install --python /opt/picsou-sidecars/camoufox/bin/python -r /opt/picsou/services/base/requirements.txt -r /opt/picsou/services/base/targets/camoufox/requirements.txt
    $STD uv pip install --python /opt/picsou-sidecars/python/bin/python -r /opt/picsou/services/base/requirements.txt
    PLAYWRIGHT_BROWSERS_PATH=/opt/picsou-sidecars/ms-playwright $STD /opt/picsou-sidecars/chromium/bin/playwright install --with-deps --only-shell chromium
    $STD /opt/picsou-sidecars/camoufox/bin/playwright install-deps firefox
    XDG_CACHE_HOME=/opt/picsou-sidecars/cache $STD /opt/picsou-sidecars/camoufox/bin/python /opt/picsou/services/base/pin_camoufox.py
    mkdir -p /opt/picsou_data/amex-profiles
    disabled=$(systemctl list-unit-files 'picsou-*-auth.service' --state=disabled --no-legend | awk '{print $1}' || true)
    rm -f /etc/systemd/system/picsou-*-auth.service /etc/systemd/system/multi-user.target.wants/picsou-*-auth.service
    sed -i '/_AUTH_URL=/d' /opt/picsou_data/.env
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
    systemctl daemon-reload
    for unit in /etc/systemd/system/picsou-*-auth.service; do
      grep -qx "${unit##*/}" <<<"$disabled" || systemctl enable -q --now "${unit##*/}"
    done
    msg_ok "Updated Bank Sidecars"

    msg_info "Starting Picsou"
    systemctl start picsou
    msg_ok "Started Picsou"
    msg_ok "Updated successfully!"
  fi
  exit
}

start
build_container
description

msg_ok "Completed Successfully!\n"
echo -e "${CREATING}${GN}${APP} setup has been successfully initialized!${CL}"
echo -e "${INFO}${YW}Access it using the following URL:${CL}"
echo -e "${GATEWAY}${BGN}http://${IP}:8080${CL}"
