#!/usr/bin/env python3
"""Soundtrack pieces from ACE-Step 1.5 on a ComfyUI host (alea-nvidia has it).

The owner asked for a real soundtrack for the entry level, the town (2026-11-12):
the game's music so far is synthesized chord pads (tools/gen_sound_bank.py).
ACE-Step 1.5's model card gives the licence as MIT and allows commercial use of
what it generates, so the output can ship.

    python3 tools/comfy_music.py _comfyui_generated_assets/_music --host http://127.0.0.1:8001 [--only town]

Queues every piece x seed, waits, and downloads <out>/<piece>_seed<N>.mp3.
Instrumental only. Every piece keeps its weight in the mid range: laptop
speakers reproduce almost nothing under ~150 Hz (CLAUDE.md, "Audio"), so a bed
built on low drones plays as hiss on the machine the game is tested on.
Stdlib only.
"""
import argparse
import json
import pathlib
import time
import urllib.error
import urllib.parse
import urllib.request

# Shared by every piece.
STYLE = ("instrumental, dark fantasy role-playing game soundtrack, cinematic, atmospheric, "
         "melodic, hand-played acoustic instruments, warm mid-range, no vocals, no drums kit, "
         "seamless loop, steady and calm")

PIECES = {
    # The entry level: the safe town before the first descent. Melancholy but
    # warm -- a place to breathe -- with the dread of the dungeon underneath.
    "town": {
        "tags": "slow medieval town theme, melancholic and warm, solo lute and fingerpicked acoustic "
                "guitar carrying a simple folk melody, sustained cello and viola underneath, soft harp, "
                "distant wordless choir pad, a little wind",
        "bpm": 72, "key": "D minor", "time": "3", "seconds": 120.0,
    },
    # Owner's pick for the town: XL turbo seed 3001 (2026-11-12). The dungeon
    # beds below follow the same instrumentation, darker, so the descent sounds
    # like the same world.
    # Room-and-corridor floors: stone halls and crypts.
    "rooms": {
        "tags": "slow dark dungeon exploration theme, ominous and tense but restrained, low bowed cello "
                "and viola drones with a sparse plucked lute motif, distant deep frame drum heartbeat, "
                "eerie wordless choir swells, cold reverberant stone hall",
        "bpm": 60, "key": "A minor", "time": "4", "seconds": 120.0,
    },
    # Caverns: open natural caves, wet and echoing.
    "cavern": {
        "tags": "slow dark cave ambience theme, mysterious and lonely, dripping water percussion, soft "
                "harp and glassy bowed strings, a low hummed choir, hollow wooden flute phrases, wide "
                "cavernous reverb",
        "bpm": 56, "key": "E minor", "time": "4", "seconds": 120.0,
    },
    # Outdoor bands (2026-11-14), same instrumentation as the owner's town pick
    # so the world stays one world, but daylit and travelling rather than tense.
    # Forest floors: an old wood, watchful, with birdsong far off.
    "forest": {
        "tags": "slow mysterious forest exploration theme, ancient woodland, melancholic and watchful, "
                "fingerpicked acoustic guitar and soft wooden flute melody, sustained viola and cello, gentle "
                "harp arpeggios, a distant wordless choir, faint birdsong and rustling leaves",
        "bpm": 66, "key": "G minor", "time": "3", "seconds": 120.0,
    },
    # Desert floors: heat and distance, a little exotic, never shrill.
    "desert": {
        "tags": "slow desert travelling theme, vast and sun-scorched, hypnotic and lonely, plucked oud and "
                "lute melody in a phrygian mode, low frame drum pulse, bowed strings drone in the mid range, "
                "breathy reed flute, distant wordless voice, warm wind",
        "bpm": 70, "key": "D minor", "time": "4", "seconds": 120.0,
    },
    # Castle and mountain bands (2026-11-23); until now they borrowed the
    # dungeon's and the town's music.
    # Castle floors: a fallen stronghold, stately and mournful.
    "castle": {
        "tags": "slow solemn castle hall theme, a fallen stronghold, stately and mournful, a low brass "
                "chorale and bowed strings, a slow ceremonial frame drum, a lone plucked lute and harp "
                "answering, distant wordless choir, echoing stone halls",
        "bpm": 64, "key": "C minor", "time": "4", "seconds": 120.0,
    },
    # Mountain floors: cold, high and wide open, wind and distance.
    "mountain": {
        "tags": "slow epic mountain pass theme, cold and vast, windswept and lonely, a long wooden flute "
                "melody over sustained strings, soft low horn swells, gentle harp, a distant wordless "
                "choir, whistling wind",
        "bpm": 68, "key": "E minor", "time": "3", "seconds": 120.0,
    },
}
# The Squire's Adventure (kid-safe copy, 2026-12-04): cheerful, playful themes
# for each kind of floor, in place of the original's dark score. Bright major
# keys, gentle tempos, storybook instruments; no menace.
KID_PIECES = {
    "town": "cheerful playful village theme for a children's adventure game, bright and bouncy, "
            "ukulele and glockenspiel melody, pizzicato strings, light hand claps, whistling, happy and sunny",
    "rooms": "playful curious dungeon exploring theme for a children's game, tiptoeing and cheeky, "
             "pizzicato strings, bassoon and xylophone, light woodblock, mischievous but friendly, not scary",
    "cavern": "gentle wondrous cave theme for a children's game, sparkling and magical, music box and "
              "celesta melody, soft marimba, glittering harp, calm and curious, not scary",
    "forest": "happy forest adventure theme for a children's game, sunny woodland, flute and recorder "
              "melody, acoustic guitar, birdsong, light tambourine, carefree and bouncy",
    "desert": "jolly desert caravan theme for a children's game, sunny and playful, plucked oud and "
              "mandolin melody, hand drums, finger cymbals, bouncy and cheerful",
    "castle": "brave little knight castle theme for a children's game, heroic and playful, toy trumpet "
              "fanfare, snare drum march, pizzicato strings, glockenspiel, proud and cheerful",
    "mountain": "uplifting mountain climb theme for a children's game, bright and hopeful, pan flute and "
                "accordion melody, acoustic guitar, light percussion, airy and happy",
}
KID_META = {"town": (108, "C major", "4"), "rooms": (96, "F major", "4"), "cavern": (84, "G major", "3"),
            "forest": (112, "D major", "4"), "desert": (104, "A major", "4"), "castle": (112, "C major", "4"),
            "mountain": (100, "E major", "3")}
