#!/usr/bin/env bash
set -Eeuo pipefail

data_dir="${DATA_DIR:-/data}"
template="${MODEL_PATHS_TEMPLATE:-/opt/comfyui-flux/config/extra_model_paths.yaml.template}"
output="${MODEL_PATHS_OUTPUT:-$data_dir/extra_model_paths.yaml}"

python - "$template" "$output" "$data_dir" <<'PY'
import os
import pathlib
import sys
import tempfile
import yaml

template_path, output_path, data_dir = sys.argv[1:]
data_dir = os.path.abspath(data_dir)
with open(template_path, "r", encoding="utf-8") as handle:
    document = yaml.safe_load(handle)
if not isinstance(document, dict) or not isinstance(document.get("comfyui_data"), dict):
    raise SystemExit("invalid model path template")

root = document["comfyui_data"]
root.update({
    "is_default": True,
    "base_path": data_dir,
    "diffusion_models": "models/diffusion_models",
    "checkpoints": "models/checkpoints",
    "text_encoders": "models/text_encoders",
    "clip": "models/clip",
    "clip_vision": "models/clip_vision",
    "vae": "models/vae",
    "loras": "models/loras",
    "controlnet": "models/controlnet",
    "ipadapter": "models/ipadapter",
    "insightface": "models/insightface",
    "facerestore_models": "models/facerestore_models",
    "upscale_models": "models/upscale_models",
})

destination = pathlib.Path(output_path)
destination.parent.mkdir(parents=True, exist_ok=True)
fd, temporary = tempfile.mkstemp(prefix=destination.name + ".", suffix=".tmp", dir=destination.parent)
try:
    with os.fdopen(fd, "w", encoding="utf-8") as handle:
        yaml.safe_dump(document, handle, sort_keys=False, allow_unicode=True)
        handle.flush()
        os.fsync(handle.fileno())
    os.replace(temporary, destination)
finally:
    if os.path.exists(temporary):
        os.unlink(temporary)
PY
