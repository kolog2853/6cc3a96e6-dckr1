# Third-party notices

This repository builds an image from independently licensed components. It does
not redistribute model weights. Review every upstream license and model license
before publishing or using an image commercially.

| Component | Source | Notes |
|---|---|---|
| NVIDIA CUDA/cuDNN container | https://hub.docker.com/r/nvidia/cuda | NVIDIA container and CUDA EULAs apply. |
| PyTorch/TorchVision/TorchAudio | https://pytorch.org/ | BSD-style and component licences apply. |
| ComfyUI | https://github.com/Comfy-Org/ComfyUI | GPL-3.0 at the pinned source revision. |
| ComfyUI-ReActor | https://github.com/Gourieff/ComfyUI-ReActor | Official SFW repository; safety features are not changed or disabled. |
| InsightFace | https://github.com/deepinsight/insightface | Library code and pretrained model licences differ. |
| ONNX Runtime | https://github.com/microsoft/onnxruntime | MIT licence. |
| Impact Pack | https://github.com/ltdrdata/ComfyUI-Impact-Pack | Review its licence and bundled dependency notices. |
| ControlNet Auxiliary Preprocessors | https://github.com/Fannovel16/comfyui_controlnet_aux | Apache-2.0 at time of review. |
| rgthree-comfy | https://github.com/rgthree/rgthree-comfy | Review the pinned revision's licence. |
| KJNodes | https://github.com/kijai/ComfyUI-KJNodes | Review the pinned revision's licence. |
| ComfyUI Essentials | https://github.com/cubiq/ComfyUI_essentials | GPL-3.0 at time of review. |
| SAM 2 | https://github.com/facebookresearch/sam2 | Apache-2.0 at time of review; model licences may differ. |

## InsightFace and face models

InsightFace library code permits uses that may not be permitted by its pretrained
models. Upstream states that pretrained models it provides are limited to
non-commercial research unless a separate licence is obtained. The image never
downloads or embeds InsightFace or ReActor models. Commercial users must source
appropriately licensed weights and assess privacy, biometric-data, publicity,
consent, and local-law requirements themselves.

## FLUX and other model weights

FLUX, CLIP, VAE, LoRA, ControlNet, IPAdapter, PuLID and other weights are not part
of this image. Their licences are separate from the software licences. A manifest
entry is not permission to download or use a model.
