# Character art pipeline

Plan for replacing the capsules with painted sprites. Agreed 2026-11-04.
**Status (2026-11-05): the cheap route is built.** Every class and every
monster type draws as painted art; back (north-east) views do not exist yet.

Source material: the user's prompt library,
[`_text_prompts_to_images_library/isometric_dungeon_prompt_library.md`](_text_prompts_to_images_library/isometric_dungeon_prompt_library.md).
It is built from a global style block (0.1), a camera block (0.2), a subject
block and a tech suffix (0.3).

## Where the game is today

- `EntityView` draws the player as a capsule (`BODY_RADIUS` 9, `BODY_HEIGHT`
  24 px). `Gait` animates it by distance walked (bob, lean, squash, breath).
- Tiles are 64x32 (`Iso.TILE_W` / `TILE_H`). A hero sprite should end up
  **~56-72 px tall on screen**.
- Facing comes from `EntityView._facing(actor)` (screen-space motion).

## Class to prompt mapping

| Class | Library block | Changes |
|---|---|---|
| Warden (armour, staying power) | 1.1 The Iron Warden | Weapon in hand rather than on the shoulder. |
| Emberwright (fire + frost, mana) | 1.2 The Ashen Sorceress | Exact fit. |
| Kestrel (fast, dodge, poison: Blur, Assassinate, Coated Blade) | 1.6 The Shadowfang Assassin | A dirk instead of claws, with a poison-green sheen. |

Add the library's `starter tier: patched cloth and rusty iron` modifier to all
three.

## Two routes

1. **Cheap route (chosen first).** One south-east image per class, drawn as a
   single sprite and flipped horizontally for west-facing directions. `Gait`'s
   bob, lean and squash carry the motion. The purpose is to judge how the art
   reads at 64 px before committing to route 2.
