#!/usr/bin/env python3
"""Walk loops for the painted figures: Wan 2.2 image-to-video, first and last
frame pinned to the figure's chosen view so the clip is a closed loop that
keeps its facing.

Two commands, so a batch can run on a ComfyUI host with nothing else running:

  queue   uploads each source view and puts every job straight into the host's
          ComfyUI queue, then writes a manifest. ComfyUI works through its
          queue on its own -- this machine, the tunnel and the agent can all go
          away.
  fetch   reads the manifest, downloads every finished clip's frames into
          <out>/<job>/f000.png..., and reports timings and failures.

    ssh -N -L 8000:127.0.0.1:8000 alfredo@100.114.92.57
    python3 tools/comfy_walk.py queue  _comfyui_generated_assets/_walk_overnight
    python3 tools/comfy_walk.py fetch  _comfyui_generated_assets/_walk_overnight

What was learned getting here (2026-11-06, ART_PIPELINE.md has the rest):
- Without the end frame pinned, Wan drifts: the figure turns to the camera,
  raises its weapon, grows a cloak. Pinning first and last frame fixed both
  the drift and the loop seam.
- Asking for "long strides" makes things worse, not better: more motion than
  Wan can give while holding the pose. The gentle prompt below held.
- 33 frames gives one step per loop; 49 gives two (left and right).
- alea-nvidia (RTX 3050, 4 GB): 480x480x33 took ~12 min; 480x480x49 spilled
  out of VRAM into shared memory and stalled for an hour. 400x400x49 is about
  the same token count as 480x480x33.
"""
import argparse
import json
import pathlib
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

sys.path.insert(0, str(pathlib.Path(__file__).parent))
from comfy_back_view import upload  # noqa: E402

ASSETS = pathlib.Path(__file__).resolve().parent.parent / "_comfyui_generated_assets"

# The owner's locked seeds (ART_PIPELINE.md, "Current art").
SEEDS = {
    "warden": 1004, "emberwright": 1001, "kestrel": 1002,
    "husk_shambler": 1001, "bilewretch": 1004, "barbed_slinger": 1003,
    "mireling": 1001, "fen_warlock": 1001, "gravehound": 1003,
    "pale_chanter": 1001, "hollow_sovereign": 1002, "ashmaw": 1002,
    # The Squire and his kid-safe stand-ins (2026-12-03; the owner picked the
    # Squire -- 4002 with its sword edited to wood, n9303 -- the stand-ins are the
    # owner's picks of 2026-12-03).
    "squire": 4002, "kid_husk_shambler": 4004, "kid_bilewretch": 4003, "kid_barbed_slinger": 4003,
    "kid_fen_warlock": 4003, "kid_gravehound": 4004, "kid_pale_chanter": 4004, "kid_ashmaw": 4002,
}
# Heroes first, then the monsters seen most often, bosses last.
ORDER = ["warden", "kestrel", "emberwright", "husk_shambler", "gravehound",
         "barbed_slinger", "bilewretch", "mireling", "fen_warlock",
         "pale_chanter", "hollow_sovereign", "ashmaw"]

