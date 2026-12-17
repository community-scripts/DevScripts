#!/usr/bin/env bash

# Copyright (c) 2021-2026 community-scripts ORG
# Author: MickLesk (CanbiZ)
# License: MIT | https://github.com/community-scripts/DevScripts/raw/main/LICENSE
# Source: https://github.com/beclab/Olares

COMMUNITY_SCRIPTS_URL="${COMMUNITY_SCRIPTS_URL:-https://raw.githubusercontent.com/community-scripts/DevScripts/main}"
source <(curl -fsSL "${COMMUNITY_SCRIPTS_CORE_URL:-https://raw.githubusercontent.com/community-scripts/core/main}/pve/vm-core.func")
load_functions

APP="Olares"
APP_TYPE="vm"
NSAPP="olares-vm"
var_os="olares"
var_version=" "
GEN_MAC=02:$(openssl rand -hex 5 | awk '{print toupper($0)}' | sed 's/\(..\)/\1:/g; s/.$//')
RANDOM_UUID="$(cat /proc/sys/kernel/random/uuid)"
METHOD=""
THIN="discard=on,ssd=1,"

header_info
echo -e "\n Loading..."

set -Eeo pipefail
shopt -s inherit_errexit
trap 'error_handler $LINENO "$BASH_COMMAND"' ERR
trap cleanup EXIT
trap 'post_update_to_api "failed" "130"' SIGINT
trap 'post_update_to_api "failed" "143"' SIGTERM
trap 'post_update_to_api "failed" "129"; exit 129' SIGHUP

vm_require_arch amd64

TEMP_DIR=$(mktemp -d)
pushd "$TEMP_DIR" >/dev/null

vm_preflight

function default_settings() {
  VMID=$(get_valid_nextid)
  vm_apply_machine_type "q35"
  DISK_SIZE="200G"
  DISK_CACHE=""
  HN="olares"
  CPU_TYPE=" -cpu host"
  CORE_COUNT="4"
  RAM_SIZE="8192"
  BRG="vmbr0"
  MAC="$GEN_MAC"
  VLAN=""
  MTU=""
  START_VM="yes"
  METHOD="default"
  vm_echo_default_settings
}

function advanced_settings() {
  METHOD="advanced"
  vm_prompt_vmid "${VMID:-$(get_valid_nextid)}"
  vm_prompt_machine_type "q35"
  vm_prompt_disk_size "200G" "Set Disk Size in GiB (Olares needs at least 200 on SSD)"
  vm_prompt_disk_cache "none"
  vm_prompt_hostname "olares"
  vm_prompt_cpu_model "host"
  vm_prompt_cpu_cores "4"
  vm_prompt_ram "8192"
  vm_prompt_bridge "vmbr0"
  vm_prompt_mac "$GEN_MAC"
  vm_prompt_vlan
  vm_prompt_mtu
  vm_prompt_keyboard
  vm_prompt_verbose "no"
  vm_prompt_start_vm "yes"

  if vm_confirm_advanced_settings "Ready to create an Olares VM?"; then
    echo -e "${CREATING}${BOLD}${DGN}Creating an Olares VM using the above advanced settings${CL}"
  else
    header_info
    echo -e "${ADVANCED}${BOLD}${RD}Using Advanced Settings${CL}"
    advanced_settings
  fi
}

vm_start_script "Use Default Settings?\n\nDefaults:\n• 4 CPU Cores (Host model)\n• 8 GB RAM\n• 200 GB Disk (SSD)\n• Q35 Machine Type, UEFI" 15 58
post_to_api_vm

vm_select_storage "$HN"

msg_info "Retrieving the URL for the Olares installer"
if ! vm_latest_from_index "https://www.olares.com/docs/manual/get-started/install-pve-iso" 'cdn\.olares\.com/olares-v\K[0-9]+(\.[0-9]+)+(?=-amd64\.iso)' \
  --probe "https://cdn.olares.com/olares-v{}-amd64.iso"; then
  exit 1
fi
URL="$VM_INDEX_URL"
OLARES_VERSION="$VM_INDEX_LATEST"
FILENAME="$(basename "$URL")"
var_version="$OLARES_VERSION"
vm_select_iso_storage "$FILENAME" "$HN"
CACHE_FILE="$ISO_PATH"
msg_ok "Olares ${CL}${BL}${OLARES_VERSION}${CL}"

[[ -s "$CACHE_FILE" ]] || msg_warn "Downloading the Olares installer (approximately 9 GB, this may take a while)"
vm_fetch_image "$URL" "$CACHE_FILE" --cache --min-bytes $((4 * 1024 * 1024 * 1024)) || exit 115

vm_claim_vmid
msg_info "Creating an Olares VM"
$STD qm create $VMID -agent 0${MACHINE} -tablet 0 -bios ovmf${CPU_TYPE} -cores $CORE_COUNT -memory $RAM_SIZE \
  -name $HN -tags community-script -net0 virtio,bridge=$BRG,macaddr=$MAC$VLAN$MTU -onboot 1 -ostype l26 -scsihw virtio-scsi-single \
  -efidisk0 ${STORAGE}:1,efitype=4m,pre-enrolled-keys=0 -scsi0 ${STORAGE}:${DISK_SIZE%G},${DISK_CACHE}${THIN%,} \
  -cdrom "$ISO_VOLUME" -boot order='scsi0;ide2' -vga std
vm_mark_created
set_description
msg_ok "Created an Olares VM ${CL}${BL}(${HN})"

vm_start_vm "Olares VM"
vm_print_summary "Version=${OLARES_VERSION}" "ISO=${FILENAME}" "Console login=olares / olares"
vm_next_steps \
  "Open the VM Console and pick 'Install Olares to Hard Disk' within 30 s; the default boots the live system (Reset the VM to get back)." \
  "Type /dev/sda as the target disk and confirm with yes; ignore NVIDIA driver warnings with Enter." \
  "After 'Installation completed successfully!', reboot the VM and detach the ISO (Hardware -> CD/DVD -> Remove)." \
  "Log in as olares / olares, change that password with passwd and check the install with: sudo olares-check" \
  "Activate it with the LarePass app on a phone in the same network: Discover nearby Olares -> Install now -> Activate now." \
  "The web UI then runs at https://desktop.<olares-id>.olares.com (on the LAN: http://desktop.<olares-id>.olares.local)."
vm_finish "VM created; complete the Olares installation in the Proxmox console."
