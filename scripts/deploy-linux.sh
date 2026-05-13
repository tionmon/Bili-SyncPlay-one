#!/usr/bin/env bash
set -Eeuo pipefail

REPO_URL="${REPO_URL:-https://github.com/tionmon/Bili-SyncPlay.git}"
REPO_BRANCH="${REPO_BRANCH:-main}"
DEPLOY_DIR="${DEPLOY_DIR:-/home/git/Bili-SyncPlay}"
SERVICE_NAME="${SERVICE_NAME:-bili-syncplay}"
SERVICE_USER="${SERVICE_USER:-bili-syncplay}"
SERVICE_GROUP="${SERVICE_GROUP:-${SERVICE_USER}}"
PORT="${PORT:-8787}"
INSTANCE_ID="${INSTANCE_ID:-room-node-a}"
REDIS_URL="${REDIS_URL:-redis://127.0.0.1:6379}"
ROOM_STORE_PROVIDER="${ROOM_STORE_PROVIDER:-redis}"
INSTALL_REDIS="${INSTALL_REDIS:-true}"
NODE_MAJOR="${NODE_MAJOR:-22}"
ALLOWED_ORIGINS="${ALLOWED_ORIGINS:-chrome-extension://lbmckljnginagfabglpfdepofoglfdkj,chrome-extension://cpgcalajpoihfgfeidmnijcdimnjniam}"

usage() {
  cat <<USAGE
Usage:
  bash scripts/deploy-linux.sh [options]

Options:
  --dir PATH                 Deploy directory. Default: /home/git/Bili-SyncPlay
  --repo URL                 Git repository URL. Default: https://github.com/tionmon/Bili-SyncPlay.git
  --branch NAME              Git branch to clone or checkout. Default: main
  --port PORT                Service port. Default: 8787
  --allowed-origins VALUE    Comma-separated Origin allowlist. Default allows the
                             published Chrome/Edge extension ids. Example:
                             chrome-extension://<extension-id>,https://sync.example.com
  --memory                   Use in-memory room store instead of Redis
  --skip-redis               Do not install or start local redis-server
  --redis-url URL            Redis URL. Default: redis://127.0.0.1:6379
  --service-name NAME        systemd service name. Default: bili-syncplay
  --service-user NAME        Linux service user. Default: bili-syncplay
  --service-group NAME       Linux service group. Default: same as --service-user
  --instance-id ID           Server instance id. Default: room-node-a
  --node-major VERSION       Node.js major version installed through NodeSource. Default: 22
  -h, --help                 Show this help

Environment variables with the same names are also supported:
  REPO_URL REPO_BRANCH DEPLOY_DIR PORT ALLOWED_ORIGINS ROOM_STORE_PROVIDER
  INSTALL_REDIS REDIS_URL SERVICE_NAME SERVICE_USER SERVICE_GROUP INSTANCE_ID
  NODE_MAJOR
USAGE
}

log() {
  printf '[deploy] %s\n' "$*"
}

fail() {
  printf '[deploy] ERROR: %s\n' "$*" >&2
  exit 1
}

need_root_or_sudo() {
  if [[ "${EUID}" -ne 0 ]] && ! command -v sudo >/dev/null 2>&1; then
    fail "This script needs root privileges or sudo."
  fi
}

as_root() {
  if [[ "${EUID}" -eq 0 ]]; then
    "$@"
  else
    sudo env \
      "http_proxy=${http_proxy:-}" \
      "https_proxy=${https_proxy:-}" \
      "HTTP_PROXY=${HTTP_PROXY:-}" \
      "HTTPS_PROXY=${HTTPS_PROXY:-}" \
      "no_proxy=${no_proxy:-}" \
      "NO_PROXY=${NO_PROXY:-}" \
      "$@"
  fi
}

require_command() {
  command -v "$1" >/dev/null 2>&1 || fail "Missing required command: $1"
}

