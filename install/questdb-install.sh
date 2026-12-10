#!/usr/bin/env bash

# Copyright (c) 2021-2026 community-scripts ORG
# Author: MickLesk (CanbiZ)
# License: MIT | https://github.com/community-scripts/DevScripts/raw/main/LICENSE
# Source: https://github.com/questdb/questdb

source /dev/stdin <<<"$FUNCTIONS_FILE_PATH"
color
verb_ip6
catch_errors
setting_up_container
network_check
update_os

if [[ "$(arch_resolve)" == "arm64" ]]; then
  JAVA_VERSION="25" setup_java
fi
fetch_and_deploy_gh_release "questdb" "questdb/questdb" "prebuild" "latest" "/opt/questdb" "questdb-*-$(arch_resolve "rt-linux-x86-64" "no-jre-bin").tar.gz"

msg_info "Configuring QuestDB"
QDB_PASS=$(random_password)
mkdir -p /opt/questdb_data/{conf,db}
cat <<EOF >/opt/questdb_data/conf/server.conf
http.user=admin
http.password=${QDB_PASS}
pg.user=admin
pg.password=${QDB_PASS}
line.tcp.enabled=false
EOF
chmod 600 /opt/questdb_data/conf/server.conf
msg_ok "Configured QuestDB"

msg_info "Creating Service"
cat <<EOF >/etc/systemd/system/questdb.service
[Unit]
Description=QuestDB
After=network.target

[Service]
Type=exec
User=root
WorkingDirectory=/opt/questdb_data
ExecStart=$(arch_resolve "/opt/questdb/bin/java" "/usr/bin/java") \\
    -DQuestDB-Runtime-66535 \\
    -Dcontainerized=false \\
    -ea -Dnoebug \\
    -XX:ErrorFile=/opt/questdb_data/db/hs_err_pid+%%p.log \\
    -XX:+UnlockExperimentalVMOptions \\
    -XX:+AlwaysPreTouch \\
    -XX:+UseParallelGC \\
    --sun-misc-unsafe-memory-access=allow \\
    --enable-native-access=io.questdb \\
    --add-opens=java.base/java.lang=io.questdb \\
    --add-opens=java.base/java.lang.reflect=io.questdb \\
    --add-opens=java.base/java.nio=io.questdb \\
    --add-opens=java.base/java.time.zone=io.questdb \\
    --add-exports=java.base/jdk.internal.vm=io.questdb \\
    -p /opt/questdb/questdb.jar \\
    -m io.questdb/io.questdb.ServerMain \\
    -d /opt/questdb_data
SuccessExitStatus=143
Restart=always
RestartSec=5

[Install]
WantedBy=multi-user.target
EOF
systemctl enable -q --now questdb
msg_ok "Created Service"

motd_ssh
customize
cleanup_lxc