# How each body moves. Everything else in the prompt is shared.
GAIT = {
    "gravehound": "The four-legged hound trots on the spot, its legs stepping in turn, staying low",
    "ashmaw": "The huge beast lumbers on the spot, its heavy clawed legs stepping in turn",
    "mireling": "The small creature scuttles on the spot, its thin legs stepping in turn",
    "bilewretch": "The bloated creature waddles on the spot, its stubby legs stepping in turn",
    "husk_shambler": "The corpse shambles on the spot, dragging one foot after the other",
}
# The gentle wording above left the three beasts almost still (overnight
# 2026-11-07: motion 0.4-0.9 against 2-5 for everything else). With the first
# and last frames pinned to one image, "on the spot" lets the model barely move.
# --strong asks for the leg motion outright.
STRONG_GAIT = {
    "gravehound": "The four-legged hound trots briskly on the spot with big, clearly visible strides: "
                  "each leg lifts high off the ground and swings forward in turn, front and back legs "
                  "alternating, its body rocking with every step, staying low",
    "ashmaw": "The huge beast lumbers heavily on the spot with big, clearly visible steps: each massive "
              "clawed leg lifts high off the ground and stamps down in turn, its shoulders and body "
              "rolling from side to side with every step",
    "mireling": "The small creature scurries quickly on the spot with clearly visible steps: each thin "
                "leg lifts high off the ground and steps down in turn, its body bobbing and swaying "
                "with every step",
}
# One attack, starting and ending at rest: the same first/last-frame pin that
# closes a walk loop returns the figure to its still, so the clip slots in
# between two stills. 33 frames is about two seconds -- one swing.
ATTACK = {
    "warden": "The armoured warrior swings his sword in one strong overhead strike, bringing the blade "
              "down in front of him, then raises it back to where it started, shield held steady",
    "kestrel": "The hooded assassin lunges and slashes once with the curved dirk in a fast sweeping cut, "
               "then draws back into the same ready stance",
    "emberwright": "The sorceress thrusts one hand forward and a burst of fire flares from her palm, the "
                   "staff glowing, then she draws the hand back to where it started",
    # 2026-12-05, the owner: a clearer swing at the enemy. The first prompt came
    # out as a sideways sweep; this one spells out up, forward and down.
    "squire": "The young boy lifts his wooden toy sword high above his head, then chops it straight down "
              "in front of him in the direction he is facing, in one big clear bonk, as if tapping a "
              "monster standing just in front of him, then brings the sword back up to where it started; "
              "the bin-lid shield stays raised on his other arm and his feet stay planted",
    # The Squire's kid-safe stand-ins (2026-12-03): each does its monster's
    # attack in a friendly way, and returns to its still.
    "kid_husk_shambler": "The little goblin raises its knobbly wooden club and bonks it down once in front of "
                         "him, then lifts it back to where it started",
    "kid_bilewretch": "The big grumpy toad puffs up its cheeks and leaps forward in one heavy belly-flop "
                      "bounce, then settles back to where it started",
    "kid_barbed_slinger": "The cheeky monkey pulls back its slingshot and lets a pebble fly forward, then "
                          "lowers the slingshot back to where it started",
    "kid_fen_warlock": "The little frost imp points its twig staff forward and the snowflake crystal sparkles "
                       "with a puff of snow, then it lowers the staff back to where it started",
    "kid_gravehound": "The wild boar lowers its head and charges forward in one quick tusk shove, then trots "
                      "back to where it started",
    "kid_pale_chanter": "The tiny storm sprite throws its hands forward and a little spark crackles from its "
                        "cloud hair, then it floats back to where it started",
    "kid_ashmaw": "The big grumpy bear rears up and swipes one huge paw down in front of him, then drops "
                  "back onto all fours where it started",
    # Monsters (2026-11-09). Each names the attack its table entry deals, in
    # the body its still has, and returns to that still.
    "husk_shambler": "The dried corpse lurches forward and rakes once with both clawed hands in a clumsy "
                     "swiping blow, then sags back to where it started",
    "bilewretch": "The bloated creature heaves forward and spews a gout of yellow-green bile from its wide "
                  "mouth, then settles back to where it started",
    "barbed_slinger": "The ghoul whirls its sling once and snaps it forward to hurl a barbed iron shot, then "
                      "crouches back into the same stance",
    "mireling": "The small mud creature rears up tall on its hind legs, throws both long arms high above its "
                "head with the claws spread wide, then lunges and rakes both claws down hard in one big fast "
                "slash, its whole body dipping with the blow, and springs back to its crouch",
    "fen_warlock": "The marsh sorcerer thrusts his crooked staff forward and the lantern flares with a burst "
                   "of glowing green swamp gas, then he draws the staff back to where it started",
    "gravehound": "The hound lunges forward and snaps its jaws shut in one vicious bite, then pulls back low "
                  "into the same stance",
    "pale_chanter": "The robed figure shakes its iron hand-bell once and a crackle of pale-blue light bursts "
                    "from its hands, then it lowers the bell back to where it started",
    "hollow_sovereign": "The armoured undead king heaves his massive sword up and brings it down in one "
                        "crushing two-handed blow, then raises it back to where it started",
    "ashmaw": "The huge beast rears up and rakes one heavy clawed forelimb down in a crushing swipe, embers "
              "flaring in its jaw, then settles back to where it started",
}
DEFAULT_GAIT = ("The character walks forward on the spot with a steady, natural walking cycle, "
                "legs stepping one after the other and arms swinging, as if on a treadmill")
