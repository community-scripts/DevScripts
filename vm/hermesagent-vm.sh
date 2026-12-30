#!/usr/bin/env bash
# Copyright (c) 2021-2026 community-scripts ORG
# Author: FabioCamin8
# License: MIT | https://github.com/community-scripts/DevScripts/raw/main/LICENSE
# Source: https://github.com/NousResearch/hermes-agent

COMMUNITY_SCRIPTS_URL="${COMMUNITY_SCRIPTS_URL:-https://raw.githubusercontent.com/community-scripts/DevScripts/main}"
source <(curl -fsSL "${COMMUNITY_SCRIPTS_CORE_URL:-https://raw.githubusercontent.com/community-scripts/core/main}/pve/vm-core.func")
load_functions

APP="Hermes Agent"
APP_TYPE="vm"
NSAPP="hermesagent-vm"
var_os="debian"
var_version="13"
GEN_MAC=02:$(openssl rand -hex 5 | awk '{print toupper($0)}' | sed 's/\(..\)/\1:/g; s/.$//')
RANDOM_UUID="$(cat /proc/sys/kernel/random/uuid)"
METHOD=""
CLOUDINIT_REQUIRED=1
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

TEMP_DIR=$(mktemp -d)
pushd "$TEMP_DIR" >/dev/null

vm_preflight
vm_require_tools virt-customize jq

function default_settings() {
  vm_apply_machine_type "q35"
  VMID=$(get_valid_nextid)
  DISK_SIZE="20G"
  DISK_CACHE=""
  HN="hermesagent"
  CPU_TYPE=" -cpu host"
  CORE_COUNT="2"
  RAM_SIZE="4096"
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
  vm_prompt_disk_size "20G"
  vm_prompt_disk_cache "none"
  vm_prompt_hostname "hermesagent"
  vm_prompt_cpu_model "host"
  vm_prompt_cpu_cores "2"
  vm_prompt_ram "4096"
  vm_prompt_bridge "vmbr0"
  vm_prompt_mac "$GEN_MAC"
  vm_prompt_vlan
  vm_prompt_mtu
  vm_prompt_keyboard
  vm_prompt_verbose "no"
  vm_prompt_start_vm "yes"

  if vm_confirm_advanced_settings "Ready to create a Hermes Agent VM?"; then
    echo -e "${CREATING}${BOLD}${DGN}Creating a Hermes Agent VM using the above advanced settings${CL}"
  else
    header_info
    echo -e "${ADVANCED}${BOLD}${RD}Using Advanced Settings${CL}"
    advanced_settings
  fi
}

vm_start_script "Use Default Settings?\n\nDefaults:\n• 2 CPU Cores\n• 4 GB RAM\n• 20 GB Disk\n• Cloud-Init enabled" 14 58
vm_prompt_cloud_init "root"
if [[ "$USE_CLOUD_INIT" != "yes" ]]; then
  msg_error "Hermes Agent requires Cloud-Init"
  exit 1
fi
if [[ "${CLOUDINIT_USER:-${CLOUDINIT_DEFAULT_USER:-root}}" == "hermes" ]]; then
  msg_error "The user hermes runs the agent and must not be the Cloud-Init administrator"
  exit 1
fi
post_to_api_vm

vm_select_storage "$HN"
vm_define_disk_references 2

URL="https://cloud.debian.org/images/cloud/trixie/latest/debian-13-generic-$(vm_arch_resolve amd64 arm64).qcow2"
CACHE_FILE="$(vm_image_cache_path "$URL")"
vm_fetch_image "$URL" "$CACHE_FILE" --cache --min-bytes $((100 * 1024 * 1024)) || exit 115
WORK_FILE="$TEMP_DIR/hermesagent.qcow2"
cp -f "$CACHE_FILE" "$WORK_FILE"

vm_fetch_image "https://hermesagent.com/install.sh" "$TEMP_DIR/hermes-install.sh" || exit 115

