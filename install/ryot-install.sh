#!/usr/bin/env bash

# Copyright (c) 2021-2026 community-scripts ORG
# Author: MickLesk (CanbiZ)
# License: MIT | https://github.com/community-scripts/DevScripts/raw/main/LICENSE
# Source: https://github.com/IgnisDa/ryot

ryot_action=${1:-install}
if [[ $ryot_action == install ]]; then
  source /dev/stdin <<<"$FUNCTIONS_FILE_PATH"
  color
  verb_ip6
  catch_errors
fi

# landlock_create_ruleset(NULL, 0, LANDLOCK_CREATE_RULESET_VERSION) on amd64 and arm64.
landlock_error=$(perl -e 'print "$!" if syscall(444, 0, 0, 1) == -1 && !$!{ENOSYS}')
if [[ -n "$landlock_error" ]]; then
  msg_error "Ryot cannot query Landlock ($landlock_error). Check that the host enables Landlock at boot and allows it in this container."
  exit 1
fi

if [[ $ryot_action == install ]]; then
  setting_up_container
  network_check
  update_os

  PG_VERSION="18" setup_postgresql
  PG_DB_NAME="ryot" PG_DB_USER="ryot" PG_DB_EXTENSIONS="pg_trgm" setup_postgresql_db

  msg_info "Configuring Ryot"
  mkdir -p /opt/ryot_data
  install -m 600 /dev/null /opt/ryot_data/.env
  cat <<EOF >/opt/ryot_data/.env
DATABASE_URL=postgres://ryot:${PG_DB_PASS}@127.0.0.1:5432/ryot
SERVER_ADMIN_ACCESS_TOKEN=$(openssl rand -hex 32)
FRONTEND_URL=http://${LOCAL_IP}:8000
USERS_ALLOW_REGISTRATION=true
RYOT_PLUGIN__RYOT__MEDIA__TMDB_ACCESS_TOKEN=
RYOT_PLUGIN__RYOT__MEDIA__TWITCH_CLIENT_ID=
RYOT_PLUGIN__RYOT__MEDIA__TWITCH_CLIENT_SECRET=
EOF
  msg_ok "Configured Ryot"
fi

msg_info "Installing Ryot dependencies"
$STD apt install -y --no-install-recommends skopeo umoci
msg_ok "Installed Ryot dependencies"

CLEAN_INSTALL=1 fetch_and_deploy_gh_release "ryot" "IgnisDa/ryot" "tarball" "${CHECK_UPDATE_RELEASE:-latest}" "/opt/ryot-release" "" "v11."

msg_info "Unpacking the native Ryot release"
cd /opt/ryot-release || exit 1
chmod 700 /opt/ryot-release
$STD skopeo copy --retry-times 3 "docker://ghcr.io/ignisda/ryot:v$(<~/.ryot)" oci:image:ryot
$STD umoci unpack --rootless --image image:ryot bundle
rootfs=/opt/ryot-release/bundle/rootfs
payload="$rootfs/home/ryot"
"$rootfs/usr/local/bin/bun" --version >/dev/null
items=(client dist node_modules packages plugins release-notes.json src)
for item in "${items[@]}" dist/main.aot sandboxd/ryot-sandboxd; do
  test -e "$payload/$item"
done
msg_ok "Unpacked the native Ryot release"

if [[ $ryot_action == update ]]; then
  msg_info "Stopping Ryot"
  systemctl stop ryot
  msg_ok "Stopped Ryot"
fi

msg_info "Installing Ryot"
$STD bash /opt/ryot-release/kernel/sandbox/native/provision.sh \
  "$rootfs/usr/local/libexec/ryot-sandbox-launcher" "$payload/sandboxd/ryot-sandboxd" "$payload/sandboxd/snapshots"
cd /home/ryot || exit 1
install -m 755 "$rootfs/usr/local/bin/bun" bun
install -d -o ryot-backend -g ryot-backend logs storage tmp work
for item in "${items[@]}"; do
  rm -rf "$item"
  mv "$payload/$item" .
done
rm -rf /opt/ryot-release
$STD systemd-run --quiet --wait --pipe --uid=ryot-backend --working-directory=/home/ryot \
  /home/ryot/bun run dist/prepare-sandbox-runtime.js
msg_ok "Installed Ryot"

