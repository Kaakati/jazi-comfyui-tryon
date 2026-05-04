# Jazi · ComfyUI try-on worker
#
# Extends the official runpod/worker-comfyui base image with:
#   - ComfyUI_CatVTON_Wrapper      (try-on nodes; CatVTON internalizes DensePose + SCHP)
#   - ComfyUI_LayerStyle_Advance   (HumanPartsUltra — auto-mask of clothing region)
#   - CatVTON weights (~6 GB) baked in from Hugging Face for fast cold starts
#
# The base image already provides: ComfyUI, the runpod handler, /workspace volume,
# the /run + /runsync HTTP handler, image upload/download plumbing.

ARG WORKER_COMFYUI_TAG=5.8.5-base
FROM runpod/worker-comfyui:${WORKER_COMFYUI_TAG}

# --- Custom nodes -----------------------------------------------------------
# ComfyUI lives at /comfyui in the worker-comfyui base image.
WORKDIR /comfyui/custom_nodes

RUN git clone --depth=1 https://github.com/chflame163/ComfyUI_CatVTON_Wrapper.git \
 && git clone --depth=1 https://github.com/chflame163/ComfyUI_LayerStyle_Advance.git

# Install custom-node Python deps. LayerStyle's requirements.txt sometimes
# pulls a torch version that conflicts with the base image's torch — `|| true`
# lets the build proceed and rely on the base torch.
RUN pip install --no-cache-dir -r ComfyUI_CatVTON_Wrapper/requirements.txt \
 && pip install --no-cache-dir -r ComfyUI_LayerStyle_Advance/requirements.txt || true

# --- CatVTON weights from Hugging Face -------------------------------------
# Faster transfer + safer than pulling from the upstream Baidu/GDrive that the
# wrapper README points at. `zhengchong/CatVTON` is the official author's repo.
RUN pip install --no-cache-dir "huggingface_hub[cli]" "hf_transfer"
ENV HF_HUB_ENABLE_HF_TRANSFER=1

RUN mkdir -p /comfyui/models/CatVTON \
 && huggingface-cli download zhengchong/CatVTON \
      --local-dir /comfyui/models/CatVTON \
      --exclude "*.md" "*.txt" ".gitattributes"

# Sanity-check that the weights landed where the wrapper expects them.
RUN ls -la /comfyui/models/CatVTON | head -20

# Reset workdir for the runtime; the base image's CMD/ENTRYPOINT handles the rest.
WORKDIR /