FACING = {
    "se": "the figure stays in exactly the same place in the frame, facing the same way",
    "ne": "the figure is seen from behind and stays in exactly the same place in the frame, "
          "facing away from the camera the same way throughout",
}
TAIL = ("Static locked-off camera, no camera movement, no zoom. Plain flat mid-grey background. "
        "Hand-painted isometric game sprite.")
NEG = ("camera movement, zoom, pan, walking out of frame, turning around, changing direction, "
       "extra limbs, blurry, distorted, text, watermark, background scenery")


# The Ashmaw's --strong loops still barely walked (leg motion 12-19 against
# 28-38 for the humanoids, 2026-11-08): "lifts high and stamps" read as a
# biped's step on a hunched, ape-like body. This names the gait its build has.
HEAVY_GAIT = {
    "ashmaw": "The hulking beast prowls on the spot in a heavy four-limbed gait like a great ape: its "
              "huge forelimbs plant on their knuckles one after the other while the hind legs step in "
              "turn, every limb clearly lifting and landing, its massive shoulders rising and dipping "
              "with each step and its tail swaying",
}

# From behind, the mane hides the forelimbs, so a prowl reads as standing (every
# --heavy back clip scored 12-19, 2026-11-09). What shows from behind is the
# feet, hips and tail, so the back view asks for those.
HEAVY_BACK_GAIT = {
    "ashmaw": "Seen from behind, the hulking beast walks on the spot with heavy, clearly visible steps: "
              "its big clawed hind feet lift off the ground one after the other so the soles show, then "
              "stamp down again, its broad hips shifting from side to side with every step and its long "
              "tail swinging the opposite way",
}

# The armoured bipeds' first loops shuffled and turned to face the camera: no
# readable left-right step (owner, 2026-11-10: "no coherent stepping motion", of
# the Warden and the Hollow Sovereign). --march names the step itself, foot by
# foot, and says outright that the chest must not turn.
MARCH_GAIT = ("The armoured warrior marches on the spot with a steady, even walking cycle: the left foot "
              "lifts clear of the ground and steps down, then the right foot lifts clear and steps down, "
              "knees bending, two full even steps of the same size, the arms and cloak swaying a little "
              "with each step; the chest and head keep pointing the same way the whole time and never "
              "turn toward the camera, and the weapon stays in the same grip")
MARCH_BACK_GAIT = ("Seen from behind, the armoured warrior marches on the spot with a steady, even walking "
                   "cycle: the left boot lifts off the ground so its heel shows and steps down, then the "
                   "right boot lifts and steps down, knees bending, two full even steps of the same size, "
                   "the hips shifting and the cloak swaying with each step; the back stays square to the "
                   "camera the whole time and the weapon stays in the same grip")

# The Hollow Sovereign's front stayed planted even under MARCH_GAIT (2026-11-10:
# feet motion 11 against 30 for his back view): the long cloak and armour let
# Wan read "walking" as a sway. STOMP names the boots and the knee lift, and
# what the camera must see between them.
STOMP = {
    "hollow_sovereign": "The armoured king takes slow, heavy marching steps on the spot toward the camera: "
                        "his left knee lifts high so the left armoured boot rises well clear of the ground "
                        "and the gap under it is plainly visible, then the boot stamps down, then the right "
                        "knee lifts high and the right boot rises clear and stamps down, the cloak parting "
                        "at the legs with each step so both boots stay in view; his crowned head and chest "
                        "keep facing the same way and the sword stays lowered in the same hand",
}
# STOMP gave the first front clips where a boot leaves the ground (n10002,
# n12002), but only the leg on the left of the picture ever lifts, once: as a
# loop that is a limp. Every clip starts and ends on the same still, so a clip
# where only the *other* leg steps can be appended for a seamless two-step
# cycle. STOMP_OTHER asks for that leg alone, by its side of the picture.
STOMP_OTHER = {
    "hollow_sovereign": "The armoured king takes one slow, heavy marching step on the spot toward the camera "
                        "with the leg on the right side of the picture: that knee lifts high so the armoured "
                        "boot on the right of the picture rises well clear of the ground and the gap under it "
                        "is plainly visible, then the boot stamps back down where it was, while the boot on "
                        "the left of the picture stays planted the whole time; the cloak parts at the legs so "
                        "both boots stay in view, his crowned head and chest keep facing the same way and the "
                        "sword stays lowered in the same hand",
}


