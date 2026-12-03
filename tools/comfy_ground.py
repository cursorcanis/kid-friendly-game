#!/usr/bin/env python3
"""Ground textures for the surface biomes (forest, desert, ...): Flux.1 Schnell,
seen straight down, so they can be made seamless and projected onto the
isometric diamond grid afterwards (tools/ground_tiles.py).

The owner wants the game to leave the dungeon: forests, deserts, castles and
mountains (2026-11-10/11). Every floor so far is flat colour drawn by TileAtlas.
These are the painted grounds those floors will use.

    python3 tools/comfy_ground.py _comfyui_generated_assets/_ground [--host URL] [--only forest_grass ...]

Queues every terrain x seed, waits, and downloads <out>/<terrain>_seed<N>.png.
Flux.1 Schnell is Apache 2.0, so the output can ship. Stdlib only.
"""
import argparse
import json
import pathlib
import time
import urllib.parse
import urllib.request

# Shared by every terrain. Straight down and evenly lit, because the texture is
# re-projected to the isometric 2:1 diamond: any perspective or cast light baked
# in here would be skewed by that projection and fight the game's own lighting.
STYLE = ("Seamless tileable ground texture seen from directly above, a flat top-down orthographic view "
         "with no perspective and no horizon, filling the whole image edge to edge. Realistic hand-painted "
         "terrain texture with natural, muted, slightly desaturated earth colours, low contrast and an even "
         "overall tone with no bright patches, soft even overcast light and no cast shadows. Everything is very small and finely detailed, as seen from high above, a dense "
         "even surface with no single large object, no text, no border, no frame.")

# First pass (2026-11-11): "dark fantasy ... late-1990s" painted big cartoon
# leaves and blue stones. These ask for the surface itself, small and natural.
# Second pass: calmer, but bright moss patches drowned the figures standing on
# it, so the style line now asks for low contrast and an even tone.
TERRAINS = {
    "forest_grass": "Mostly short dense dark green grass and patches of olive moss on a forest floor, with "
                    "only a few small scattered brown fallen leaves, tiny grey pebbles and thin twigs.",
    "forest_path": "A packed brown earth forest trail, fine dirt with thin exposed roots, small grey stones "
                   "pressed into it and a scattering of dry pine needles.",
    "desert_sand": "Fine pale ochre and beige desert sand formed into soft, shallow, evenly spaced wind "
                   "ripples, with a few tiny scattered darker pebbles.",
    # The owner wants the town paved "cobblestones throughout" (2026-11-12).
    "town_cobblestone": "An old worn cobblestone town street paved with many small rounded grey and "
                        "brown cobbles of slightly different sizes, set tightly in dark earthy mortar, "
                        "a little dirt and moss in the joints.",
    "desert_hardpan": "Cracked dry desert hardpan: sun-baked tan and pale rust clay split into small "
                      "irregular plates by thin dark cracks, with a light dusting of sand and grit.",
    # The dungeon floors (2026-11-21): rooms and caverns were the last floors
    # still drawn as flat colour.
    "dungeon_flagstone": "An old worn dungeon floor of large irregular dark grey and brown flagstones fitted "
                         "together, cracked and chipped, with grime, dust and a little dark moss in the joints.",
    "cavern_floor": "A rough natural cave floor of dark grey-brown rock and packed earth, uneven and pitted, "
                    "with loose gravel, small flat stones and a few damp darker patches.",
    # Stone walls (2026-11-21): a face seen straight on, and the top of the wall
    # seen from above. They wrap the raised wall blocks (tools/wall_tiles.py).
    "dungeon_wall_face": "WALL| A dungeon wall of many small rough-cut dark grey and brown stone blocks laid in "
                         "even horizontal courses, about sixteen courses from top to bottom, with deep dark "
                         "mortar joints, chips and grime.",
    "dungeon_wall_top": "The flat top of a thick old stone wall seen from above: rough dark grey capstones "
                        "and rubble packed together, cracked, with dust and a little dark moss.",
    "cavern_wall_face": "WALL| A natural cave wall of rough layered dark grey-brown rock strata in thin "
                        "horizontal bands, cracked and jagged, with damp darker streaks.",
    "cavern_wall_top": "The rough top of a mass of dark cave rock seen from above: broken, uneven grey-brown "
                       "stone with crevices, gravel and damp dark patches.",
    # Castle and mountain candidates (2026-11-22).
    "castle_courtyard": "A worn castle courtyard paved with large square grey stone slabs, cracked and uneven, "
                        "with grass and moss growing in the joints.",
    "mountain_scree": "A rocky mountain slope of loose grey scree, gravel and small broken stones, with thin "
                      "patches of dry grass and a little snow.",
    "castle_wall_face": "WALL| A massive castle wall of large rectangular pale grey ashlar blocks in even "
                        "courses, weathered, with dark joints and streaks of grime.",
}
SEEDS = (2001, 2002, 2003, 2004)

