#!/usr/bin/env bash
set -Eeuo pipefail

is_true() { [[ "${1,,}" =~ ^(1|true|yes|on)$ ]]; }
fail_or_skip() {
  if is_true "${REQUIRE_MODEL_SYNC:-false}"; then echo "$1" >&2; exit 1; fi
  echo "[s3-download] $1; skipping"; exit 0
}

data_dir="${DATA_DIR:-/data}"
bucket="${S3_BUCKET:-}"
prefix="${S3_MODEL_PREFIX:-models/}"
remote="${RCLONE_REMOTE:-comfy-s3}"
config="$(mktemp)"
trap 'rm -f "$config"' EXIT
chmod 0600 "$config"

if [[ -n "${RCLONE_CONFIG_BASE64:-}" ]]; then
  printf '%s' "$RCLONE_CONFIG_BASE64" | base64 --decode > "$config" \
    || fail_or_skip "RCLONE_CONFIG_BASE64 is invalid"
elif [[ -n "${S3_ENDPOINT:-}" && -n "$bucket" ]]; then
  [[ -n "${AWS_ACCESS_KEY_ID:-}" && -n "${AWS_SECRET_ACCESS_KEY:-}" ]] \
    || fail_or_skip "S3 credentials are incomplete"
  cat > "$config" <<EOF
[$remote]
type = s3
provider = Other
env_auth = true
endpoint = ${S3_ENDPOINT}
region = ${AWS_DEFAULT_REGION:-auto}
acl = private
no_check_bucket = true
EOF
else
  fail_or_skip "no complete S3 or rclone configuration"
fi

[[ -n "$bucket" ]] || fail_or_skip "S3_BUCKET is empty"
source_path="${remote}:${bucket}/${prefix#/}"
mkdir -p "$data_dir/models"
echo "[s3-download] Copying missing model objects (non-destructive)"
rclone --config "$config" copy "$source_path" "$data_dir/models" \
  --ignore-existing --checkers 8 --transfers 4 --stats 30s