2. **Full route (later, if 1 reads well).** Concept image, then image-to-3D
   (Meshy / Tripo / Rodin / TRELLIS), then rig and animate (Mixamo or the
   tool's own library), then a headless Blender script with an orthographic
   camera at the game's 2:1 dimetric projection and a top-left key light. It
   renders 8 directions x idle/walk/attack/cast/hit/death with a transparent
   background, and the frames are downscaled and packed into one sheet per
   class. The frames are consistent because they all come from one model; a
   text-to-image tool cannot hold a character steady across 8 directions or a
   walk cycle. **Blender is not installed on this machine.**

## Cheap route: the ComfyUI workflow

The user has only ComfyUI. The machine's GPU is an integrated **AMD Radeon
890M**, and official Windows ROCm support for it (ComfyUI 0.7.0) is still
beta. Both templates below are built in (Workflow → Browse Templates).

### 1. Generate: the "Flux.1 Schnell" template

- Its licence is Apache 2.0, so the output can ship in a game. **Avoid Flux.1
  Dev**: its licence is non-commercial.
- Settings: 1024x1024, **4 steps, CFG 1** (so there is no negative prompt), a
  batch of 4. Pick the best image and **record its seed** so the other classes
  match.
- If it is too slow or runs out of memory, fall back to the **SDXL** template
  at 1024x1024 (its licence also allows commercial use).

Emberwright prompt:

```
Isometric top-down view. A single full-body dark fantasy spellcaster, the Emberwright: a gaunt pale figure in layered charcoal and deep violet robes embroidered with glowing ember-orange runes, a high stiff collar, long white hair, one hand wreathed in fire, the other holding a swirling orb of frost-blue light, a gnarled blackwood staff topped with a caged burning crystal. Starter gear: patched, worn cloth. Hand-painted gritty textures in the style of late-1990s pre-rendered 3D sprites, muted desaturated palette of umber, ash grey and bone with small accents of torch orange and arcane blue, a single warm light from the top-left, deep shadows. True isometric 2:1 dimetric projection, orthographic, camera about 30 degrees above the ground, the character facing south-east (toward the bottom-right of the image). Small, readable silhouette, centered, whole body visible including the feet, on a plain flat mid-grey background, no ground shadow, no text. Isometric top-down view, game sprite asset.
```

A good pick shows the whole body including the feet, does not crop the staff,
and has a clear silhouette. At 64 px it must still read as "robed figure,
staff, one fire hand and one frost hand".

### 2. Cut out: the "Remove an image background" template

It uses BiRefNet and joins the result with an alpha channel, producing a
transparent PNG.

### 3. Hand-off

Save the image as **`art/source/emberwright_se.png`**. Claude then:

- downscales it to game size and anchors the feet on the actor's ground point
- draws it in `EntityView` in place of the capsule, flipped for west-facing
  directions, with `Gait`'s bob and lean applied, and status tints applied by
  modulating the sprite's colour
- keeps the capsule as the fallback when a class has no sprite, so the
  headless tests are unaffected
- amends the ARPG_SPEC.md §1 art rule to allow the user's own generated art,
  records the decision in NOTES.md, and notes the licence of each tool used
- screenshots the result in town and in a dungeon through the run-arpg driver

## Open items

- **The spec amendment.** §1 says placeholder art is programmatic and nothing
  third-party is downloaded. The user's own generations are theirs to use. If
  route 2 uses Mixamo animations, those are Adobe assets that are free for use
  in games; record that when it happens.
- Monsters, the town NPCs and the tiles use the same library later; nothing is
  planned for them yet.

## Current art (2026-11-05)

Front (south-east) views, all Flux.1 Schnell at 1024², 4 steps, CFG 1,
from the prompts in `_comfyui_generated_assets/prompts.json`. **Every seed
below is the owner's pick** (Emberwright on 2026-11-05, the rest on 2026-11-06).
Lock them: every later image of a figure starts from its seed.

| id | seed | height px |
|---|---|---|
| emberwright | 1001 | 64 |
| warden | 1004 | 74 front, 71 back (the raised sword adds height; the body stays the size it was at 66) |
| kestrel | 1002 | 62 |
| husk_shambler | 1001 | 46 |
| bilewretch | 1004 | 46 |
| barbed_slinger | 1003 | 44 |
| mireling | 1001 | 32 |
| fen_warlock | 1001 | 50 |
| gravehound | 1003 | 40 |
| pale_chanter | 1001 | 52 |
| hollow_sovereign | 1002 | 92 |
| ashmaw | 1002 | 84 |

**The Warden's art is repaired, not raw** (2026-11-06). Seed 1004 held its sword
by the crossguard. Its front is a Klein edit of that render, noise 4004, with a
prompt naming each part of the sword in order: pommel, handle, crossguard, blade.
Three of seven tries still gripped the guard. The back view took three edits in
a row, each starting from the one before:
1. Turn the figure around, noise 10004. The prompt said which side the shield
   and the sword are on, because without that the shield came out on the wrong
   side.
2. Make the sword larger, noise 2004.
3. Turn the shield's face away from the camera, noise 4004.
The owner approved each step.

Later the same day the owner asked for the sword carried blade-up, so both views
were edited once more (front noise 2004, back noise 2004). Sprite heights went
up to 74 and 71, so that the sword tip above his head does not shrink his body.

**The Hollow Sovereign's front is repaired too** (2026-11-07). Seed 1002 held
two swords jammed together, a broad blade crossed by a red-hilted one. Its front
is now a Klein edit of that render, noise 5002, carrying exactly one sword by the
handle with the blade down and the other hand an empty fist. The prompt named
pommel, handle and crossguard in order again; of four tries, one gripped the
guard, one split the blade in two, and one dropped the sword. The owner picked
5002. The back view was left alone, because his cape hides the sword.

**The barbed slinger is repaired front and back** (2026-11-07). Seed 1003 held a
long sling strap that curved back to its hip, and it read as the creature holding
its own tail. The back view was worse: it had a real barbed tail hanging from the
belt, plus the strap. Both are now Klein edits that give him one thin cord with a
single pouch hanging from his right fist, with nothing joining hand to body. The
owner picked front noise 5003 and back noise 6003, whose longer cord matches the
front. At 44 px the cord is about a pixel wide, so the pouch reads as almost
detached. Two of the four front tries drew two pouches.

Mireling 1001 keeps its puddle and Fen Warlock 1001 a faint ground patch through
the cutout; both were picked knowing that.

after commit bee40b4):
`_comfyui_generated_assets/`):

```
python3 tools/make_sprite.py _comfyui_generated_assets/warden_se_seed1004.png warden 66 --preview /tmp/p.png
godot --headless --path . --editor --quit    # import the new PNG
```

`make_sprite.py` writes `resources/sprites/<id>_se.png` and the entry in
`resources/sprites/sprite_table.tres`, which `ActorSprite` reads. A
`--view back` run adds the north-east view the same way.

### What the prompts taught

- Subject + the shared style block ("Isometric top-down view. <subject>. Hand-painted
  ... facing south-east ... plain flat mid-grey background, no ground shadow, no
  floor, no text.") works for heroes and monsters alike.
- Flux ignores "no ground shadow" about half the time. The cutout removes it.
- Some seeds draw a floor tile under the figure, which the cutout cannot remove:
  reject those. **Adding "no base, no pedestal" made it worse** -- 4 of 4 Fen
  Warlocks then stood on a plinth. Do not name the thing you want left out.
- A monster's name can leak in as lettering (Hollow Sovereign 1001 had text on
  its sword). Reject those.

