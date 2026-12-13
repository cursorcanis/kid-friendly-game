# Handoff: The Squire's Adventure (kid-safe copy)

Written the night of 2026-12-03/04; updated 2026-12-05 (start at "Still to do", item 0). Start
here next session in **this folder**
(`C:\Users\alfre\Desktop\_desktop\_projects\_kid_safe_game`).

**Standing rule (owner, 2026-12-04): mirror all Squire work.** Any Squire
art, sound or world-building made in the main game
(`_projects/_diablo_style_claude_generated_game`) must also be copied into the
kid game (`_projects/_kid_safe_game`, GitHub cursorcanis/kid-friendly-game) in
the same session, tested there and pushed -- both projects can be worked on
together. Keep the kid game's own differences (KidSkins always on, original
monster art deleted, kid-safe names, KidStyle screens) when copying.

**FIRST, before the next overnight render (owner, 2026-12-04):** point the
watchdog at the Desktop app's port, or close one of the two ComfyUI servers
first. Comfy Desktop now serves on alea's 127.0.0.1:8001; `kid_music_guard.ps1`,
`tools/music_watchdog.py` and the original repo's `tools/alea_watchdog.py` still
watch 8000 and restart `game_comfyui.bat`, which would start a second server
beside Desktop on the 4 GB card. Check what is listening (8000/8001) and make
sure exactly one server runs before queuing anything.

Repo: https://github.com/cursorcanis/kid-friendly-game (pushed). It is a
**SHA-256** repository: git refuses to push SHA-1 history into it, so this
folder's `.git` is a clone of it (the copy's first three local commits were
folded into one). Saves backed up to `_desktop/_projects/_save_backups/2026-12-04/`.

## The owner's request (2026-12-04)

> Make a copy of this game in _kid_safe_game with just one character, the Squire
> ... a completely kid-safe version ... make the startup menu completely kid
> friendly. ... use this github repo ... Do all the steps you mentioned ...
> Leave the assets running on the computers overnight ...

The steps I had offered, all requested:

1. **Kid-friendly in-game screens** (HUD, bag, pause menu, character sheet,
   hotbar, orbs?) to match the storybook start menu. **Not started at hand-off.**
2. **Cheerful music for every floor kind.** Rendering on alea overnight (below).
3. **A desktop shortcut with its own icon.** **Not started at hand-off.**
4. GitHub repo: done (the owner gave the repo).

## Done (pushed)

- One hero (the Squire), kid-safe monsters, art and names, separate saves,
  storybook start menu in Fredoka (SIL OFL). 597 tests pass. See README.md /
  CLAUDE.md, which open with what differs from the original.

## Rendering on alea overnight: the kid music

At hand-off (00:20): 1 rendering, 11 queued, 0 finished; each XL theme takes
roughly 30-40 minutes, so all 14 should be done by morning if alea holds.

`tools/comfy_music.py` has `KID_PIECES` (cheerful themes for town, forest,
rooms, cavern, desert, castle, mountain; castle's key changed to C major after
"B flat major" was rejected). 14 jobs (7 themes x seeds 3001, 3002, XL turbo)
are JSON files in alea's `C:\Users\Alfredo\kidmusic\`, and
**`kid_music_guard.ps1` runs on alea itself** (started through WMI, no window):
every 5 minutes it starts the headless ComfyUI if port 8000 is down and, when the
queue is empty, re-submits every job whose mp3 is not yet in
`Documents\ComfyUI\output\music\`. Log: `kidmusic\guard.log`. It stops when all
14 exist.

### Next for the music

1. `scp "alfredo@100.114.92.57:Documents/ComfyUI/output/music/kid_*_xl_*.mp3"`
   into a local folder (e.g. `_kid_music/`, outside git or gdignored).
2. Put both seeds of each theme on a review page for the owner (use the
   claude-artifacts tools; the original's review page is full at 256 MB, so make
   a **new** page for the kid game).
3. Loop the picks into `resources/audio/music/ambience_<bed>.ogg` with
   `tools/music_loop.py` (Windows `python.exe`; it needs numpy) and match the
   others' loudness (~-18 dB mean, `--gain`). `ambience_town` also plays on the
   menu.

## Done 2026-12-04 (pushed)

- **Kid-friendly in-game screens** (`b0f2f3f`): `scripts/view/ui/kid_style.gd`
  (Fredoka installed as the fallback font at start-up; cream rounded panels with
  a sunny border; dark ink). Bag, character sheet, stash, trader, pause menu
  (rounded blue buttons), hotbar restyled; rarity colours deepened; the HUD
  corner speaks plainly ('The Squire · level 4', 'Forest · floor 2', 'Oops!
  Back up in 3s'); gloom 18% indoors / 8% outdoors. Seen on screen.
- **Icon and desktop shortcut** (`ac00976`): the Squire on a sky-blue badge
  (`resources/icon/game_icon.png/.ico`); `Desktop\The Squire's Adventure.lnk`
  runs Godot on this folder.

