#!/usr/bin/env bash
set -Eeuo pipefail

data_dir="${DATA_DIR:-/data}"
bucket="${S3_BUCKET:?S3_BUCKET is required}"
prefix="${S3_OUTPUT_PREFIX:-outputs/}"
remote="${RCLONE_REMOTE:-comfy-s3}"
config="$(mktemp)"
trap 'rm -f "$config"' EXIT
chmod 0600 "$config"

if [[ -n "${RCLONE_CONFIG_BASE64:-}" ]]; then
  printf '%s' "$RCLONE_CONFIG_BASE64" | base64 --decode > "$config"
else
  : "${S3_ENDPOINT:?S3_ENDPOINT is required without RCLONE_CONFIG_BASE64}"
  : "${AWS_ACCESS_KEY_ID:?AWS_ACCESS_KEY_ID is required}"
  : "${AWS_SECRET_ACCESS_KEY:?AWS_SECRET_ACCESS_KEY is required}"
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
fi

destination="${remote}:${bucket}/${prefix#/}"
echo "[s3-upload] Copying output and workflows; remote deletion is disabled"
[[ ! -d "$data_dir/output" ]] || rclone --config "$config" copy "$data_dir/output" "${destination%/}/output" --checkers 8 --transfers 4
[[ ! -d "$data_dir/workflows" ]] || rclone --config "$config" copy "$data_dir/workflows" "${destination%/}/workflows" --checkers 8 --transfers 4