### Back views (2026-11-06)

Every figure has a back (north-east) view, `<id>_ne_seed<N>.png` under the same
locked seed, cut with `make_sprite.py ... --view back` at the same height as the
front. Made by **FLUX.2 [klein] 4B fp8** (Apache 2.0) image edit, with the
chosen front view as a ReferenceLatent, through `tools/comfy_back_view.py`:

```
ssh -N -L 8000:127.0.0.1:8000 alfredo@100.114.92.57        # alea-nvidia
python3 tools/comfy_back_view.py _comfyui_generated_assets/warden_se_seed1004.png warden --seed 1004
# re-roll: --noise 1002 --tag _try2 ; ThinkPad: --host http://127.0.0.1:8189
```

4 steps, CFG 1, 1024², `qwen_3_4b` text encoder, `flux2-vae`. About 35-45 s an
image on the RTX 3050 once warm. All of them are the owner's picks: ten on the
first render; Emberwright needed a re-roll (try 4, ThinkPad) because the first
render dropped the staff, and Gravehound one (try 3) because the first stood up
on its hind legs. When a re-roll is needed, add one sentence naming what was
lost ("It still holds its staff ..." / "stays low on all four legs") to the
prompt rather than rewriting it.

### Walk loops (in progress, 2026-11-06)

`tools/comfy_walk.py` sends a figure's chosen view through Wan 2.2 image-to-video.
The first and last frames are both pinned to that view
(`WanFirstLastFrameToVideo`), so every clip is a closed loop that keeps its
facing.
- Without the pin, the figure drifted: it turned toward the camera, raised its
  weapon and grew a cloak.
- Asking for "long strides" made the drift worse.
- 33 frames gives one step per loop, and 49 frames gives two.
- On alea-nvidia's 4 GB card, 480x480x49 overflows video memory and stalls.
  The batch therefore runs at 400x400x49.

The owner's pilot loops for the Warden are in `_comfyui_generated_assets/_walk_pilot/`.
An overnight batch of 48 clips (fronts and backs, two noise seeds each) is in
`_walk_overnight/manifest.json`; `comfy_walk.py fetch` downloads them.

### Walk loops in the game (2026-11-07)

The owner's first picks are in the game: the barbed slinger front and back
(round 1 of the repaired stills) and the Hollow Sovereign front (round 2). Every
other figure, and every view without a loop, still walks on its still with
`Gait`'s bob and squash.

```
python3 tools/comfy_matte.py _comfyui_generated_assets/_walk_repair/<job>      # ThinkPad, ~6 s a frame
python tools/make_sprite.py <still>.png <id> <height> [--view back] --walk _comfyui_generated_assets/_walk_repair/<job>
godot --headless --path . --editor --quit
```

- **Matte the frames with BiRefNet first.** `make_sprite.py`'s colour cutout is
  fine on a 1024 px still. On a 400 px Wan frame, though, the slinger's grey hide
  is the floor shadow's exact colour and is just as smooth, so his legs came out
  half erased and the shadow's edges were left as ghost outlines.
  `comfy_matte.py` runs `BiRefNet-general` (MIT) through the ComfyUI-RMBG nodes on
  the ThinkPad. Do not use that pack's RMBG-2.0, which is non-commercial. The
  first run downloads 885 MB of weights, and that download hung once.
- `--walk` packs the loop into `<id>_<se|ne>_walk.png`, a strip of 48 equal
  frames, with the pinned last frame dropped. Every frame shares one crop and the
  scale that makes the first frame as tall as the still, so the figure moves
  inside the strip instead of each frame being re-fitted around it. The feet are
  read off the first frame.
- `ActorSprite.pose()` picks the frame from `Gait.distance`. One loop, two
  steps, covers the figure's own height in ground (`LOOP_HEIGHTS`), so the slinger
  plays 2.4 loops a second and the Sovereign 1.1 at their speeds. While a loop
  plays, the gait's bob, lean and squash are left out, because the clip already
  moves.
- Previews at game pace are `_walk_repair/*_game_pace.gif`.

### Hero attacks in the game (2026-11-08)

Owner's picks: seed A (noise = figure seed) for all three heroes, both views,
from `_comfyui_generated_assets/_attack_overnight/` (33-frame Wan clips,
`comfy_walk.py --action attack --tag _attack`, matted on alea).