for _bed, _tags in KID_PIECES.items():
    _bpm, _key, _time = KID_META[_bed]
    PIECES["kid_" + _bed] = {"tags": _tags, "bpm": _bpm, "key": _key, "time": _time, "seconds": 120.0}

SEEDS = (3001, 3002, 3003, 3004)


def workflow(p: dict, seed: int, prefix: str, model: str = "acestep_v1.5_turbo.safetensors") -> dict:
    def node(cls: str, **inputs: object) -> dict:
        return {"class_type": cls, "inputs": inputs}
    tags = f"{p['tags']}, {STYLE}"
    return {
        "unet": node("UNETLoader", unet_name=model, weight_dtype="default"),
        "shift": node("ModelSamplingAuraFlow", model=["unet", 0], shift=3.0),
        "clip": node("DualCLIPLoader", clip_name1="qwen_0.6b_ace15.safetensors",
                     clip_name2="qwen_4b_ace15.safetensors", type="ace", device="default"),
        "vae": node("VAELoader", vae_name="ace_1.5_vae.safetensors"),
        "pos": node("TextEncodeAceStepAudio1.5", clip=["clip", 0], tags=tags, lyrics="[Instrumental]",
                    seed=seed, bpm=p["bpm"], duration=p["seconds"], timesignature=p["time"],
                    language="en", keyscale=p["key"], generate_audio_codes=True, cfg_scale=2.0,
                    temperature=0.85, top_p=0.9, top_k=0, min_p=0.0),
        "neg": node("ConditioningZeroOut", conditioning=["pos", 0]),
        "latent": node("EmptyAceStep1.5LatentAudio", seconds=p["seconds"], batch_size=1),
        "sample": node("KSampler", model=["shift", 0], seed=seed, steps=8, cfg=1.0, sampler_name="euler",
                       scheduler="simple", positive=["pos", 0], negative=["neg", 0],
                       latent_image=["latent", 0], denoise=1.0),
        "decode": node("VAEDecodeAudio", samples=["sample", 0], vae=["vae", 0]),
        "save": node("SaveAudioMP3", audio=["decode", 0], filename_prefix=prefix, quality="V0"),
    }


