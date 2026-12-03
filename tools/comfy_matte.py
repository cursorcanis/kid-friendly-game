#!/usr/bin/env python3
"""Matte a walk loop's frames with BiRefNet on a ComfyUI host.

    python3 tools/comfy_matte.py _comfyui_generated_assets/_walk_repair/<job> [--host URL] [--only f000]

Writes `<job>/matte/fNNN.png` (RGBA) beside each `fNNN.png`, skipping frames
already matted. `make_sprite.py --walk` uses the matte when that folder exists.

Why not make_sprite's own cutout: it removes "the background darkened evenly"
as floor shadow, and a Wan frame is smooth enough that the barbed slinger's grey
hide -- (98,98,96) on a (154,155,153) ground, i.e. that ground at 64% -- is the
same colour *and* texture as the shadow under its feet. No colour rule can split
them; a learned matte can. The stills keep the colour cutout: at 1024 px the hide
has enough texture to survive it.

Needs the ComfyUI-RMBG node pack (`BiRefNetRMBG`), which the ThinkPad's ComfyUI
(http://127.0.0.1:8189) has. BiRefNet-general is MIT-licensed. (The same pack's
RMBG-2.0 is non-commercial; do not switch to it.)
"""
import argparse
import json
import pathlib
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from comfy_back_view import upload  # noqa: E402

MODEL = "BiRefNet-general"


def workflow(image_name: str) -> dict:
    return {
        "load": {"class_type": "LoadImage", "inputs": {"image": image_name}},
        "matte": {"class_type": "BiRefNetRMBG",
                  "inputs": {"image": ["load", 0], "model": MODEL, "sensitivity": 1.0, "mask_blur": 0,
                             "mask_offset": 0, "invert_output": False, "refine_foreground": False,
                             "background": "Alpha", "background_color": "#222222"}},
        "save": {"class_type": "SaveImage", "inputs": {"images": ["matte", 0], "filename_prefix": "claude_matte"}},
    }


def queue(host: str, frame: pathlib.Path, front: bool = False) -> str:
    # Every job's frames are named fNNN.png, so upload under the job's name too: with a
    # bare fNNN.png, matte runs queued together overwrote each other's inputs and 11 of
    # 24 walk strips came back carrying another figure's frames (2026-11-08).
    name = upload(host, frame, f"matte_{frame.parent.name}_{frame.name}")
    req = urllib.request.Request(f"{host}/prompt", json.dumps({"prompt": workflow(name), "front": front}).encode(),
                                 {"Content-Type": "application/json"})
    return json.load(urllib.request.urlopen(req))["prompt_id"]


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("frames", type=pathlib.Path)
    ap.add_argument("--host", default="http://127.0.0.1:8189")
    ap.add_argument("--front", action="store_true",
                    help="jump the server's queue, e.g. ahead of pending Wan clips (6 s a frame vs 15 min a clip)")
    ap.add_argument("--only", nargs="*", help="frame stems to matte, e.g. f000 f012")
    a = ap.parse_args()

    out_dir = a.frames / "matte"
    out_dir.mkdir(exist_ok=True)
    frames = sorted(p for p in a.frames.glob("f*.png") if not (out_dir / p.name).exists())
    if a.only:
        frames = [p for p in frames if p.stem in a.only]
    # Queue everything up front: the server runs them back to back.
    pending = {queue(a.host, p, a.front): p for p in frames}
    start = time.time()
    while pending:
        time.sleep(1)
        for pid, frame in list(pending.items()):
            try:
                hist = json.load(urllib.request.urlopen(f"{a.host}/history/{pid}", timeout=30))
            except (urllib.error.URLError, TimeoutError) as e:  # a busy server misses a poll now and then
                print(f"  poll failed ({e}); retrying")
                time.sleep(5)
                continue
            if pid not in hist:
                continue
            entry = hist[pid]
            if entry.get("status", {}).get("status_str") == "error":
                raise SystemExit(json.dumps(entry["status"], indent=1)[:3000])
            img = entry["outputs"]["save"]["images"][0]
            q = urllib.parse.urlencode({"filename": img["filename"], "subfolder": img["subfolder"], "type": img["type"]})
            (out_dir / frame.name).write_bytes(urllib.request.urlopen(f"{a.host}/view?{q}").read())
            del pending[pid]
    print(f"{a.frames.name}: {len(frames)} frames matted ({time.time() - start:.0f}s)")


if __name__ == "__main__":
    main()