vm_prepare_cloud_image "$WORK_FILE" "$HN"

cat <<'EOF' >"$TEMP_DIR/hermesagent-install.sh"
#!/usr/bin/env bash
set -Eeuo pipefail

dpkg --configure -a
apt update
apt -o DPkg::Lock::Timeout=600 install -y \
  git \
  libasound2t64 \
  libatk-bridge2.0-0t64 \
  libatomic1 \
  libcairo2 \
  libcups2t64 \
  libgbm1 \
  libnss3 \
  libpango-1.0-0 \
  libxcomposite1 \
  libxdamage1 \
  libxfixes3 \
  libxkbcommon0 \
  libxrandr2

id hermes &>/dev/null || useradd -m -s /bin/bash hermes
loginctl enable-linger hermes
if [[ ! -f /var/lib/hermes-agent.installed ]]; then
  rm -rf /home/hermes/{.cache,.hermes,.local}
  runuser -l hermes -c 'bash /usr/local/share/hermes-install.sh --non-interactive --install-gateway-service'
  sync
  touch /var/lib/hermes-agent.installed
fi
runuser -l hermes -c '
  export XDG_RUNTIME_DIR="/run/user/$(id -u)"
  hermes webapp --build-only &&
    hermes config set webapp.enabled true &&
    systemctl --user enable hermes-gateway &&
    systemctl --user restart hermes-gateway
'
EOF

vm_firstboot_unit "$WORK_FILE" hermesagent-install "$TEMP_DIR/hermesagent-install.sh" \
  --description "Hermes Agent installation" \
  --cloud-init yes || exit 1
vm_customize "Hermes Agent installer" "$WORK_FILE" \
  --upload "$TEMP_DIR/hermes-install.sh:/usr/local/share/hermes-install.sh" \
  --chmod "0644:/usr/local/share/hermes-install.sh" || exit 1

vm_claim_vmid
msg_info "Creating a Hermes Agent VM"
qm create "$VMID" -agent 1${MACHINE} -tablet 0 -bios ovmf${CPU_TYPE} -cores "$CORE_COUNT" -memory "$RAM_SIZE" \
  -name "$HN" -tags community-script -net0 "virtio,bridge=$BRG,macaddr=$MAC$VLAN$MTU" -onboot 1 -ostype l26 -scsihw virtio-scsi-pci
vm_mark_created
msg_ok "Created a Hermes Agent VM ${CL}${BL}(${HN})"

vm_alloc_efi_disk "$DISK0"
vm_import_disk "$VMID" "$WORK_FILE" "$STORAGE"
qm set "$VMID" \
  --efidisk0 "${DISK0_REF}${FORMAT}" \
  --scsi0 "${VM_IMPORTED_DISK},${DISK_CACHE}${THIN%,}" \
  --boot order=scsi0 \
  --serial0 socket >/dev/null
vm_resize_disk "scsi0" "$DISK_SIZE"
set_description
vm_provision "$VMID"

vm_start_vm "Hermes Agent VM"
vm_wait_for_ip 180 || true
display_cloud_init_info "$VMID" "$HN"

vm_print_summary \
  "OS=Debian 13 (Trixie)" \
  "Hermes Agent=installs on first boot, runs as hermes (no sudo)"
vm_next_steps \
  "Follow the installation, as root in the VM: journalctl -ft hermesagent-install" \
  "Choose a model provider, as root in the VM: su - hermes -c 'hermes setup'" \
  "The Webapp listens on 127.0.0.1:9120 in the VM. Tunnel it with: ssh -L 9120:127.0.0.1:9120 ${CLOUDINIT_USER:-root}@${VM_IP:-<VM-IP>}" \
  "Get a sign-in link for the tunnel, as root in the VM: su - hermes -c 'hermes webapp --no-open'"
vm_finish "VM created. Hermes Agent installs on first boot."
