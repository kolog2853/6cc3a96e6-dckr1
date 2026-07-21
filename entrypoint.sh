#!/usr/bin/env bash
set -Eeuo pipefail

log() { printf '[comfyui-flux] %s\n' "$*"; }
die() { printf '[comfyui-flux] ERROR: %s\n' "$*" >&2; exit 1; }
is_true() { [[ "${1,,}" =~ ^(1|true|yes|on)$ ]]; }

DATA_DIR="${DATA_DIR:-/data}"
COMFYUI_DIR="${COMFYUI_DIR:-/opt/ComfyUI}"
COMFYUI_HOST="${COMFYUI_HOST:-0.0.0.0}"
COMFYUI_PORT="${COMFYUI_PORT:-8188}"
COMFYUI_CUDA_DEVICE="${COMFYUI_CUDA_DEVICE:-0}"
PUID="${PUID:-1000}"
PGID="${PGID:-1000}"
ALLOW_CPU="${ALLOW_CPU:-false}"

[[ "$PUID" =~ ^[0-9]+$ && "$PUID" -gt 0 ]] || die "PUID must be a positive integer"
[[ "$PGID" =~ ^[0-9]+$ && "$PGID" -gt 0 ]] || die "PGID must be a positive integer"
[[ "$COMFYUI_PORT" =~ ^[0-9]+$ ]] || die "COMFYUI_PORT must be numeric"
[[ "$COMFYUI_CUDA_DEVICE" =~ ^[0-9]+$ ]] || die "COMFYUI_CUDA_DEVICE must be numeric"

if ! command -v nvidia-smi >/dev/null 2>&1; then
  is_true "$ALLOW_CPU" || die "nvidia-smi is unavailable; start with NVIDIA Container Toolkit"
  log "nvidia-smi unavailable; ALLOW_CPU=true, continuing in CPU test mode"
else
  nvidia-smi --query-gpu=index,name,memory.total,compute_cap --format=csv,noheader
fi

python - "$COMFYUI_CUDA_DEVICE" "$ALLOW_CPU" <<'PY'
import sys
import torch

device_index = int(sys.argv[1])
allow_cpu = sys.argv[2].lower() in {"1", "true", "yes", "on"}
available = torch.cuda.is_available()
print(f"torch={torch.__version__} torch_cuda={torch.version.cuda} cuda_available={available}")
if not available:
    if not allow_cpu:
        raise SystemExit("torch.cuda.is_available() is false")
else:
    if device_index >= torch.cuda.device_count():
        raise SystemExit(f"COMFYUI_CUDA_DEVICE={device_index} but only {torch.cuda.device_count()} GPU(s) are visible")
    properties = torch.cuda.get_device_properties(device_index)
    print(
        f"gpu={properties.name} vram_gib={properties.total_memory / 2**30:.2f} "
        f"compute_capability={properties.major}.{properties.minor}"
    )
PY

directories=(
  models/diffusion_models models/checkpoints models/text_encoders models/clip
  models/clip_vision models/vae models/loras models/controlnet models/ipadapter
  models/insightface models/facerestore_models models/upscale_models
  input output workflows user cache manifests
)
for relative in "${directories[@]}"; do
  install -d -m 0775 "$DATA_DIR/$relative"
done

if [[ "$(id -u)" -eq 0 ]]; then
  if [[ "$(getent group comfy | cut -d: -f3)" != "$PGID" ]]; then
    groupmod --non-unique --gid "$PGID" comfy
  fi
  if [[ "$(id -u comfy)" != "$PUID" ]]; then
    usermod --non-unique --uid "$PUID" comfy
  fi
  chown -R "$PUID:$PGID" "$DATA_DIR"
fi

# One lock covers both object-store copy and manifest downloads when multiple
# containers/processes share the same persistent DATA_DIR.
exec 8>"$DATA_DIR/.model-download.lock"
flock 8

if [[ -n "${S3_BUCKET:-}" || -n "${RCLONE_CONFIG_BASE64:-}" ]]; then
  /usr/local/lib/comfyui-flux/s3-download.sh
elif is_true "${REQUIRE_MODEL_SYNC:-false}"; then
  die "REQUIRE_MODEL_SYNC=true but no S3/Rclone configuration was supplied"
else
  log "No S3 configuration; remote model copy skipped"
fi

