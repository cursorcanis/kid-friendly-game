#!/usr/bin/env python3
"""Queue repair-edit + clip jobs that need nothing but the ComfyUI host.

A Wan clip from a *repaired* still normally takes two trips: the Klein edit,
then an upload of its result for comfy_walk.py. That needs this machine awake
in between. Here each job is one graph -- the Klein edit feeds Wan's first and
last frame directly -- so a whole night's batch can be queued at once and the
laptop shut. The same edit seed gives the same still in every job that uses it,
and jobs for one still are queued together so ComfyUI's cache reuses the edit.

    python3 tools/comfy_chain.py _comfyui_generated_assets/_mireling_clean
    python3 tools/comfy_chain.py <out> --host http://127.0.0.1:8189 --views ne   # the ThinkPad

Fetch with `comfy_walk.py fetch <out>`; the stills land on the host under
output/repair/. Written for the mireling (2026-11-10), whose plinth, grass and
cast shadow made every cutout ragged; edit FIG and EDIT for another figure.
"""
import argparse
import json
import pathlib
import sys
import time

sys.path.insert(0, str(pathlib.Path(__file__).parent))
import comfy_back_view as kb  # noqa: E402
import comfy_walk as cw  # noqa: E402

FIG = "mireling"
EDIT = ("Remove the dark stone slab, the mud, the grass stalks and the cast shadow from under this creature, "
        "so that it stands alone on the plain flat light-grey background with nothing beneath it or around it. "
        "Keep the creature itself exactly the same: the same pose, the same size and position in the image, the "
        "same colours, the same glowing green eyes and the same hand-painted art style. Whole body visible "
        "including the feet. Game sprite asset.")
CLEAN = " The creature casts no shadow and stands on nothing: no ground slab, no grass, no dark patch under it."
EDIT_NOISES = (5001, 6001, 7001, 8001)
# (tag, action, length, noise offset, strong)
CLIPS = (("attack", "attack", 33, 0, False), ("walk", "walk", 49, 0, True), ("attack", "attack", 33, 1000, False))


def edit_graph(image: str, noise: int, prefix: str) -> dict:
    g = {"k_" + k: v for k, v in kb.workflow(image, EDIT, noise, 1024, 4).items()}
    for node in g.values():
        for key, val in node["inputs"].items():
            if isinstance(val, list) and len(val) == 2 and isinstance(val[0], str):
                node["inputs"][key] = ["k_" + val[0], val[1]]
    g["k_save"]["inputs"]["filename_prefix"] = prefix
    return g


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("out", type=pathlib.Path)
    ap.add_argument("--host", default="http://127.0.0.1:8000")
    ap.add_argument("--views", nargs="+", default=["se", "ne"])
    ap.add_argument("--edit-noises", nargs="+", type=int, default=list(EDIT_NOISES))
    args = ap.parse_args()
    out, HOST = args.out, args.host
    out.mkdir(parents=True, exist_ok=True)
    seed = cw.SEEDS[FIG]
    jobs = []
    for view in args.views:
        image = kb.upload(HOST, cw.ASSETS / f"{FIG}_{view}_seed{seed}.png")
        for en in args.edit_noises:
            still = f"repair/{FIG}_{view}_seed{seed}_fix_n{en}"
            for tag, action, length, offset, strong in CLIPS:
                noise = seed + offset
                job = f"{FIG}_{view}_s{seed}_n{noise}_fix{en}_{tag}"
                prompt = cw.prompt_for(FIG, view, strong, action) + CLEAN
                g = edit_graph(image, en, still)
                wan = cw.workflow(image, prompt, noise, 400, length, f"walk/{job}/f")
                del wan["img"]
                wan["i2v"]["inputs"]["start_image"] = ["k_decode", 0]
                wan["i2v"]["inputs"]["end_image"] = ["k_decode", 0]
                g.update(wan)
                pid = cw.post(HOST, "/prompt", {"prompt": g})["prompt_id"]
                jobs.append({"job": job, "fig": FIG, "view": view, "source": still, "edit_noise": en, "noise": noise,
                             "action": action, "prompt": prompt, "size": 400, "length": length, "prompt_id": pid,
                             "host": HOST, "queued_at": time.strftime("%Y-%m-%d %H:%M:%S")})
                print("queued", job)
    manifest = out / "manifest.json"
    old = json.loads(manifest.read_text()) if manifest.exists() else []
    manifest.write_text(json.dumps(old + jobs, indent=1))
    print(len(jobs), "jobs queued; manifest", manifest)


if __name__ == "__main__":
    main()
