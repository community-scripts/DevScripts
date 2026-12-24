#!/usr/bin/env bash
_CS_DEFAULT_URL="https://raw.githubusercontent.com/community-scripts/DevScripts/main"
_cs_boot="${COMMUNITY_SCRIPTS_CORE_DIR:-$(dirname "${BASH_SOURCE[0]}")/../../core}/core/build.func"
source "$_cs_boot" 2>/dev/null || source <(curl -fsSL "${COMMUNITY_SCRIPTS_CORE_URL:-https://raw.githubusercontent.com/community-scripts/core/main}/core/build.func")
# Copyright (c) 2021-2026 community-scripts ORG
# Author: ph7ti
# License: MIT | https://github.com/community-scripts/DevScripts/raw/main/LICENSE
# Source: https://erugo.app/

APP="Erugo"
var_tags="${var_tags:-file-sharing;files}"
var_cpu="${var_cpu:-2}"
var_ram="${var_ram:-2048}"
var_disk="${var_disk:-8}"
var_unprivileged="${var_unprivileged:-1}"
var_arm64="${var_arm64:-yes}"

if [[ -z "${var_os:-}" ]] && command -v pveversion >/dev/null 2>&1; then
  var_os=$(msg_menu "Choose the container OS" \
    "debian" "Debian 13" \
    "ubuntu" "Ubuntu 24.04" \
    "alpine" "Alpine 3.24 (smaller footprint)")
fi

if [[ "${var_os:-}" == "alpine" ]]; then
  var_version="${var_version:-3.24}"
elif [[ "${var_os:-}" == "ubuntu" ]]; then
  var_version="${var_version:-24.04}"
else
  var_os="${var_os:-debian}"
  var_version="${var_version:-13}"
fi

header_info "$APP"
variables
color
catch_errors

update_deb_based() {
  if [[ ! -d /opt/erugo ]]; then
    msg_error "No ${APP} Installation Found!"
    exit
  fi

  if check_for_gh_release "tusd" "tus/tusd"; then
    msg_info "Stopping tusd Service"
    systemctl stop tusd
    msg_ok "Stopped tusd Service"

    CLEAN_INSTALL=1 fetch_and_deploy_gh_release "tusd" "tus/tusd" "prebuild" "latest" "/opt/tusd" "tusd_linux_$(arch_resolve).tar.gz"
    ln -sf "/opt/tusd/tusd_linux_$(arch_resolve)/tusd" /usr/local/bin/tusd

    msg_info "Starting tusd Service"
    systemctl start tusd
    msg_ok "Started tusd Service"
  fi

  if check_for_gh_release "erugo" "ErugoOSS/Erugo"; then
    msg_info "Stopping Services"
    systemctl stop caddy erugo-queue tusd
    msg_ok "Stopped Services"

    create_backup /opt/erugo/.env /opt/erugo/storage

    CLEAN_INSTALL=1 CLEAN_INSTALL_KEEP="storage" fetch_and_deploy_gh_release "erugo" "ErugoOSS/Erugo" "tarball"

    restore_backup

    msg_info "Updating Erugo"
    cd /opt/erugo || exit
    export COMPOSER_ALLOW_SUPERUSER=1
    $STD composer install --no-dev --prefer-dist --no-interaction --optimize-autoloader
    $STD npm ci
    $STD npx vite build
    rm -rf /opt/erugo/node_modules /root/.npm

    mkdir -p \
      /opt/erugo/storage/app/backgrounds/cache/thumbs \
      /opt/erugo/storage/app/public/images

    rm -rf /opt/erugo/public/storage /opt/erugo/public/backgrounds /opt/erugo/public/images
    ln -s ../storage/app/public /opt/erugo/public/storage
    ln -s ../storage/app/backgrounds /opt/erugo/public/backgrounds
    ln -s ../storage/app/public/images /opt/erugo/public/images

    chown -R www-data:www-data /opt/erugo/storage /opt/erugo/bootstrap/cache /opt/erugo/public
    chmod -R 775 /opt/erugo/storage /opt/erugo/bootstrap/cache

    if [[ -f ~/.erugo ]]; then
      sed -i "s/^APP_VERSION=.*/APP_VERSION=$(cat ~/.erugo)/" /opt/erugo/.env
    fi

    $STD su -s /bin/sh www-data -c "php /opt/erugo/artisan migrate --force"
    $STD su -s /bin/sh www-data -c "php /opt/erugo/artisan db:seed --force"
    $STD su -s /bin/sh www-data -c "php /opt/erugo/artisan clear-settings-cache"
    $STD su -s /bin/sh www-data -c "php /opt/erugo/artisan view:clear"
    $STD su -s /bin/sh www-data -c "php /opt/erugo/artisan config:clear"
    $STD su -s /bin/sh www-data -c "php /opt/erugo/artisan route:clear"
    $STD su -s /bin/sh www-data -c "php /opt/erugo/artisan clear-compiled"
    $STD su -s /bin/sh www-data -c "php /opt/erugo/artisan update-legacy-share-paths"
    msg_ok "Updated Erugo"

    msg_info "Starting Services"
    systemctl start tusd erugo-queue caddy
    msg_ok "Started Services"
    msg_ok "Updated successfully!"
  fi
}

