#!/usr/bin/env bash
set -Eeuo pipefail
host="${HEALTHCHECK_HOST:-127.0.0.1}"
port="${COMFYUI_PORT:-8188}"
curl --fail --silent --show-error --max-time 5 "http://${host}:${port}/system_stats" >/dev/null