# A wall face is seen straight on, not from above: the same texture rules
# otherwise (flat, even light, edge to edge, fine detail).
WALL_STYLE = ("Seamless tileable texture seen straight on, a flat front-on orthographic view of a vertical "
              "surface with no perspective, filling the whole image edge to edge. Realistic hand-painted "
              "texture with natural, muted, slightly desaturated colours, low contrast and an even overall "
              "tone, soft even light and no cast shadows. No single large object, no text, no border, no frame.")


def workflow(prompt: str, seed: int, size: int, prefix: str) -> dict:
    def node(cls: str, **inputs: object) -> dict:
        return {"class_type": cls, "inputs": inputs}
    return {
        "unet": node("UNETLoader", unet_name="flux1-schnell.safetensors", weight_dtype="fp8_e4m3fn"),
        "clip": node("DualCLIPLoader", clip_name1="clip_l.safetensors", clip_name2="t5xxl_fp16.safetensors",
                     type="flux", device="default"),
        "vae": node("VAELoader", vae_name="ae.safetensors"),
        "pos": node("CLIPTextEncode", text=prompt, clip=["clip", 0]),
        "neg": node("CLIPTextEncode", text="", clip=["clip", 0]),
        "latent": node("EmptySD3LatentImage", width=size, height=size, batch_size=1),
        "sample": node("KSampler", model=["unet", 0], seed=seed, steps=4, cfg=1.0, sampler_name="euler",
                       scheduler="simple", positive=["pos", 0], negative=["neg", 0],
                       latent_image=["latent", 0], denoise=1.0),
        "decode": node("VAEDecode", samples=["sample", 0], vae=["vae", 0]),
        "save": node("SaveImage", images=["decode", 0], filename_prefix=prefix),
    }


def post(host: str, body: dict) -> dict:
    req = urllib.request.Request(f"{host}/prompt", json.dumps(body).encode(), {"Content-Type": "application/json"})
    return json.load(urllib.request.urlopen(req))


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("out", type=pathlib.Path)
    ap.add_argument("--host", default="http://127.0.0.1:8189")
    ap.add_argument("--size", type=int, default=1024)
    ap.add_argument("--only", nargs="+", default=None)
    ap.add_argument("--seeds", nargs="+", type=int, default=list(SEEDS))
    ap.add_argument("--fetch", action="store_true", help="queue nothing; collect what the manifest lists")
    a = ap.parse_args()
    a.out.mkdir(parents=True, exist_ok=True)
    manifest = a.out / "manifest.json"
    if a.fetch:
        collect(a.out, [j for j in json.loads(manifest.read_text()) if j["host"] == a.host], wait=False)
        return
    jobs = []
    for name in a.only or TERRAINS:
        for seed in a.seeds:
            text = TERRAINS[name]
            prompt = f"{text[5:].strip()} {WALL_STYLE}" if text.startswith("WALL|") else f"{text} {STYLE}"
            pid = post(a.host, {"prompt": workflow(prompt, seed, a.size, f"ground/{name}_seed{seed}")})["prompt_id"]
            jobs.append({"terrain": name, "seed": seed, "prompt": prompt, "prompt_id": pid, "host": a.host})
            print("queued", name, seed, flush=True)
    old = json.loads(manifest.read_text()) if manifest.exists() else []
    manifest.write_text(json.dumps(old + jobs, indent=1))
    collect(a.out, jobs, wait=True)


def collect(out: pathlib.Path, jobs: list, wait: bool) -> None:
    start = time.time()
    for j in jobs:
        dest = out / f"{j['terrain']}_seed{j['seed']}.png"
        if dest.exists():
            continue
        while True:
            hist = json.load(urllib.request.urlopen(f"{j['host']}/history/{j['prompt_id']}")).get(j["prompt_id"])
            if hist or not wait:
                break
            time.sleep(3)
        if not hist:
            print("pending", dest.name)
            continue
        if hist.get("status", {}).get("status_str") == "error":
            print("FAILED", j["terrain"], j["seed"], json.dumps(hist["status"].get("messages", ""))[:400])
            continue
        img = hist["outputs"]["save"]["images"][0]
        q = urllib.parse.urlencode({"filename": img["filename"], "subfolder": img["subfolder"], "type": img["type"]})
        dest.write_bytes(urllib.request.urlopen(f"{j['host']}/view?{q}").read())
        print(f"done   {dest.name}  ({time.time() - start:.0f}s)", flush=True)


if __name__ == "__main__":
    main()
