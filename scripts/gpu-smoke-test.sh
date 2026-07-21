#!/usr/bin/env bash
set -Eeuo pipefail

mode="${1:-gpu}"
if [[ "$mode" != "gpu" && "$mode" != "--cpu" ]]; then
  echo "usage: gpu-smoke-test.sh [--cpu]" >&2
  exit 2
fi
cpu=false
[[ "$mode" == "--cpu" ]] && cpu=true

python - "$cpu" <<'PY'
import importlib.metadata as md
import sys
import torch

cpu = sys.argv[1].lower() == "true"
print("torch", torch.__version__, "cuda", torch.version.cuda)
if not cpu:
    assert torch.cuda.is_available()
    p = torch.cuda.get_device_properties(0)
    print("gpu", p.name, "capability", f"{p.major}.{p.minor}", "vram_gib", round(p.total_memory / 2**30, 2))
    x = torch.arange(1024, device="cuda", dtype=torch.float32)
    assert (x.square().sum().item()) > 0
else:
    x = torch.arange(1024, dtype=torch.float32)
    assert (x.square().sum().item()) > 0

import onnxruntime as ort
providers = ort.get_available_providers()
print("onnxruntime", ort.__version__, providers)
names = {d.metadata['Name'].lower() for d in md.distributions() if d.metadata.get('Name')}
assert "onnxruntime-gpu" in names and "onnxruntime" not in names
if not cpu:
    assert "CUDAExecutionProvider" in providers
import insightface
print("insightface", getattr(insightface, "__version__", "imported"))
PY

cd "${COMFYUI_DIR:-/opt/ComfyUI}"
python - <<'PY'
import importlib.util
import pathlib
import re

root = pathlib.Path("custom_nodes")
required = [
    "ComfyUI-ReActor", "ComfyUI-Impact-Pack", "comfyui_controlnet_aux",
    "rgthree-comfy", "ComfyUI-KJNodes", "ComfyUI_essentials",
]
for index, name in enumerate(required):
    init = root / name / "__init__.py"
    if not init.is_file():
        raise SystemExit(f"missing custom node: {name}")
    module_name = "smoke_" + re.sub(r"[^A-Za-z0-9_]", "_", name) + f"_{index}"
    spec = importlib.util.spec_from_file_location(module_name, init, submodule_search_locations=[str(init.parent)])
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    print("custom node imported", name)
PY

port="${SMOKE_TEST_PORT:-8188}"
args=(python main.py --listen 127.0.0.1 --port "$port" --enable-manager --preview-method auto)
$cpu && args+=(--cpu)
"${args[@]}" > /tmp/comfyui-smoke.log 2>&1 &
pid=$!
cleanup() { kill -TERM "$pid" 2>/dev/null || true; wait "$pid" 2>/dev/null || true; }
trap cleanup EXIT INT TERM

for _ in $(seq 1 90); do
  if curl --fail --silent "http://127.0.0.1:${port}/system_stats" >/dev/null; then
    echo "ComfyUI HTTP smoke test passed"
    exit 0
  fi
  if ! kill -0 "$pid" 2>/dev/null; then
    cat /tmp/comfyui-smoke.log >&2
    exit 1
  fi
  sleep 1
done
cat /tmp/comfyui-smoke.log >&2
echo "ComfyUI did not become healthy" >&2
exit 1
