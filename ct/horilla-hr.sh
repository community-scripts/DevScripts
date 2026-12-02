#!/usr/bin/env bash
_CS_DEFAULT_URL="https://raw.githubusercontent.com/community-scripts/DevScripts/main"
_cs_boot="${COMMUNITY_SCRIPTS_CORE_DIR:-$(dirname "${BASH_SOURCE[0]}")/../../core}/core/build.func"
source "$_cs_boot" 2>/dev/null || source <(curl -fsSL "${COMMUNITY_SCRIPTS_CORE_URL:-https://raw.githubusercontent.com/community-scripts/core/main}/core/build.func")

# Copyright (c) 2021-2026 community-scripts ORG
# Author: Davor Ornik (davorornik)
# License: MIT | https://github.com/community-scripts/DevScripts/raw/main/LICENSE
# Source: https://github.com/horilla/horilla-hr

APP="Horilla-HR"
var_tags="${var_tags:-hr;business;erp;django}"
var_cpu="${var_cpu:-2}"
var_ram="${var_ram:-4096}"
var_disk="${var_disk:-12}"
var_os="${var_os:-debian}"
var_version="${var_version:-13}"
var_arm64="${var_arm64:-yes}"
var_unprivileged="${var_unprivileged:-1}"
var_testurl="${var_testurl:-https://github.com/community-scripts/DevScripts/issues/2772}"

header_info "$APP"
variables
color
catch_errors

function update_script() {
  header_info
  check_container_storage
  check_container_resources

  if [[ ! -d /opt/horilla ]]; then
    msg_error "No ${APP} Installation Found!"
    exit
  fi

  if check_for_gh_release "horilla" "horilla/horilla-hr"; then
    msg_info "Stopping Horilla HR"
    systemctl stop horilla-scheduler horilla
    msg_ok "Stopped Horilla HR"

    create_backup /opt/horilla/.env /opt/horilla/media

    CLEAN_INSTALL=1 CLEAN_INSTALL_KEEP=".venv" fetch_and_deploy_gh_release "horilla" "horilla/horilla-hr" "tarball"

    restore_backup

    PYTHON_VERSION="3.13" setup_uv

    msg_info "Updating Horilla HR"
    $STD uv pip install --python /opt/horilla/.venv/bin/python -r /opt/horilla/requirements.txt
    cd /opt/horilla
    set -a && source /opt/horilla/.env && set +a
    $STD /opt/horilla/.venv/bin/python manage.py compilemessages
    $STD /opt/horilla/.venv/bin/python manage.py collectstatic --noinput
    $STD /opt/horilla/.venv/bin/python manage.py migrate --noinput
    msg_ok "Updated Horilla HR"

    msg_info "Starting Horilla HR"
    systemctl start horilla horilla-scheduler
    msg_ok "Started Horilla HR"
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
echo -e "${GATEWAY}${BGN}http://${IP}:8000${CL}"
echo -e "${INFO}${YW}First run: open the URL, choose \"Initialize Database\" and enter DB_INIT_PASSWORD from /opt/horilla/.env (inside the container).${CL}"
