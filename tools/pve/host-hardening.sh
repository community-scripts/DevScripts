#!/usr/bin/env bash

# Copyright (c) 2021-2026 community-scripts ORG
# Author: MickLesk (CanbiZ)
# License: MIT | https://github.com/community-scripts/DevScripts/raw/main/LICENSE

set -uo pipefail

function header_info() {
  [[ -t 1 ]] && clear
  cat <<"EOF"
    __  __           __     __  __               __           _
   / / / /___  _____/ /_   / / / /___ __________/ /__  ____  (_)___  ____ _
  / /_/ / __ \/ ___/ __/  / /_/ / __ `/ ___/ __  / _ \/ __ \/ / __ \/ __ `/
 / __  / /_/ (__  ) /_   / __  / /_/ / /  / /_/ /  __/ / / / / / / / /_/ /
/_/ /_/\____/____/\__/  /_/ /_/\__,_/_/   \__,_/\___/_/ /_/_/_/ /_/\__, /
                                                                  /____/
EOF
}

if [[ -t 1 ]]; then
  RD="\033[01;31m" YW="\033[33m" GN="\033[1;92m" BL="\033[36m" DIM="\033[2m" CL="\033[m"
else
  RD="" YW="" GN="" BL="" DIM="" CL=""
fi
CM="${GN}✓${CL}"
CROSS="${RD}✗${CL}"
WARN="${YW}!${CL}"
INFO="${BL}i${CL}"

msg_info() { echo -e " - ${YW}$1...${CL}"; }
msg_ok() { echo -e " ${CM} ${GN}$1${CL}"; }
msg_error() { echo -e " ${CROSS} ${RD}$1${CL}"; }
msg_warn() { echo -e " ${WARN} ${YW}$1${CL}"; }

source <(curl -fsSL "${COMMUNITY_SCRIPTS_CORE_URL:-https://raw.githubusercontent.com/community-scripts/core/main}/api/api.func" 2>/dev/null) 2>/dev/null || true
declare -f init_tool_telemetry &>/dev/null && init_tool_telemetry "host-hardening" "pve"

BACKTITLE="Proxmox VE Helper Scripts"
STATE_DIR="/usr/local/community-scripts/host-hardening"
STATE_FILE="${STATE_DIR}/applied"
SSH_DROPIN="/etc/ssh/sshd_config.d/01-community-scripts-hardening.conf"
PVEPROXY_CONF="/etc/default/pveproxy"
F2B_JAIL="/etc/fail2ban/jail.d/community-scripts-proxmox.conf"
F2B_FILTER="/etc/fail2ban/filter.d/community-scripts-proxmox.conf"
REVERT_AFTER=180
MODE="${HARDENING_MODE:-}"

if [[ "$(id -u)" -ne 0 ]]; then
  msg_error "This script must be run as root."
  exit 1
fi
if ! command -v pveversion >/dev/null 2>&1; then
  msg_error "No Proxmox VE detected."
  exit 1
fi

NODE="$(basename "$(readlink -f /etc/pve/local 2>/dev/null)" 2>/dev/null)"
[[ -n "$NODE" && "$NODE" != "local" ]] || NODE="$(hostname -s)"
NODE_COUNT="$(find /etc/pve/nodes -mindepth 1 -maxdepth 1 -type d 2>/dev/null | wc -l)"
CLUSTERED=no
[[ -f /etc/pve/corosync.conf ]] && CLUSTERED=yes
LOCALNET_INFO="$(pve-firewall localnet 2>/dev/null)"
LOCALNET="$(awk -F': ' '/local_network/{v=$2} END{print v}' <<<"$LOCALNET_INFO")"
HOST_IP="$(awk -F': ' '/local IP address/{print $2; exit}' <<<"$LOCALNET_INFO")"
[[ -n "$HOST_IP" ]] || HOST_IP="$(hostname -I 2>/dev/null | awk '{print $1}')"
CLIENT_IP="${SSH_CONNECTION:-}"
CLIENT_IP="${CLIENT_IP%% *}"
MOUNTED_CT=""

declare -A PVE_EOL=([6]="2022-09" [7]="2024-07" [8]="2026-08")
declare -a F_LEVEL=() F_AREA=() F_TEXT=() F_HINT=() F_FIX=()
declare -a GUEST_EMPTY_ROOT=() CT_STOPPED=() GUEST_SSH_FIX=() GUEST_UU_FIX=()
declare -a OTHER_LISTENERS=() GUESTS_OWN_FW=() APPLIED=()
declare -a PUBLIC_V4=() GLOBAL_V6=() ROOT_KEYS=() FW_OPTS_MISSING=()
declare -A GUEST_LABEL=()
EXTERNAL_KEYS=0
NODE_KEYS=0
EXPOSED=no
MGMT_BRIDGE=""
MGMT_TAG=""

cleanup() {
  [[ -n "$MOUNTED_CT" ]] && pct unmount "$MOUNTED_CT" >/dev/null 2>&1
  return 0
}
trap cleanup EXIT

finding() {
  local text="${3//[[:cntrl:]]/}"
  F_LEVEL+=("$1")
  F_AREA+=("$2")
  F_TEXT+=("${text//\\/\\\\}")
  F_HINT+=("${4:-}")
  F_FIX+=("${5:-}")
}

join_list() {
  local max=10 n=$# out="" i=0 x
  for x in "$@"; do
    ((i++ < max)) || break
    out+="${out:+, }$x"
  done
  ((n > max)) && out+=" and $((n - max)) more"
  echo "$out"
}

count() {
  if [[ "$1" == "1" ]]; then echo "1 $2"; else echo "$1 $2s"; fi
}

state_has() { grep -qxF "$1" "$STATE_FILE" 2>/dev/null; }
state_add() {
  mkdir -p "$STATE_DIR"
  state_has "$1" || echo "$1" >>"$STATE_FILE"
}
state_del() {
  [[ -f "$STATE_FILE" ]] || return 0
  grep -vxF "$1" "$STATE_FILE" >"${STATE_FILE}.tmp"
  mv "${STATE_FILE}.tmp" "$STATE_FILE"
}

fit_box() {
  local max
  BOX_ROWS=$(($(echo -e "$1" | fold -s -w 72 | wc -l) + ${2:-7}))
  BOX_SCROLL=()
  max=$(($(tput lines 2>/dev/null || echo 24) - 2))
  if ((BOX_ROWS > max)); then
    BOX_ROWS=$max
    BOX_SCROLL=(--scrolltext)
  fi
}
ask() {
  fit_box "$2"
  whiptail --backtitle "$BACKTITLE" --title "$1" --defaultno "${BOX_SCROLL[@]}" --yesno "$2" "$BOX_ROWS" 78
}
note() {
  fit_box "$2"
  whiptail --backtitle "$BACKTITLE" --title "$1" "${BOX_SCROLL[@]}" --msgbox "$2" "$BOX_ROWS" 78
}
input() {
  fit_box "$2" 9
  whiptail --backtitle "$BACKTITLE" --title "$1" "${BOX_SCROLL[@]}" --inputbox "$2" "$BOX_ROWS" 78 "$3" 3>&1 1>&2 2>&3
}
pause() { read -r -p " $1 " _; }

