# Jazi · ComfyUI try-on worker

Extends [`runpod/worker-comfyui`](https://github.com/runpod-workers/worker-comfyui) with a CatVTON-based virtual try-on workflow. Takes a person photo + a garment photo, returns the person wearing the garment.

## Why this and not the standalone Leffa worker

- ComfyUI is more flexible — same endpoint can run any ComfyUI workflow later (face swap, background swap, IP-Adapter, etc.) by changing the JSON we send.
- Sidesteps the RunPod Hub indexing flow — this worker deploys directly from a Docker image / GitHub source, no Hub required.
- CatVTON preserves printed patterns better than the Leffa workflow we benchmarked.

## What's baked in

| Layer | What | Size |
| --- | --- | --- |
| Base | `runpod/worker-comfyui:5.8.5-base` (ComfyUI + the runpod handler) | ~7 GB |
| Custom node | [`chflame163/ComfyUI_CatVTON_Wrapper`](https://github.com/chflame163/ComfyUI_CatVTON_Wrapper) — try-on nodes, with DensePose + SCHP internalized | small |
| Custom node | [`chflame163/ComfyUI_LayerStyle_Advance`](https://github.com/chflame163/ComfyUI_LayerStyle_Advance) — `HumanPartsUltra` for auto-segmenting clothing | small |
| Weights | [`zhengchong/CatVTON`](https://huggingface.co/zhengchong/CatVTON) | ~6 GB |

## Input contract (the JSON the Jazi app POSTs)

```json
{
  "input": {
    "workflow": { "...": "ComfyUI workflow in API format" },
    "images": [
      { "name": "person.png",  "image": "<base64 png>" },
      { "name": "garment.png", "image": "<base64 png>" }
    ]
  }
}
```

The workflow JSON is a graph with two `LoadImage` nodes referencing those filenames, a `LayerMask: HumanPartsUltra` node to auto-mask the clothing region, a `CatVTONWrapper` node to do the try-on, and a `SaveImage` node. We store the workflow template in the Jazi app at `lib/workflows/catvton-tryon.json` and substitute the filenames at request time.

See `workflows/catvton-tryon-ui.json` here for the editable ComfyUI form (drop into ComfyUI's UI to inspect / tune); the API form lives in the Jazi app.

## Output

```json
{
  "output": {
    "images": [
      { "filename": "ComfyUI_00001_.png", "type": "base64", "data": "iVBORw0..." }
    ]
  }
}
```

The Jazi app's `components/Result.tsx::extractMedia` already handles this shape.

## Deploy options

### Option A — GitHub source (no local Docker, easiest)

1. Push this directory to its own GitHub repo (e.g. `Kaakati/jazi-comfyui-tryon`).
2. RunPod console → **Serverless** → **New Endpoint** → **Custom Source** → connect the repo.
3. Settings:
   - **GPU**: 4090 / A40 / A100 (24 GB+ VRAM — CatVTON is light, but with FP16 we want headroom)
   - **Container Disk**: 25 GB
   - **Active workers**: 0 (scale-to-zero)
   - **Max workers**: 1–3
   - **Idle timeout**: 5 s
   - **Execution timeout**: 300 s
   - **Flashboot**: enabled
4. First build is ~15–25 min (custom nodes are small; weights are ~6 GB).

### Option B — Build locally, push to a registry

```bash
cd runpod-workers/comfyui-tryon
docker build -t YOUR_REGISTRY/jazi-comfyui-tryon:0.1 .
docker push YOUR_REGISTRY/jazi-comfyui-tryon:0.1
```

Then RunPod → **New Endpoint** → **Container Image** → paste the image tag.

## After deployment

Copy the endpoint ID into Jazi's `.env.local`:

```
RUNPOD_TRYON_ENDPOINT_ID=<your-endpoint-id>
```

…and restart the Next dev server. The wizard's image path will start sending CatVTON try-on requests.

## Pinning the base image

`Dockerfile` defaults to `WORKER_COMFYUI_TAG=5.8.5-base`. Once you've verified a build works, bump to whatever the latest stable `*-base` tag is on Docker Hub: <https://hub.docker.com/r/runpod/worker-comfyui/tags?name=base>.

## Troubleshooting

- **`No module named 'detectron2'` (CatVTON)** — the wrapper's requirements should pull this in. If pip can't compile detectron2 on the build, pre-install with `pip install --no-cache-dir 'git+https://github.com/facebookresearch/detectron2.git'` in the Dockerfile before installing the wrapper requirements.
- **`HumanPartsUltra` model not found** — `ComfyUI_LayerStyle_Advance` lazy-downloads its parsing model on first use. The first cold-start request will be slow; subsequent ones reuse the cached download. To pre-bake, run a dry inference in the Dockerfile after weights install.
- **OOM at inference** — set `mixed_precision: "fp16"` in the workflow's `CatVTONWrapper` node. Drop `steps` from 50 to 25 if needed.
- **Garment placement looks wrong** — the wrapper's `mask_grow` parameter (default 50, range 0–100) controls how far the auto-segmentation expands. Try smaller for fitted garments, larger for loose dresses.
