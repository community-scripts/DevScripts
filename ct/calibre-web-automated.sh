#!/usr/bin/env bash
_CS_DEFAULT_URL="https://raw.githubusercontent.com/community-scripts/DevScripts/main"
_cs_boot="${COMMUNITY_SCRIPTS_CORE_DIR:-$(dirname "${BASH_SOURCE[0]}")/../../core}/core/build.func"
source "$_cs_boot" 2>/dev/null || source <(curl -fsSL "${COMMUNITY_SCRIPTS_CORE_URL:-https://raw.githubusercontent.com/community-scripts/core/main}/core/build.func")

# Copyright (c) 2021-2026 community-scripts ORG
# Author: Lars Zimmermann (larszi)
# License: MIT | https://github.com/community-scripts/DevScripts/raw/main/LICENSE
# Source: https://github.com/crocodilestick/Calibre-Web-Automated

APP="Calibre-Web-Automated"
var_tags="${var_tags:-media;books}"
var_cpu="${var_cpu:-2}"
var_ram="${var_ram:-2048}"
var_disk="${var_disk:-10}"
var_os="${var_os:-debian}"
var_version="${var_version:-13}"
var_unprivileged="${var_unprivileged:-1}"
#var_arm64="${var_arm64:-no}" # unset = ask the user; set yes/no only when verified

header_info "$APP"
variables
color
catch_errors

function update_script() {
  header_info
  check_container_storage
  check_container_resources

  if [[ ! -d /opt/calibre-web-automated ]]; then
    msg_error "No Calibre-Web-Automated Installation Found!"
    exit
  fi

  STOPPED=0
  UPDATED=0

  if check_for_gh_release "kepubify" "pgaskin/kepubify"; then
    fetch_and_deploy_gh_release "kepubify" "pgaskin/kepubify" "singlefile" "latest" "/usr/bin" "kepubify-linux-$(arch_resolve "64bit" "arm64")"
    cat <<EOF >/app/KEPUBIFY_RELEASE
v$(cat ~/.kepubify)
EOF
    UPDATED=1
  fi

  if check_for_gh_release "calibre" "kovidgoyal/calibre"; then
    if [[ "$STOPPED" -eq 0 ]]; then
      msg_info "Stopping Calibre-Web-Automated"
      systemctl stop calibre-web-automated calibre-web-automated-ingest calibre-web-automated-metadata calibre-web-automated-checksums
      msg_ok "Stopped Calibre-Web-Automated"
      STOPPED=1
    fi

    CLEAN_INSTALL=1 fetch_and_deploy_gh_release "calibre" "kovidgoyal/calibre" "prebuild" "latest" "/opt/calibre" "calibre-*-$(arch_resolve "x86_64" "arm64").txz"

    msg_info "Configuring Calibre"
    $STD /opt/calibre/calibre_postinstall
    cat <<EOF >/CALIBRE_RELEASE
$(cat ~/.calibre)
EOF
    msg_ok "Configured Calibre"
    UPDATED=1
  fi

  if check_for_gh_release "calibre-web-automated" "crocodilestick/Calibre-Web-Automated"; then
    if [[ "$STOPPED" -eq 0 ]]; then
      msg_info "Stopping Calibre-Web-Automated"
      systemctl stop calibre-web-automated calibre-web-automated-ingest calibre-web-automated-metadata calibre-web-automated-checksums
      msg_ok "Stopped Calibre-Web-Automated"
      STOPPED=1
    fi

    PYTHON_VERSION="3.13" setup_uv

    CLEAN_INSTALL=1 fetch_and_deploy_gh_release "calibre-web-automated" "crocodilestick/Calibre-Web-Automated" "tarball" "latest" "/opt/calibre-web-automated"

    msg_info "Updating Calibre-Web-Automated"
    $STD uv venv --python 3.13 /opt/calibre-web-automated/.venv
    $STD uv pip install --python /opt/calibre-web-automated/.venv/bin/python -r /opt/calibre-web-automated/requirements.txt "pyOpenSSL>=24.2.1" "bibtexparser<2.0.0"
    $STD bash /opt/calibre-web-automated/scripts/compile_translations.sh
    cp /opt/calibre-web-automated/root/defaults/policy.xml /etc/ImageMagick-7/policy.xml
    cd /opt/calibre-web-automated/koreader/plugins || exit
    PLUGIN_DIGEST=$(find cwasync.koplugin -type f \( -name "*.lua" -o -name "*.json" \) | sort | xargs sha256sum | sha256sum | cut -d' ' -f1)
    cat <<EOF >"cwasync.koplugin/${PLUGIN_DIGEST}.digest"
Plugin files digest: ${PLUGIN_DIGEST}
Build date: $(date)
Files included:
$(find cwasync.koplugin -type f \( -name "*.lua" -o -name "*.json" \) | sort)
EOF
    $STD zip -r /opt/calibre-web-automated/cps/static/koplugin.zip cwasync.koplugin/
    cd /opt/calibre-web-automated || exit
    sed -i 's/exec s6-setuidgid.*/:/' /opt/calibre-web-automated/root/etc/s6-overlay/s6-rc.d/cwa-ingest-service/run
    sed -i 's/s6-setuidgid abc //g; s/-o abc -g abc//g' /opt/calibre-web-automated/root/etc/s6-overlay/s6-rc.d/metadata-change-detector/run
    mkdir -p /opt/calibre-web-automated/cps/cache
    ln -sfn /opt/calibre-web-automated_data/metadata_change_logs /opt/calibre-web-automated/metadata_change_logs
    ln -sfn /opt/calibre-web-automated_data/metadata_temp /opt/calibre-web-automated/metadata_temp
    cat <<EOF >/app/CWA_RELEASE
v$(cat ~/.calibre-web-automated)
EOF
    msg_ok "Updated Calibre-Web-Automated"
    UPDATED=1
  fi

  if [[ "$STOPPED" -eq 1 ]]; then
    msg_info "Starting Calibre-Web-Automated"
    systemctl start calibre-web-automated calibre-web-automated-ingest calibre-web-automated-metadata calibre-web-automated-checksums
    msg_ok "Started Calibre-Web-Automated"
  fi

  if [[ "$UPDATED" -eq 1 ]]; then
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
echo -e "${GATEWAY}${BGN}http://${IP}:8083${CL}"