- **The music is in, in both games** (kid `20cbf55`, main `7691fc7`): the
  owner's picks Town A, Forest B, Dungeon A, Caves A, Desert A, Castle A,
  Mountain A (A = seed 3001, B = 3002), looped at ~-17.7 dB. Here they are the
  floor beds; in the main game `ambience_<kind>_kid.ogg`, for the Squire only.
  Review page: https://claude.ai/artifact/CtaiGzzqEudgocTXALEkne

## Still to do

**START HERE (written 2026-12-13):** nothing is half-done. The Squire's walking
work is finished and PUSHED in both repos (main `128f43f`, kid `41176ae`; suites
623 / 604). He has his own view in all eight directions, sword in his right hand:
`front` down-right, `front_w` down-left, `back` up-right, `back_w` up-left,
`front_s` straight down, `back_n` straight up (`ActorSprite.STRAIGHT_SLANT`).
Clip: https://claude.ai/artifact/6BRxwpHQatVNEMjnjCGnHN

Next, only if the owner wants it (ask, do not start unasked):
1. **Web version of this kid game on AWS**, for a child and two adults, ~8 h/week.
   Estimated $0-2/month (S3 + CloudFront free allowance, Cognito login,
   Lambda + DynamoDB cloud saves) against ~$30-40/month for streaming the Windows
   build from a g4dn.xlarge (~$0.84/h in Frankfurt incl. Windows). Work needed:
   Godot web export; the sound bank renders on threads (needs COOP/COEP headers
   or a single-threaded rework); saves move from user:// to the cloud. The AWS
   MCP server had no credentials configured in this session.
2. The swings seen from behind twist his body a little (owner has not objected).

alea: my headless ComfyUI (`game_comfyui.bat`, 127.0.0.1:8000) was started
2026-12-08 and may still be running; Comfy Desktop is closed. Never run both.
Tunnel: `ssh -f -N -L 8001:127.0.0.1:8000 alfredo@100.114.92.57`. Do not
`pkill -f` the tunnel pattern -- it kills the agent's own shell.

How the views were made (main repo `_comfyui_generated_assets/_squire_back_hands/`):
Klein edits on alea -> mirror if the sword landed in the wrong hand -> Wan walk +
swing (`comfy_walk.py queue ... --views ne --source ...`) -> BiRefNet mattes
(`birefnet_job/matte_job.py`) -> `make_sprite.py --view <v> --matted --walk/--attack
--span --loop-heights`. Pace: loop = steps in the clip x 0.55 body heights (the
down-right pace); count steps by which foot is forward, not by foot spread --
from behind the spread is foreshortened and halved the loops once (the wiggle).
Geometry: walking up-left his LEFT side faces the camera (shield nearest us).

Earlier log:

- **2026-12-12 (latest): straight-up view added** (main `128f43f`, kid `ae41e45`,
  suites 623 / 604): optional `back_n` (like `front_s`), the first walk-away still
  `squire_back_upleft_n9902m`. All eight walking directions now have their own
  view. Clip page updated. **Still NOT pushed -- ask the owner.**
- **2026-12-08: walk-away views redone** (main `5edca57`, kid `3de56c0`):
  the owner said up-left and up-right faced the wrong way. Now true half-turns:
  up-left `diag_upleft_n9924` (shield nearest us, sword far side), up-right the
  mirror of `turn180_upleft_n9911` (sword nearest us); loops 1.1 / 3.3 (the
  up-right clip has six steps). Also 2026-12-07: camera-facing `front_s` view for
  straight down, walk-away pace fixed (main `2ee5133`, kid `57098c9`). Suites
  622 / 603. Clip page updated. **Still NOT pushed -- ask the owner.**
  Open offers: a straight-up view; a web version of the kid game for AWS
  (estimated $0-2 a month vs ~$30-40 streaming a cloud PC).
  alea: my headless ComfyUI on 8000 (restarted 2026-12-08), Desktop closed.