# The Kestrel's loop took tiny steps and read as hopping from foot to foot
# (owner, 2026-11-24: "make the Kestrel stride longer like he's almost
# running"). --run asks for a loping run: long reaching strides, knees up,
# arms pumping, a slight forward lean.
RUN_GAIT = {
    "kestrel": "The lithe hooded rogue runs lightly on the spot with long, loping strides: one leg reaches far "
               "forward and lands on its heel while the other kicks far back behind the body, then they swap, "
               "two full long strides, knees bending high, the arms pumping forward and back in time with the "
               "legs and the curved blade swinging with them, the body leaning forward a little; the head and "
               "chest keep pointing the same way the whole time",
}
RUN_BACK_GAIT = {
    "kestrel": "Seen from behind, the lithe hooded rogue runs lightly on the spot with long, loping strides: "
               "one boot reaches far forward while the other kicks back so its sole shows, then they swap, "
               "two full long strides, knees bending high, the arms pumping and the hood and cloak bouncing "
               "with each stride; the back stays square to the camera the whole time",
}


# The Warden's first strike raised the sword and chopped down beside his own
# leg: a short arc that never reached an enemy (owner, 2026-11-10: "does not
# have a full swing into the bad opponents"). --sweep asks for reach.
SWEEP = {
    "warden": "The warrior pulls his sword arm far back, then swings the blade in one wide, fast, "
              "horizontal sweep at chest height, the arm fully extended and the blade reaching far out "
              "in front of him, his shoulders and hips twisting hard into the blow and following through "
              "past the middle of his body, then he brings the sword back up to where it started, the "
              "shield held steady at his side",
}


# Swings seen from behind. The plain ATTACK chop, filmed from behind, made the
# Squire turn and twist his whole body into the blow (owner, 2026-12-14: make
# the walk-away swings smoother), so this one pins the body and moves the arm.
BACK_ATTACK = {
    "squire": ("Seen from behind, the young boy keeps his back, shoulders and hips facing exactly the same "
               "way the whole time and does not turn or twist his body at all. Only his sword arm moves: he "
               "lifts his wooden toy sword straight up above his head and chops it straight down in front of "
               "him, away from the camera, in one clear bonk, then lowers it back to where it started; the "
               "shield stays still on his other arm and his feet stay planted"),
}


def prompt_for(fig: str, view: str, strong: bool = False, action: str = "walk", heavy: bool = False,
               march: bool = False, sweep: bool = False, other: bool = False, run: bool = False) -> str:
    if action == "walk" and run and fig in RUN_GAIT:
        return f"{RUN_BACK_GAIT[fig] if view == 'ne' else RUN_GAIT[fig]}; {FACING[view]}. {TAIL}"
    if action == "attack" and sweep and fig in SWEEP:
        return f"{SWEEP[fig]}; {FACING[view]}. {TAIL}"
    if action == "walk" and march and other and view == "se" and fig in STOMP_OTHER:
        return f"{STOMP_OTHER[fig]}; {FACING[view]}. {TAIL}"
    if action == "walk" and march and view == "se" and fig in STOMP:
        return f"{STOMP[fig]}; {FACING[view]}. {TAIL}"
    if action == "walk" and march:
        return f"{MARCH_BACK_GAIT if view == 'ne' else MARCH_GAIT}; {FACING[view]}. {TAIL}"
    if heavy and view == "ne" and fig in HEAVY_BACK_GAIT:
        return f"{HEAVY_BACK_GAIT[fig]}; {FACING[view]}. {TAIL}"
    if heavy and fig in HEAVY_GAIT:
        return f"{HEAVY_GAIT[fig]}; {FACING[view]}. {TAIL}"
    if action == "attack" and view == "ne" and fig in BACK_ATTACK:
        return f"{BACK_ATTACK[fig]}; {FACING[view]}. {TAIL}"
    if action == "attack":
        return f"{ATTACK[fig]}; {FACING[view]}. {TAIL}"
    gait = STRONG_GAIT[fig] if strong and fig in STRONG_GAIT else GAIT.get(fig, DEFAULT_GAIT)
    return f"{gait}; {FACING[view]}. {TAIL}"