ip4_to_int() {
  local a b c d
  IFS=. read -r a b c d <<<"$1"
  echo $(((a << 24) + (b << 16) + (c << 8) + d))
}
ip4_in_cidr() {
  local ip="$1" net="${2%/*}" bits=32 mask
  [[ "$2" == */* ]] && bits="${2#*/}"
  [[ "$ip" =~ ^[0-9]+(\.[0-9]+){3}$ && "$net" =~ ^[0-9]+(\.[0-9]+){3}$ && "$bits" =~ ^[0-9]+$ ]] || return 1
  mask=$((bits == 0 ? 0 : (0xFFFFFFFF << (32 - bits)) & 0xFFFFFFFF))
  (($(($(ip4_to_int "$ip") & mask)) == $(($(ip4_to_int "$net") & mask))))
}
client_outside_localnet() { [[ -n "$CLIENT_IP" ]] && ! ip4_in_cidr "$CLIENT_IP" "${LOCALNET:-0.0.0.0/32}"; }
ip4_is_public() {
  local net
  [[ "$1" =~ ^[0-9]+(\.[0-9]+){3}$ ]] || return 1
  for net in 10.0.0.0/8 172.16.0.0/12 192.168.0.0/16 100.64.0.0/10 169.254.0.0/16 127.0.0.0/8 192.0.0.0/24 198.18.0.0/15; do
    ip4_in_cidr "$1" "$net" && return 1
  done
  return 0
}

# guest_run <ct:id|vm:id> <seconds> <script> [args]: runs sh inside a container or, through the guest agent, a VM
guest_run() {
  local kind="${1%%:*}" id="${1#*:}" t="$2" script="$3"
  shift 3
  if [[ "$kind" == "ct" ]]; then
    # pct exec would hand this shell's environment (proxy, TMPDIR) to the guest
    timeout "$t" pct exec "$id" -- env -i PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin HOME=/root LANG=C \
      sh -c "$script" sh "$@" 2>/dev/null
  else
    qm guest exec "$id" --timeout "$t" -- sh -c "$script" sh "$@" 2>/dev/null | perl -MJSON -e '
      local $/; my $d = eval { decode_json(<STDIN>) } || {};
      print $d->{"out-data"} // "";
      exit(($d->{exited} // 0) ? ($d->{exitcode} // 1) : 1)' 2>/dev/null
  fi
}
guest_name() {
  local n="${GUEST_LABEL[$1]:-}"
  [[ -n "$n" ]] || n="${1/ct:/CT }" n="${n/vm:/VM }"
  echo "$n"
}
guest_names() {
  local g out=()
  for g in "$@"; do out+=("$(guest_name "$g")"); done
  join_list "${out[@]}"
}

in_web_shell() {
  local pid=$$ comm
  while [[ -n "$pid" && "$pid" -gt 1 ]]; do
    comm="$(ps -o comm= -p "$pid" 2>/dev/null)"
    [[ "$comm" == termproxy* || "$comm" == vncterm* || "$comm" == spiceterm* ]] && return 0
    pid="$(ps -o ppid= -p "$pid" 2>/dev/null | tr -d ' ')"
  done
  return 1
}

sshd_dump() { sshd -G 2>/dev/null || sshd -T 2>/dev/null; }
# A socket-activated sshd dies on reload (it cannot bind the port systemd holds); a restart keeps sessions
sshd_reload() {
  if systemctl is-active --quiet ssh.socket 2>/dev/null; then
    systemctl try-restart ssh.service >/dev/null 2>&1
  else
    systemctl reload ssh >/dev/null 2>&1 || systemctl restart ssh >/dev/null 2>&1
  fi
}

fw_enabled() {
  awk '/^\[/{s=(toupper($0)=="[OPTIONS]")} s && /^enable:[[:space:]]*1/{f=1} END{exit !f}' "$1" 2>/dev/null
}

guest_main() { awk '/^\[/{exit} {print}' "$1"; }

# ---------------------------------------------------------------- checks

check_updates() {
  local sim pending security stale=""
  sim="$(LC_ALL=C apt-get -s dist-upgrade 2>/dev/null)"
  pending="$(grep -c '^Inst ' <<<"$sim")"
  security="$(grep -c '^Inst .*[Ss]ecurity' <<<"$sim")"
  [[ -n "$(find /var/lib/apt/lists -maxdepth 1 -name '*Release' -mtime -3 2>/dev/null | head -n1)" ]] ||
    stale=" The package lists are older than three days, so this may be incomplete."
  if ((pending > 0)); then
    finding warn System "${pending} package updates are waiting, ${security} of them from Debian security.${stale}" \
      "Install them under Node > Updates or with: apt update && apt dist-upgrade"
  elif [[ -n "$stale" ]]; then
    finding info System "No pending updates known.${stale}" "Refresh with: apt update"
  else
    finding ok System "All packages are up to date"
  fi
}

check_kernel() {
  local running newest
  running="$(uname -r)"
  newest="$(find /boot -maxdepth 1 -name 'vmlinuz-*-pve' -printf '%f\n' 2>/dev/null | sed 's/^vmlinuz-//' | sort -V | tail -n1)"
  if [[ "$running" != *-pve ]]; then
    finding info System "The running kernel ${running} is not a Proxmox kernel"
  elif [[ -n "$newest" && "$newest" != "$running" && "$(printf '%s\n%s\n' "$running" "$newest" | sort -V | tail -n1)" == "$newest" ]]; then
    finding warn System "Kernel ${newest} is installed, but ${running} is still running" \
      "Its fixes take effect after a reboot (unless you pinned the older kernel on purpose)."
  else
    finding ok System "The newest installed kernel is running (${running})"
  fi
}

check_repos() {
  local policy
  policy="$(LC_ALL=C apt-cache policy pve-manager 2>/dev/null)"
  if ! grep -Eq 'proxmox\.com/debian/pve' <<<"$policy"; then
    finding crit System "No working Proxmox package repository: this host gets no Proxmox updates" \
      "Usual cause: the enterprise repository without a subscription. The PVE Post Install tool sets the repositories."
  elif grep -Eq 'pve-?test' <<<"$policy"; then
    finding warn System "The Proxmox test repository is enabled" "It carries untested packages; meant for development hosts."
  else
    finding ok System "A Proxmox package repository is set up and answering"
  fi
}

check_version() {
  local major eol
  major="$(pveversion 2>/dev/null | sed -n 's|^pve-manager/\([0-9]*\).*|\1|p')"
  [[ "$major" =~ ^[0-9]+$ ]] || return 0
  eol="${PVE_EOL[$major]:-}"
  if ((major < 6)); then
    finding crit System "Proxmox VE ${major} has been without security updates for years" \
      "Upgrade step by step to a current release; the Proxmox wiki has a guide for each step."
  elif [[ -n "$eol" && "$(date +%Y-%m)" > "$eol" ]]; then
    finding crit System "Proxmox VE ${major} gets no security updates any more (support ended ${eol})" \
      "Upgrade to the next release: 'Upgrade from ${major} to $((major + 1))' in the Proxmox wiki."
  elif [[ -n "$eol" ]]; then
    finding warn System "Support for Proxmox VE ${major} ends ${eol}" \
      "Plan the upgrade: 'Upgrade from ${major} to $((major + 1))' in the Proxmox wiki."
  else
    finding ok System "Proxmox VE ${major} is a supported release"
  fi
}

check_cpu_flaws() {
  local f open=()
  for f in /sys/devices/system/cpu/vulnerabilities/*; do
    [[ -r "$f" ]] || continue
    grep -qi '^vulnerable' "$f" && open+=("$(basename "$f")")
  done
  if grep -qw 'mitigations=off' /proc/cmdline; then
    finding warn System "The kernel was started with mitigations=off: its protections against CPU flaws are switched off, guests can read each other's memory" \
      "Remove it from /etc/default/grub or /etc/kernel/cmdline, then run update-grub or proxmox-boot-tool refresh, and reboot."
  elif ((${#open[@]} > 0)); then
    finding warn System "The kernel reports this CPU as open to: $(join_list "${open[@]}")" \
      "Current CPU microcode and a current kernel usually close it. Details: grep . /sys/devices/system/cpu/vulnerabilities/*"
  else
    finding ok System "The kernel reports no open CPU flaw"
  fi
}

check_microcode() {
  local vendor pkg
  [[ "$(systemd-detect-virt 2>/dev/null)" == "none" ]] || return 0
  vendor="$(awk -F': ' '/^vendor_id/{print $2; exit}' /proc/cpuinfo)"
  case "$vendor" in
  GenuineIntel) pkg="intel-microcode" ;;
  AuthenticAMD) pkg="amd64-microcode" ;;
  *) return 0 ;;
  esac
  if dpkg-query -W -f='${Status}' "$pkg" 2>/dev/null | grep -q 'ok installed'; then
    finding ok System "CPU microcode updates are installed (${pkg})"
  else
    finding info System "No CPU microcode package (${pkg}): fixes for CPU flaws come only with firmware updates" \
      "The Processor Microcode tool installs it."
  fi
}

check_secureboot() {
  local var state
  if [[ ! -d /sys/firmware/efi ]]; then
    finding info System "Legacy BIOS boot: Secure Boot is not available"
    return 0
  fi
  var="$(find /sys/firmware/efi/efivars -maxdepth 1 -name 'SecureBoot-*' 2>/dev/null | head -n1)"
  state="$(od -An -t u1 "$var" 2>/dev/null | awk '{print $5}')"
  if [[ "$state" == "1" ]]; then
    finding ok System "Secure Boot is on"
  else
    finding info System "Secure Boot is off"
  fi
}

check_host_passwords() {
  local empty
  mapfile -t empty < <(awk -F: '$2==""{print $1}' /etc/shadow 2>/dev/null)
  if ((${#empty[@]} > 0)); then
    finding crit System "Host accounts with an empty password, which every login accepts: $(join_list "${empty[@]}")" \
      "Set one with 'passwd <name>' or lock the account with 'passwd -l <name>'."
  else
    finding ok System "No host account has an empty password"
  fi
}

check_cert() {
  local cert="/etc/pve/local/pveproxy-ssl.pem"
  [[ -f "$cert" ]] || cert="/etc/pve/local/pve-ssl.pem"
  [[ -f "$cert" ]] || return 0
  if openssl x509 -checkend 2592000 -noout -in "$cert" >/dev/null 2>&1; then
    finding ok System "The web interface certificate is valid for more than 30 days"
  else
    finding warn System "The web interface certificate has expired or expires within 30 days" \
      "Self-signed: pvecm updatecerts --force. ACME: Node > Certificates > Renew."
  fi
}

check_backups() {
  local n
  n="$(pvesh get /cluster/backup-info/not-backed-up --output-format json 2>/dev/null | grep -o '"vmid"' | wc -l)"
  ((n > 0)) && finding info System "Guests in no backup job: ${n}" "Datacenter > Backup shows them."
  return 0
}

scan_root_keys() {
  local file="/root/.ssh/authorized_keys" own line keypart blob comment node fp limited
  EXTERNAL_KEYS=0
  NODE_KEYS=0
  ROOT_KEYS=()
  [[ -r "$file" ]] || return 0
  own="$(cat /root/.ssh/id_*.pub 2>/dev/null | awk '{print $2}')"
  while read -r line; do
    [[ -z "$line" || "$line" == \#* ]] && continue
    keypart="$(grep -oE '(ssh-(rsa|ed25519|dss)|ecdsa-sha2-[a-z0-9-]+|sk-[a-z0-9@.-]+) [A-Za-z0-9+/=]+' <<<"$line" | head -n1)"
    [[ -n "$keypart" ]] || continue
    blob="${keypart#* }"
    comment="${line#*"$blob"}"
    comment="${comment//[[:cntrl:]]/}"
    comment="${comment# }"
    if grep -qxF "$blob" <<<"$own"; then
      NODE_KEYS=$((NODE_KEYS + 1))
      continue
    fi
    for node in /etc/pve/nodes/*/; do
      if [[ "$comment" == "root@$(basename "$node")" ]]; then
        NODE_KEYS=$((NODE_KEYS + 1))
        continue 2
      fi
    done
    limited=""
    if [[ "$line" == *command=* ]]; then
      limited=", limited to one command"
    else
      EXTERNAL_KEYS=$((EXTERNAL_KEYS + 1))
    fi
    fp="$(ssh-keygen -lf - <<<"$keypart" 2>/dev/null | awk '{print $2}')"
    comment="${comment:0:40}"
    ROOT_KEYS+=("${comment:-no name} (${keypart%% *} ${fp:0:23}${limited})")
  done <"$file"
}

check_ssh() {
  local cfg root pw lvl=warn where=""
  scan_root_keys
  if ! systemctl is-active --quiet ssh.service 2>/dev/null && ! systemctl is-active --quiet ssh.socket 2>/dev/null; then
    finding ok Access "SSH is not running"
    return 0
  fi
  if [[ "$EXPOSED" == "yes" ]]; then
    lvl=crit
    where=", on a host with a public address"
  fi
  cfg="$(sshd_dump)"
  root="$(awk '$1=="permitrootlogin"{print $2}' <<<"$cfg")"
  pw="$(awk '$1=="passwordauthentication"{print $2}' <<<"$cfg")"
  case "$root" in
  yes)
    if [[ "$pw" != "yes" ]]; then
      finding ok Access "SSH accepts no passwords"
    elif ((EXTERNAL_KEYS > 0)); then
      finding "$lvl" Access "root can sign in over SSH with a password${where}" "" ssh
    else
      finding "$lvl" Access "root can sign in over SSH with a password${where}, and no SSH key of yours is stored" \
        "Store your public key first (ssh-copy-id root@${HOST_IP}), then run this tool again to switch to keys only."
    fi
    ;;
  no)
    if [[ "$CLUSTERED" == "yes" ]]; then
      finding warn Access "root cannot sign in over SSH at all, but this node is in a cluster" \
        "Migration, replication and the console of other nodes use SSH as root. Use 'PermitRootLogin prohibit-password'."
    else
      finding ok Access "root cannot sign in over SSH"
    fi
    ;;
  *) finding ok Access "root signs in over SSH with a key only" ;;
  esac
}

