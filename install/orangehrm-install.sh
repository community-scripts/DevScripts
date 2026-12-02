#!/usr/bin/env bash

# Copyright (c) 2021-2026 community-scripts ORG
# Author: Davor Ornik (davorornik)
# License: MIT | https://github.com/community-scripts/DevScripts/raw/main/LICENSE
# Source: https://github.com/orangehrm/orangehrm

source /dev/stdin <<<"$FUNCTIONS_FILE_PATH"
color
verb_ip6
catch_errors
setting_up_container
network_check
update_os

msg_info "Installing Dependencies"
$STD apt install -y \
  nginx \
  unzip
msg_ok "Installed Dependencies"

setup_mariadb
MARIADB_DB_NAME="orangehrm" MARIADB_DB_USER="orangehrm" MARIADB_DB_CREDS_FILE="/opt/orangehrm.env" setup_mariadb_db

PHP_VERSION="8.4" PHP_FPM="YES" PHP_MODULE="gd,intl,mysql,zip,ldap,xml,mbstring,curl" setup_php
PHP_SOCK=$(get_php_fpm_socket)

fetch_and_deploy_gh_release "orangehrm" "orangehrm/orangehrm" "prebuild" "latest" "/opt/orangehrm-release" "orangehrm-*.zip"
# the zip has extra files next to the app folder, so the helper does not flatten it
mv /opt/orangehrm-release/orangehrm-*/ /opt/orangehrm
rm -rf /opt/orangehrm-release

msg_info "Setting Permissions"
chown -R www-data:www-data /opt/orangehrm
chmod -R 775 /opt/orangehrm/lib/confs /opt/orangehrm/src/cache /opt/orangehrm/src/log /opt/orangehrm/src/config
msg_ok "Set Permissions"

msg_info "Configuring Nginx"
cat <<EOF >/etc/nginx/sites-available/orangehrm
map \$http_x_forwarded_proto \$fwd_https {
    default off;
    https on;
}

server {
    listen 80 default_server;
    server_name _;
    root /opt/orangehrm;
    index index.php;
    client_max_body_size 64M;

    location / {
        try_files \$uri \$uri/ /index.php?\$query_string;
    }

    location ~ \.php(/|\$) {
        fastcgi_split_path_info ^(.+\.php)(/.*)\$;
        include fastcgi_params;
        fastcgi_pass unix:${PHP_SOCK};
        fastcgi_param SCRIPT_FILENAME \$document_root\$fastcgi_script_name;
        fastcgi_param PATH_INFO \$fastcgi_path_info;
        fastcgi_param HTTPS \$fwd_https;
    }
}
EOF
nginx_enable_site "orangehrm"
msg_ok "Configured Nginx"

motd_ssh
customize
cleanup_lxc
