# Handoff: The Squire's Adventure (kid-safe copy)

Preliminary, written 2026-12-04 just after midnight in case the session's usage
runs out overnight. Start here next session in **this folder**
(`C:\Users\alfre\Desktop\_desktop\_projects\_kid_safe_game`).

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

## Notes

- alea's ComfyUI dies every few hours with an access violation; the original
  repo's `tools/alea_watchdog.py` (and this guard) restart it. Batch by model and
  POST `/free` between model types.
- The pavlina iMac cannot run these models (a Klein job froze it, 2026-12-03).
- Keep everything kid-safe: no skeletons, gore, skulls, slime or grim words.
