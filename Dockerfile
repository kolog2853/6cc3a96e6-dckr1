# syntax=docker/dockerfile:1.7
ARG BASE_IMAGE=nvidia/cuda:12.8.1-cudnn-devel-ubuntu24.04
ARG BASE_IMAGE_DIGEST=sha256:24c8e3581ea6330038b0d374920721983312627f8adbfcf390bdb4b399d280ed
FROM ${BASE_IMAGE}@${BASE_IMAGE_DIGEST}

ARG TARGETARCH
ARG UBUNTU_SNAPSHOT=20260720T000000Z
ARG COMFYUI_REPOSITORY=https://github.com/Comfy-Org/ComfyUI.git
ARG COMFYUI_COMMIT=d0fec2ef7e7086533fde261de3fdb88289bdca9e
ARG SAM2_REPOSITORY=https://github.com/facebookresearch/sam2.git
ARG SAM2_COMMIT=2b90b9f5ceec907a1c18123530e92e794ad901a4
ARG INCLUDE_OPTIONAL_NODES=false
ARG APP_UID=1000
ARG APP_GID=1000

LABEL org.opencontainers.image.title="ComfyUI FLUX CUDA 12.8" \
      org.opencontainers.image.description="Pinned ComfyUI/FLUX runtime for NVIDIA Blackwell, Ada and Ampere GPUs" \
      org.opencontainers.image.version="1.0.0-cu128" \
      org.opencontainers.image.source="https://github.com/OWNER/comfyui-flux-docker" \
      org.opencontainers.image.licenses="MIT"

ENV DEBIAN_FRONTEND=noninteractive \
    PYTHONUNBUFFERED=1 \
    PYTHONDONTWRITEBYTECODE=1 \
    PIP_DISABLE_PIP_VERSION_CHECK=1 \
    PIP_NO_CACHE_DIR=1 \
    VIRTUAL_ENV=/opt/venv \
    PATH=/opt/venv/bin:${PATH} \
    PYTHONPATH=/opt/comfyui-flux/python:/opt/ComfyUI \
    COMFYUI_DIR=/opt/ComfyUI \
    DATA_DIR=/data \
    COMFYUI_HOST=0.0.0.0 \
    COMFYUI_PORT=8188 \
    COMFYUI_CUDA_DEVICE=0 \
    COMFYUI_EXTRA_ARGS= \
    ENABLE_MODEL_DOWNLOAD=true \
    MODEL_MANIFEST=/data/manifests/models.json \
    REQUIRE_MODEL_SYNC=false \
    S3_MODEL_PREFIX=models/ \
    S3_OUTPUT_PREFIX=outputs/

SHELL ["/bin/bash", "-o", "pipefail", "-c"]

