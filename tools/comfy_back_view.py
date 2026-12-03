#!/usr/bin/env python3
"""Make a back (north-east) view of a figure from its chosen front view.

FLUX.2 [klein] 4B (Apache 2.0) image edit, with the front view as a
ReferenceLatent, so the character is redrawn from the picture rather than from
a prompt -- a changed prompt alone redraws a different character.

Talks to a ComfyUI server over HTTP; stdlib only. For alea-nvidia, open a
tunnel first:   ssh -N -L 8000:127.0.0.1:8000 alfredo@100.114.92.57

    python3 tools/comfy_back_view.py _comfyui_generated_assets/warden_se_seed1004.png warden --seed 1004

writes _comfyui_generated_assets/warden_ne_seed1004.png (or ..._v<N> with --tag).
"""
import argparse
import json
import pathlib
import time
import urllib.parse
import urllib.request
import uuid

PROMPT = (
    "Turn this exact character around so we see it from behind: the same "
    "figure seen from the back, walking away from the camera toward the "
    "top-right of the image (facing north-east), its face hidden. Keep the "
    "same isometric camera about 30 degrees above the ground, the same "
    "outfit, colours, proportions, size and hand-painted art style, and the "
    "same plain flat mid-grey background. Whole body visible including the "
    "feet. Game sprite asset."
)


def workflow(image_name: str, prompt: str, seed: int, size: int, steps: int,
             unet: str = "flux-2-klein-4b-fp8.safetensors") -> dict:
    return {
        "unet": {"class_type": "UNETLoader",
                 "inputs": {"unet_name": unet, "weight_dtype": "default"}},
        "clip": {"class_type": "CLIPLoader",
                 "inputs": {"clip_name": "qwen_3_4b.safetensors", "type": "flux2", "device": "default"}},
        "vae": {"class_type": "VAELoader", "inputs": {"vae_name": "flux2-vae.safetensors"}},
        "img": {"class_type": "LoadImage", "inputs": {"image": image_name}},
        "scaled": {"class_type": "ImageScaleToTotalPixels",
                   "inputs": {"image": ["img", 0], "upscale_method": "lanczos",
                              "megapixels": size * size / 1e6, "resolution_steps": 16}},
        "ref": {"class_type": "VAEEncode", "inputs": {"pixels": ["scaled", 0], "vae": ["vae", 0]}},
        "pos": {"class_type": "CLIPTextEncode", "inputs": {"text": prompt, "clip": ["clip", 0]}},
        "neg": {"class_type": "CLIPTextEncode", "inputs": {"text": "", "clip": ["clip", 0]}},
        "pos_ref": {"class_type": "ReferenceLatent",
                    "inputs": {"conditioning": ["pos", 0], "latent": ["ref", 0]}},
        "neg_ref": {"class_type": "ReferenceLatent",
                    "inputs": {"conditioning": ["neg", 0], "latent": ["ref", 0]}},
        "guider": {"class_type": "CFGGuider",
                   "inputs": {"model": ["unet", 0], "positive": ["pos_ref", 0],
                              "negative": ["neg_ref", 0], "cfg": 1.0}},
        "noise": {"class_type": "RandomNoise", "inputs": {"noise_seed": seed}},
        "sampler": {"class_type": "KSamplerSelect", "inputs": {"sampler_name": "euler"}},
        "sigmas": {"class_type": "Flux2Scheduler",
                   "inputs": {"steps": steps, "width": size, "height": size}},
        "latent": {"class_type": "EmptyFlux2LatentImage",
                   "inputs": {"width": size, "height": size, "batch_size": 1}},
        "sample": {"class_type": "SamplerCustomAdvanced",
                   "inputs": {"noise": ["noise", 0], "guider": ["guider", 0], "sampler": ["sampler", 0],
                              "sigmas": ["sigmas", 0], "latent_image": ["latent", 0]}},
        "decode": {"class_type": "VAEDecode", "inputs": {"samples": ["sample", 0], "vae": ["vae", 0]}},
        "save": {"class_type": "SaveImage", "inputs": {"images": ["decode", 0], "filename_prefix": "claude_back"}},
    }


def upload(host: str, path: pathlib.Path, name: str | None = None) -> str:
    """Upload `path` into the server's shared input folder as `name` (default: its own
    file name). It overwrites, and LoadImage reads the file when the prompt *runs*, so
    two queued jobs uploading the same name get each other's image -- give anything
    without a globally unique file name (walk frames are all fNNN.png) its own `name`."""
    boundary = uuid.uuid4().hex
    body = (f"--{boundary}\r\nContent-Disposition: form-data; name=\"image\"; filename=\"{name or path.name}\"\r\n"
            "Content-Type: image/png\r\n\r\n").encode() + path.read_bytes() + \
        f"\r\n--{boundary}\r\nContent-Disposition: form-data; name=\"overwrite\"\r\n\r\ntrue\r\n--{boundary}--\r\n".encode()
    req = urllib.request.Request(f"{host}/upload/image", body,
                                 {"Content-Type": f"multipart/form-data; boundary={boundary}"})
    return json.load(urllib.request.urlopen(req))["name"]


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("source", type=pathlib.Path)
    ap.add_argument("id")
    ap.add_argument("--seed", type=int, required=True, help="the figure's locked seed")
    ap.add_argument("--host", default="http://127.0.0.1:8000")
    ap.add_argument("--size", type=int, default=1024)
    ap.add_argument("--steps", type=int, default=4)
    ap.add_argument("--prompt", default=PROMPT)
    ap.add_argument("--noise", type=int, default=None,
                    help="noise seed for a re-roll; defaults to --seed. The file keeps --seed.")
    ap.add_argument("--tag", default="", help="suffix for trial variants")
    # Apple silicon cannot run the 8-bit file; the pavlina iMac has a 16-bit copy
    # (2026-12-03): --unet flux-2-klein-4b-bf16.safetensors
    ap.add_argument("--unet", default="flux-2-klein-4b-fp8.safetensors")
    ap.add_argument("--out", type=pathlib.Path, default=None,
                    help="write here instead of <id>_ne_seed<N><tag>.png (e.g. for a repair edit of a front view)")
    a = ap.parse_args()

    name = upload(a.host, a.source)
    req = urllib.request.Request(f"{a.host}/prompt",
                                 json.dumps({"prompt": workflow(name, a.prompt, a.seed if a.noise is None else a.noise, a.size, a.steps, a.unet)}).encode(),
                                 {"Content-Type": "application/json"})
    pid = json.load(urllib.request.urlopen(req))["prompt_id"]
    start = time.time()
    while True:
        hist = json.load(urllib.request.urlopen(f"{a.host}/history/{pid}"))
        if pid in hist:
            entry = hist[pid]
            if entry.get("status", {}).get("status_str") == "error":
                raise SystemExit(json.dumps(entry["status"], indent=1)[:3000])
            imgs = entry["outputs"]["save"]["images"]
            break
        time.sleep(2)
    img = imgs[0]
    q = urllib.parse.urlencode({"filename": img["filename"], "subfolder": img["subfolder"], "type": img["type"]})
    out = a.out or a.source.parent / f"{a.id}_ne_seed{a.seed}{a.tag}.png"
    out.write_bytes(urllib.request.urlopen(f"{a.host}/view?{q}").read())
    print(f"{out}  ({time.time() - start:.0f}s)")


if __name__ == "__main__":
    main()
