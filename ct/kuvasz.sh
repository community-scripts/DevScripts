#!/usr/bin/env bash
_CS_DEFAULT_URL="https://raw.githubusercontent.com/community-scripts/DevScripts/main"
_cs_boot="${COMMUNITY_SCRIPTS_CORE_DIR:-$(dirname "${BASH_SOURCE[0]}")/../../core}/core/build.func"
source "$_cs_boot" 2>/dev/null || source <(curl -fsSL "${COMMUNITY_SCRIPTS_CORE_URL:-https://raw.githubusercontent.com/community-scripts/core/main}/core/build.func")

# Copyright (c) 2021-2026 community-scripts ORG
# Author: Jan Wiebe Klijnsma (jwklijnsma)
# License: MIT | https://github.com/community-scripts/DevScripts/raw/main/LICENSE
# Source: https://github.com/kuvasz-uptime/kuvasz

APP="Kuvasz"
var_tags="${var_tags:-monitoring;uptime}"
var_cpu="${var_cpu:-2}"
var_ram="${var_ram:-4096}"
var_disk="${var_disk:-8}"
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

  if [[ ! -f /opt/kuvasz/kuvasz.jar ]]; then
    msg_error "No ${APP} Installation Found!"
    exit
  fi

  if check_for_gh_release "kuvasz" "kuvasz-uptime/kuvasz"; then
    msg_info "Stopping Kuvasz"
    systemctl stop kuvasz
    msg_ok "Stopped Kuvasz"

    JAVA_VERSION="25" setup_java
    CLEAN_INSTALL=1 fetch_and_deploy_gh_release "kuvasz" "kuvasz-uptime/kuvasz" "tarball" "latest" "/opt/kuvasz-build"

    msg_info "Building Kuvasz"
    cd /opt/kuvasz-build
    # The build reads its version from a git tag, which a release tarball does not carry
    $STD git init -q -b main
    $STD git add -A
    $STD git -c user.name=kuvasz -c user.email=kuvasz@localhost commit -q -m "v$(cat ~/.kuvasz)"
    $STD git tag "v$(cat ~/.kuvasz)"
    $STD ./gradlew --no-daemon :app:shadowJar
    mv /opt/kuvasz-build/app/build/libs/*-all.jar /opt/kuvasz/kuvasz.jar
    rm -rf /opt/kuvasz-build ~/.gradle
    msg_ok "Built Kuvasz"

    msg_info "Starting Kuvasz"
    systemctl start kuvasz
    msg_ok "Started Kuvasz"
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
echo -e "${INFO}${YW}Login credentials are in /opt/kuvasz/.env${CL}"