A clip is about 2 s; a swing is 0.28-0.53 s. So each strip keeps only the
strike, from the last frame at rest before the wind-up to the first one back at
rest, and the game stretches it over one swing interval (the owner's choice):

```
python tools/make_sprite.py <clip>/f000.png warden <still height> --view front \
    --attack <clip> --span 1:23
```

| hero | front span | back span |
|---|---|---|
| warden | 1:23 | 1:27 |
| kestrel | 2:26 | 4:24 |
| emberwright | 1:22 | 1:21 |

Spans were read off the per-frame motion (mean difference from frame 0) and a
contact sheet. In the game, `SwingClock` starts a swing when the player's
attack cooldown rises (or on a skill cast, via `EntityView.begin_cast`), and
`ActorSprite.pose(gait, swing)` plays the strike in place of the walk or still.
The hero faces the target for the swing. Watch it with
`godot --path . res://tools/walk_show.tscn -- --fight --class kestrel`
(add `--write-movie <dir>/f.png --fixed-fps 60 --quit-after 480` to record).
Monster strikes followed on 2026-11-09 (below).

### The Ashmaw's walk, redone (2026-11-09)

Its `--strong` loops barely walked. Owner's picks, both from
`_comfyui_generated_assets/_walk_beasts_heavy/`:

- Front: `ashmaw_se_s1002_n8002_heavy` (`comfy_walk.py --heavy`, an ape-like
  knuckle prowl).
- Back: `ashmaw_ne_s1002_n12002_heavyback`. `--heavy` on the `ne` view asks for
  what shows from behind: the hind feet lifting, the hips and the tail.

The back clip grows a pale wisp of smoke off the crown. It was cut with
`--specks 0.05 --wisp`: `drop_wisp` clears a pale, colourless blob in the top
30% of the figure.

### Monster attacks in the game (2026-11-09)

Owner's picks: seed A (noise = figure seed) for every monster, both views, from
`_comfyui_generated_assets/_attack_monsters/` (36 clips: 9 monsters x 2 views x
2 seeds, 33 frames, about 7.5 min each on alea-nvidia, 306 min in all). The
prompts are `ATTACK` in `tools/comfy_walk.py`. **The mireling came a day later (below):**
its first clips slashed with one arm and never sprang, so the owner asked for a
re-render (`_attack_mireling/`, a stronger prompt, noises 3001 and 4001).

Same recipe as the heroes. Spans (first:last frame kept):

| monster | front | back | extra flags |
|---|---|---|---|
| husk_shambler | 1:29 | 3:29 | |
| bilewretch | 5:25 | 5:28 | |
| barbed_slinger | 1:25 | 1:26 | |
| fen_warlock | 4:21 | 3:24 | `--ground-chroma 20 --wisp` |
| gravehound | 1:26 | 1:31 | |
| pale_chanter | 5:22 | 2:22 | |
| hollow_sovereign | 4:30 | 5:29 | |
| ashmaw | 4:26 | 3:26 | back: `--specks 0.05 --wisp` |

The spans came from `_attack_monsters/_review/review.py`: the run of frames
around the peak whose difference from frame 0 is over a quarter of the peak,
plus one frame each side. `cut.py` beside it replays the cuts.

In the game each monster has its own `SwingClock` (`EntityView._monster_swings`),
started when its attack cooldown rises, and it faces the player for the swing.
A dodged swing plays too: the monster swung and missed. Known leftovers: the fen
warlock's front keeps a two-pixel pale puff over the lantern in four frames, and
the bilewretch's bile barely shows from behind.

### The Mireling, repaired (2026-11-10)

The owner saw shadow noise around the Mireling as it moved and asked for a
clean contour. The fault was the still: seed 1001 stood on a dark slab with
grass stalks and a cast shadow, every clip is pinned to the still, and
`--ground-chroma 8` could not carve a near-black creature off a near-black slab
without leaving blocky chunks at the feet.

Fix: a Klein repair edit of each still (`EDIT` in `tools/comfy_chain.py`: remove
the slab, mud, grass and shadow; keep the creature the same), four noises each.
Owner's picks: **front = repair 5001, back = repair 8001**, copied over
`mireling_<view>_seed1001.png` (kept as `_repair/mireling_<view>_seed1001_fix_n<N>.png`).
The other back repairs painted green eye glints on the back of the head. The
creature now sits a little more upright than the first still did.

Clips from the repaired stills are in `_mireling_clean/`. They cut cleanly with
**no `--ground-chroma`**. Front walk: `..._n1001_fix5001_walk`. Front attack:
`..._n1001_fix5001_attack`, span 1:22, `--specks 0.03` (one stray dot). Back
walk: `mireling_ne_s1001_n1001_fix8001_walk` (alea). Back attack:
`mireling_ne_s1001_n1001_fix8001_tp_attack` (ThinkPad), span 1:23. Both backs were
matted with `comfy_matte.py` on the ThinkPad. All four at height 32. The
attack prompt was strengthened too (rear up, both arms high, rake down): the
first one slashed with one arm and never sprang.

`comfy_chain.py` queues the edit and the clip as one graph so a batch needs no
second trip. It ran on alea-nvidia. **On the ThinkPad the same graph killed
ComfyUI while loading Wan**; a plain `comfy_walk.py --source <still>` job there
got past that point. A chained job also re-runs the edit on whichever host it
is queued on, and a different GPU paints a different still, so once a repair is
*picked*, render its clips with `comfy_walk.py --source`, not the chain.

**No outline (2026-11-10).** A one-pixel rim round the Mireling
(`make_sprite.py --rim`, pale moss) was built and the owner rejected it as too
prominent; it was reverted and the option removed. Dark figures are helped by
lighting instead: `LightField.kindled` / `nearest` / `ease` and
`AmbienceView._step_stir` give every awake creature a pale pool on the floor
and flare a room's fire while one stands in it. Don't propose outlining
sprites again.

**Facings.** A figure has two painted views, front (south-east) and back
(north-east), each mirrored for the west side: four diagonal facings.
`godot --path . res://tools/walk_gallery.tscn -- --compass` walks all 12 round
a square to show them.

### The Warden's strike, redone (2026-11-10)

The owner: the Warden's sword stroke "does not have a full swing into the bad
opponents". The first clip chopped down beside his own leg. `comfy_walk.py
--action attack --sweep` (`SWEEP["warden"]`: pull back, wide horizontal sweep at
full stretch, body twisting into it) rendered on the ThinkPad into
`_attack_sweep/`. Owner's pick: **noise 6004, front and back**. Spans: front
1:27; back 2:28 with `--specks 0.05 --wisp` (a pale smudge above the head).

The owner kept the Warden's **old** walks, front and back; `--march` loops were
rejected for him. The Hollow Sovereign's **front walk still has no foot motion**
(walking down the screen, either way): `--march` failed too, and `STOMP` in
`comfy_walk.py` is the next try.

### The Hollow Sovereign's front walk, joined from two steps (2026-11-11)

Walking down the screen (south-east, and its mirror) his feet never left the
ground. `--march` failed twice; `STOMP` made the first clips where a boot
lifts, but only the leg on the picture's left, once -- a limp as a loop.
`--march --other-leg` (`STOMP_OTHER`) asks for a single step of the other leg.
Every clip starts and ends on the same still, so the two join with no seam:
`_walk_march/hollow_sovereign_se_s1002_join_10002_14002` is `n10002_stomp`
frames 5-41 then `n14002_other` frames 5-33 (each trimmed to its step by
`_attack_monsters/_review/join.py`), mattes alongside. Cut at height 92 with
`--walk`: 66 frames. The still is unchanged, as the owner asked. This is the
recipe for any figure whose front walk will not step: render one step per leg
and join them.

## Surface grounds: forest and desert (started 2026-11-11)

The owner approved the creature lighting (2026-11-11) and asked for grounds for
the surface world, forests and deserts first. Every floor so far is flat colour
from `TileAtlas`; these are painted grounds for when it gets textured tiles.

1. `python3 tools/comfy_ground.py _comfyui_generated_assets/_ground [--host URL]`
   -- Flux.1 Schnell (Apache 2.0), straight down and evenly lit, four terrains
   (`forest_grass`, `forest_path`, `desert_sand`, `desert_hardpan`) x four
   seeds. `--fetch` collects what the manifest lists without queuing.
2. `python tools/ground_tiles.py <texture> --tiles 10 --preview out.png` --
   makes the texture seamless (cross-faded with itself rolled by half) and
   projects it onto the 64x32 diamond grid, with figures standing on it for
   scale. Not wired into the game yet.

First pass, "dark fantasy, late-1990s" in the style line: cartoon leaves and
blue stones, far too busy. Second pass ("realistic, muted, very small") is
calmer but the moss patches and leaves are still too bright against the
figures; seed 2003 is the most natural. **Grounds want low contrast**: the
figures have to read on them, and the gloom darkens them further.

**In the game (2026-11-12).** `Level.ground` names a painted ground; the town
uses `forest_grass` (`TownGen.GROUND`). `python tools/ground_tiles.py <texture>
--tiles 10 --gain 0.6 --atlas resources/tiles/<name>.png` bakes it into 10 x 10
diamond cells, and `TileAtlas` adds that sheet as a second source that
`WorldView` uses for every floor cell (walls stay blocks). Dungeon floors keep
the flat colours. **The town's sheet is a stand-in** (forest grass seed 2003,
from the second pass) until the owner picks. Watch it in the real game with
`godot --path . res://tools/town_show.tscn` (a fresh character; never touches
the save).