parse_args() {
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --dir)
        DEPLOY_DIR="${2:?Missing value for --dir}"
        shift 2
        ;;
      --repo)
        REPO_URL="${2:?Missing value for --repo}"
        shift 2
        ;;
      --branch)
        REPO_BRANCH="${2:?Missing value for --branch}"
        shift 2
        ;;
      --port)
        PORT="${2:?Missing value for --port}"
        shift 2
        ;;
      --allowed-origins)
        ALLOWED_ORIGINS="${2:?Missing value for --allowed-origins}"
        shift 2
        ;;
      --memory)
        ROOM_STORE_PROVIDER="memory"
        INSTALL_REDIS="false"
        shift
        ;;
      --skip-redis)
        INSTALL_REDIS="false"
        shift
        ;;
      --redis-url)
        REDIS_URL="${2:?Missing value for --redis-url}"
        shift
        ;;
      --service-name)
        SERVICE_NAME="${2:?Missing value for --service-name}"
        shift 2
        ;;
      --service-user)
        SERVICE_USER="${2:?Missing value for --service-user}"
        if [[ "${SERVICE_GROUP}" == "bili-syncplay" ]]; then
          SERVICE_GROUP="${SERVICE_USER}"
        fi
        shift 2
        ;;
      --service-group)
        SERVICE_GROUP="${2:?Missing value for --service-group}"
        shift 2
        ;;
      --instance-id)
        INSTANCE_ID="${2:?Missing value for --instance-id}"
        shift 2
        ;;
      --node-major)
        NODE_MAJOR="${2:?Missing value for --node-major}"
        shift 2
        ;;
      -h|--help)
        usage
        exit 0
        ;;
      *)
        fail "Unknown option: $1"
        ;;
    esac
  done
}

detect_os() {
  if [[ ! -r /etc/os-release ]]; then
    fail "Cannot detect Linux distribution: /etc/os-release not found."
  fi
  # shellcheck disable=SC1091
  . /etc/os-release
  case "${ID:-}" in
    ubuntu|debian) ;;
    *)
      case "${ID_LIKE:-}" in
        *debian*|*ubuntu*) ;;
        *) fail "Only Debian/Ubuntu-like systems are supported by this script." ;;
      esac
      ;;
  esac
}

install_base_packages() {
  log "Installing base packages."
  as_root apt-get update
  as_root apt-get install -y ca-certificates curl gnupg git
}

install_nodejs() {
  if command -v node >/dev/null 2>&1; then
    local current_major
    current_major="$(node -p 'process.versions.node.split(".")[0]' 2>/dev/null || true)"
    if [[ "${current_major}" =~ ^[0-9]+$ ]] && [[ "${current_major}" -ge 18 ]]; then
      log "Node.js $(node -v) is already installed."
      return
    fi
  fi

  log "Installing Node.js ${NODE_MAJOR}.x from NodeSource."
  curl -fsSL "https://deb.nodesource.com/setup_${NODE_MAJOR}.x" | as_root bash -
  as_root apt-get install -y nodejs
}

install_redis_if_needed() {
  if [[ "${ROOM_STORE_PROVIDER}" != "redis" ]]; then
    log "Skipping Redis because --memory was selected."
    return
  fi
  if [[ "${INSTALL_REDIS}" != "true" ]]; then
    log "Skipping local Redis installation. Make sure REDIS_URL is reachable: ${REDIS_URL}"
    return
  fi

  log "Installing and enabling Redis."
  as_root apt-get install -y redis-server
  as_root systemctl enable --now redis-server
}

prepare_deploy_dir() {
  log "Preparing deploy directory: ${DEPLOY_DIR}"
  as_root mkdir -p "$(dirname "${DEPLOY_DIR}")"

  if [[ -d "${DEPLOY_DIR}/.git" ]]; then
    log "Repository already exists, pulling latest code."
    as_root git -c "safe.directory=${DEPLOY_DIR}" -C "${DEPLOY_DIR}" fetch --all --prune
    as_root git -c "safe.directory=${DEPLOY_DIR}" -C "${DEPLOY_DIR}" checkout "${REPO_BRANCH}"
    as_root git -c "safe.directory=${DEPLOY_DIR}" -C "${DEPLOY_DIR}" pull --ff-only
  elif [[ -e "${DEPLOY_DIR}" ]] && [[ -n "$(find "${DEPLOY_DIR}" -mindepth 1 -maxdepth 1 2>/dev/null)" ]]; then
    fail "${DEPLOY_DIR} exists but is not an empty git repository."
  else
    as_root git clone --branch "${REPO_BRANCH}" "${REPO_URL}" "${DEPLOY_DIR}"
  fi
}

build_project() {
  log "Installing npm dependencies and building the project."
  as_root npm --prefix "${DEPLOY_DIR}" install
  as_root npm --prefix "${DEPLOY_DIR}" run build
}

