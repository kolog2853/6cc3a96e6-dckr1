#!/usr/bin/env bash
set -Eeuo pipefail

lock_file="${1:?usage: install-custom-nodes.sh LOCK_FILE}"
comfyui_dir="${COMFYUI_DIR:-/opt/ComfyUI}"
constraints="${REQUIREMENTS_LOCK:-/build/requirements.lock.txt}"

[[ -r "$lock_file" ]] || { echo "Lock file is not readable: $lock_file" >&2; exit 2; }
[[ -r "$constraints" ]] || { echo "Requirements lock is not readable: $constraints" >&2; exit 2; }
install -d -m 0755 "$comfyui_dir/custom_nodes"

while IFS=$'\t' read -r name repository commit target requirements_path extra; do
  [[ -z "${name:-}" || "$name" == \#* ]] && continue
  [[ -z "${extra:-}" ]] || { echo "Unexpected extra column for $name" >&2; exit 2; }
  [[ "$repository" =~ ^https://github\.com/[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+\.git$ ]] || {
    echo "Refusing non-GitHub or malformed repository for $name" >&2; exit 2;
  }
  [[ "$commit" =~ ^[0-9a-f]{40}$ ]] || { echo "Invalid commit for $name" >&2; exit 2; }
  [[ "$target" =~ ^[A-Za-z0-9_.-]+$ ]] || { echo "Invalid target for $name" >&2; exit 2; }

  destination="$comfyui_dir/custom_nodes/$target"
  [[ ! -e "$destination" ]] || { echo "Target already exists: $destination" >&2; exit 2; }
  echo "Installing pinned custom node: $name @ $commit"
  git init "$destination"
  git -C "$destination" remote add origin "$repository"
  git -C "$destination" fetch --depth 1 origin "$commit"
  git -C "$destination" checkout --detach "$commit"
  [[ "$(git -C "$destination" rev-parse HEAD)" == "$commit" ]] || {
    echo "Commit verification failed for $name" >&2; exit 2;
  }

  if [[ "$requirements_path" != "-" && -f "$destination/$requirements_path" ]]; then
    sanitized="$(mktemp)"
    # Git requirements from upstream are intentionally replaced by the pinned VCS
    # entries in requirements.lock.txt. CPU ORT is never allowed into the final image.
    awk '
      /^[[:space:]]*git\+/ { next }
      tolower($0) ~ /^[[:space:]]*onnxruntime([[:space:]<>=!~;]|$)/ { next }
      { print }
    ' "$destination/$requirements_path" > "$sanitized"
    if grep -Eq '^[[:space:]]*[^#[:space:]]' "$sanitized"; then
      python -m pip install --no-cache-dir --constraint "$constraints" --requirement "$sanitized"
    fi
    rm -f "$sanitized"
  fi

  rm -rf "$destination/.git"
done < "$lock_file"