## Soundtrack (started 2026-11-12)

The owner asked for a soundtrack for the start of the game. The menu and the
town both play the bed `ambience_town`. `tools/comfy_music.py` generates
pieces with **ACE-Step 1.5** on alea-nvidia (MIT licence; commercial use of the
output allowed per the official model card): instrumental, mid-range, as
`PIECES` describes. `tools/music_loop.py <piece.mp3>
resources/audio/music/ambience_town.ogg` makes a seamless loop by cross-fading
the end into the start. `AudioView.play_bed` plays that file instead of the
synthesized pad when it exists.

**Owner's picks (2026-11-12, final): town theme = XL turbo seed 3004** (it replaced 3001, the first pick), **rooms = 3001, caverns = 3001**, installed as `resources/audio/music/ambience_{town,rooms,cavern}.ogg` (114.5 / 108.9 / 109.2 s loops). Rooms 3001 carries about a quarter of its energy below 150 Hz, so it is the quietest on laptop speakers. Earlier note, kept: **town theme = ACE-Step 1.5 XL turbo, seed 3001**
(`comfy_music.py --model acestep_v1.5_xl_turbo_bf16.safetensors --tag _xl`),
installed as `resources/audio/music/ambience_town.ogg`. Both hosts have the XL
turbo. Dungeon themes for the other two beds (`rooms`, `cavern` in `PIECES`)
were queued on alea next, in the same instrumentation and darker.