create_service_user() {
  if getent group "${SERVICE_GROUP}" >/dev/null 2>&1; then
    log "Service group ${SERVICE_GROUP} already exists."
  else
    log "Creating service group ${SERVICE_GROUP}."
    as_root groupadd --system "${SERVICE_GROUP}"
  fi

  if id "${SERVICE_USER}" >/dev/null 2>&1; then
    log "Service user ${SERVICE_USER} already exists."
    as_root usermod -a -G "${SERVICE_GROUP}" "${SERVICE_USER}"
  else
    log "Creating service user ${SERVICE_USER}."
    as_root useradd --system --gid "${SERVICE_GROUP}" --home "${DEPLOY_DIR}" --shell /usr/sbin/nologin "${SERVICE_USER}"
  fi
  as_root chown -R "${SERVICE_USER}:${SERVICE_GROUP}" "${DEPLOY_DIR}"
}

write_environment_file() {
  local env_dir="/etc/${SERVICE_NAME}"
  local env_file="${env_dir}/server.env"

  log "Writing environment file: ${env_file}"
  as_root mkdir -p "${env_dir}"

  local redis_env=""
  if [[ "${ROOM_STORE_PROVIDER}" == "redis" ]]; then
    redis_env=$(cat <<EOF
REDIS_URL=${REDIS_URL}
RUNTIME_STORE_PROVIDER=redis
ROOM_EVENT_BUS_PROVIDER=redis
ADMIN_COMMAND_BUS_PROVIDER=redis
NODE_HEARTBEAT_ENABLED=true
EOF
)
  else
    redis_env=$(cat <<EOF
RUNTIME_STORE_PROVIDER=memory
ROOM_EVENT_BUS_PROVIDER=memory
ADMIN_COMMAND_BUS_PROVIDER=memory
NODE_HEARTBEAT_ENABLED=false
EOF
)
  fi

  local allowed_origins_line=""
  if [[ -n "${ALLOWED_ORIGINS}" ]]; then
    allowed_origins_line="ALLOWED_ORIGINS=${ALLOWED_ORIGINS}"
  fi

  local tmp_file
  tmp_file="$(mktemp)"
  cat >"${tmp_file}" <<EOF
PORT=${PORT}
INSTANCE_ID=${INSTANCE_ID}
ROOM_STORE_PROVIDER=${ROOM_STORE_PROVIDER}
GLOBAL_ADMIN_ENABLED=false
${redis_env}
${allowed_origins_line}
EOF
  as_root install -m 0640 -o root -g "${SERVICE_USER}" "${tmp_file}" "${env_file}"
  rm -f "${tmp_file}"
}

write_systemd_service() {
  local unit_file="/etc/systemd/system/${SERVICE_NAME}.service"
  log "Writing systemd unit: ${unit_file}"

  local tmp_file
  tmp_file="$(mktemp)"
  cat >"${tmp_file}" <<EOF
[Unit]
Description=Bili-SyncPlay server
After=network.target
Wants=network-online.target

[Service]
Type=simple
User=${SERVICE_USER}
Group=${SERVICE_GROUP}
WorkingDirectory=${DEPLOY_DIR}
EnvironmentFile=/etc/${SERVICE_NAME}/server.env
ExecStart=/usr/bin/node ${DEPLOY_DIR}/server/dist/index.js
Restart=always
RestartSec=3

[Install]
WantedBy=multi-user.target
EOF

  as_root install -m 0644 "${tmp_file}" "${unit_file}"
  rm -f "${tmp_file}"
  as_root systemctl daemon-reload
  as_root systemctl enable --now "${SERVICE_NAME}"
}

verify_service() {
  log "Checking service status."
  as_root systemctl --no-pager --full status "${SERVICE_NAME}" || true

  log "Checking local health endpoint."
  if curl -fsS "http://127.0.0.1:${PORT}/" >/dev/null; then
    log "Deployment succeeded. Local endpoint: http://127.0.0.1:${PORT}/"
  else
    fail "Service started, but health check failed. Run: journalctl -u ${SERVICE_NAME} -f"
  fi

  if [[ -z "${ALLOWED_ORIGINS}" ]]; then
    log "ALLOWED_ORIGINS is empty. Set it before using the browser extension, for example:"
    log "  sudo sed -i '/^ALLOWED_ORIGINS=/d' /etc/${SERVICE_NAME}/server.env"
    log "  echo 'ALLOWED_ORIGINS=chrome-extension://<extension-id>' | sudo tee -a /etc/${SERVICE_NAME}/server.env"
    log "  sudo systemctl restart ${SERVICE_NAME}"
  fi
}

main() {
  parse_args "$@"
  need_root_or_sudo
  detect_os
  require_command bash
  install_base_packages
  install_nodejs
  install_redis_if_needed
  prepare_deploy_dir
  build_project
  create_service_user
  write_environment_file
  write_systemd_service
  verify_service
}

main "$@"