def workflow(image: str, prompt: str, seed: int, size: int, length: int, prefix: str) -> dict:
    def node(cls: str, **inputs: object) -> dict:
        return {"class_type": cls, "inputs": inputs}

    def sampler(model: str, latent: list, first: bool) -> dict:
        return node("KSamplerAdvanced", model=[model, 0], add_noise="enable" if first else "disable",
                    noise_seed=seed, steps=4, cfg=1.0, sampler_name="euler", scheduler="simple",
                    positive=["i2v", 0], negative=["i2v", 1], latent_image=latent,
                    start_at_step=0 if first else 2, end_at_step=2 if first else 4,
                    return_with_leftover_noise="enable" if first else "disable")

    return {
        "hi": node("UNETLoader", unet_name="wan2.2_i2v_high_noise_14B_fp8_scaled.safetensors", weight_dtype="default"),
        "lo": node("UNETLoader", unet_name="wan2.2_i2v_low_noise_14B_fp8_scaled.safetensors", weight_dtype="default"),
        "hil": node("LoraLoaderModelOnly", model=["hi", 0], strength_model=1.0,
                    lora_name="wan2.2_i2v_lightx2v_4steps_lora_v1_high_noise.safetensors"),
        "lol": node("LoraLoaderModelOnly", model=["lo", 0], strength_model=1.0,
                    lora_name="wan2.2_i2v_lightx2v_4steps_lora_v1_low_noise.safetensors"),
        "his": node("ModelSamplingSD3", model=["hil", 0], shift=5.0),
        "los": node("ModelSamplingSD3", model=["lol", 0], shift=5.0),
        "clip": node("CLIPLoader", clip_name="umt5_xxl_fp8_e4m3fn_scaled.safetensors", type="wan", device="default"),
        "vae": node("VAELoader", vae_name="wan_2.1_vae.safetensors"),
        "img": node("LoadImage", image=image),
        "pos": node("CLIPTextEncode", text=prompt, clip=["clip", 0]),
        "neg": node("CLIPTextEncode", text=NEG, clip=["clip", 0]),
        "i2v": node("WanFirstLastFrameToVideo", positive=["pos", 0], negative=["neg", 0], vae=["vae", 0],
                    width=size, height=size, length=length, batch_size=1,
                    start_image=["img", 0], end_image=["img", 0]),
        "k1": sampler("his", ["i2v", 2], True),
        "k2": sampler("los", ["k1", 0], False),
        "dec": node("VAEDecode", samples=["k2", 0], vae=["vae", 0]),
        "save": node("SaveImage", images=["dec", 0], filename_prefix=prefix),
    }


def post(host: str, path: str, body: dict) -> dict:
    req = urllib.request.Request(f"{host}{path}", json.dumps(body).encode(), {"Content-Type": "application/json"})
    try:
        return json.load(urllib.request.urlopen(req))
    except urllib.error.HTTPError as e:
        raise SystemExit(f"{path}: {e.code} {e.read().decode()[:2000]}")


def plan(args: argparse.Namespace) -> list[dict]:
    jobs = []
    for rnd, offset in enumerate(args.seed_offsets):
        for view in args.views:
            for fig in args.only or ORDER:
                seed = SEEDS[fig]
                source = args.source.resolve().relative_to(ASSETS).as_posix() if args.source else f"{fig}_{view}_seed{seed}.png"
                jobs.append({"job": f"{fig}_{view}_s{seed}_n{seed + offset}{args.tag}", "fig": fig, "view": view,
                             "source": source, "noise": seed + offset, "round": rnd})
    return jobs