def post(host: str, body: dict) -> dict:
    req = urllib.request.Request(f"{host}/prompt", json.dumps(body).encode(), {"Content-Type": "application/json"})
    try:
        return json.load(urllib.request.urlopen(req))
    except urllib.error.HTTPError as e:
        raise SystemExit(f"/prompt: {e.code} {e.read().decode()[:2000]}")


def collect(out: pathlib.Path, jobs: list, wait: bool) -> None:
    start = time.time()
    for j in jobs:
        dest = out / f"{j['piece']}_seed{j['seed']}.mp3"
        if dest.exists():
            continue
        while True:
            hist = json.load(urllib.request.urlopen(f"{j['host']}/history/{j['prompt_id']}")).get(j["prompt_id"])
            if hist or not wait:
                break
            time.sleep(5)
        if not hist:
            print("pending", dest.name)
            continue
        if hist.get("status", {}).get("status_str") == "error":
            print("FAILED", dest.name, json.dumps(hist["status"].get("messages", ""))[:600])
            continue
        outputs = hist["outputs"]["save"]
        item = (outputs.get("audio") or outputs.get("images"))[0]
        q = urllib.parse.urlencode({"filename": item["filename"], "subfolder": item["subfolder"], "type": item["type"]})
        dest.write_bytes(urllib.request.urlopen(f"{j['host']}/view?{q}").read())
        print(f"done   {dest.name}  ({time.time() - start:.0f}s)", flush=True)


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("out", type=pathlib.Path)
    ap.add_argument("--host", default="http://127.0.0.1:8001")
    ap.add_argument("--only", nargs="+", default=None)
    ap.add_argument("--seeds", nargs="+", type=int, default=list(SEEDS))
    ap.add_argument("--fetch", action="store_true", help="queue nothing; collect what the manifest lists")
    ap.add_argument("--model", default="acestep_v1.5_turbo.safetensors",
                    help="alea has the turbo; the ThinkPad has acestep_v1.5_xl_turbo_bf16.safetensors")
    ap.add_argument("--tag", default="", help="suffix for the file names, e.g. _xl")
    a = ap.parse_args()
    a.out.mkdir(parents=True, exist_ok=True)
    manifest = a.out / "manifest.json"
    if a.fetch:
        collect(a.out, [j for j in json.loads(manifest.read_text()) if j["host"] == a.host], wait=False)
        return
    jobs = []
    for name in a.only or PIECES:
        for seed in a.seeds:
            pid = post(a.host, {"prompt": workflow(PIECES[name], seed, f"music/{name}_seed{seed}{a.tag}", a.model)})["prompt_id"]
            jobs.append({"piece": name + a.tag, "seed": seed, "spec": PIECES[name], "model": a.model,
                         "prompt_id": pid, "host": a.host})
            print("queued", name, seed, flush=True)
    old = json.loads(manifest.read_text()) if manifest.exists() else []
    manifest.write_text(json.dumps(old + jobs, indent=1))
    collect(a.out, jobs, wait=True)


if __name__ == "__main__":
    main()