**Owner's ground picks (2026-11-12):** forest grass 2004, forest path 2002,
desert sand 2004, desert hardpan 2002, all baked in `resources/tiles/` with
`--gain` set so the sheets sit together (mean level ~45 forest grass, 55 path,
65 desert, against ~45 for the dungeon floor): grass 1.2, path 0.6, sand 0.33,
hardpan 0.46. The owner wants **the town paved "cobblestones throughout"**:
`town_cobblestone` (new in `comfy_ground.py` TERRAINS), seed 2004, gain
0.45, is now `TownGen.GROUND`. Cobbles are a regular pattern, so the seamless
cross-fade shows as faint soft bands there; organic grounds hide it. Only the
town uses a painted ground so far; the forest and desert sheets wait for the
outdoor levels. alea's ComfyUI crashed loading the Flux text encoder too
(2026-11-12 14:48), so these were rendered on the ThinkPad.

### The iron Warden (2026-11-14)

On 2026-11-12 another tool (Google Antigravity / Gemini) replaced the Warden's
stills with an "iron knight" (dark plate, nasal helm, braided beard, sun
tabard, fur cloak) and left his walk and strike as the old Warden flipped. The
owner chose to **keep the iron knight**. His source stills are
`_comfyui_generated_assets/_iron_warden/warden_iron_{se,ne}.png`; the walk and
strike were re-rendered from them with `comfy_walk.py --source`, the strikes
with `--sweep`. Owner's picks: **front walk n2004, back walk n2004, front
strike n6004 (span 1:29), back strike n6004 (span 3:30)**, heights 74 / 71.
The front walks and strike rendered on the ThinkPad, the back strikes on alea;
all five were matted on alea with `birefnet_job\matte_job.py` after copying
the ThinkPad frames into alea's `output\walk\<job>\`. The original Warden
(the 2026-11-06 picks) remains in git history and in
`_comfyui_generated_assets/warden_*_seed1004.png`.

### Outdoor props (2026-11-14)