def queue(args: argparse.Namespace) -> None:
    out: pathlib.Path = args.out
    out.mkdir(parents=True, exist_ok=True)
    jobs = plan(args)
    uploaded: dict[str, str] = {}
    for j in jobs:
        if j["source"] not in uploaded:
            uploaded[j["source"]] = upload(args.host, ASSETS / j["source"])
        prompt = prompt_for(j["fig"], j["view"], args.strong, args.action, args.heavy, args.march, args.sweep, args.other_leg, args.run)
        wf = workflow(uploaded[j["source"]], prompt, j["noise"], args.size, args.length, f"walk/{j['job']}/f")
        j.update(prompt=prompt, size=args.size, length=args.length,
                 prompt_id=post(args.host, "/prompt", {"prompt": wf})["prompt_id"],
                 queued_at=time.strftime("%Y-%m-%d %H:%M:%S"))
        print(f"queued {j['job']}")
    manifest = out / "manifest.json"
    old = json.loads(manifest.read_text()) if manifest.exists() else []
    manifest.write_text(json.dumps(old + jobs, indent=1))
    print(f"{len(jobs)} jobs queued on {args.host}; manifest {manifest}")


def fetch(args: argparse.Namespace) -> None:
    out: pathlib.Path = args.out
    jobs = json.loads((out / "manifest.json").read_text())
    done = 0
    for j in jobs:
        h = json.load(urllib.request.urlopen(f"{args.host}/history/{j['prompt_id']}")).get(j["prompt_id"])
        if not h:
            print(f"pending  {j['job']}")
            continue
        status = h.get("status", {})
        if status.get("status_str") == "error":
            print(f"FAILED   {j['job']}: {json.dumps(status.get('messages', ''))[:300]}")
            continue
        msgs = {m[0]: m[1].get("timestamp", 0) for m in status.get("messages", [])}
        took = (msgs.get("execution_success", 0) - msgs.get("execution_start", 0)) / 1000
        dest = out / j["job"]
        dest.mkdir(exist_ok=True)
        imgs = h["outputs"]["save"]["images"]
        for i, im in enumerate(imgs):
            target = dest / f"f{i:03d}.png"
            if not target.exists():
                q = urllib.parse.urlencode({"filename": im["filename"], "subfolder": im["subfolder"], "type": im["type"]})
                target.write_bytes(urllib.request.urlopen(f"{args.host}/view?{q}").read())
        done += 1
        print(f"done     {j['job']}  {len(imgs)} frames  {took:.0f}s")
    print(f"{done}/{len(jobs)} fetched into {out}")


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("command", choices=["queue", "fetch"])
    ap.add_argument("out", type=pathlib.Path)
    ap.add_argument("--host", default="http://127.0.0.1:8000")
    ap.add_argument("--size", type=int, default=400)
    ap.add_argument("--length", type=int, default=49)
    ap.add_argument("--views", nargs="+", default=["se", "ne"])
    ap.add_argument("--only", nargs="+", default=None, help="figure ids; default all, in ORDER")
    ap.add_argument("--seed-offsets", nargs="+", type=int, default=[0],
                    help="noise = seed + offset; several offsets queue several rounds")
    ap.add_argument("--source", type=pathlib.Path, default=None,
                    help="a repaired still under _comfyui_generated_assets to use instead of <fig>_<view>_seed<N>.png; "
                         "needs exactly one --only figure and one --views view")
    ap.add_argument("--action", choices=["walk", "attack"], default="walk",
                    help="attack: one strike from ATTACK, start and end at rest (use --length 33)")
    ap.add_argument("--strong", action="store_true", help="the emphatic STRONG_GAIT prompt for beasts")
    ap.add_argument("--heavy", action="store_true", help="the HEAVY_GAIT prompt (a four-limbed prowl)")
    ap.add_argument("--march", action="store_true", help="the MARCH_GAIT prompt (an armoured biped, foot by foot)")
    ap.add_argument("--other-leg", action="store_true", help="with --march: STOMP_OTHER, the other leg's single step")
    ap.add_argument("--sweep", action="store_true", help="with --action attack: the SWEEP prompt (a wide, reaching swing)")
    ap.add_argument("--run", action="store_true", help="the RUN_GAIT prompt (long loping strides)")
    ap.add_argument("--tag", default="", help="suffix for the job names, e.g. _fix5002")
    a = ap.parse_args()
    if a.source and (not a.only or len(a.only) != 1 or len(a.views) != 1):
        ap.error("--source needs exactly one --only figure and one --views view")
    queue(a) if a.command == "queue" else fetch(a)


if __name__ == "__main__":
    main()
