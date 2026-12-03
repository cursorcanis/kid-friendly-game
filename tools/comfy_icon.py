#!/usr/bin/env python3
"""Candidate icons for the game's desktop shortcut (2026-11-22). Flux.1 Schnell,
four seeds; the owner picks one, then it is cut to .ico sizes.

    python3 tools/comfy_icon.py _comfyui_generated_assets/_icon [--host URL] [--fetch]

Shares comfy_ground.py's workflow and collector. Stdlib only.
"""
import argparse
import json
import pathlib
import sys

sys.path.insert(0, str(pathlib.Path(__file__).parent))
import comfy_ground as cg  # noqa: E402

PROMPT = ("A dark fantasy video game icon emblem: an old iron sword standing point-down in front of a carved "
          "stone archway, a warm orange ember glow inside the arch, hand-painted, muted iron grey, umber and "
          "gold with ember orange, on a plain near-black background. Centred, bold simple silhouette that "
          "stays readable when shrunk to a small desktop icon, strong contrast, no text, no letters, no border.")
SEEDS = (5101, 5102, 5103, 5104)


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("out", type=pathlib.Path)
    ap.add_argument("--host", default="http://127.0.0.1:8001")
    ap.add_argument("--fetch", action="store_true")
    a = ap.parse_args()
    a.out.mkdir(parents=True, exist_ok=True)
    manifest = a.out / "manifest.json"
    if a.fetch:
        cg.collect(a.out, json.loads(manifest.read_text()), wait=False)
        return
    jobs = []
    for seed in SEEDS:
        pid = cg.post(a.host, {"prompt": cg.workflow(PROMPT, seed, 1024, f"icon/icon_seed{seed}")})["prompt_id"]
        jobs.append({"terrain": "icon", "seed": seed, "prompt": PROMPT, "prompt_id": pid, "host": a.host})
        print("queued icon", seed, flush=True)
    manifest.write_text(json.dumps(jobs, indent=1))
    cg.collect(a.out, jobs, wait=True)


if __name__ == "__main__":
    main()