- **2026-12-07: walk-away views DONE** (main `07035a0`, kid `7653e9e`, not pushed;
  suites 620 / 601): the old back view held the sword in his LEFT hand. New
  `back` (up-right) and `back_w` (up-left), all in main `_squire_back_hands/`.
  Clip on the same page updated. Push both with the rest on the owner's OK.
- Possible follow-ups the owner may ask for: the down-right swing twists his
  body round (offered a re-render); a `back_w` up-left view so the sword stays
  in his right hand walking away too (needs a Klein edit of the back still).
- **alea state:** Comfy Desktop got stuck after its 2026-12-06 package update
  (window open, server never started). With the owner's OK I closed it and
  started the headless `game_comfyui.bat` on 127.0.0.1:8000 (tunnel
  `-L 8001:127.0.0.1:8000`). That server is still running, idle. Before
  reopening Comfy Desktop, stop it -- never run both.
- This machine's WSL is capped at 12 GB (`C:\Users\alfre\.wslconfig`); a
  background job was reaped for low memory on 2026-12-06 while other Claude
  sessions ran heavy Python. Keep long waits short or in the foreground.

0a. **(DONE, see START HERE) the Squire accuracy pass** (owner, 2026-12-05: "the down
   right and down left are mixed up ... the animation should be more accurate";
   asked for all four of: sword in his right hand, feet matching the ground, a
   clearer swing, smoother turning). Committed, NOT pushed (main `59ea1c7`,
   kid `0815de7`, both suites green):
   - Directions: n9802 faces down-LEFT (I misread it); mirrored once
     (`_squire_turn_se`) for the east view. Fixed, filmed, checked against the
     ground scroll.
   - Feet: walks take `make_sprite --walk --span 4:39 --loop-heights 0.6`
     (his clip stood still 13 of 49 frames and two steps cover 0.6 of his
     height); back walk `--loop-heights 1.07`. `ActorSprite` reads `loop`.
   - Turning: `ActorSprite.TURN_SLANT` hysteresis; hero faces his target
     between swings (`EntityView`).
   - West views: table `front_w`/`back_w`, shown unmirrored. `front_w` = n9802
     as painted (sword in right hand).
   **Still to do, needs alea:**
   1. True down-right still with the sword in his RIGHT hand: Klein tries
      `_squire/squire_east_n9901..9904.png` (job waits for alea). Show the
      owner, pick, matte, cut as `front` (no mirror), then Wan walk
      (`comfy_walk.py queue ... --source <pick> --only squire --views se`).
   2. Clearer swing: new ATTACK prompt for "squire" in `tools/comfy_walk.py`
      (overhead chop forward). Render for the east pick AND for the west
      (`--source _squire/squire_turned_n9802.png`), matte, cut spans by
      motion, `--view front` / `--view front_w`.
   3. Optional: a `back_w` (up-left) view so the sword stays in his right
      hand walking away too.
   4. Film (`floor_show.tscn -- --depth 1 --class squire --turns`), update
      https://claude.ai/artifact/6BRxwpHQatVNEMjnjCGnHN, owner approves, mirror
      into this game, push both.

0. **DONE 2026-12-05, committed in both games but NOT pushed until the owner
   approves the clip** (https://claude.ai/artifact/6BRxwpHQatVNEMjnjCGnHN;
   main `be3f2ec`, kid `7ad7fd1`): new front still n9802, walk and swing span
   2:26, height 58; filmed with `floor_show.tscn -- --depth 1 --class squire
   --turns`. On approval: `git push` in both. The notes below are how it was
   made.
   **(was) the Squire turning fix** (owner, 2026-12-04: he looks the same walking
   down-left and down-right). Cause: his front picture faced straight out, so
   ActorSprite's westward mirror barely changes it. Fix in progress, **in both
   games** (main repo paths below):
   - New front still: Klein edit **n9802** of 4002/n9303, turned three-quarters to
     the lower right. I picked it (9801 barely turns the body, 9803 still faces
     out); the owner can still overrule -- page
     https://claude.ai/artifact/C1jPBCDxsNenquuhWfm1mD. It is staged as
     `_comfyui_generated_assets/squire_se_seed4002.png`; the old one is backed up
     as `_squire/squire_se_seed4002_facing_out.png`.
   - Wan clips on alea (Comfy Desktop, 127.0.0.1:8001, the only server running):
     **walk done** (49 frames). The **swing** (prompt 4fd7b7a9-...) was still
     rendering at hand-off and writes into the SAME folder,
     `output/walk/squire_se_s4002_n4002_turn`, as f_00050..f_00082.
     Manifest: `_comfyui_generated_assets/_squire_turn/manifest.json`.
   - A background job in the 2026-12-05 session (may have been cut off) was to:
     move frames 50+ into `output/walk/squire_se_s4002_n4002_attack_turn`
     (renumbered f_00001..), POST /free, matte the still
     (`matte_stills.py --gpu matte\turn squire_se_seed4002.png`) and both clips
     (`matte_job.py turn.txt`, lines `squire_se_s4002_n4002_turn 49` /
     `squire_se_s4002_n4002_attack_turn 33`) in `C:\Users\Alfredo\birefnet_job`,
     then copy frames (as fNNN.png) + `matte/` into
     `_comfyui_generated_assets/_squire_turn/<job>/` and the still matte into
     `_squire_turn/stills/`. **Check what got done before redoing anything.**
   - Then cut (Windows `python.exe`, height **58** like now):
     `make_sprite.py _squire_turn/stills/squire_se_seed4002.png squire 58 --view front --matted`,
     then `--walk _squire_turn/squire_se_s4002_n4002_turn`, then
     `--attack _squire_turn/squire_se_s4002_n4002_attack_turn --span A:B` (span
     from the per-frame mean difference from frame 0; see ART_PIPELINE.md).
     Re-cut `portrait_squire` from the new still too only if it looks better.
     The back (`squire_ne*`) stays.
   - Rescan, test, film him walking SE/SW and swinging
     (`floor_show.tscn -- --class squire`), show the owner, then copy the four
     `squire_se*` PNGs + `sprite_table.json/.tres` entries into **this** game,
     rescan, test (597) and push both repos.

