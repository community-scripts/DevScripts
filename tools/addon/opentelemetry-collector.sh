#!/usr/bin/env bash

# community-scripts ORG | OpenTelemetry Collector Addon Installer
# Copyright (c) 2021-2026 community-scripts ORG
# Author: MickLesk (CanbiZ)
# License: MIT | https://github.com/community-scripts/DevScripts/raw/main/LICENSE
# Source: https://github.com/open-telemetry/opentelemetry-collector-releases

if ! command -v curl &>/dev/null; then
  if [[ -f /etc/alpine-release ]]; then
    apk add --no-cache curl >/dev/null 2>&1
  else
    apt-get update >/dev/null 2>&1
    apt-get install -y curl >/dev/null 2>&1
  fi
fi
source <(curl -fsSL "${COMMUNITY_SCRIPTS_CORE_URL:-https://raw.githubusercontent.com/community-scripts/core/main}/core/core.func")
source <(curl -fsSL "${COMMUNITY_SCRIPTS_CORE_URL:-https://raw.githubusercontent.com/community-scripts/core/main}/lib/tools.func")
source <(curl -fsSL "${COMMUNITY_SCRIPTS_CORE_URL:-https://raw.githubusercontent.com/community-scripts/core/main}/core/error_handler.func")
source <(curl -fsSL "${COMMUNITY_SCRIPTS_CORE_URL:-https://raw.githubusercontent.com/community-scripts/core/main}/api/api.func") 2>/dev/null || true
declare -f init_tool_telemetry &>/dev/null && init_tool_telemetry "opentelemetry-collector" "addon"

load_functions
color
catch_errors

APP="OpenTelemetry-Collector"
APP_TYPE="addon"
INSTALL_DIR="/opt/otelcol-contrib"
CONFIG_DIR="/etc/otelcol-contrib"
REPO="open-telemetry/opentelemetry-collector-releases"

if [[ -f /etc/alpine-release ]]; then
  OS="Alpine"
  SERVICE_PATH="/etc/init.d/otelcol-contrib"
  command -v jq &>/dev/null || apk add --no-cache jq >/dev/null 2>&1
elif [[ -f /etc/debian_version ]]; then
  OS="Debian"
  SERVICE_PATH="/etc/systemd/system/otelcol-contrib.service"
else
  msg_error "Unsupported OS, use a Debian, Ubuntu or Alpine LXC."
  exit 238
fi

header_info "$APP"
confirm_not_pve_host
get_lxc_ip

function deploy_otelcol() {
  fetch_and_deploy_gh_release "otelcol-contrib" "$REPO" "prebuild" "latest" "$INSTALL_DIR" "otelcol-contrib_*_linux_$(arch_resolve).tar.gz"
}