if [[ $ryot_action == migrate ]]; then
  msg_info "Migrating Ryot settings"
  cd /opt/ryot_data || exit 1
  if [[ ! -f .env.v10 ]]; then
    install -m 600 .env .env.v10
  fi
  sed -E -i '
    /^(SERVER_BACKEND_HOST|SERVER_BACKEND_PORT|API_URL|SESSION_SECRET)=/d
    s/^MOVIES_AND_SHOWS_(TMDB_ACCESS_TOKEN|TVDB_API_KEY)=/RYOT_PLUGIN__RYOT__MEDIA__\1=/
    s/^ANIME_AND_MANGA_MAL_CLIENT_ID=/RYOT_PLUGIN__RYOT__MEDIA__MAL_CLIENT_ID=/
    s/^BOOKS_(GOOGLE_BOOKS_API_KEY|HARDCOVER_API_KEY)=/RYOT_PLUGIN__RYOT__MEDIA__\1=/
    s/^COMIC_BOOK_(METRON_USERNAME|METRON_PASSWORD)=/RYOT_PLUGIN__RYOT__MEDIA__\1=/
    s/^MUSIC_(SPOTIFY_CLIENT_ID|SPOTIFY_CLIENT_SECRET)=/RYOT_PLUGIN__RYOT__MEDIA__\1=/
    s/^VIDEO_GAMES_(TWITCH_CLIENT_ID|TWITCH_CLIENT_SECRET|GIANT_BOMB_API_KEY)=/RYOT_PLUGIN__RYOT__MEDIA__\1=/
    s/^PODCASTS_LISTENNOTES_API_TOKEN=/RYOT_PLUGIN__RYOT__MEDIA__LISTENNOTES_API_KEY=/
    s/^SERVER_IMPORTER_TRAKT_CLIENT_ID=/RYOT_PLUGIN__RYOT__MEDIA__TRAKT_CLIENT_ID=/
    s/^SERVER_PROGRESS_UPDATE_THRESHOLD=/RYOT_PLUGIN__RYOT__MEDIA__PROGRESS_UPDATE_THRESHOLD_HOURS=/
  ' .env
  msg_ok "Migrated Ryot settings"
  msg_info "Stopping Ryot v10"
  systemctl disable -q --now ryot-frontend ryot-backend
  rm -f /etc/nginx/sites-enabled/ryot
  if systemctl is-active --quiet nginx; then
    systemctl reload nginx
  fi
  msg_ok "Stopped Ryot v10"
fi

if [[ $ryot_action != update ]]; then
  msg_info "Creating the Ryot service"
  cat <<EOF >/etc/systemd/system/ryot.service
[Unit]
Description=Ryot
After=network.target postgresql.service
Requires=postgresql.service

[Service]
User=ryot-backend
WorkingDirectory=/home/ryot
EnvironmentFile=/opt/ryot_data/.env
Environment=NODE_ENV=production NODE_PATH=/home/ryot/node_modules
ExecStartPre=+/usr/bin/install -d -m 0700 /run/ryot-sandboxd
ExecStart=/home/ryot/bun --aot-program-file dist/main.aot
RestartSec=5

[Install]
WantedBy=multi-user.target
EOF
  msg_ok "Created the Ryot service"
fi

msg_info "Waiting for Ryot to finish database migrations"
systemctl start ryot
until curl -fs --max-time 5 http://127.0.0.1:8000/api/system/health | jq -e '.status == "healthy"' >/dev/null; do
  if ! systemctl is-active --quiet ryot; then
    msg_error "Ryot failed to start. Check journalctl -u ryot before retrying."
    exit 1
  fi
  sleep 2
done
msg_ok "Ryot is ready"

if [[ $ryot_action != update ]]; then
  if [[ $ryot_action == migrate ]]; then
    rm -f /etc/systemd/system/ryot-{backend,frontend}.service
  fi
  sed -i '/^RestartSec=/i Restart=on-failure' /etc/systemd/system/ryot.service
  systemctl daemon-reload
  systemctl enable -q ryot
fi

if [[ $ryot_action == migrate ]]; then
  msg_warn "Open /instance-admin with SERVER_ADMIN_ACCESS_TOKEN to review the migration and generate password reset links."
elif [[ $ryot_action == install ]]; then
  motd_ssh
  customize
  cleanup_lxc
fi
