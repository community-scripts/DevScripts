#!/usr/bin/env bash

# Copyright (c) 2021-2026 community-scripts ORG
# Author: Aleks1688
# License: MIT | https://github.com/community-scripts/DevScripts/raw/main/LICENSE
# Source: https://www.retroarch.com/

source /dev/stdin <<<"$FUNCTIONS_FILE_PATH"
color
verb_ip6
catch_errors
setting_up_container
network_check
update_os

msg_info "Creating service user"
$STD apt-get install -y sudo
if ! id retro >/dev/null 2>&1; then
  $STD useradd -m -G audio,video,input,render,sudo retro
fi
RUID=$(id -u retro)
$STD loginctl enable-linger retro
mkdir -p "/run/user/$RUID"
chown "retro:retro" "/run/user/$RUID"
mkdir -p /home/retro/.config/sunshine /home/retro/.config/retroarch
chown -R retro:retro /home/retro/.config
echo "d /run/user/$RUID 0700 retro retro -" > /etc/tmpfiles.d/retro-user.conf
echo "L /run/udev/data - - - - /opt/host-udev-data" > /etc/tmpfiles.d/retro-udev.conf
systemd-tmpfiles --create
msg_ok "Created service user"

msg_info "Installing dependencies"
$STD apt-get install -y --no-install-recommends xorg xvfb openbox pipewire pipewire-pulse wireplumber \
  imagemagick x11-apps joystick evtest unzip unclutter dbus-x11 curl ca-certificates p7zip-full \
  libretro-snes9x libretro-beetle-pce-fast libretro-gambatte libretro-genesisplusgx libretro-nestopia libretro-mgba libretro-beetle-psx
if [ "${var_gpu:-yes}" = "yes" ] && [ "$(dpkg --print-architecture)" = "amd64" ]; then
  $STD apt-get install -y --no-install-recommends intel-media-va-driver vainfo
fi
msg_ok "Installed dependencies"

msg_info "Installing RetroArch (buildbot stable)"
latest=$(get_latest_github_release "libretro/RetroArch")
cd /tmp
$STD curl -fsSL -o RetroArch.7z "https://buildbot.libretro.com/stable/${latest}/linux/x86_64/RetroArch.7z"
7z x RetroArch.7z -y -o/tmp/ra >/dev/null 2>&1
app=$(find /tmp/ra -name '*.AppImage' | head -1)
chmod +x "$app" && "$app" --appimage-extract >/dev/null 2>&1
mv /tmp/squashfs-root /opt/retroarch
msg_ok "Installed RetroArch"