download_manifest() {
  local manifest="$1"
  [[ -f "$manifest" ]] || { log "Model manifest not found; no manifest download: $manifest"; return 0; }
  jq -e '.schema_version == 1 and (.models | type == "array")' "$manifest" >/dev/null \
    || die "Invalid model manifest schema"

  while IFS= read -r item; do
    local relative url sha expected_size destination part actual_size actual_sha
    relative="$(jq -r '.path' <<<"$item")"
    url="$(jq -r '.url' <<<"$item")"
    sha="$(jq -r '.sha256' <<<"$item")"
    expected_size="$(jq -r '.size_bytes' <<<"$item")"
    [[ "$sha" =~ ^[0-9a-fA-F]{64}$ ]] || die "Invalid SHA-256 in manifest for $relative"
    [[ "$expected_size" =~ ^[0-9]+$ && "$expected_size" -gt 0 ]] || die "Invalid size in manifest for $relative"
    [[ "$url" =~ ^https:// ]] || die "Only HTTPS manifest URLs are accepted for $relative"
    destination="$(python - "$DATA_DIR" "$relative" <<'PY'
import os, sys
root = os.path.realpath(sys.argv[1])
candidate = os.path.realpath(os.path.join(root, sys.argv[2]))
if os.path.commonpath([root, candidate]) != root or candidate == root:
    raise SystemExit("manifest path escapes DATA_DIR")
print(candidate)
PY
)"
    if [[ -f "$destination" ]]; then
      actual_size="$(stat -c %s "$destination")"
      actual_sha="$(sha256sum "$destination" | cut -d' ' -f1)"
      if [[ "$actual_size" == "$expected_size" && "${actual_sha,,}" == "${sha,,}" ]]; then
        log "Model already verified: $relative"
        continue
      fi
      die "Existing model failed integrity verification: $relative"
    fi

    install -d -m 0775 "$(dirname "$destination")"
    part="$destination.part"
    log "Downloading model: $relative"
    curl_args=(--fail --location --retry 5 --retry-all-errors --continue-at - --output "$part")
    if [[ -n "${HF_TOKEN:-}" && "$url" == https://huggingface.co/* ]]; then
      curl_args+=(--header "Authorization: Bearer ${HF_TOKEN}")
    fi
    curl "${curl_args[@]}" "$url"
    actual_size="$(stat -c %s "$part")"
    [[ "$actual_size" == "$expected_size" ]] || die "Size mismatch for $relative"
    actual_sha="$(sha256sum "$part" | cut -d' ' -f1)"
    [[ "${actual_sha,,}" == "${sha,,}" ]] || die "SHA-256 mismatch for $relative"
    chmod 0664 "$part"
    mv -f "$part" "$destination"
  done < <(jq -c '.models[]' "$manifest")
}

if is_true "${ENABLE_MODEL_DOWNLOAD:-true}"; then
  download_manifest "${MODEL_MANIFEST:-$DATA_DIR/manifests/models.json}"
else
  log "Manifest downloads disabled"
fi
flock -u 8

MODEL_PATHS_OUTPUT="$DATA_DIR/extra_model_paths.yaml" \
  /usr/local/lib/comfyui-flux/render-model-paths.sh

python - "$ALLOW_CPU" <<'PY'
import importlib.metadata as md
import sys
import torch  # preload the matching CUDA/cuDNN libraries first
import onnxruntime as ort

allow_cpu = sys.argv[1].lower() in {"1", "true", "yes", "on"}
distributions = {d.metadata['Name'].lower() for d in md.distributions() if d.metadata.get('Name')}
if "onnxruntime" in distributions or "onnxruntime-gpu" not in distributions:
    raise SystemExit(f"invalid ONNX Runtime distributions: {sorted(n for n in distributions if 'onnxruntime' in n)}")
providers = ort.get_available_providers()
print(f"onnxruntime={ort.__version__} providers={providers}")
if not allow_cpu and "CUDAExecutionProvider" not in providers:
    raise SystemExit("CUDAExecutionProvider is unavailable")
PY

command=(
  python "$COMFYUI_DIR/main.py"
  --listen "$COMFYUI_HOST"
  --port "$COMFYUI_PORT"
  --enable-manager
  --preview-method auto
  --input-directory "$DATA_DIR/input"
  --output-directory "$DATA_DIR/output"
  --user-directory "$DATA_DIR/user"
  --extra-model-paths-config "$DATA_DIR/extra_model_paths.yaml"
)
if is_true "$ALLOW_CPU"; then
  command+=(--cpu)
else
  command+=(--cuda-device "$COMFYUI_CUDA_DEVICE")
fi
if [[ -n "${COMFYUI_EXTRA_ARGS:-}" ]]; then
  read -r -a extra_args <<<"$COMFYUI_EXTRA_ARGS"
  command+=("${extra_args[@]}")
fi

log "Starting ComfyUI on ${COMFYUI_HOST}:${COMFYUI_PORT}"
if [[ "$(id -u)" -eq 0 ]]; then
  exec gosu "$PUID:$PGID" "${command[@]}"
fi
exec "${command[@]}"
