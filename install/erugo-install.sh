#!/usr/bin/env bash

# Copyright (c) 2021-2026 community-scripts ORG
# Author: ph7ti
# License: MIT | https://github.com/community-scripts/DevScripts/raw/main/LICENSE
# Source: https://erugo.app/

source /dev/stdin <<<"$FUNCTIONS_FILE_PATH"
color
verb_ip6
catch_errors
setting_up_container
network_check
update_os

msg_info "Installing Dependencies"
$STD apt install -y \
  caddy \
  cron \
  libheif-examples \
  libimage-exiftool-perl \
  librsvg2-bin \
  poppler-utils \
  unzip
msg_ok "Installed Dependencies"

setup_ffmpeg
setup_imagemagick
PHP_VERSION="8.4" PHP_FPM="YES" PHP_MODULE="imap,ldap,memcached,mongodb,soap" PHP_MEMORY_LIMIT="4G" PHP_UPLOAD_MAX_FILESIZE="4G" PHP_POST_MAX_SIZE="4G" PHP_MAX_EXECUTION_TIME="1000" setup_php
setup_composer
NODE_VERSION="20" setup_nodejs

fetch_and_deploy_gh_release "tusd" "tus/tusd" "prebuild" "latest" "/opt/tusd" "tusd_linux_$(dpkg --print-architecture).tar.gz"
ln -sf "/opt/tusd/tusd_linux_$(dpkg --print-architecture)/tusd" /usr/local/bin/tusd

fetch_and_deploy_gh_release "erugo" "ErugoOSS/Erugo" "tarball"

msg_info "Setting up Erugo"
cd /opt/erugo || exit

if [[ ! -f /opt/erugo/storage/.setup-lock ]]; then
  rm -rf /opt/erugo/storage/*
  cp -r /opt/erugo/storage_skell/* /opt/erugo/storage/
  touch /opt/erugo/storage/.setup-lock
fi

mkdir -p \
  /opt/erugo/storage/app/private \
  /opt/erugo/storage/app/uploads \
  /opt/erugo/storage/app/public/images \
  /opt/erugo/storage/app/backgrounds/cache/thumbs \
  /opt/erugo/storage/framework/cache \
  /opt/erugo/storage/framework/sessions \
  /opt/erugo/storage/framework/views \
  /opt/erugo/storage/logs \
  /opt/erugo/bootstrap/cache

TUSD_HOOK_SECRET=$(random_password 32)
JWT_SECRET=$(php -r "echo base64_encode(random_bytes(32));")
ERUGO_VERSION=$(cat ~/.erugo 2>/dev/null || echo "unknown")

cat <<EOF >/opt/erugo/.env
APP_NAME=Erugo
APP_ENV=production
APP_KEY=
APP_DEBUG=false
APP_TIMEZONE=UTC
APP_URL=http://${LOCAL_IP}
ASSET_URL=/
APP_VERSION=${ERUGO_VERSION}

DB_CONNECTION=sqlite
DB_DATABASE=/opt/erugo/storage/app/private/database.sqlite

JWT_SECRET=${JWT_SECRET}
JWT_ALGO=HS256

TUSD_HOOK_SECRET=${TUSD_HOOK_SECRET}
ERUGO_LIVESHARES=false
ERUGO_APP_CALLBACK_SCHEMES=erugo
EOF

export COMPOSER_ALLOW_SUPERUSER=1
$STD composer install --no-dev --prefer-dist --no-interaction --optimize-autoloader
$STD npm ci
$STD npx vite build
rm -rf /opt/erugo/node_modules /root/.npm /root/.cache/node-gyp

$STD php artisan key:generate --force

rm -rf /opt/erugo/public/storage /opt/erugo/public/backgrounds /opt/erugo/public/images
ln -s ../storage/app/public /opt/erugo/public/storage
ln -s ../storage/app/backgrounds /opt/erugo/public/backgrounds
ln -s ../storage/app/public/images /opt/erugo/public/images

chown -R www-data:www-data /opt/erugo/storage /opt/erugo/bootstrap/cache /opt/erugo/public
chmod -R 775 /opt/erugo/storage /opt/erugo/bootstrap/cache

$STD su -s /bin/sh www-data -c "php /opt/erugo/artisan migrate --force"
$STD su -s /bin/sh www-data -c "php /opt/erugo/artisan db:seed --force"
msg_ok "Set up Erugo"

msg_info "Configuring PHP and Caddy"
cat <<EOF >/etc/php/8.4/mods-available/erugo.ini
output_buffering = Off
implicit_flush = Off
zlib.output_compression = Off
opcache.enable = 1
opcache.memory_consumption = 192
opcache.interned_strings_buffer = 16
opcache.max_accelerated_files = 20000
EOF
$STD phpenmod erugo

PHP_SOCK=$(get_php_fpm_socket)

cat <<EOF >/etc/caddy/Caddyfile
{
    log errors {
        output file /opt/erugo/storage/logs/caddy-error.log {
            roll_size 10MiB
            roll_keep 3
            roll_keep_for 168h
        }
        format json
        level ERROR
    }
}

:80 {
    root * /opt/erugo/public

    request_body {
        max_size 500MB
    }

    encode gzip

    log {
        output file /opt/erugo/storage/logs/caddy-access.log {
            roll_size 20MiB
            roll_keep 7
            roll_keep_for 168h
        }
        format json
    }

    header {
        X-Content-Type-Options "nosniff"
        X-Frame-Options "SAMEORIGIN"
        Referrer-Policy "strict-origin-when-cross-origin"
        X-XSS-Protection "1; mode=block"
        -Server
    }

    @build_assets {
        path /build/*
    }
    header @build_assets Cache-Control "public, max-age=31536000, immutable"

    @static {
        path *.ico *.css *.js *.gif *.jpg *.jpeg *.png *.svg *.woff *.woff2 *.ttf *.eot *.mp4 *.webm *.webp
        not path /build/*
        not path /images/*
        not path /backgrounds/*
        not path /storage/*
    }
    header @static Cache-Control "public, max-age=86400"

    @user_assets {
        path /images/* /backgrounds/* /storage/*
    }
    header @user_assets Cache-Control "public, max-age=300, must-revalidate"

    @svg {
        path *.svg
    }
    header @svg Content-Security-Policy "default-src 'none'; style-src 'unsafe-inline'; img-src data:; sandbox"

    @svg_logo {
        path /images/logo.png
        file /images/logo.svg
    }
    header @svg_logo Content-Security-Policy "default-src 'none'; style-src 'unsafe-inline'; img-src data:; sandbox"

    @tusd_hooks_external {
        path_regexp (?i)tusd-hooks
        not remote_ip 127.0.0.1 ::1
    }
    handle @tusd_hooks_external {
        respond 404
    }

    handle /files/* {
        @not_upload_id not path_regexp ^/files/[0-9a-fA-F]*/?$
        respond @not_upload_id 404

        reverse_proxy 127.0.0.1:8080 {
            header_up X-Forwarded-Proto {header.X-Forwarded-Proto}
            header_up X-Forwarded-Host {header.X-Forwarded-Host}
        }
    }

    handle {
        rewrite @svg_logo /images/logo.svg

        file_server {
            index index.php
        }

        try_files {path} {path}/ /index.php?{query}

        php_fastcgi unix/${PHP_SOCK}
    }
}
EOF