msg_info "Installing Sunshine"
SURL=$(curl -fsSL https://api.github.com/repos/LizardByte/Sunshine/releases/latest | grep browser_download_url | grep 'ubuntu24.04_amd64.deb' | cut -d'"' -f4 | head -1)
$STD curl -fsSL -o /tmp/sunshine.deb "$SURL"
$STD apt-get install -y /tmp/sunshine.deb
msg_ok "Installed Sunshine"

msg_info "Installing libretro cores"
CD=/home/retro/.config/retroarch/cores
mkdir -p "$CD"
for so in /usr/lib/x86_64-linux-gnu/libretro/*.so; do ln -sf "$so" "$CD/$(basename "$so")"; done
$STD curl -fsSL -o /tmp/cores.7z "https://buildbot.libretro.com/stable/${latest}/linux/x86_64/RetroArch_cores.7z"
7z x /tmp/cores.7z -y -o/tmp/cores >/dev/null 2>&1
find /tmp/cores -name '*_libretro.so' -exec cp -f {} "$CD/" \; 2>/dev/null
chown -R retro:retro "$CD"
msg_ok "Installed libretro cores"

msg_info "Configuring Xorg"
if [ "${var_gpu:-yes}" = "yes" ] && [ -e /dev/dri/renderD128 ]; then
cat <<'XEOF' > /etc/X11/xorg-retro.conf
Section "Device"
    Identifier "GPU"
    Driver "modesetting"
    Option "AccelMethod" "glamor"
    Option "DRI" "3"
EndSection
Section "Screen"
    Identifier "Screen0"
    Device "GPU"
    DefaultDepth 24
    SubSection "Display"
        Depth 24
        Virtual 1920 1080
    EndSubSection
EndSection
Section "ServerFlags"
    Option "BlankTime" "0"
    Option "OffTime" "0"
EndSection
XEOF
XSTART="/usr/bin/Xorg :0 -config /etc/X11/xorg-retro.conf -noreset"
else
XSTART="/usr/bin/Xvfb :0 -screen 0 1920x1080x24"
fi
msg_ok "Configured Xorg"

msg_info "Creating services"
cat > /etc/systemd/system/retro-x.service <<SEOF
[Unit]
Description=Retro Xorg
After=network.target
[Service]
Environment=DISPLAY=:0
ExecStart=$XSTART
ExecStartPost=-/bin/sh -c "for i in \$(seq 30); do DISPLAY=:0 xhost +local: >/dev/null 2>&1 && exit 0; sleep 0.5; done; exit 0"
ExecStartPost=-/bin/sh -c "DISPLAY=:0 xset s off -dpms; DISPLAY=:0 xset s noblank"
Restart=always
[Install]
WantedBy=multi-user.target
SEOF
cat > /etc/systemd/system/retro-wm.service <<SEOF
[Unit]
Description=Retro Openbox
After=retro-x.service
[Service]
User=retro
Environment=DISPLAY=:0
Environment=XDG_RUNTIME_DIR=/run/user/$RUID
Environment=HOME=/home/retro
ExecStart=/usr/bin/openbox
ExecStartPost=-/bin/sh -c "DISPLAY=:0 unclutter -idle 0 -root >/dev/null 2>&1 &"
Restart=on-failure
[Install]
WantedBy=multi-user.target
SEOF
cat > /etc/systemd/system/retro-ra.service <<SEOF
[Unit]
Description=RetroArch
After=retro-x.service retro-wm.service
[Service]
User=retro
Environment=DISPLAY=:0
Environment=XDG_RUNTIME_DIR=/run/user/$RUID
Environment=HOME=/home/retro
Environment=SDL_AUDIODRIVER=pipewire
ExecStartPre=/bin/bash -c "for i in \$(seq 20); do XDG_RUNTIME_DIR=/run/user/$RUID pactl info >/dev/null 2>&1 && break; sleep 0.5; done; XDG_RUNTIME_DIR=/run/user/$RUID pactl list short sinks | grep -q retro_sink || XDG_RUNTIME_DIR=/run/user/$RUID pactl load-module module-null-sink sink_name=retro_sink"
ExecStart=/usr/bin/dbus-run-session -- /opt/retroarch/AppRun --menu
Restart=always
[Install]
WantedBy=multi-user.target
SEOF
cat > /etc/systemd/system/retro-sunshine.service <<SEOF
[Unit]
Description=Sunshine stream server
After=retro-x.service
[Service]
User=retro
Environment=DISPLAY=:0
Environment=XDG_RUNTIME_DIR=/run/user/$RUID
Environment=HOME=/home/retro
ExecStart=/usr/bin/sunshine
LimitNICE=-15
LimitRTPRIO=99
Restart=always
[Install]
WantedBy=multi-user.target
SEOF
systemctl enable -q --now retro-x retro-wm retro-sunshine retro-ra
msg_ok "Created services"

msg_info "Configuring RetroArch"
CFG=/home/retro/.config/retroarch/retroarch.cfg
mkdir -p "$(dirname "$CFG")"
touch "$CFG"
for kv in "video_vsync:false" "video_refresh_rate:60.000000" "video_hard_sync:false" "video_frame_delay:0" "video_fullscreen:false" "menu_driver:xmb" "menu_mouse_enable:false" "video_hide_cursor:true" "audio_driver:pulse" "audio_device:retro_sink" "input_joypad_driver:linuxraw" "input_autodetect_enable:true" "input_player1_joypad_index:1" "input_enable_hotkey_btn:10" "input_menu_toggle_btn:12" "input_exit_emulator_btn:11" "config_save_on_exit:true" "libretro_directory:~/.config/retroarch/cores"; do
  k=${kv%%:*}; v=${kv##*:}
  grep -q "^$k = " "$CFG" && sed -i "s|^$k = .*|$k = \"$v\"|" "$CFG" || echo "$k = \"$v\"" >> "$CFG"
done
chown -R retro:retro /home/retro/.config
msg_ok "Configured RetroArch"

msg_info "Cleaning up unit state"
systemctl mask --now proxmox-regenerate-snakeoil.service 2>/dev/null || true
systemctl reset-failed 2>/dev/null || true
msg_ok "Cleaned up unit state"

motd_ssh
customize
cleanup_lxc