1. **The music, for BOTH games** (owner, 2026-12-04: "play it in both games for
   the Squire"): loop each picked theme twice -- here as
   `resources/audio/music/ambience_<bed>.ogg` (replacing the dark beds), and in
   the main game as `resources/audio/music/ambience_<bed>_kid.ogg`, which its
   `AudioView.kid_bed` plays only while the Squire is the hero (`8a2de30` in the main
   repo, test `test_the_squire_gets_his_floor_theme_only_where_there_is_one`).
   All 14 renders are on alea, but alea kept dropping off the
   network on 2026-12-04 so they were not yet copied. Copy, review page, loop
   the picks (see above).
2. Maybe: the world art itself is still the original's dark stone in town and
   dungeons; the owner might want brighter, storybook ground and walls.

## (Done) Order for tomorrow

1. Collect the music (above), show the owner both seeds of each theme, loop the
   picks into the game.
2. **Kid-friendly in-game screens.** The HUD text (`scripts/view/hud_text.gd`),
   hotbar (`ui/hotbar_slot.gd`), bag and equipment (`ui/inventory_panel.gd`,
   `ui/item_grid_view.gd`), character sheet (`ui/character_panel.gd`), pause
   menu (`ui/options_panel.gd`), stash and vendor panels all still use the
   original's dark, square style. Restyle them like the start menu: Fredoka
   (`main_menu.gd::_font()`), rounded `StyleBoxFlat` panels with soft shadows,
   bright colours, big readable text. Drive each panel from a test before
   trusting it on screen (CLAUDE.md gotchas); check with
   `godot --path . res://scenes/main_menu.tscn --write-movie ...` or the
   run-arpg driver.
3. **Desktop shortcut with its own icon**: make a kid icon (e.g. from
   `resources/sprites/portrait_squire_se.png` on a bright round badge), set
   `config/icon` and `windows_native_icon` in project.godot, and create a
   Windows shortcut that runs `godot --path <this folder>` (the original game's
   shortcut is the pattern; see the original repo's NOTES.md).
4. Commit and push to cursorcanis/kid-friendly-game after each step.

## Update 2026-12-04 morning

- **All 14 kid themes finished** (guard log: "03:16:02 all done"), in alea's
  `Documents\ComfyUI\output\music\kid_*_xl_*.mp3`.
- The owner updated Comfy Desktop; it now serves on alea **127.0.0.1:8001**
  (ComfyUI 0.47.0, the latest release). My headless server on 8000 was stopped
  so only one server uses the card. Tunnel `-L 8001:127.0.0.1:8001`; the guard
  and the original repo's alea_watchdog.py still assume 8000 -- update them
  before reuse.

## Notes

- alea's ComfyUI dies every few hours with an access violation; the original
  repo's `tools/alea_watchdog.py` (and this guard) restart it. Batch by model and
  POST `/free` between model types.
- The pavlina iMac cannot run these models (a Klein job froze it, 2026-12-03).
- Keep everything kid-safe: no skeletons, gore, skulls, slime or grim words.