check_root_access() {
  local extra="" u uid0=() users=() nopw=()
  if ((${#ROOT_KEYS[@]} > 0)); then
    ((NODE_KEYS > 0)) && extra=" (not counting $(count "$NODE_KEYS" key) the nodes use among themselves)"
    finding info Access "SSH keys that open root on this host${extra}: $(join_list "${ROOT_KEYS[@]}")" \
      "Remove what you do not recognise from /root/.ssh/authorized_keys. Compare with: ssh-keygen -lf <your key>.pub"
  fi
  mapfile -t uid0 < <(awk -F: '$3==0 && $1!="root"{print $1}' /etc/passwd)
  ((${#uid0[@]} > 0)) &&
    finding crit Access "Besides root, these accounts have user ID 0 and with it all of root's rights: $(join_list "${uid0[@]}")" \
      "Unless you created them yourself, treat the host as taken over."
  while read -r u; do
    [[ -n "$u" ]] || continue
    if id -nG "$u" 2>/dev/null | grep -qw sudo; then users+=("${u} (sudo)"); else users+=("$u"); fi
  done < <(awk -F: '$3>=1000 && $3<65534 && $7 !~ /(nologin|false|sync|shutdown|halt)$/{print $1}' /etc/passwd)
  ((${#users[@]} > 0)) &&
    finding info Access "Host accounts besides root that can sign in: $(join_list "${users[@]}")"
  if command -v sudo >/dev/null 2>&1; then
    mapfile -t nopw < <(grep -hEv '^[[:space:]]*(#|$)' /etc/sudoers /etc/sudoers.d/* 2>/dev/null | awk '/NOPASSWD/{print $1}' | sort -u)
    ((${#nopw[@]} > 0)) &&
      finding warn Access "sudo without a password for: $(join_list "${nopw[@]}")" \
        "Whoever gets into such an account is root at once. The lines are in /etc/sudoers and /etc/sudoers.d."
  fi
  return 0
}

check_hashes() {
  local old=() weak=()
  mapfile -t weak < <(awk -F: '$2 ~ /^\$1\$/ || $2 ~ /^_/ || ($2 !~ /^[$!*]/ && length($2)==13) {print $1}' /etc/shadow 2>/dev/null)
  ((${#weak[@]} > 0)) &&
    finding warn Access "Host accounts whose password is stored in an outdated format (MD5 or DES): $(join_list "${weak[@]}")" \
      "Set the password again with 'passwd <name>'; it is then stored in the current format."
  mapfile -t old < <(awk -F: '$2 ~ /^\$5\$/{print $1 "@pve"}' /etc/pve/priv/shadow.cfg 2>/dev/null)
  ((${#old[@]} > 0)) &&
    finding info Access "Accounts of the Proxmox realm whose password is stored in the older SHA-256 format: $(join_list "${old[@]}")" \
      "Setting the password again (Datacenter > Permissions > Users > Password) stores it in the current format."
  return 0
}

check_tfa() {
  local with_tfa users u oidc missing=()
  with_tfa="$(pvesh get /access/tfa --output-format json 2>/dev/null | perl -MJSON -e '
    local $/; my $d = eval { decode_json(<STDIN>) } || [];
    for my $u (@$d) { print "$u->{userid}\n" if grep { ($_->{type} // "") ne "recovery" } @{ $u->{entries} || [] } }' 2>/dev/null)"
  oidc="$(awk '$1=="openid:"{print $2}' /etc/pve/domains.cfg 2>/dev/null)"
  users="$(awk -F: '$1=="user" && $3==1 {print $2}' /etc/pve/user.cfg 2>/dev/null)"
  while read -r u; do
    [[ -n "$u" && "$u" != "root@pam" ]] || continue
    grep -qxF "${u##*@}" <<<"$oidc" && continue
    grep -qxF "$u" <<<"$with_tfa" || missing+=("$u")
  done <<<"$users"
  if grep -qx 'root@pam' <<<"$with_tfa"; then
    finding ok Access "root@pam has a second factor for the web interface"
  else
    finding warn Access "root@pam has no second factor for the web interface: the password alone opens everything" \
      "Add one under Datacenter > Permissions > Two Factor (TOTP or a security key) and keep the recovery keys."
  fi
  ((${#missing[@]} > 0)) &&
    finding info Access "Other accounts without a second factor: $(join_list "${missing[@]}")" \
      "A realm can require one for all its users (Datacenter > Permissions > Realms > Require TFA)."
  return 0
}

check_tokens() {
  local full=() admins
  mapfile -t full < <(awk -F: '$1=="token" && $4==0 {print $2}' /etc/pve/user.cfg 2>/dev/null)
  if ((${#full[@]} > 0)); then
    finding warn Access "API tokens with the full rights of their user: $(join_list "${full[@]}")" \
      "Tick Privilege Separation and give the token only the roles it needs (Datacenter > Permissions > API Tokens)."
  else
    finding ok Access "No API token carries the full rights of its user"
  fi
  admins="$(awk -F: '$1=="acl" && $3=="/" && $5 ~ /(^|,)Administrator(,|$)/ {print $4}' /etc/pve/user.cfg 2>/dev/null | tr ',' '\n' | sort -u | paste -sd, | sed 's/,/, /g')"
  [[ -n "$admins" ]] && finding info Access "Administrator on the whole datacenter besides root@pam: ${admins}"
  return 0
}

check_fail2ban() {
  local jails j ssh_jail=no web_jail=no
  if ! command -v fail2ban-client >/dev/null 2>&1 || ! systemctl is-active --quiet fail2ban 2>/dev/null; then
    finding warn Access "Nothing slows down password guessing on SSH and the web interface (no fail2ban)" "" fail2ban
    return 0
  fi
  jails="$(fail2ban-client status 2>/dev/null | sed -n 's/.*Jail list:[[:space:]]*//p' | tr -d ' ' | tr ',' '\n')"
  while read -r j; do
    [[ -n "$j" ]] || continue
    [[ "$j" == sshd* ]] && ssh_jail=yes
    fail2ban-client get "$j" failregex 2>/dev/null | grep -q pvedaemon && web_jail=yes
  done <<<"$jails"
  if [[ "$ssh_jail" == "yes" && "$web_jail" == "yes" ]]; then
    finding ok Access "fail2ban watches SSH and the web interface"
  elif [[ "$ssh_jail" == "yes" ]]; then
    finding warn Access "fail2ban watches SSH, but not the web interface" "" fail2ban
  else
    finding warn Access "fail2ban is running, but watches neither SSH nor the web interface completely" "" fail2ban
  fi
}

check_notifications() {
  local mail
  mail="$(awk -F: '$1=="user" && $2=="root@pam" {print $7}' /etc/pve/user.cfg 2>/dev/null)"
  if [[ -z "$mail" ]] && ! grep -Eq '^(smtp|gotify|webhook):|^[[:space:]]+mailto[[:space:]]' /etc/pve/notifications.cfg 2>/dev/null; then
    finding warn Access "Notices about updates, failed backups and disk errors reach nobody: root@pam has no e-mail address and no other target exists" "" notify
  else
    finding ok Access "Notifications have a target"
  fi
}

detect_network() {
  local addr ifc
  PUBLIC_V4=()
  EXPOSED=no
  MGMT_BRIDGE=""
  MGMT_TAG=""
  while read -r addr; do
    ip4_is_public "${addr%/*}" && PUBLIC_V4+=("${addr%/*}")
  done < <(ip -o -4 addr show scope global 2>/dev/null | awk '{print $4}')
  mapfile -t GLOBAL_V6 < <(ip -o -6 addr show scope global 2>/dev/null | awk '$4 !~ /^f[cd]/{sub(/\/.*/, "", $4); print $4}')
  ((${#PUBLIC_V4[@]} > 0)) && EXPOSED=yes
  ifc="$(ip -o -4 addr show 2>/dev/null | awk -v ip="$HOST_IP" '{split($4, a, "/"); if (a[1] == ip) {sub(/@.*/, "", $2); print $2; exit}}')"
  if [[ "$ifc" =~ ^(.+)\.([0-9]+)$ && -d "/sys/class/net/${BASH_REMATCH[1]}/bridge" ]]; then
    MGMT_BRIDGE="${BASH_REMATCH[1]}"
    MGMT_TAG="${BASH_REMATCH[2]}"
  elif [[ -n "$ifc" && -d "/sys/class/net/${ifc}/bridge" ]]; then
    MGMT_BRIDGE="$ifc"
  fi
}

check_exposure() {
  if [[ "$EXPOSED" == "yes" ]]; then
    finding warn Network "This host has a public address ($(join_list "${PUBLIC_V4[@]}")): unless a firewall in front of it filters, the whole internet reaches it" \
      "Web interface and SSH should then answer chosen addresses only, or sit behind a VPN."
  elif ((${#GLOBAL_V6[@]} > 0)); then
    finding info Network "This host has a global IPv6 address (${GLOBAL_V6[0]}): whether it is reachable from outside depends on the IPv6 firewall of your router"
  else
    finding ok Network "The host has no public address of its own (a port forward on the router can still expose it)"
  fi
}

check_web_access() {
  if grep -Eq '^[[:space:]]*(ALLOW_FROM|LISTEN_IP)=' "$PVEPROXY_CONF" 2>/dev/null; then
    finding ok Network "The web interface is limited to chosen addresses (${PVEPROXY_CONF})"
  elif fw_enabled /etc/pve/firewall/cluster.fw; then
    finding ok Network "The firewall limits the web interface to the management networks"
  elif [[ "$EXPOSED" == "yes" ]]; then
    finding crit Network "The web interface on port 8006 answers every address, on a host with a public address" "" pveproxy
  else
    finding warn Network "The web interface on port 8006 answers every address that can reach this host" "" pveproxy
  fi
}

fw_options_missing() {
  local json
  FW_OPTS_MISSING=()
  json="$(pvesh get "/nodes/${NODE}/firewall/options" --output-format json 2>/dev/null)" || return 0
  grep -Eq '"protection_synflood" *: *1' <<<"$json" || FW_OPTS_MISSING+=(protection_synflood)
  grep -Eq '"tcpflags" *: *1' <<<"$json" || FW_OPTS_MISSING+=(tcpflags)
  grep -Eq '"log_level_in" *: *"(emerg|alert|crit|err|warning|notice|info|debug)"' <<<"$json" || FW_OPTS_MISSING+=(log_level_in)
}
fw_option_names() {
  local o out=()
  for o in "$@"; do
    case "$o" in
    protection_synflood) out+=("SYN flood protection") ;;
    tcpflags) out+=("drop of invalid TCP flag combinations") ;;
    log_level_in) out+=("log of dropped packets") ;;
    esac
  done
  join_list "${out[@]}"
}

check_firewall() {
  local f
  GUESTS_OWN_FW=()
  for f in /etc/pve/firewall/[0-9]*.fw; do
    [[ -f "$f" ]] || continue
    fw_enabled "$f" && GUESTS_OWN_FW+=("$(basename "$f" .fw)")
  done
  if ! fw_enabled /etc/pve/firewall/cluster.fw; then
    finding warn Network "The Proxmox firewall is switched off for the whole datacenter" "" firewall
  elif grep -Eq '^enable:[[:space:]]*0' "/etc/pve/nodes/${NODE}/host.fw" 2>/dev/null; then
    finding warn Network "The firewall is on for the datacenter but switched off for this node" \
      "Node > Firewall > Options > Firewall"
  else
    finding ok Network "The Proxmox firewall is on (local network: ${LOCALNET:-unknown})"
    fw_options_missing
    ((${#FW_OPTS_MISSING[@]} > 0)) &&
      finding info Network "Firewall extras that are off on this node: $(fw_option_names "${FW_OPTS_MISSING[@]}")" "" fw-options
  fi
  return 0
}

check_doors() {
  local lvl=info fwd=() exports=() shares=()
  [[ "$EXPOSED" == "yes" ]] && lvl=warn
  mapfile -t fwd < <({
    nft list ruleset 2>/dev/null
    iptables-save -t nat 2>/dev/null
    iptables-legacy-save -t nat 2>/dev/null
  } | grep -oE 'dnat( ip6?)? to [^ ;]+|--to-destination [^ ]+' | awk '{print $NF}' | grep -E '^[0-9[]' | sort -u)
  ((${#fwd[@]} > 0)) &&
    finding "$lvl" Network "Port forwards on this host lead to: $(join_list "${fwd[@]}")" \
      "Each makes that service reachable from wherever the host is reachable. Check that every one is still wanted."
  if systemctl is-active --quiet nfs-server 2>/dev/null; then
    mapfile -t exports < <(awk '!/^[[:space:]]*(#|$)/{
      for (i = 2; i <= NF; i++) if ($i == "*" || $i ~ /^(\*|0\.0\.0\.0\/0|::\/0)?\(/) {
        o = $i; sub(/^[^(]*\(?/, "", o); sub(/\)$/, "", o)
        if (o ~ /(^|,)rw(,|$)/) print $1 " (writable" ((o ~ /no_root_squash/) ? ", root stays root" : "") ")"
        else print $1 " (read-only)"
      }}' /etc/exports /etc/exports.d/*.exports 2>/dev/null)
    ((${#exports[@]} > 0)) &&
      finding warn Network "NFS exports open to every address: $(join_list "${exports[@]}")" \
        "Name the clients or the network instead of '*' in /etc/exports, then run: exportfs -ra"
  fi
  if systemctl is-active --quiet smbd 2>/dev/null && command -v testparm >/dev/null 2>&1; then
    mapfile -t shares < <(testparm -s 2>/dev/null | awk '/^\[/{s = $0; gsub(/[][]/, "", s)} tolower($0) ~ /guest ok *= *yes/{print s}')
    ((${#shares[@]} > 0)) &&
      finding warn Network "Samba shares open without a password: $(join_list "${shares[@]}")" \
        "Remove 'guest ok' from the share in /etc/samba/smb.conf, then run: systemctl reload smbd"
  fi
  return 0
}

known_port() {
  local proto="$1" port="$2"
  if [[ "$proto" == "tcp" ]]; then
    case "$port" in 22 | 8006 | 3128 | 111 | 3300 | 6789) return 0 ;; esac
    ((port >= 5900 && port <= 5999)) || ((port >= 60000 && port <= 60050)) || ((port >= 6800 && port <= 7568))
  else
    [[ "$port" == "111" ]] || ((port >= 5405 && port <= 5412))
  fi
}

check_listeners() {
  local proto port proc rpc=no
  OTHER_LISTENERS=()
  while read -r proto port proc; do
    [[ "$port" =~ ^[0-9]+$ ]] || continue
    [[ "$port" == "111" ]] && rpc=yes
    known_port "$proto" "$port" || OTHER_LISTENERS+=("${proto}/${port} (${proc})")
  done < <(ss -Hlntup 2>/dev/null | awk '{
      n=split($5,a,":"); port=a[n]; addr=substr($5,1,length($5)-length(port)-1)
      if (addr ~ /^127\./ || addr=="[::1]" || addr ~ /%lo$/) next
      proc="?"; if (match($0,/users:\(\("[^"]+"/)) proc=substr($0,RSTART+9,RLENGTH-10)
      print $1, port, proc }' | sort -u -k1,2)
  ((${#OTHER_LISTENERS[@]} > 0)) &&
    finding info Network "Besides Proxmox itself, these answer on the network: $(join_list "${OTHER_LISTENERS[@]}")" \
      "Check that each is wanted. With the firewall on they need their own rule."
  if [[ "$rpc" == "yes" ]] && ! grep -Eq '^nfs:' /etc/pve/storage.cfg 2>/dev/null &&
    ! systemctl is-active --quiet nfs-server 2>/dev/null && ! grep -Eq ' nfs4? ' /proc/mounts; then
    finding info Network "rpcbind answers on port 111, and nothing here uses NFS (no NFS storage, mount or server)" "" rpcbind
  fi
  return 0
}

read -r -d '' GUEST_PROBE <<'EOF'
awk -F: '$2==""{print "EMPTY:"$1} $1=="root"{print "ROOT:" (($2 ~ /^[!*]/) ? "locked" : "set")}' /etc/shadow 2>/dev/null
echo "OS:$(sed -n 's/^ID=//p' /etc/os-release 2>/dev/null | tr -d '"')"
command -v chpasswd >/dev/null 2>&1 && echo "PW:chpasswd"
if command -v sshd >/dev/null 2>&1; then
  (sshd -G 2>/dev/null || sshd -T 2>/dev/null) | awk '$1=="permitrootlogin"||$1=="passwordauthentication"{print "SSH:"$1":"$2}'
  (ss -ltn 2>/dev/null || netstat -ltn 2>/dev/null) | grep -q ':22 ' && echo "SSH:listening:yes"
  grep -Eqi '^[[:space:]]*Include[[:space:]]+/etc/ssh/sshd_config\.d/' /etc/ssh/sshd_config 2>/dev/null && echo "SSH:include:yes"
  k=$(awk 'NF && $1 !~ /^#/{n++} END{print n+0}' /root/.ssh/authorized_keys 2>/dev/null)
  echo "KEYS:${k:-0}"
fi
if command -v apt-get >/dev/null 2>&1; then
  s=$(LC_ALL=C apt-get -s -o Debug::NoLocking=1 dist-upgrade 2>/dev/null | grep '^Inst ')
  f=stale
  [ -n "$(find /var/lib/apt/lists -maxdepth 1 -name '*Release' -mtime -14 2>/dev/null | head -n 1)" ] && f=fresh
  echo "UPD:$(printf '%s' "$s" | grep -c '^Inst '):$(printf '%s' "$s" | grep -ci security):$f"
  u=no
  command -v unattended-upgrade >/dev/null 2>&1 && apt-config dump 2>/dev/null | grep -q '^APT::Periodic::Unattended-Upgrade "1"' && u=yes
  echo "UU:$u"
fi
EOF

read -r -d '' GUEST_SSH_APPLY <<'EOF'
f=/etc/ssh/sshd_config.d/01-community-scripts-hardening.conf
dump() { sshd -G 2>/dev/null || sshd -T 2>/dev/null; }
# A socket-activated sshd dies on reload (it cannot bind the port systemd holds); a restart keeps sessions
reload() {
  if systemctl is-active --quiet ssh.socket 2>/dev/null; then
    systemctl try-restart ssh.service 2>/dev/null
  else
    systemctl reload ssh 2>/dev/null || systemctl reload sshd 2>/dev/null || rc-service sshd reload >/dev/null 2>&1 || service ssh reload >/dev/null 2>&1
  fi
  return 0
}
if [ "$1" = "undo" ]; then
  rm -f "$f"
  reload
  exit 0
fi
printf '# Written by the community-scripts Host Hardening tool\nPermitRootLogin prohibit-password\n' >"$f"
if ! dump >/dev/null; then
  rm -f "$f"
  exit 2
fi
case "$(dump | awk '$1=="permitrootlogin"{print $2}')" in
prohibit-password | without-password | no | forced-commands-only)
  reload
  exit 0
  ;;
esac
rm -f "$f"
exit 3
EOF

read -r -d '' GUEST_UU_APPLY <<'EOF'
only=/etc/apt/apt.conf.d/51community-scripts-security-only
auto=/etc/apt/apt.conf.d/52community-scripts-auto-upgrades
export DEBIAN_FRONTEND=noninteractive LC_ALL=C
if [ "$1" = "undo" ]; then
  rm -f "$only" "$auto"
  if [ "$2" = "purge" ]; then
    apt-get purge -y unattended-upgrades >/dev/null 2>&1
    command -v unattended-upgrade >/dev/null 2>&1 && exit 4
  fi
  exit 0
fi
new=no
if ! command -v unattended-upgrade >/dev/null 2>&1; then
  log="$(apt-get install -y unattended-upgrades 2>&1)" || {
    apt-get update >/dev/null 2>&1
    log="$(apt-get install -y unattended-upgrades 2>&1)"
  } || {
    why="$(printf '%s\n' "$log" | sed -n 's/^E: //p' | head -n 1)"
    [ -n "$why" ] || why="$(printf '%s\n' "$log" | grep . | tail -n 1)"
    echo "ERR:${why:-apt-get gave no reason}"
    exit 2
  }
  new=yes
fi
if [ "$(sed -n 's/^ID=//p' /etc/os-release | tr -d '"')" = "debian" ]; then
  cat >"$only" <<'CONF'
// Written by the community-scripts Host Hardening tool
#clear Unattended-Upgrade::Origins-Pattern;
Unattended-Upgrade::Origins-Pattern {
        "origin=Debian,codename=${distro_codename}-security,label=Debian-Security";
        "origin=Debian,codename=${distro_codename},label=Debian-Security";
};
CONF
fi
cat >"$auto" <<'CONF'
// Written by the community-scripts Host Hardening tool
APT::Periodic::Update-Package-Lists "1";
APT::Periodic::Unattended-Upgrade "1";
CONF
systemctl enable --now apt-daily.timer apt-daily-upgrade.timer >/dev/null 2>&1
if ! apt-config dump 2>/dev/null | grep -q '^APT::Periodic::Unattended-Upgrade "1"'; then
  rm -f "$only" "$auto"
  [ "$new" = yes ] && apt-get purge -y unattended-upgrades >/dev/null 2>&1
  exit 3
fi
echo "NEW:$new"
EOF

count_nics() {
  local line
  while read -r line; do
    [[ -n "$line" ]] || continue
    NICS=$((NICS + 1))
    [[ "$line" == *firewall=1* ]] || NICS_NOFW=$((NICS_NOFW + 1))
  done < <(grep -E '^net[0-9]+:' <<<"$1")
}

guest_in_mgmt() {
  local line tag
  [[ -n "$MGMT_BRIDGE" ]] || return 1
  while read -r line; do
    [[ "$line" =~ bridge=${MGMT_BRIDGE}(,|$) ]] || continue
    tag=""
    [[ "$line" =~ (^|,)tag=([0-9]+) ]] && tag="${BASH_REMATCH[2]}"
    [[ "$tag" == "$MGMT_TAG" ]] && return 0
  done < <(grep -E '^net[0-9]+:' <<<"$1")
  return 1
}

risky_host_path() {
  case "${1%/}" in
  "" | /etc | /etc/* | /root | /root/* | /boot | /boot/* | /usr | /usr/* | /bin | /sbin | /lib | /lib64 | /var | /var/lib | \
    /var/lib/pve-cluster | /var/lib/pve-cluster/* | /var/lib/lxc | /var/lib/lxc/* | /dev | /proc | /sys | /run | /var/run | */docker.sock) return 0 ;;
  esac
  return 1
}

risky_mounts() {
  local line src opts
  while read -r line; do
    case "$line" in
    mp[0-9]*:*)
      src="${line#*:}"
      src="${src# }"
      opts=",${src#*,},"
      src="${src%%,*}"
      [[ "$src" == /* && "$opts" != *,ro=1,* ]] || continue
      ;;
    lxc.mount.entry:*)
      read -r src _ _ opts _ <<<"${line#*:}"
      [[ ",${opts}," == *,ro,* ]] && continue
      ;;
    *) continue ;;
    esac
    risky_host_path "$src" && echo "$src"
  done <<<"$1"
  return 0
}

# Appends to the lists of check_guests; returns 1 when the guest gave no answer
inspect_guest() {
  local key="$1" label="${GUEST_LABEL[$1]}" out empty keys upd total sec age
  [[ -t 1 ]] && printf '\r - Looking into %s   ' "${label%% (*}"
  out="$(guest_run "$key" 60 "$GUEST_PROBE")"
  [[ -n "$out" ]] || return 1
  empty="$(sed -n 's/^EMPTY://p' <<<"$out" | paste -sd, | sed 's/,/, /g')"
  if [[ -n "$empty" ]] && grep -qx 'OS:haos' <<<"$out"; then
    bydesign+=("$label")
  elif [[ -n "$empty" ]]; then
    emptypw+=("${label}: ${empty}")
    # qm guest passwd needs chpasswd inside the VM
    if grep -qx 'EMPTY:root' <<<"$out" && { [[ "$key" == ct:* ]] || grep -qx 'PW:chpasswd' <<<"$out"; }; then
      GUEST_EMPTY_ROOT+=("$key")
    fi
  fi
  if grep -qx 'ROOT:set' <<<"$out" && grep -qx 'SSH:permitrootlogin:yes' <<<"$out" &&
    grep -qx 'SSH:passwordauthentication:yes' <<<"$out" && grep -qx 'SSH:listening:yes' <<<"$out" &&
    ! grep -qx 'EMPTY:root' <<<"$out"; then
    keys="$(sed -n 's/^KEYS://p' <<<"$out")"
    if [[ "${keys:-0}" =~ ^[1-9] ]] && grep -qx 'SSH:include:yes' <<<"$out"; then
      sshpw+=("$label")
      GUEST_SSH_FIX+=("$key")
    else
      sshpw_nokey+=("$label")
    fi
  fi
  upd="$(sed -n 's/^UPD://p' <<<"$out")"
  if [[ -n "$upd" ]]; then
    IFS=: read -r total sec age <<<"$upd"
    apt_guests=$((apt_guests + 1))
    [[ "$sec" =~ ^[1-9] ]] && secupd+=("${label}: ${sec}")
    [[ "$age" == "stale" ]] && stale+=("$label")
    if grep -qx 'UU:no' <<<"$out" && grep -Eqx 'OS:(debian|ubuntu)' <<<"$out"; then
      noauto+=("$label")
      GUEST_UU_FIX+=("$key")
    fi
  fi
  return 0
}

check_guests() {
  local conf id name label main status key m n_ct=0 n_vm=0 vm_skipped=0 total=0 shared=0 apt_guests=0 net=""
  local priv=() privnest=() loose=() mounts=() emptypw=() bydesign=() sshpw=() sshpw_nokey=() secupd=() stale=() noauto=()
  local -A ct_status=() vm_status=()
  GUEST_EMPTY_ROOT=()
  CT_STOPPED=()
  GUEST_SSH_FIX=()
  GUEST_UU_FIX=()
  GUEST_LABEL=()
  NICS=0
  NICS_NOFW=0
  while read -r id status _; do
    [[ "$id" =~ ^[0-9]+$ ]] && ct_status[$id]="$status"
  done < <(pct list 2>/dev/null)
  while read -r id _ status _; do
    [[ "$id" =~ ^[0-9]+$ ]] && vm_status[$id]="$status"
  done < <(qm list 2>/dev/null)

  for conf in /etc/pve/lxc/*.conf; do
    [[ -f "$conf" ]] || continue
    id="$(basename "$conf" .conf)"
    main="$(guest_main "$conf")"
    grep -q '^template:[[:space:]]*1' <<<"$main" && continue
    name="$(awk '$1=="hostname:"{print $2}' <<<"$main")"
    label="${id} (${name:-?})"
    key="ct:${id}"
    GUEST_LABEL[$key]="CT ${label}"
    total=$((total + 1))
    guest_in_mgmt "$main" && shared=$((shared + 1))
    if ! grep -q '^unprivileged:[[:space:]]*1' <<<"$main"; then
      if grep -Eq '^features:.*nesting=1' <<<"$main"; then privnest+=("$label"); else priv+=("$label"); fi
    fi
    grep -Eq '^lxc\.apparmor\.profile:[[:space:]]*unconfined|^lxc\.cap\.drop:[[:space:]]*$|^lxc\.cgroup2?\.devices\.allow:[[:space:]]*a[[:space:]]*$' <<<"$main" && loose+=("$label")
    m="$(risky_mounts "$main" | sort -u | paste -sd' ')"
    [[ -n "$m" ]] && mounts+=("${label}: ${m}")
    count_nics "$main"

    if [[ "${ct_status[$id]:-}" != "running" ]]; then
      CT_STOPPED+=("$id")
      continue
    fi
    inspect_guest "$key" && n_ct=$((n_ct + 1))
  done

  for conf in /etc/pve/qemu-server/*.conf; do
    [[ -f "$conf" ]] || continue
    id="$(basename "$conf" .conf)"
    main="$(guest_main "$conf")"
    grep -q '^template:[[:space:]]*1' <<<"$main" && continue
    name="$(awk '$1=="name:"{print $2}' <<<"$main")"
    key="vm:${id}"
    GUEST_LABEL[$key]="VM ${id} (${name:-?})"
    total=$((total + 1))
    guest_in_mgmt "$main" && shared=$((shared + 1))
    count_nics "$main"
    if [[ "${vm_status[$id]:-}" == "running" ]] && grep -Eq '^agent:[[:space:]]*(1|enabled=1)' <<<"$main" &&
      ! grep -Eq '^ostype:[[:space:]]*w' <<<"$main" && timeout 8 qm agent "$id" ping >/dev/null 2>&1 && inspect_guest "$key"; then
      n_vm=$((n_vm + 1))
    else
      vm_skipped=$((vm_skipped + 1))
    fi
  done
  [[ -t 1 ]] && printf '\r\033[K'

  if ((${#GUEST_EMPTY_ROOT[@]} > 0)); then
    finding crit Guests "Guests with an empty password, which every login inside accepts: $(join_list "${emptypw[@]}")" "" guest-rootpw
  elif ((${#emptypw[@]} > 0)); then
    finding crit Guests "Guests with an empty password, which every login inside accepts: $(join_list "${emptypw[@]}")" \
      "Inside the guest: passwd <name>, or passwd -l <name> to lock the account."
  elif ((${#bydesign[@]} > 0)); then
    finding ok Guests "No account in the guests looked into has an empty password, apart from root in $(join_list "${bydesign[@]}"): Home Assistant OS ships it that way, and only the VM's console gets there"
  elif ((n_ct + n_vm > 0)); then
    finding ok Guests "No account in the guests looked into has an empty password"
  fi
  ((${#privnest[@]} > 0)) &&
    finding warn Guests "Privileged containers with nesting, where root inside is close to root on the host: $(join_list "${privnest[@]}")" \
      "Rebuild them unprivileged; the PVE Privilege Converter tool does it from a backup."
  ((${#priv[@]} > 0)) &&
    finding warn Guests "Privileged containers: $(join_list "${priv[@]}")" \
      "Rebuild them unprivileged unless the app needs it; the PVE Privilege Converter tool does it from a backup."
  ((${#loose[@]} > 0)) &&
    finding warn Guests "Containers with loosened confinement (AppArmor off, all capabilities kept or all devices allowed): $(join_list "${loose[@]}")" \
      "Often left by USB or GPU passthrough. Look at the lxc.* lines in /etc/pve/lxc/<id>.conf and keep only what the app needs."
  ((${#mounts[@]} > 0)) &&
    finding warn Guests "Containers with a writable mount of a sensitive host path: $(join_list "${mounts[@]}")" \
      "root inside can change the host through it. Mount it read-only (ro=1) or mount only the folder the app needs."
  ((${#sshpw[@]} > 0)) &&
    finding warn Guests "root can sign in over SSH with a password, although a key is stored, in: $(join_list "${sshpw[@]}")" "" guest-ssh
  ((${#sshpw_nokey[@]} > 0)) &&
    finding warn Guests "root can sign in over SSH with a password in: $(join_list "${sshpw_nokey[@]}")" \
      "Store a key inside first (ssh-copy-id root@<guest>), then run this tool again to switch to keys only."
  if ((${#secupd[@]} > 0)); then
    finding warn Guests "Security updates are waiting in: $(join_list "${secupd[@]}")" \
      "Inside the guest: apt update && apt dist-upgrade. The PVE LXC Updater tool does it for all containers."
  elif ((apt_guests > ${#stale[@]})); then
    finding ok Guests "No security update is waiting in $(count "$((apt_guests - ${#stale[@]}))" "Debian or Ubuntu guest") with current package lists"
  fi
  ((${#stale[@]} > 0)) &&
    finding info Guests "Package lists older than two weeks, so waiting updates are unknown, in: $(join_list "${stale[@]}")" \
      "Inside the guest: apt update. The PVE LXC Updater tool does it for all containers."
  ((${#noauto[@]} > 0)) &&
    finding info Guests "Security updates are not installed automatically in: $(join_list "${noauto[@]}")" "" guest-uu
  if ((shared > 0)); then
    [[ -n "$MGMT_TAG" ]] && net=", VLAN ${MGMT_TAG}"
    finding info Guests "${shared} of ${total} guests are in the same network as the host's own address (${MGMT_BRIDGE}${net}): a taken-over guest reaches web interface and SSH directly" \
      "A VLAN or bridge of their own for guests keeps them away; so does limiting the web interface to chosen addresses."
  fi
  ((NICS_NOFW > 0)) &&
    finding info Guests "${NICS_NOFW} of ${NICS} guest network cards do not use the Proxmox firewall" \
      "Tick Firewall on the network device; rules apply once the guest's own firewall is on."
  finding info Guests "Looked into: $(count "$n_ct" "running container"), $(count "$n_vm" VM) through the guest agent. Not looked into: $(count "${#CT_STOPPED[@]}" "stopped container"), $(count "$vm_skipped" VM) (stopped, Windows or without a guest agent that runs commands)"
}

run_audit() {
  F_LEVEL=() F_AREA=() F_TEXT=() F_HINT=() F_FIX=()
  detect_network
  check_version
  check_updates
  check_kernel
  check_repos
  check_microcode
  check_cpu_flaws
  check_secureboot
  check_host_passwords
  check_cert
  check_backups
  check_ssh
  check_root_access
  check_hashes
  check_tfa
  check_tokens
  check_fail2ban
  check_notifications
  check_exposure
  check_web_access
  check_firewall
  check_listeners
  check_doors
  check_guests
}

print_wrapped() {
  local first="$1" colour="$2" text="$3" width line n=0
  width=$(($(tput cols 2>/dev/null || echo 80) - 8))
  ((width >= 40)) || width=72
  while IFS= read -r line; do
    line="${line//\[can be closed here\]/${GN}[can be closed here]${CL}${colour}}"
    if ((n++ == 0)); then
      echo -e "${first}${colour}${line}${CL}"
    else
      echo -e "      ${colour}${line}${CL}"
    fi
  done < <(fold -s -w "$width" <<<"$text")
}

print_report() {
  local area i mark n_crit=0 n_warn=0 n_info=0 n_ok=0 version cluster=""
  version="$(pveversion | sed -n 's|^pve-manager/\([^ /]*\).*|\1|p')"
  [[ "$CLUSTERED" == "yes" ]] && cluster=", cluster of ${NODE_COUNT} nodes (only this node is checked)"
  echo -e "\n Proxmox VE ${version} on ${NODE}${cluster}"
  for area in System Access Network Guests; do
    echo -e "\n ${BL}${area}${CL}"
    for i in "${!F_LEVEL[@]}"; do
      [[ "${F_AREA[i]}" == "$area" ]] || continue
      case "${F_LEVEL[i]}" in
      ok) mark="$CM" n_ok=$((n_ok + 1)) ;;
      info) mark="$INFO" n_info=$((n_info + 1)) ;;
      warn) mark="$WARN" n_warn=$((n_warn + 1)) ;;
      *) mark="$CROSS" n_crit=$((n_crit + 1)) ;;
      esac
      if [[ -n "${F_FIX[i]}" ]]; then
        print_wrapped "  ${mark} " "" "${F_TEXT[i]} [can be closed here]"
      else
        print_wrapped "  ${mark} " "" "${F_TEXT[i]}"
      fi
      [[ -n "${F_HINT[i]}" ]] && print_wrapped "      " "$DIM" "${F_HINT[i]}"
    done
  done
  echo -e "\n ${RD}${n_crit} critical${CL}, ${YW}${n_warn} warnings${CL}, ${BL}${n_info} notes${CL}, ${GN}${n_ok} fine${CL}\n"
}

has_fix() {
  local f
  for f in "${F_FIX[@]}"; do [[ "$f" == "$1" ]] && return 0; done
  return 1
}

# ----------------------------------------------------------------- fixes

arm_revert() {
  systemctl stop "cs-hardening-$1.timer" >/dev/null 2>&1
  systemctl reset-failed "cs-hardening-$1.service" >/dev/null 2>&1
  systemd-run --quiet --unit="cs-hardening-$1" --on-active="$REVERT_AFTER" --timer-property=AccuracySec=1s /bin/sh "${STATE_DIR}/revert-$1.sh"
}

# 0 = confirmed in time, 1 = taken back
confirm_or_revert() {
  local name="$1" question="$2"
  if ask "STILL REACHABLE?" "${question}\n\nAnswer within $((REVERT_AFTER / 60)) minutes. Without an answer, or with No, the old state comes back."; then
    if systemctl is-active --quiet "cs-hardening-${name}.timer"; then
      systemctl stop "cs-hardening-${name}.timer" >/dev/null 2>&1
      return 0
    fi
    note "TOO LATE" "The answer came after $((REVERT_AFTER / 60)) minutes, so the old state is already back. Nothing was changed."
    return 1
  fi
  systemctl stop "cs-hardening-${name}.timer" >/dev/null 2>&1
  /bin/sh "${STATE_DIR}/revert-${name}.sh" >/dev/null 2>&1
  return 1
}

fix_guest_rootpw() {
  local g cts=() vms=() closed=()
  for g in "${GUEST_EMPTY_ROOT[@]}"; do
    if [[ "$g" == ct:* ]]; then cts+=("$g"); else vms+=("$g"); fi
  done
  if ((${#cts[@]} > 0)) && ask "EMPTY ROOT PASSWORD" "Found: root has an empty password in $(guest_names "${cts[@]}"). Every login inside accepts it, also over the network if the app offers a system login.\n\nChange: root gets no usable password there ('*' in /etc/shadow). The console of the container (pct enter, web console with auto-login) and SSH keys keep working.\n\nIf you sign in as root with a password inside, set one afterwards with 'passwd root'.\n\nClose it?"; then
    for g in "${cts[@]}"; do
      if guest_run "$g" 30 "sed -i 's/^root::/root:*:/' /etc/shadow && ! grep -q '^root::' /etc/shadow" >/dev/null; then
        closed+=("$(guest_name "$g")")
      else
        msg_error "$(guest_name "$g"): could not change /etc/shadow"
      fi
    done
  fi
  for g in "${vms[@]}"; do
    ask "EMPTY ROOT PASSWORD" "Found: root has an empty password in $(guest_name "$g"). Every login inside accepts it.\n\nA VM has no console that gets in without a password, so root is not locked here: you set a password instead. The next step asks for it twice, without showing it, and stores it through the guest agent.\n\nSet a root password now?" || continue
    if qm guest passwd "${g#vm:}" root; then
      closed+=("$(guest_name "$g")")
    else
      msg_error "$(guest_name "$g"): the password was not set. Set it inside the guest: passwd root"
    fi
  done
  ((${#closed[@]} > 0)) && APPLIED+=("Empty root password closed in $(join_list "${closed[@]}")")
  return 0
}

fix_guest_ssh() {
  local g done_list=()
  ask "GUESTS: SSH KEYS ONLY FOR ROOT" "Found: root can sign in over SSH with a password in $(guest_names "${GUEST_SSH_FIX[@]}"), and each of them has an SSH key stored for root.\n\nChange: a file in /etc/ssh/sshd_config.d inside each guest sets 'PermitRootLogin prohibit-password'. root then signs in there with a key only. Other accounts are not affected.\n\nYou cannot lock yourself out: the console (pct enter, web console) keeps working.\n\nSwitch root to keys only in these guests?" || return 0
  for g in "${GUEST_SSH_FIX[@]}"; do
    guest_run "$g" 30 "$GUEST_SSH_APPLY" >/dev/null
    case $? in
    0)
      state_add "guest-ssh|${g}"
      done_list+=("$(guest_name "$g")")
      ;;
    3) msg_warn "$(guest_name "$g"): another file in /etc/ssh/sshd_config.d sets PermitRootLogin first; left as it is" ;;
    *) msg_error "$(guest_name "$g"): sshd rejected the change; left as it is" ;;
    esac
  done
  ((${#done_list[@]} > 0)) && APPLIED+=("SSH: root signs in with a key only in $(join_list "${done_list[@]}")")
  return 0
}

undo_guest_ssh() {
  local entry g
  while read -r entry; do
    [[ -n "$entry" ]] || continue
    g="${entry#guest-ssh|}"
    if guest_run "$g" 30 "$GUEST_SSH_APPLY" undo >/dev/null; then
      state_del "$entry"
      msg_ok "$(guest_name "$g"): root may sign in over SSH with a password again"
    else
      msg_warn "$(guest_name "$g") is not reachable (stopped?); start it and choose Undo again"
    fi
  done < <(grep '^guest-ssh|' "$STATE_FILE" 2>/dev/null)
}

fix_guest_uu() {
  local g items=() choice out rc why done_list=()
  ask "GUESTS: AUTOMATIC SECURITY UPDATES" "Found: security updates are installed only by hand in $(count "${#GUEST_UU_FIX[@]}" "Debian or Ubuntu guest").\n\nChange: installs the package unattended-upgrades inside the guests you tick next and switches on the daily run. On Debian only the security archive is used, on Ubuntu the distribution's own default (security). Other package sources, such as Docker's or an app's own, are never touched.\n\nGood to know: this covers the operating system of the guest. Apps installed by a script from source or as a release file still need their own update. Nothing reboots by itself.\n\nChoose guests?" || return 0
  for g in "${GUEST_UU_FIX[@]}"; do items+=("$g" "$(guest_name "$g")" ON); done
  choice="$(whiptail --backtitle "$BACKTITLE" --title "GUESTS: AUTOMATIC SECURITY UPDATES" --checklist \
    "Space switches a guest off or on:" "$((${#GUEST_UU_FIX[@]} > 12 ? 20 : ${#GUEST_UU_FIX[@]} + 8))" 78 \
    "$((${#GUEST_UU_FIX[@]} > 12 ? 12 : ${#GUEST_UU_FIX[@]}))" "${items[@]}" 3>&1 1>&2 2>&3)" || return 0
  for g in $choice; do
    g="${g//\"/}"
    msg_info "Setting up $(guest_name "$g")"
    out="$(guest_run "$g" 600 "$GUEST_UU_APPLY")"
    rc=$?
    why="$(sed -n 's/^ERR://p' <<<"$out" | head -n 1 | tr -d '[:cntrl:]\\')"
    # pct exec itself exits 2 as well, for a container that is gone
    case "${rc}:${why:+apt}" in
    0:*)
      state_add "guest-uu|${g}"
      [[ "$out" == *NEW:yes* ]] && state_add "guest-uu-pkg|${g}"
      done_list+=("$(guest_name "$g")")
      ;;
    2:apt) msg_error "$(guest_name "$g"): unattended-upgrades could not be installed. apt says: ${why}" ;;
    3:*) msg_error "$(guest_name "$g"): the daily run did not switch on; nothing was left behind" ;;
    *) msg_error "$(guest_name "$g") did not answer (stopped, or busy for more than 10 minutes?)" ;;
    esac
  done
  ((${#done_list[@]} > 0)) && APPLIED+=("Automatic security updates in $(join_list "${done_list[@]}")")
  return 0
}

undo_guest_uu() {
  local entry g purge
  while read -r entry; do
    [[ -n "$entry" ]] || continue
    g="${entry#guest-uu|}"
    purge=""
    state_has "guest-uu-pkg|${g}" && purge="purge"
    guest_run "$g" 600 "$GUEST_UU_APPLY" undo "$purge" >/dev/null
    case $? in
    0)
      state_del "$entry"
      state_del "guest-uu-pkg|${g}"
      msg_ok "$(guest_name "$g"): security updates are no longer installed automatically"
      ;;
    4) msg_warn "$(guest_name "$g"): the package could not be removed, so the updates stay on. Inside the guest: apt-get purge unattended-upgrades" ;;
    *) msg_warn "$(guest_name "$g") did not answer (stopped?); start it and choose Undo again" ;;
    esac
  done < <(grep '^guest-uu|' "$STATE_FILE" 2>/dev/null)
}

fix_notify() {
  local addr reason line="" scope="this host"
  [[ "$CLUSTERED" == "yes" ]] && scope="the whole cluster"
  ask "NOTIFICATIONS" "Found: root@pam has no e-mail address and no other notification target exists. Notices about failed backups, disk errors, replication and waiting updates reach nobody.\n\nChange: stores an address for root@pam (Datacenter > Permissions > Users), which is where ${scope} sends its notices by default. A test mail follows.\n\nSet an address?" || return 0
  while true; do
    addr="$(input "E-MAIL ADDRESS" "Address that receives the notices:" "")" || return 0
    addr="${addr// /}"
    [[ "$addr" =~ ^[^@[:space:],]+@[^@[:space:],]+\.[^@[:space:],]+$ ]] && break
    note "INVALID ADDRESS" "That does not look like an e-mail address."
  done
  if ! pveum user modify root@pam --email "$addr" >/dev/null 2>&1; then
    msg_error "Could not store the address (pveum user modify root@pam --email ...)"
    return 0
  fi
  state_add notify
  APPLIED+=("Notifications go to ${addr}")
  msg_info "Sending a test mail"
  pvesh create /cluster/notifications/targets/mail-to-root/test >/dev/null 2>&1 ||
    printf 'Subject: Test mail from Proxmox VE node %s\n\nSent by the community-scripts Host Hardening tool.\n' "$NODE" | /usr/sbin/sendmail root 2>/dev/null
  for _ in 1 2 3 4 5 6; do
    sleep 4
    line="$(journalctl --since "-60 seconds" --no-pager -o cat 2>/dev/null | grep -F "to=<${addr}>" | grep 'status=' | tail -n1)"
    [[ -n "$line" ]] && break
  done
  reason="$(sed -n 's/.*status=[a-z]* (\(.*\))$/\1/p' <<<"$line")"
  case "$line" in
  *status=sent*)
    note "TEST MAIL SENT" "The mail server of ${addr#*@} accepted the test mail.\n\nIf it does not show up in the inbox, look into the spam folder."
    ;;
  *status=*)
    note "TEST MAIL NOT DELIVERED" "The test mail to ${addr} did not get out:\n\n${reason:-no reason given}\n\nMany connections cannot deliver mail directly. Add an SMTP target with your mail provider's server under Datacenter > Notifications. The address stays stored."
    ;;
  *)
    note "TEST MAIL" "A test mail to ${addr} was handed to the mail service of this host, which has not reported yet whether it got out.\n\nIf nothing arrives in a few minutes (look into the spam folder too), add an SMTP target with your mail provider's server under Datacenter > Notifications."
    ;;
  esac
}

undo_notify() {
  if pveum user modify root@pam --email "" >/dev/null 2>&1; then
    state_del notify
    msg_ok "Notifications: root@pam has no e-mail address again"
  else
    msg_error "Could not clear the address; do it under Datacenter > Permissions > Users"
  fi
}

fix_rpcbind() {
  ask "RPCBIND" "Found: rpcbind answers on port 111 to every address that can reach this host, and nothing here uses NFS.\n\nChange: stops rpcbind and keeps it from starting at boot. Only NFS needs it (as storage, as a mount or as a server).\n\nIf you add NFS storage later, switch it back on first: Undo in this tool.\n\nSwitch rpcbind off?" || return 0
  if systemctl disable --now rpcbind.socket rpcbind.service >/dev/null 2>&1; then
    state_add rpcbind
    APPLIED+=("rpcbind switched off")
  else
    msg_error "Could not switch rpcbind off (systemctl disable --now rpcbind.socket rpcbind.service)"
  fi
}

undo_rpcbind() {
  systemctl enable --now rpcbind.socket rpcbind.service >/dev/null 2>&1
  state_del rpcbind
  msg_ok "rpcbind: running again"
}

fix_fw_options() {
  local o args=() where="this node"
  fw_options_missing
  ((${#FW_OPTS_MISSING[@]} > 0)) || return 0
  [[ "$CLUSTERED" == "yes" ]] && where="this node (the options are per node)"
  for o in "${FW_OPTS_MISSING[@]}"; do
    case "$o" in
    log_level_in) args+=(--log_level_in info) ;;
    *) args+=("--${o}" 1) ;;
    esac
  done
  ask "FIREWALL EXTRAS" "Found: with the firewall on, these options are still off on ${where}: $(fw_option_names "${FW_OPTS_MISSING[@]}").\n\nChange: switches them on under Node > Firewall > Options.\n- SYN flood protection drops an address that opens more than 200 new connections per second.\n- Packets with TCP flag combinations no real connection uses are dropped.\n- Dropped incoming packets are written to Node > Firewall > Log (/var/log/pve-firewall.log), one line per second at most.\n\nSwitch them on?" || return 0
  if pvesh set "/nodes/${NODE}/firewall/options" "${args[@]}" >/dev/null 2>&1; then
    for o in "${FW_OPTS_MISSING[@]}"; do state_add "fw-options|${o}"; done
    APPLIED+=("Firewall extras on: $(fw_option_names "${FW_OPTS_MISSING[@]}")")
  else
    msg_error "Could not set the firewall options (pvesh set /nodes/${NODE}/firewall/options)"
  fi
}

undo_fw_options() {
  local entry list=""
  while read -r entry; do
    [[ -n "$entry" ]] || continue
    list+="${list:+,}${entry#fw-options|}"
    state_del "$entry"
  done < <(grep '^fw-options|' "$STATE_FILE" 2>/dev/null)
  [[ -n "$list" ]] && pvesh set "/nodes/${NODE}/firewall/options" --delete "$list" >/dev/null 2>&1
  msg_ok "Firewall extras: back to the defaults"
}

fix_stopped_cts() {
  local id shadow closed=()
  ((${#CT_STOPPED[@]} > 0)) || return 0
  ask "STOPPED CONTAINERS" "${#CT_STOPPED[@]} containers are stopped and were not looked into.\n\nCheck them too? Each one is mounted for a moment, and an empty root password is closed where found, the same way as in running containers." || return 0
  for id in "${CT_STOPPED[@]}"; do
    pct mount "$id" >/dev/null 2>&1 || {
      msg_warn "Container ${id} could not be mounted (locked?), skipped"
      continue
    }
    MOUNTED_CT="$id"
    shadow="/var/lib/lxc/${id}/rootfs/etc/shadow"
    if grep -q '^root::' "$shadow" 2>/dev/null; then
      sed -i 's/^root::/root:*:/' "$shadow" && closed+=("$id")
    fi
    pct unmount "$id" >/dev/null 2>&1
    MOUNTED_CT=""
  done
  if ((${#closed[@]} > 0)); then
    APPLIED+=("Empty root password closed in stopped container(s) $(join_list "${closed[@]}")")
  else
    msg_ok "No stopped container has an empty root password"
  fi
}

fix_ssh() {
  local eff cluster_note=""
  [[ "$CLUSTERED" == "yes" ]] && cluster_note="\n\nThe file is per node: run this on every node. Nodes keep reaching each other, they use keys."
  if ! grep -Eq '^[[:space:]]*Include[[:space:]]+/etc/ssh/sshd_config\.d/' /etc/ssh/sshd_config; then
    note "SSH" "sshd_config does not read /etc/ssh/sshd_config.d, so this tool leaves it alone. Set 'PermitRootLogin prohibit-password' in /etc/ssh/sshd_config yourself."
    return 0
  fi
  ask "SSH: KEYS ONLY FOR ROOT" "Found: root can sign in over SSH with a password.\n\nChange: ${SSH_DROPIN} sets 'PermitRootLogin prohibit-password'. root then signs in with an SSH key only. ${EXTERNAL_KEYS} key(s) of yours are stored.\n\nBefore you agree: open a second terminal and check that 'ssh root@${HOST_IP}' works without asking for a password. Open sessions stay open. The web interface and its shell are not affected.${cluster_note}\n\nSwitch root to keys only?" || return 0
  printf '# Written by the community-scripts Host Hardening tool\nPermitRootLogin prohibit-password\n' >"$SSH_DROPIN"
  if ! sshd_dump >/dev/null; then
    rm -f "$SSH_DROPIN"
    msg_error "sshd rejected the new file; nothing was changed"
    return 0
  fi
  eff="$(sshd_dump | awk '$1=="permitrootlogin"{print $2}')"
  if [[ "$eff" == "yes" || -z "$eff" ]]; then
    rm -f "$SSH_DROPIN"
    msg_error "Another file in /etc/ssh/sshd_config.d sets PermitRootLogin first; nothing was changed"
    return 0
  fi
  sshd_reload
  state_add ssh
  APPLIED+=("SSH: root signs in with a key only")
}

undo_ssh() {
  rm -f "$SSH_DROPIN"
  sshd_reload
  state_del ssh
  msg_ok "SSH: root may sign in with a password again"
}

fix_fail2ban() {
  ask "FAIL2BAN" "Found: nothing slows down password guessing on SSH and the web interface.\n\nChange: installs fail2ban and adds two jails, sshd and proxmox (web interface and API). Five wrong logins within ten minutes block the address for one hour.\n\nLocked yourself out? On the console: fail2ban-client unban <address>, or wait an hour.\n\nBehind a reverse proxy every wrong login counts against the proxy's address.\n\nSet it up?" || return 0
  if ! command -v fail2ban-client >/dev/null 2>&1; then
    msg_info "Installing fail2ban"
    if ! DEBIAN_FRONTEND=noninteractive apt-get install -y fail2ban python3-systemd >/dev/null 2>&1; then
      msg_error "Could not install fail2ban (apt-get install fail2ban python3-systemd)"
      return 0
    fi
    state_add fail2ban-pkg
  fi
  cat >"$F2B_FILTER" <<'EOF'
# Written by the community-scripts Host Hardening tool
[Definition]
failregex = pvedaemon\[.*authentication failure; rhost=<HOST> user=.* msg=.*
ignoreregex =
journalmatch = _SYSTEMD_UNIT=pvedaemon.service
EOF
  cat >"$F2B_JAIL" <<'EOF'
# Written by the community-scripts Host Hardening tool
[sshd]
enabled = true
backend = systemd
maxretry = 5
findtime = 10m
bantime = 1h

[proxmox]
enabled = true
port = https,http,8006
filter = community-scripts-proxmox
backend = systemd
maxretry = 5
findtime = 10m
bantime = 1h
EOF
  systemctl enable -q fail2ban >/dev/null 2>&1
  systemctl restart fail2ban >/dev/null 2>&1
  sleep 2
  if fail2ban-client status proxmox >/dev/null 2>&1 && fail2ban-client status sshd >/dev/null 2>&1; then
    state_add fail2ban
    APPLIED+=("fail2ban watches SSH and the web interface")
  else
    rm -f "$F2B_JAIL" "$F2B_FILTER"
    systemctl restart fail2ban >/dev/null 2>&1
    msg_error "fail2ban did not start the new jails; they were removed again (journalctl -u fail2ban)"
  fi
}

undo_fail2ban() {
  rm -f "$F2B_JAIL" "$F2B_FILTER"
  if state_has fail2ban-pkg && whiptail --backtitle "$BACKTITLE" --title "FAIL2BAN" --yesno "This tool installed fail2ban. Remove the package too?" 8 60; then
    DEBIAN_FRONTEND=noninteractive apt-get purge -y fail2ban >/dev/null 2>&1
    state_del fail2ban-pkg
  else
    systemctl restart fail2ban >/dev/null 2>&1
  fi
  state_del fail2ban
  msg_ok "fail2ban: the two jails are removed"
}

valid_addr_list() { [[ "$1" =~ ^[0-9a-fA-F:./-]+(,[0-9a-fA-F:./-]+)*$ ]]; }

fix_pveproxy() {
  local list hint="" cluster_note=""
  if in_web_shell; then
    note "WEB INTERFACE" "Limiting the web interface restarts it, which would end this shell half way. Run this step over SSH."
    return 0
  fi
  [[ "$CLUSTERED" == "yes" ]] && cluster_note="\n\nThe file is per node: run this on every node and keep the addresses of all nodes in the list."
  ask "WEB INTERFACE: WHO MAY REACH IT" "Found: the web interface on port 8006 answers every address that can reach this host.\n\nChange: ALLOW_FROM in ${PVEPROXY_CONF} limits it to the addresses you enter next. pveproxy and spiceproxy restart, open consoles in the browser close.\n\nSafety net: if you do not confirm within $((REVERT_AFTER / 60)) minutes that the web interface still loads, the old state comes back by itself. SSH is not affected.${cluster_note}\n\nContinue?" || return 0
  list="127.0.0.1"
  if [[ -n "$LOCALNET" ]] && ! ip4_is_public "${LOCALNET%/*}"; then
    list+=",${LOCALNET}"
    hint="The suggestion is this host's own network"
  else
    hint="This host's own network is a public one and was left out"
  fi
  if client_outside_localnet || [[ -n "$CLIENT_IP" && "$list" == "127.0.0.1" ]]; then
    list+=",${CLIENT_IP}"
    hint+=", plus the address you are connected from"
  fi
  while true; do
    list="$(input "ALLOWED ADDRESSES" "Addresses and networks that may open the web interface, comma separated (192.168.1.0/24, 10.0.0.5, 10.0.0.1-10.0.0.9).\n\n${hint}. Add a VPN network if you use one." "$list")" || return 0
    list="${list// /}"
    valid_addr_list "$list" && break
    note "INVALID LIST" "Use addresses, networks (a.b.c.d/nn) or ranges (a-b), separated by commas."
  done

  mkdir -p "$STATE_DIR"
  if [[ -f "$PVEPROXY_CONF" ]]; then cp "$PVEPROXY_CONF" "${STATE_DIR}/pveproxy.orig"; else rm -f "${STATE_DIR}/pveproxy.orig"; fi
  cat >"${STATE_DIR}/revert-pveproxy.sh" <<EOF
#!/bin/sh
if [ -f "${STATE_DIR}/pveproxy.orig" ]; then cp "${STATE_DIR}/pveproxy.orig" "${PVEPROXY_CONF}"; else rm -f "${PVEPROXY_CONF}"; fi
systemctl restart pveproxy.service spiceproxy.service
EOF
  arm_revert pveproxy
  {
    grep -Ev '^[[:space:]]*(ALLOW_FROM|DENY_FROM|POLICY)=' "$PVEPROXY_CONF" 2>/dev/null
    printf 'ALLOW_FROM="%s"\nDENY_FROM="all"\nPOLICY="allow"\n' "$list"
  } >"${PVEPROXY_CONF}.new"
  mv "${PVEPROXY_CONF}.new" "$PVEPROXY_CONF"
  systemctl restart pveproxy.service spiceproxy.service >/dev/null 2>&1
  if confirm_or_revert pveproxy "The web interface now answers only: ${list}\n\nOpen https://${HOST_IP}:8006 in your browser (reload the page). Does it load?"; then
    state_add pveproxy
    APPLIED+=("Web interface limited to ${list}")
  else
    msg_warn "Web interface: the old state is back"
  fi
}

undo_pveproxy() {
  /bin/sh "${STATE_DIR}/revert-pveproxy.sh" >/dev/null 2>&1
  state_del pveproxy
  msg_ok "Web interface: answers every address again"
}

# The firewall lets corosync through by itself, but not Ceph
ceph_needs_rule() {
  [[ -e /etc/pve/ceph.conf ]] || ss -Hltn 2>/dev/null | grep -Eq ':(3300|6789)[[:space:]]' || return 1
  ! grep -Eqis '^IN[[:space:]]+(Ceph\(ACCEPT\)|ACCEPT[[:space:]].*-dport[[:space:]]+[0-9:,]*(3300|6789))' /etc/pve/firewall/cluster.fw /etc/pve/nodes/*/host.fw
}

fix_firewall() {
  local extra others="" guests="" scope="this host" entry default_extra="" outside="" net nets between=""
  ((NODE_COUNT > 1)) && scope="all ${NODE_COUNT} nodes of the cluster"
  ((${#OTHER_LISTENERS[@]} > 0)) && others="\n\nNo longer reachable until you add a rule for them: $(join_list "${OTHER_LISTENERS[@]}")."
  ((${#GUESTS_OWN_FW[@]} > 0)) && guests="\n\nGuests $(join_list "${GUESTS_OWN_FW[@]}") have their own firewall switched on and are filtered from then on."
  ask "PROXMOX FIREWALL" "Found: the Proxmox firewall is switched off for the whole datacenter.\n\nChange: switches it on for ${scope} (Datacenter > Firewall > Options). The host then accepts only the web interface, SSH, consoles and migration from ${LOCALNET:-the local network}, from addresses in the 'management' IP set, and cluster traffic. Everything else to the host is dropped.${others}${guests}\n\nGuests without their own firewall are not filtered.\n\nSafety net: if you do not confirm within $((REVERT_AFTER / 60)) minutes that you still reach the host, the firewall switches off again by itself.\n\nSwitch it on?" || return 0
  if ceph_needs_rule; then
    nets="$(sed -n -E 's/^[[:space:]]*(public|cluster)[_ ]network[[:space:]]*=//p' /etc/pve/ceph.conf 2>/dev/null | tr -d ' \t' | tr ',' '\n' | sort -u | paste -sd, | sed 's/,/, /g')"
    ask "CEPH NEEDS ITS OWN RULE" "Ceph is set up in this cluster, and the Proxmox firewall has no rule for it by itself. None was found in the datacenter or node rules.\n\nWithout one the firewall drops new Ceph connections between the nodes. Running connections stay, so all looks fine at first and the storage fails later, when a Ceph service or a node restarts.\n\nAdd the rule first: Datacenter > Firewall > Add, Direction in, Action ACCEPT, Macro Ceph, Source your Ceph networks${nets:+ (${nets})}. Then run this tool again.\n\nSwitch the firewall on anyway? Only if your rules already let Ceph through in a way this tool did not recognise, for example by accepting everything from the Ceph network." || return 0
  fi
  if client_outside_localnet; then
    default_extra="$CLIENT_IP"
    outside="\n\nYou are connected from ${CLIENT_IP}, which is outside that network."
  fi
  while read -r net; do
    [[ -n "$net" ]] || continue
    ip4_in_cidr "${net%/*}" "${LOCALNET:-0.0.0.0/32}" && continue
    between+="${between:+,}${net}"
  done < <(sed -n -E 's/^(migration|replication):.*network=([^,[:space:]]+).*/\2/p' /etc/pve/datacenter.cfg 2>/dev/null | sort -u)
  if [[ -n "$between" ]]; then
    default_extra+="${default_extra:+,}${between}"
    outside+="\n\nMigration and replication between the nodes run over ${between//,/, }. That is not the local network, so it has to be in the list."
  fi
  while true; do
    extra="$(input "MANAGEMENT ADDRESSES" "More addresses or networks that must reach the web interface and SSH, comma separated: a VPN network, another VLAN. ${LOCALNET:-The local network} is included already.${outside}\n\nLeave empty for none." "$default_extra")" || return 0
    extra="${extra// /}"
    if [[ -z "$extra" ]] || valid_addr_list "$extra"; then break; fi
    note "INVALID LIST" "Use addresses or networks (a.b.c.d/nn), separated by commas."
  done

  mkdir -p "$STATE_DIR"
  if [[ -n "$extra" ]]; then
    if ! pvesh get /cluster/firewall/ipset --output-format json 2>/dev/null | grep -q '"name":"management"'; then
      pvesh create /cluster/firewall/ipset --name management --comment "Hosts that may reach the web interface and SSH" >/dev/null 2>&1 && state_add fw-ipset-created
    fi
    for entry in ${extra//,/ }; do
      if pvesh create /cluster/firewall/ipset/management --cidr "$entry" --comment "host-hardening" >/dev/null 2>&1; then
        state_add "fw-ipset|${entry}"
      else
        msg_warn "Could not add ${entry} to the management IP set (already there, or not an address)"
      fi
    done
  fi
  printf '#!/bin/sh\npvesh set /cluster/firewall/options --enable 0\n' >"${STATE_DIR}/revert-firewall.sh"
  arm_revert firewall
  if ! pvesh set /cluster/firewall/options --enable 1 >/dev/null 2>&1; then
    systemctl stop cs-hardening-firewall.timer >/dev/null 2>&1
    msg_error "Could not switch the firewall on (pvesh set /cluster/firewall/options --enable 1)"
    return 0
  fi
  if confirm_or_revert firewall "The firewall is on.\n\nCheck from your own computer: reload https://${HOST_IP}:8006 and open a NEW SSH session. Do both still work?"; then
    state_add firewall
    APPLIED+=("Proxmox firewall switched on for ${scope}")
  else
    msg_warn "Firewall: switched off again"
  fi
}

undo_firewall() {
  local entry
  pvesh set /cluster/firewall/options --enable 0 >/dev/null 2>&1
  while read -r entry; do
    [[ -n "$entry" ]] || continue
    pvesh delete "/cluster/firewall/ipset/management/${entry#fw-ipset|}" >/dev/null 2>&1
    state_del "$entry"
  done < <(grep '^fw-ipset|' "$STATE_FILE" 2>/dev/null)
  if state_has fw-ipset-created; then
    pvesh delete /cluster/firewall/ipset/management >/dev/null 2>&1
    state_del fw-ipset-created
  fi
  state_del firewall
  msg_ok "Firewall: switched off for the datacenter again"
}

# ------------------------------------------------------------------ flow

guided() {
  local fixable=0 f
  APPLIED=()
  header_info
  msg_info "Checking host and guests"
  run_audit
  print_report
  for f in guest-rootpw guest-ssh guest-uu notify rpcbind ssh fail2ban pveproxy firewall fw-options; do
    has_fix "$f" && fixable=$((fixable + 1))
  done
  if ((fixable == 0 && ${#CT_STOPPED[@]} == 0)); then
    echo -e " Nothing here can be closed by this tool. The notes above say where to look.\n"
    pause "Press Enter to return to the menu"
    return 0
  fi
  pause "Press Enter to go through ${fixable} finding(s), one question each"
  has_fix guest-rootpw && fix_guest_rootpw
  fix_stopped_cts
  has_fix guest-ssh && fix_guest_ssh
  has_fix guest-uu && fix_guest_uu
  has_fix notify && fix_notify
  has_fix rpcbind && fix_rpcbind
  has_fix ssh && fix_ssh
  has_fix fail2ban && fix_fail2ban
  has_fix pveproxy && fix_pveproxy
  has_fix firewall && fix_firewall
  if has_fix fw-options || { has_fix firewall && state_has firewall; }; then fix_fw_options; fi

  echo
  if ((${#APPLIED[@]} > 0)); then
    echo -e " ${GN}Changed:${CL}"
    printf '  - %s\n' "${APPLIED[@]}"
    echo -e "\n Take changes back: start this tool again and choose Undo.\n"
  else
    echo -e " Nothing was changed.\n"
  fi
  msg_info "Checking again"
  run_audit
  print_report
  pause "Press Enter to return to the menu"
}

undo_menu() {
  local items=() choice c
  state_has ssh && items+=("ssh" "SSH: let root sign in with a password again" OFF)
  state_has fail2ban && items+=("fail2ban" "fail2ban: remove the two jails" OFF)
  state_has pveproxy && items+=("pveproxy" "Web interface: answer every address again" OFF)
  state_has firewall && items+=("firewall" "Firewall: switch off for the datacenter" OFF)
  grep -q '^fw-options|' "$STATE_FILE" 2>/dev/null && items+=("fw-options" "Firewall extras: back to the defaults" OFF)
  state_has rpcbind && items+=("rpcbind" "rpcbind: switch on again" OFF)
  state_has notify && items+=("notify" "Notifications: clear the e-mail address of root@pam" OFF)
  grep -q '^guest-ssh|' "$STATE_FILE" 2>/dev/null && items+=("guest-ssh" "Guests: let root sign in with a password again" OFF)
  grep -q '^guest-uu|' "$STATE_FILE" 2>/dev/null && items+=("guest-uu" "Guests: no automatic security updates" OFF)
  if ((${#items[@]} == 0)); then
    note "UNDO" "This tool has changed nothing on this host that could be taken back.\n\nClosed empty passwords stay closed."
    return 0
  fi
  choice="$(whiptail --backtitle "$BACKTITLE" --title "UNDO" --checklist \
    "Space selects what to take back:" "$((${#items[@]} / 3 + 8))" 78 "$((${#items[@]} / 3))" "${items[@]}" 3>&1 1>&2 2>&3)" || return 0
  header_info
  for c in $choice; do
    case "${c//\"/}" in
    ssh) undo_ssh ;;
    fail2ban) undo_fail2ban ;;
    pveproxy) undo_pveproxy ;;
    fw-options) undo_fw_options ;;
    firewall) undo_firewall ;;
    rpcbind) undo_rpcbind ;;
    notify) undo_notify ;;
    guest-ssh) undo_guest_ssh ;;
    guest-uu) undo_guest_uu ;;
    esac
  done
  pause "Press Enter to return to the menu"
}

if [[ "$MODE" == "audit" ]]; then
  run_audit
  print_report
  exit 0
fi

while true; do
  header_info
  CHOICE="$(whiptail --backtitle "$BACKTITLE" --title "Proxmox VE Host Hardening" --menu \
    "Checks this host and its guests against Proxmox's own security settings.\nNothing changes without a question first." 16 78 4 \
    "1" "Check only: show what is open (changes nothing)" \
    "2" "Check, then close findings one by one" \
    "3" "Undo changes this tool made" \
    "4" "Exit" 3>&1 1>&2 2>&3)" || exit 0
  case "$CHOICE" in
  1)
    header_info
    msg_info "Checking host and guests"
    run_audit
    print_report
    pause "Press Enter to return to the menu"
    ;;
  2) guided ;;
  3) undo_menu ;;
  *)
    [[ -t 1 ]] && clear
    exit 0
    ;;
  esac
done
