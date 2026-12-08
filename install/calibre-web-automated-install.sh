#!/usr/bin/env bash

# Copyright (c) 2021-2026 community-scripts ORG
# Author: Lars Zimmermann (larszi)
# License: MIT | https://github.com/community-scripts/DevScripts/raw/main/LICENSE
# Source: https://github.com/crocodilestick/Calibre-Web-Automated

source /dev/stdin <<<"$FUNCTIONS_FILE_PATH"
color
verb_ip6
catch_errors
setting_up_container
network_check
update_os

msg_info "Installing Dependencies"
$STD apt install -y \
  build-essential \
  gettext \
  ghostscript \
  imagemagick \
  inotify-tools \
  libasound2t64 \
  libegl1 \
  libgl1 \
  libglx-mesa0 \
  libldap2-dev \
  libmagic1 \
  libnss3 \
  libopengl0 \
  libsasl2-dev \
  libxcb-cursor0 \
  libxcomposite1 \
  libxcursor1 \
  libxdamage1 \
  libxfixes3 \
  libxi6 \
  libxkbcommon0 \
  libxkbfile1 \
  libxrandr2 \
  libxrender1 \
  libxslt1.1 \
  libxtst6 \
  lsof \
  sqlite3 \
  unrar-free \
  xdg-utils \
  xz-utils \
  zip
msg_ok "Installed Dependencies"

PYTHON_VERSION="3.13" setup_uv

fetch_and_deploy_gh_release "kepubify" "pgaskin/kepubify" "singlefile" "latest" "/usr/bin" "kepubify-linux-$(arch_resolve "64bit" "arm64")"
fetch_and_deploy_gh_release "calibre" "kovidgoyal/calibre" "prebuild" "latest" "/opt/calibre" "calibre-*-$(arch_resolve "x86_64" "arm64").txz"

msg_info "Configuring Calibre"
$STD /opt/calibre/calibre_postinstall
msg_ok "Configured Calibre"

fetch_and_deploy_gh_release "calibre-web-automated" "crocodilestick/Calibre-Web-Automated" "tarball" "latest" "/opt/calibre-web-automated"

msg_info "Setting up Calibre-Web-Automated"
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
msg_ok "Set up Calibre-Web-Automated"

msg_info "Configuring Calibre-Web-Automated"
mkdir -p /app /opt/calibre-web-automated_data/{.cwa_conversion_tmp,.config/calibre,metadata_change_logs,metadata_temp,processed_books/failed}
mkdir -p /opt/calibre-web-automated-library /opt/calibre-web-automated-ingest /opt/calibre-web-automated/cps/cache
ln -sfn /opt/calibre-web-automated /app/calibre-web-automated
ln -sfn /opt/calibre /app/calibre
ln -sfn /opt/calibre-web-automated_data /config
ln -sfn /opt/calibre-web-automated-library /calibre-library
ln -sfn /opt/calibre-web-automated-ingest /cwa-book-ingest
ln -sfn /opt/calibre-web-automated_data/metadata_change_logs /opt/calibre-web-automated/metadata_change_logs
ln -sfn /opt/calibre-web-automated_data/metadata_temp /opt/calibre-web-automated/metadata_temp
cat <<EOF >/app/CWA_RELEASE
v$(cat ~/.calibre-web-automated)
EOF
cat <<EOF >/app/KEPUBIFY_RELEASE
v$(cat ~/.kepubify)
EOF
cat <<EOF >/CALIBRE_RELEASE
$(cat ~/.calibre)
EOF
cat <<EOF >/opt/calibre-web-automated_data/client_secrets.json
{}
EOF
cat <<EOF >/opt/calibre-web-automated_data/cwa.env
HOME=/config
CALIBRE_DBPATH=/config
CALIBRE_CONFIG_DIR=/config/.config/calibre
CWA_PORT_OVERRIDE=8083
EOF
CALIBRE_DBPATH=/config $STD /opt/calibre-web-automated/.venv/bin/python /opt/calibre-web-automated/scripts/auto_library.py
sqlite3 /opt/calibre-web-automated_data/app.db "UPDATE settings SET config_kepubifypath=COALESCE(NULLIF(config_kepubifypath,''),'/usr/bin/kepubify'), config_converterpath=COALESCE(NULLIF(config_converterpath,''),'/usr/bin/ebook-convert'), config_binariesdir=COALESCE(NULLIF(config_binariesdir,''),'/usr/bin');"
msg_ok "Configured Calibre-Web-Automated"