# Freeze Ubuntu packages to a dated official snapshot. Package names deliberately
# remain readable; the snapshot timestamp makes their resolved versions stable.
RUN test "${TARGETARCH:-amd64}" = "amd64" \
    && sed -Ei "s#https?://(archive|security).ubuntu.com/ubuntu/?#https://snapshot.ubuntu.com/ubuntu/${UBUNTU_SNAPSHOT}/#g" /etc/apt/sources.list.d/ubuntu.sources \
    && apt-get update \
    && apt-get install -y --no-install-recommends \
        build-essential \
        ca-certificates \
        cmake \
        curl \
        ffmpeg \
        git \
        git-lfs \
        gosu \
        jq \
        libgl1 \
        libglib2.0-0 \
        libgomp1 \
        libopenblas-dev \
        libportaudio2 \
        libsm6 \
        libxext6 \
        libxrender1 \
        ninja-build \
        pkg-config \
        python3.12 \
        python3.12-dev \
        python3.12-venv \
        rclone \
        tini \
        unzip \
        util-linux \
    && rm -rf /var/lib/apt/lists/* \
    && git lfs install --system \
    && python3.12 -m venv /opt/venv \
    && python -m pip install --no-cache-dir pip==26.0.1 setuptools==81.0.0 wheel==0.46.3

WORKDIR /build
COPY requirements.lock.txt requirements.in versions.env ./

RUN grep -vE '^(sam-2[[:space:]]+@|insightface==)' requirements.lock.txt > /tmp/requirements.bulk.txt \
    && python -m pip install --no-cache-dir -r /tmp/requirements.bulk.txt \
    && python -m pip install --no-cache-dir --no-deps --no-build-isolation insightface==0.7.3 \
    && [[ "${SAM2_COMMIT}" =~ ^[0-9a-f]{40}$ ]] \
    && SAM2_BUILD_CUDA=0 python -m pip install --no-cache-dir --no-deps --no-build-isolation \
       "sam-2 @ git+${SAM2_REPOSITORY}@${SAM2_COMMIT}" \
    && rm -f /tmp/requirements.bulk.txt

RUN test "${COMFYUI_COMMIT}" != "" \
    && [[ "${COMFYUI_COMMIT}" =~ ^[0-9a-f]{40}$ ]] \
    && git init /opt/ComfyUI \
    && git -C /opt/ComfyUI remote add origin "${COMFYUI_REPOSITORY}" \
    && git -C /opt/ComfyUI fetch --depth 1 origin "${COMFYUI_COMMIT}" \
    && git -C /opt/ComfyUI checkout --detach "${COMFYUI_COMMIT}" \
    && test "$(git -C /opt/ComfyUI rev-parse HEAD)" = "${COMFYUI_COMMIT}" \
    && rm -rf /opt/ComfyUI/.git

COPY custom-nodes.lock custom-nodes.optional.lock ./
COPY scripts/install-custom-nodes.sh /usr/local/bin/install-custom-nodes.sh

# rembg declares the CPU distribution. Remove both overlapping wheels and then
# reinstall the GPU distribution last so all shared module files come from it.
RUN chmod 0755 /usr/local/bin/install-custom-nodes.sh \
    && /usr/local/bin/install-custom-nodes.sh /build/custom-nodes.lock \
    && if [[ "${INCLUDE_OPTIONAL_NODES,,}" = "true" ]]; then \
         /usr/local/bin/install-custom-nodes.sh /build/custom-nodes.optional.lock; \
       fi \
    && (python -m pip uninstall -y onnxruntime onnxruntime-gpu || true) \
    && python -m pip install --no-cache-dir --force-reinstall --no-deps onnxruntime-gpu==1.23.2 \
    && python - <<'PY'
import importlib.metadata as md
names = {d.metadata['Name'].lower() for d in md.distributions() if d.metadata.get('Name')}
assert 'onnxruntime-gpu' in names, names
assert 'onnxruntime' not in names, names
import onnxruntime as ort
print('onnxruntime', ort.__version__, ort.get_available_providers())
PY

COPY entrypoint.sh /usr/local/bin/entrypoint.sh
COPY scripts/ /usr/local/lib/comfyui-flux/
COPY config/extra_model_paths.yaml.template /opt/comfyui-flux/config/extra_model_paths.yaml.template
COPY config/sitecustomize.py /opt/comfyui-flux/python/sitecustomize.py
COPY manifests/models.example.json /opt/comfyui-flux/examples/models.example.json
COPY workflows/ /opt/comfyui-flux/examples/workflows/

RUN groupadd --gid "${APP_GID}" comfy \
    && useradd --uid "${APP_UID}" --gid "${APP_GID}" --create-home --shell /bin/bash comfy \
    && install -d -o comfy -g comfy -m 0775 /data \
    && rm -rf /opt/ComfyUI/models \
    && ln -s /data/models /opt/ComfyUI/models \
    && chmod 0755 /usr/local/bin/entrypoint.sh /usr/local/lib/comfyui-flux/*.sh \
    && ln -s /usr/local/bin/entrypoint.sh /usr/local/bin/start-comfyui.sh \
    && find /opt/ComfyUI/custom_nodes -type d -name .git -prune -exec rm -rf '{}' + \
    && find /opt/ComfyUI -type d -name __pycache__ -prune -exec rm -rf '{}' + \
    && rm -rf /build

WORKDIR /opt/ComfyUI
EXPOSE 8188
VOLUME ["/data"]

HEALTHCHECK --interval=30s --timeout=10s --start-period=90s --retries=5 \
  CMD ["/usr/local/lib/comfyui-flux/healthcheck.sh"]

ENTRYPOINT ["/usr/bin/tini", "--", "/usr/local/bin/entrypoint.sh"]
