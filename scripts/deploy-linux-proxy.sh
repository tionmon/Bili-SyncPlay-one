#!/usr/bin/env bash
set -Eeuo pipefail

usage() {
  cat <<USAGE
Usage:
  bash scripts/deploy-linux-proxy.sh --proxy HOST:PORT [deploy options]

Example:
  bash scripts/deploy-linux-proxy.sh --proxy 127.0.0.1:7890 --dir /home/git/Bili-SyncPlay
  bash scripts/deploy-linux-proxy.sh --proxy socks5://127.0.0.1:7890 --branch main

All options after --proxy are passed to scripts/deploy-linux.sh.
Proxy formats: HOST:PORT, http://HOST:PORT, https://HOST:PORT, socks5://HOST:PORT
USAGE
}

PROXY_URL="${PROXY_URL:-}"
NO_PROXY_VALUE="${NO_PROXY_VALUE:-127.0.0.1,localhost,::1}"
DEPLOY_SCRIPT_URL="${DEPLOY_SCRIPT_URL:-https://raw.githubusercontent.com/tionmon/Bili-SyncPlay-one/main/scripts/deploy-linux.sh}"
ARGS=()

while [[ $# -gt 0 ]]; do
  case "$1" in
    --proxy)
      PROXY_URL="${2:?Missing value for --proxy}"
      shift 2
      ;;
    --no-proxy)
      NO_PROXY_VALUE="${2:?Missing value for --no-proxy}"
      shift 2
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      ARGS+=("$1")
      shift
      ;;
  esac
done

if [[ -z "${PROXY_URL}" ]]; then
  printf '[deploy] ERROR: --proxy HOST:PORT is required.\n' >&2
  usage >&2
  exit 1
fi

if [[ "${PROXY_URL}" != http://* && "${PROXY_URL}" != https://* && "${PROXY_URL}" != socks5://* ]]; then
  PROXY_URL="http://${PROXY_URL}"
fi

export http_proxy="${PROXY_URL}"
export https_proxy="${PROXY_URL}"
export HTTP_PROXY="${PROXY_URL}"
export HTTPS_PROXY="${PROXY_URL}"
export no_proxy="${no_proxy:-${NO_PROXY_VALUE}}"
export NO_PROXY="${NO_PROXY:-${no_proxy}}"

printf '[deploy] Using proxy: %s\n' "${PROXY_URL}"
printf '[deploy] NO_PROXY: %s\n' "${NO_PROXY}"

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" >/dev/null 2>&1 && pwd || pwd)"
LOCAL_DEPLOY_SCRIPT="${SCRIPT_DIR}/deploy-linux.sh"

if [[ -f "${LOCAL_DEPLOY_SCRIPT}" ]]; then
  bash "${LOCAL_DEPLOY_SCRIPT}" "${ARGS[@]}"
else
  TMP_DEPLOY_SCRIPT="$(mktemp)"
  trap 'rm -f "${TMP_DEPLOY_SCRIPT}"' EXIT
  printf '[deploy] Downloading deploy script: %s\n' "${DEPLOY_SCRIPT_URL}"
  curl -fsSL "${DEPLOY_SCRIPT_URL}" -o "${TMP_DEPLOY_SCRIPT}"
  bash "${TMP_DEPLOY_SCRIPT}" "${ARGS[@]}"
fi