function install_otelcol() {
  local endpoint="${OTEL_ENDPOINT:-}" exporter port
  for port in 4317 4318; do
    if ss -tlnH "sport = :${port}" 2>/dev/null | grep -q .; then
      msg_error "Port ${port} is already in use."
      exit 1
    fi
  done
  if [[ -z "${OTEL_ENDPOINT+x}" ]]; then
    if command -v whiptail &>/dev/null; then
      endpoint=$(whiptail --backtitle "Proxmox VE Helper Scripts" --title "OpenTelemetry Collector" \
        --inputbox "OTLP/HTTP endpoint to send telemetry to, e.g. http://192.168.1.10:4318\n\nLeave it empty to only log to the journal and edit ${CONFIG_DIR}/config.yaml later." \
        12 72 3>&1 1>&2 2>&3) || endpoint=""
    else
      read -r -p "${TAB}OTLP/HTTP endpoint (e.g. http://192.168.1.10:4318, empty = none): " endpoint || endpoint=""
    fi
  fi
  endpoint="${endpoint//[[:space:]]/}"

  deploy_otelcol

  msg_info "Configuring OpenTelemetry Collector"
  mkdir -p "$CONFIG_DIR"
  if [[ -n "$endpoint" ]]; then
    exporter="otlp_http"
  else
    exporter="debug"
  fi
  cat <<EOF >"${CONFIG_DIR}/config.yaml"
extensions:
  health_check:
    endpoint: 127.0.0.1:13133

receivers:
  otlp:
    protocols:
      grpc:
        endpoint: 0.0.0.0:4317
      http:
        endpoint: 0.0.0.0:4318
  host_metrics:
    collection_interval: 60s
    scrapers:
      cpu: {}
      memory: {}
      load: {}
      disk: {}
      filesystem: {}
      network: {}

processors:
  resource_detection:
    detectors: [system]

exporters:
EOF
  if [[ -n "$endpoint" ]]; then
    cat <<EOF >>"${CONFIG_DIR}/config.yaml"
  otlp_http:
    endpoint: ${endpoint}
    sending_queue:
      batch: {}
EOF
  else
    cat <<EOF >>"${CONFIG_DIR}/config.yaml"
  debug:
    verbosity: basic
EOF
  fi
  cat <<EOF >>"${CONFIG_DIR}/config.yaml"

service:
  extensions: [health_check]
  pipelines:
    traces:
      receivers: [otlp]
      exporters: [${exporter}]
    metrics:
      receivers: [otlp, host_metrics]
      processors: [resource_detection]
      exporters: [${exporter}]
    logs:
      receivers: [otlp]
      exporters: [${exporter}]
EOF
  if ! "${INSTALL_DIR}/otelcol-contrib" validate --config="${CONFIG_DIR}/config.yaml" &>/dev/null; then
    msg_error "The generated config does not validate, check the endpoint: ${endpoint}"
    exit 1
  fi
  msg_ok "Configured OpenTelemetry Collector"

  msg_info "Creating Service"
  if [[ "$OS" == "Alpine" ]]; then
    cat <<EOF >"$SERVICE_PATH"
#!/sbin/openrc-run

name="otelcol-contrib"
description="OpenTelemetry Collector"
command="${INSTALL_DIR}/otelcol-contrib"
command_args="--config=${CONFIG_DIR}/config.yaml"
command_background=true
pidfile="/run/\${RC_SVCNAME}.pid"
retry="TERM/30/KILL/5"
output_log="/var/log/otelcol-contrib.log"
error_log="/var/log/otelcol-contrib.log"

depend() {
    need net
}
EOF
    chmod +x "$SERVICE_PATH"
    $STD rc-update add otelcol-contrib default
    $STD rc-service otelcol-contrib start
  else
    cat <<EOF >"$SERVICE_PATH"
[Unit]
Description=OpenTelemetry Collector
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
ExecStart=${INSTALL_DIR}/otelcol-contrib --config=${CONFIG_DIR}/config.yaml
Restart=on-failure
RestartSec=5

[Install]
WantedBy=multi-user.target
EOF
    systemctl daemon-reload
    systemctl enable -q --now otelcol-contrib
  fi
  msg_ok "Created Service"

  if ! curl -fs -o /dev/null --retry 15 --retry-delay 2 --retry-all-errors "http://127.0.0.1:13133/"; then
    msg_error "The collector did not come up, check its log (journalctl -u otelcol-contrib or /var/log/otelcol-contrib.log)."
    exit 1
  fi
  echo ""
  msg_ok "OpenTelemetry Collector receives OTLP on ${BL}${LOCAL_IP}:4317${CL} (gRPC) and ${BL}${LOCAL_IP}:4318${CL} (HTTP)"
  if [[ -n "$endpoint" ]]; then
    echo -e "${INFO}${YW}Exporting to:${CL} ${endpoint}"
  else
    echo -e "${INFO}${YW}No exporter set, data only goes to the log. Add one in ${CONFIG_DIR}/config.yaml and restart the service.${CL}"
  fi
}

function update_otelcol() {
  if check_for_gh_release "otelcol-contrib" "$REPO"; then
    msg_info "Stopping OpenTelemetry Collector"
    if [[ "$OS" == "Alpine" ]]; then
      $STD rc-service otelcol-contrib stop
    else
      systemctl stop otelcol-contrib
    fi
    msg_ok "Stopped OpenTelemetry Collector"

    CLEAN_INSTALL=1 deploy_otelcol

    msg_info "Starting OpenTelemetry Collector"
    if [[ "$OS" == "Alpine" ]]; then
      $STD rc-service otelcol-contrib start
    else
      systemctl start otelcol-contrib
    fi
    msg_ok "Started OpenTelemetry Collector"
    msg_ok "Updated OpenTelemetry Collector"
  fi
}

function uninstall_otelcol() {
  msg_info "Uninstalling OpenTelemetry Collector"
  if [[ "$OS" == "Alpine" ]]; then
    rc-service otelcol-contrib stop &>/dev/null || true
    rc-update del otelcol-contrib &>/dev/null || true
  else
    systemctl disable -q --now otelcol-contrib &>/dev/null || true
  fi
  rm -f "$SERVICE_PATH" /var/log/otelcol-contrib.log ~/.otelcol-contrib
  [[ "$OS" == "Debian" ]] && systemctl daemon-reload
  rm -rf "$INSTALL_DIR" "$CONFIG_DIR"
  msg_ok "Uninstalled OpenTelemetry Collector"
}

if [[ -f "$SERVICE_PATH" ]]; then
  if [[ "${type:-}" == "update" ]]; then
    update_otelcol
    exit 0
  fi
  read -r -p "${TAB}Update (1), Uninstall (2), Cancel (3)? [1/2/3]: " action || action=""
  action="${action//[[:space:]]/}"
  case "$action" in
  1) update_otelcol ;;
  2) uninstall_otelcol ;;
  3) msg_warn "No changes made to OpenTelemetry Collector" ;;
  *) msg_error "Invalid input - no changes made to OpenTelemetry Collector" ;;
  esac
else
  read -r -p "${TAB}Install OpenTelemetry Collector? (y/n): " answer || answer=""
  answer="${answer//[[:space:]]/}"
  if [[ "${answer,,}" =~ ^(y|yes)$ ]]; then
    install_otelcol
  else
    msg_warn "OpenTelemetry Collector installation skipped"
  fi
fi