usermod -aG www-data caddy
systemctl enable -q --now php8.4-fpm
systemctl restart caddy
msg_ok "Configured PHP and Caddy"

msg_info "Creating Services"
cat <<EOF >/etc/systemd/system/tusd.service
[Unit]
Description=tusd Resumable Upload Server for Erugo
After=network.target

[Service]
Type=simple
User=www-data
Group=www-data
ExecStart=/usr/local/bin/tusd -host 127.0.0.1 -behind-proxy -show-startup-logs=false -disable-download -hooks-http-timeout 20m -hooks-enabled-events pre-create,post-create,post-finish,post-terminate -hooks-http http://tusd:${TUSD_HOOK_SECRET}@127.0.0.1/api/tusd-hooks -upload-dir /opt/erugo/storage/app/uploads -base-path /files/
Restart=on-failure
RestartSec=5

[Install]
WantedBy=multi-user.target
EOF

cat <<EOF >/etc/systemd/system/erugo-queue.service
[Unit]
Description=Erugo Laravel Queue Worker
After=network.target php8.4-fpm.service

[Service]
Type=simple
User=www-data
Group=www-data
WorkingDirectory=/opt/erugo
ExecStart=/usr/bin/php /opt/erugo/artisan queue:work --sleep=3 --tries=3 --max-time=3600
Restart=always
RestartSec=5
TimeoutStopSec=3600

[Install]
WantedBy=multi-user.target
EOF

cat <<EOF >/etc/cron.d/erugo
* * * * * www-data cd /opt/erugo || exit && /usr/bin/php artisan schedule:run >> /dev/null 2>&1
EOF

systemctl enable -q --now tusd erugo-queue
msg_ok "Created Services"

motd_ssh
customize
cleanup_lxc