`tools/comfy_props.py` renders prop stills (Flux.1 Schnell, the figures' style
line without the figure parts) into `_comfyui_generated_assets/_props/`. Owner's
picks, all seed 4004: **forest_oak, forest_pine, forest_bush, desert_rock,
desert_cactus**. Oak and cactus 4004 stood on a square slab of ground; a Klein
repair edit removed it (`*_seed4004_fix.png`, the same fix as the Mireling's).
Cut with `make_sprite.py <still> <id> <height> --view front` at heights oak 130,
pine 140, bush 46, rock 64, cactus 92; they live in the sprite table like a
figure with only a front view.

`PropField` (node-free) puts one on every obstacle cell bordering open ground,
picked by a hash of the tile (oak 45 / pine 40 / bush 15; rock 70 / cactus 30),
so a floor always grows the same trees without touching the level RNG.
`EntityView` draws them sorted with the actors by ground y, culled to the
screen; `WorldView` paints the ground under them; `OccluderView` stands down
outdoors. All or nothing per kind: with any prop's art missing, the floor keeps
its blocks. Measured on a desert floor with 24 monsters: 3.37 ms a frame,
1% low 10.4 ms.

`tools/floor_show.tscn -- --depth N` records any floor on a scratch character.

**Forest and desert themes (2026-11-15), owner's picks:** forest = XL turbo
seed 3004 (`ambience_forest.ogg`, 112.3 s, cut with `music_loop.py --gain 8`
because it rendered ~8 dB quieter than the rest), desert = seed 3001
(`ambience_desert.ogg`, 109.4 s). All five beds now sit at about -18 to -25 dB
RMS. Both rendered on the ThinkPad: alea jammed loading ACE-Step's text encoder
again (2026-11-14 23:03), so music goes to the ThinkPad.


### Forest trees and their growth stages (2026-11-16 to 18)

Six more species by `tools/comfy_props.py` (Flux Schnell, seeds 4001-4004), the
owner's picks: **birch 4003, willow 4002, yew 4004, maple 4003, deadwood 4001,
hawthorn 4002**. Yew and hawthorn had a ground slab or patch removed by a Klein
edit (`*_fix.png`, kept variant n9102 and n9101). Cut at 124-136 px (hawthorn 96).

Growth stages for all eight species (with the oak and pine) are Klein edits of the
picked still by `tools/comfy_back_view.py --prompt --out`, in
`_comfyui_generated_assets/_props/_stages/`. A generic "make it young" prompt
lost the species for half of them (a willow that did not weep, a dead tree in
leaf, identical green-stick saplings), so the redo (`run_stages2.sh`, n93xx)
writes each species' defining look into the edit. Picks, young / sapling: oak
9201/9201, pine 9201/9301, birch 9202/9201, willow 9301/9301, yew 9201/9301,
maple 9202/9301, deadwood 9302/9301, hawthorn 9201/9302. Cut at 78 px (young)
and 42 px (sapling) as `forest_<species>_young` / `_sapling`. Young trees join
the treeline in `PropField.FOREST`; saplings are `PropField.UNDERGROWTH`, on 3%
of open off-trail cells, because a sapling on a blocked cell reads as grass the
player cannot step onto.

### More desert props (2026-11-21)

Six kinds by `tools/comfy_props.py` on alea, my picks on the owner's say-so:
**boulders 4002, spire 4004, bones 4002, scrub 4001, barrel 4001, palm 4001**.
Boulders and palm stood on a pale patch of sand that showed as an oval in the
game; a Klein edit removed it (`*_fix.png`, n9101). Scrub 4004 had a beige
background the cutout could not separate, so 4001 replaced it. A small rock
(`desert_rock_small`, from rock 4004, n9402) and a young cactus
(`desert_cactus_young`, from cactus 4004, n9401) are Klein edits like the
forest's young trees. Heights: boulders 56, spire 120, palm 130, barrel 44,
small rock 40, young cactus 58 (obstacles, `PropField.DESERT`); bones 40 and
scrub 38 lie on open sand (`PropField.DESERT_UNDERGROWTH`).

alea's ComfyUI Desktop listened on **8001** this session (8000 was held by a
stray server), so the tunnel was `-L 8002:127.0.0.1:8001`;
`_comfyui_generated_assets/_props/_watch_alea.sh` collects renders and reopens a
dropped tunnel by itself.

### Dungeon floors (2026-11-21)

`comfy_ground.py` terrains `dungeon_flagstone` and `cavern_floor`, seeds
2001-2004 on alea. Provisional picks, pending the owner: **flagstone 2003**
(the most even; 2004 shows a repeating haze, 2002 is high contrast) and
**cavern 2004** (2001 repeats a gravel pattern). Baked with
`ground_tiles.py --tiles 10 --gain 0.55 --atlas resources/tiles/<name>.png`.
`Level.ground_for` now names a ground for ROOMS and CAVERN too, and
`Dungeon.generate` assigns it; every floor kind is painted. The walls are
still flat blocks and now read as the plainest thing on screen.

### Stone walls (2026-11-21/22)

`comfy_ground.py` terrains `dungeon_wall_face`, `dungeon_wall_top`,
`cavern_wall_face`, `cavern_wall_top` (faces use `WALL_STYLE`, seen straight
on). Provisional picks: dungeon **face 2001, top 2004**; cavern **face 2004,
top 2004** (tops 2002-2004 re-rendered 2026-11-22 after alea dropped mid-batch; 2004 is darkest against the floor).
`tools/wall_tiles.py <face> <top> --gain 0.32 --face-gain 0.8 --atlas
resources/tiles/dungeon_wall.png` (cavern: 0.3 / 0.85) wraps them onto
TileAtlas's raised block: the top in the grounds' continuous projection, the
faces by screen x and height, SE lit and SW 18% darker, a dark lip on the top's
front edges. `Level.wall_for(kind)` names the sheet; `WorldView` and
`OccluderView` both draw edge walls from it (`TileAtlas.WALL_SOURCE_ID`).
`ROCK_COLOR` went near-black so solid rock reads as rock. Gotcha found on the
way: a cell can name a source its tile set lacks and draws nothing, silently;
`_ensure_layer` built the first tile set without the wall sheet.

