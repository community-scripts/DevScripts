#!/usr/bin/env bash

# Copyright (c) 2021-2026 community-scripts ORG
# Author: Jan Wiebe Klijnsma (jwklijnsma)
# License: MIT | https://github.com/community-scripts/DevScripts/raw/main/LICENSE
# Source: https://github.com/kuvasz-uptime/kuvasz

source /dev/stdin <<<"$FUNCTIONS_FILE_PATH"
color
verb_ip6
catch_errors
setting_up_container
network_check
update_os

msg_info "Installing Dependencies"
$STD apt install -y \
  git \
  iputils-ping
msg_ok "Installed Dependencies"

JAVA_VERSION="25" setup_java
PG_VERSION="18" setup_postgresql
PG_DB_NAME="kuvasz" PG_DB_USER="kuvasz" setup_postgresql_db

fetch_and_deploy_gh_release "kuvasz" "kuvasz-uptime/kuvasz" "tarball" "latest" "/opt/kuvasz-build"

msg_info "Building Kuvasz"
cd /opt/kuvasz-build
# The build reads its version from a git tag, which a release tarball does not carry
$STD git init -q -b main
$STD git add -A
$STD git -c user.name=kuvasz -c user.email=kuvasz@localhost commit -q -m "v$(cat ~/.kuvasz)"
$STD git tag "v$(cat ~/.kuvasz)"
$STD ./gradlew --no-daemon :app:shadowJar
mkdir -p /opt/kuvasz
mv /opt/kuvasz-build/app/build/libs/*-all.jar /opt/kuvasz/kuvasz.jar
rm -rf /opt/kuvasz-build ~/.gradle
msg_ok "Built Kuvasz"

msg_info "Configuring Kuvasz"
touch /opt/kuvasz/kuvasz.yml
cat <<EOF >/opt/kuvasz/.env
DATABASE_HOST=localhost
DATABASE_PORT=5432
DATABASE_NAME=kuvasz
DATABASE_USER=kuvasz
DATABASE_PASSWORD=${PG_DB_PASS}
ADMIN_USER=admin
ADMIN_PASSWORD=$(random_password)
MICRONAUT_CONFIG_FILES=/opt/kuvasz/kuvasz.yml
JAVA_TOOL_OPTIONS=-Xms64M -Xmx192M
TZ=UTC
EOF
chmod 600 /opt/kuvasz/.env
msg_ok "Configured Kuvasz"

msg_info "Creating Service"
cat <<EOF >/etc/systemd/system/kuvasz.service
[Unit]
Description=Kuvasz
After=network.target postgresql.service
Requires=postgresql.service

[Service]
Type=simple
User=root
WorkingDirectory=/opt/kuvasz
EnvironmentFile=/opt/kuvasz/.env
ExecStart=/usr/bin/java -XX:+UseCompactObjectHeaders -jar /opt/kuvasz/kuvasz.jar
SuccessExitStatus=143
Restart=on-failure
RestartSec=5

[Install]
WantedBy=multi-user.target
EOF
systemctl enable -q --now kuvasz
msg_ok "Created Service"

motd_ssh
customize
cleanup_lxc