msg_info "Creating Services"
cat <<EOF >/etc/systemd/system/calibre-web-automated.service
[Unit]
Description=Calibre-Web-Automated
After=network.target

[Service]
Type=simple
WorkingDirectory=/opt/calibre-web-automated
EnvironmentFile=/opt/calibre-web-automated_data/cwa.env
Environment=PATH=/opt/calibre-web-automated/.venv/bin:/usr/local/bin:/usr/bin:/bin
ExecStartPre=/opt/calibre-web-automated/.venv/bin/python /opt/calibre-web-automated/scripts/auto_library.py
ExecStart=/opt/calibre-web-automated/.venv/bin/python /opt/calibre-web-automated/cps.py
Restart=on-failure
RestartSec=10

[Install]
WantedBy=multi-user.target
EOF

cat <<EOF >/etc/systemd/system/calibre-web-automated-ingest.service
[Unit]
Description=Calibre-Web-Automated Ingest Watcher
After=calibre-web-automated.service
Requires=calibre-web-automated.service
PartOf=calibre-web-automated.service

[Service]
Type=simple
WorkingDirectory=/opt/calibre-web-automated
EnvironmentFile=/opt/calibre-web-automated_data/cwa.env
Environment=PATH=/opt/calibre-web-automated/.venv/bin:/usr/local/bin:/usr/bin:/bin
ExecStart=/bin/bash /opt/calibre-web-automated/root/etc/s6-overlay/s6-rc.d/cwa-ingest-service/run
Restart=on-failure
RestartSec=10

[Install]
WantedBy=multi-user.target
EOF

cat <<EOF >/etc/systemd/system/calibre-web-automated-metadata.service
[Unit]
Description=Calibre-Web-Automated Metadata Change Detector
After=calibre-web-automated.service
Requires=calibre-web-automated.service
PartOf=calibre-web-automated.service

[Service]
Type=simple
WorkingDirectory=/opt/calibre-web-automated
EnvironmentFile=/opt/calibre-web-automated_data/cwa.env
Environment=PATH=/opt/calibre-web-automated/.venv/bin:/usr/local/bin:/usr/bin:/bin
ExecStart=/bin/bash /opt/calibre-web-automated/root/etc/s6-overlay/s6-rc.d/metadata-change-detector/run
Restart=on-failure
RestartSec=10

[Install]
WantedBy=multi-user.target
EOF

cat <<EOF >/etc/systemd/system/calibre-web-automated-auto-zipper.service
[Unit]
Description=Calibre-Web-Automated Auto Zipper
After=calibre-web-automated.service

[Service]
Type=oneshot
WorkingDirectory=/opt/calibre-web-automated
EnvironmentFile=/opt/calibre-web-automated_data/cwa.env
Environment=PATH=/opt/calibre-web-automated/.venv/bin:/usr/local/bin:/usr/bin:/bin
ExecStart=/opt/calibre-web-automated/.venv/bin/python /opt/calibre-web-automated/scripts/auto_zip.py
EOF

cat <<EOF >/etc/systemd/system/calibre-web-automated-auto-zipper.timer
[Unit]
Description=Run Calibre-Web-Automated Auto Zipper Nightly

[Timer]
OnCalendar=*-*-* 23:59:00
Persistent=true

[Install]
WantedBy=timers.target
EOF

cat <<EOF >/etc/systemd/system/calibre-web-automated-checksums.service
[Unit]
Description=Calibre-Web-Automated KOReader Checksum Backfill
After=calibre-web-automated.service
Requires=calibre-web-automated.service
PartOf=calibre-web-automated.service

[Service]
Type=oneshot
RemainAfterExit=yes
WorkingDirectory=/opt/calibre-web-automated
EnvironmentFile=/opt/calibre-web-automated_data/cwa.env
Environment=PATH=/opt/calibre-web-automated/.venv/bin:/usr/local/bin:/usr/bin:/bin
ExecStart=/opt/calibre-web-automated/.venv/bin/python /opt/calibre-web-automated/scripts/generate_book_checksums.py --library-path /calibre-library --batch-size 50

[Install]
WantedBy=multi-user.target
EOF

systemctl enable -q --now \
  calibre-web-automated \
  calibre-web-automated-ingest \
  calibre-web-automated-metadata \
  calibre-web-automated-auto-zipper.timer \
  calibre-web-automated-checksums
msg_ok "Created Services"

motd_ssh
customize
cleanup_lxc