### Town fixtures (2026-11-22)

`comfy_props.py` subjects `town_stash`, `town_trader`, `town_portal`, seeds
4001-4004 on alea. My picks on the owner's go-ahead: stash 4003, trader 4004,
portal 4004 (the others stood on slabs). **The owner's own picks (2026-11-26):
stash 4001, trader 4004, portal 4001** -- the 4001 arch keeps its small paved
threshold. Cut at 34, 72 and 88 px.
`PropField.town_fixtures` draws them as props sorted with the actors: the chest
and trader one tile behind the tile the player uses unless that tile is a wall,
the arch on the portal tile over WorldView's violet pool. The town's walls use
the dungeon masonry (`Level.wall_for(TOWN)`).

### Castles, mountains and the game icon (2026-11-23)

Owner's picks: castle **pillar 4001, banner 4004, statue 4004**; mountain
**crag 4001, pine 4004, boulder 4004**; grounds **courtyard 2003, scree 2003**;
castle wall face **2001** (top: the courtyard 2003). Banner, statue and pine
stood on slabs, removed by the Klein fix edit (banner n9101, statue n9102 keeps
a small plinth, pine n9101); the pine then also needed its sun glow and cast
shadow removed (`*_fix2_n9201`). Heights: pillar 90, banner 96, statue 84, crag
112, pine 110, boulder 56. Grounds baked at gain 0.5; the castle wall at top
0.32 / face 0.42 (its stone is pale). Castle props are decoration on open floor
against a wall (`PropField.CASTLE_DECOR`, `against_wall`); mountain props stand
on the edge cells like the desert's (`PropField.MOUNTAIN`).

Icon: **5104** (`tools/comfy_icon.py`), the owner's favourite.
`resources/icon/game_icon.png` / `.ico` (16-256 px) are the project's
`config/icon` and `windows_native_icon`, and the desktop shortcut's icon.

### The Kestrel's front view was painted facing left (2026-11-24)

`ActorSprite.face` assumes every front (south-east) view faces down-right and
mirrors it for leftward movement. The Kestrel's front still, walk and strike
(seed 1002) were painted facing down-left, so on screen it faced right while
walking down-left -- the owner spotted it. `tools/flip_front.py kestrel`
mirrors the still and each strip frame by frame, moves the feet anchors and
rewrites the table (`"flipped": true` in `sprite_table.json`). Originals in
`_comfyui_generated_assets/_kestrel_flip_backup/`. Check a new figure's front
view faces down-right before cutting it.

### The Kestrel runs (2026-11-25)

The owner found the Kestrel's walk too short-stepped ("he looks like he's
hopping from one foot to the other"). `tools/comfy_walk.py --run` (RUN_GAIT /
RUN_BACK_GAIT) rendered loping runs on alea from the corrected front still
(`kestrel_se_seed1002_faced.png`) and the back still; matted on alea with
`birefnet_job\matte_job.py kestrel_run.txt`. Owner's picks: **front n10005, back
n10006** (back changed from n10004 on 2026-11-26), cut with `make_sprite.py <still> kestrel 60 --view front|back --walk
_comfyui_generated_assets/_kestrel_run/<job>` (mattes in `<job>/matte/`). The
old walks are in `_comfyui_generated_assets/_kestrel_flip_backup/`.

### The Squire and his kid-safe stand-ins (2026-12-02/03)

`comfy_props.py` `fig_*` subjects with `FIGURE_STYLE` (storybook, not gothic).
**The Squire: the owner's pick is seed 4002 with its metal sword edited to
rough wood** (FLUX.2 Klein through `comfy_back_view.py --prompt ... --out`,
noise n9303; `_comfyui_generated_assets/squire_se_seed4002.png`). Seeds
4001-4004 all painted a metal blade; the re-worded 4005-4008 got wood but 4007
put the crossguard halfway up the blade. Editing a chosen picture keeps the boy
identical where a re-render redraws him. Stand-ins (my picks pending the
owner's): goblin 4003, toad 4003, monkey 4002, frost imp 4003, boar 4003,
storm sprite 4002, bear 4001.