update_alpine() {
  if [[ ! -d /opt/erugo ]]; then
    msg_error "No ${APP} Installation Found!"
    exit
  fi

  msg_info "Updating Alpine Packages"
  $STD apk -U upgrade
  msg_ok "Updated Alpine Packages"

  if check_for_gh_release "tusd" "tus/tusd"; then
    msg_info "Stopping tusd Service"
    $STD rc-service tusd stop
    msg_ok "Stopped tusd Service"

    CLEAN_INSTALL=1 fetch_and_deploy_gh_release "tusd" "tus/tusd" "prebuild" "latest" "/opt/tusd" "tusd_linux_$(arch_resolve).tar.gz"
    ln -sf "/opt/tusd/tusd_linux_$(arch_resolve)/tusd" /usr/local/bin/tusd

    msg_info "Starting tusd Service"
    $STD rc-service tusd start
    msg_ok "Started tusd Service"
  fi

  if check_for_gh_release "erugo" "ErugoOSS/Erugo"; then
    msg_info "Stopping Services"
    $STD rc-service caddy stop
    $STD rc-service erugo-queue stop
    $STD rc-service tusd stop
    msg_ok "Stopped Services"

    cp -a /opt/erugo/.env /tmp/erugo.env.bak
    cp -a /opt/erugo/storage /tmp/erugo.storage.bak

    CLEAN_INSTALL=1 CLEAN_INSTALL_KEEP="storage" fetch_and_deploy_gh_release "erugo" "ErugoOSS/Erugo" "tarball"

    cp -a /tmp/erugo.env.bak /opt/erugo/.env
    rm -rf /opt/erugo/storage
    cp -a /tmp/erugo.storage.bak /opt/erugo/storage
    rm -rf /tmp/erugo.env.bak /tmp/erugo.storage.bak

    msg_info "Updating Erugo"
    cd /opt/erugo || exit
    export COMPOSER_ALLOW_SUPERUSER=1
    $STD /usr/bin/php84 /usr/local/bin/composer install --no-dev --prefer-dist --no-interaction --optimize-autoloader
    $STD npm ci
    $STD npx vite build
    rm -rf /opt/erugo/node_modules /root/.npm

    mkdir -p \
      /opt/erugo/storage/app/backgrounds/cache/thumbs \
      /opt/erugo/storage/app/public/images

    rm -rf /opt/erugo/public/storage /opt/erugo/public/backgrounds /opt/erugo/public/images
    ln -s ../storage/app/public /opt/erugo/public/storage
    ln -s ../storage/app/backgrounds /opt/erugo/public/backgrounds
    ln -s ../storage/app/public/images /opt/erugo/public/images

    chown -R www-data:www-data /opt/erugo/storage /opt/erugo/bootstrap/cache /opt/erugo/public
    chmod -R 775 /opt/erugo/storage /opt/erugo/bootstrap/cache

    if [[ -f ~/.erugo ]]; then
      sed -i "s/^APP_VERSION=.*/APP_VERSION=$(cat ~/.erugo)/" /opt/erugo/.env
    fi

    $STD su-exec www-data php /opt/erugo/artisan migrate --force
    $STD su-exec www-data php /opt/erugo/artisan db:seed --force
    $STD su-exec www-data php /opt/erugo/artisan clear-settings-cache
    $STD su-exec www-data php /opt/erugo/artisan view:clear
    $STD su-exec www-data php /opt/erugo/artisan config:clear
    $STD su-exec www-data php /opt/erugo/artisan route:clear
    $STD su-exec www-data php /opt/erugo/artisan clear-compiled
    $STD su-exec www-data php /opt/erugo/artisan update-legacy-share-paths
    msg_ok "Updated Erugo"

    msg_info "Starting Services"
    $STD rc-service tusd start
    $STD rc-service erugo-queue start
    $STD rc-service caddy start
    msg_ok "Started Services"
    msg_ok "Updated successfully!"
  fi
}

function update_script() {
  header_info
  check_container_storage
  check_container_resources
  run_os_update
  exit
}

start
build_container
description

msg_ok "Completed Successfully!\n"
echo -e "${CREATING}${GN}${APP} setup has been successfully initialized!${CL}"
echo -e "${INFO}${YW}Access it using the following URL:${CL}"
echo -e "${GATEWAY}${BGN}http://${IP}${CL}"
