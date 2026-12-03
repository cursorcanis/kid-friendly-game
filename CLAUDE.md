# The Squire's Adventure: the kid-safe copy

This folder is a **kid-safe copy** of the Isometric ARPG (copied 2026-12-04 from
`_diablo_style_claude_generated_game` at `8f36723`). It has its own git history.
What differs from the original:

- **One hero, the Squire** (a 7-year-old with a wooden sword and a bin lid):
  `class_table.tres` holds only him; `ClassTables.DEFAULT_CLASS` is `squire`. He
  has 200 life and every monster has 70% life / 60% damage.
- **Nothing grotesque**: `KidSkins.applies()` is always true, so every monster
  draws as its friendly stand-in (goblin, toad, monkey, frost imp, boar, storm
  sprite, bear) and the cartoon hurt/defeat sounds always play. The original
  monster art, the other three heroes and the desert bones are **deleted**, not
  just hidden. Grim names were renamed (affixes, items, monsters, the HUD).
- **A storybook start menu** (`scripts/view/ui/main_menu.gd`): sky, sun, clouds,
  hills, a bouncing rainbow title in **Fredoka** (`resources/fonts/`, SIL Open
  Font License, `OFL.txt` beside it), rounded Play / Keep Playing / Bye buttons.
  The seed box is hidden.
- **Its own name, "The Squire's Adventure"**, so its saves and settings live in
  their own user folder, apart from the original game's.

**Rule for anything added here: it must be kid-safe.** No skeletons, gore, skulls,
slime-vomit or grim words. New monsters need a friendly look; new text a friendly
name.

---

# CLAUDE.md

Working context for this project. [ARPG_SPEC.md](ARPG_SPEC.md) is the
specification; this file records how to actually run things and what has already
bitten us.

**Status: Phases 1-6 complete and pushed. Phase 7 (Shell) is built and verified
on screen — town hub, vendor, stash, save/load, minimap and options all work.
Profiling found the static tile layer costing ~90% of the frame, and section
4.1's `TileMapLayer` replaced it: depth 25 went from 14.18 ms to 1.56 ms a
frame. The main menu now exposes class choice, so all three of section 4.4's
classes are reachable and a saved class survives a reload. Section 4.8 is
closed: orbs, a hotbar with cooldowns, and every input -- including the mouse --
through a named action. Section 4.5's bag can be rearranged by dragging, which
is what finally gave `Inventory.move()` a caller. The Warden has a kit rather
than a single button: Tremor and Executioner were converted from passives, and
the hotbar now says `far` when the armed skill cannot reach the target.
Dying now costs the floor rather than the whole
descent: `World.return_depth` sends the portal back to where the player fell.
The balance probe's "could not
reach the stairs" turned out to be a fixed 12s travel budget rather than
difficulty, and measuring the route instead took all three classes from depth
4/5/4 to depth 8. That stall on floors 5-8 was the bot never
catching anything: `World.request_attack` set the target without clearing the
path in flight, so a new order did nothing until the walk to the old one
finished. Fixing it, and committing the bot to a target, took stalled floors
from 15 to 3. The depth-4 "cliff" was
the first boss floor (`depth % 4 == 0`) against a bot that stood in every
telegraphed special; teaching it to step out took the Warden and Emberwright to
2 deaths across all 24 floors and the Kestrel from depth 4 to 8. The stalled
floors that remained were not difficulty and not the bot: dodging a boss special
froze its wind-up forever (so a dodged boss was disarmed for the rest of the
fight), and an actor stopped half a tile over a boundary rounded onto the wall
beside it and became untargetable. Abandoned floors went 22 of 90 to 9, and
nothing now stalls on something it cannot reach. Section 4.9's gloom and
firelight are wired up and drawn. The balance pass has made three changes, all
validated at 48 paired seeds (see "Balance" below): two repairs of the
`life_regen_percent` defect, and the design decision that closed the pass. The
Kestrel's remaining gap went to dodge, which its tagline promises
(`AGILITY_DODGE_PERCENT` 0.5 → 0.8), rather than to its life pool. The
residual spread is **accepted**, which amends the target from "equal depth" to
"comparable depth". **Phase 7 is closed.** The 120s floor timeout has been measured and **never
binds** -- 120s and 300s give byte-identical results at 48 seeds -- and the
`abandoned` column counts the floor each descent gave up on, not stalls.**

**Outdoor world (2026-11-14):** the descent runs in bands of four floors,
each ending on its boss: forest 1-4, dungeon 5-8, desert 9-12, dungeon 13-16,
repeating (`Dungeon.BANDS`, `OutdoorGen`). See NOTES.md, "The outdoor world".
The 48-seed tables below predate the bands; re-measured on the bands 2026-11-15 (48 seeds, cap 10, stand-and-trade bot) the medians did not move -- Warden 8.0 / Emberwright 8.0 / Kestrel 4.0 -- see "Balance".

**Painted art (2026-11-05):** every class and monster draws as a painted
sprite, front and back views, every seed the owner's pick (see "Art" below and
ART_PIPELINE.md).

**Phase 8 (sound) is built, awaiting review.** Every sound effect is synthesized at
startup from `resources/audio/sound_bank.tres`; the only audio files are the
five music loops in `resources/audio/music/` (2026-11-15). See
"Audio" below and NOTES.md, "Phase 8: sound, all of it generated". First
listen on 2026-11-03 replaced the noise beds with music and the snare-like hits
with a swept-filter clank (armed) and punch (unarmed); the user approved them,
and all of the new sounds, by ear on 2026-11-04. The deferred list was cleared on 2026-11-04: settings
persist, the vendor, stash, bag and menu have sound, and the player has
footsteps.

## Engine

**Godot 4.7.1 stable** (`4.7.1.stable.official.a13da4feb`), installed via
`winget install GodotEngine.GodotEngine`. Pinned — ARPG_SPEC.md §2 says do not
upgrade mid-project without flagging it.

WinGet could not create its own `godot` alias (that needs admin rights), and the
packaged exe carries the version in its filename. So there is a hand-written
shim at `%LOCALAPPDATA%\Microsoft\WinGet\Links\godot.cmd` that resolves whatever
`Godot_v*_win64.exe` is installed. That directory is already on the user PATH.
**If `godot` stops resolving after an engine upgrade, check that shim first.**

## Commands

All verified working on this machine.

```bash
# Run the game. This opens the MAIN MENU (scenes/main_menu.tscn), not the game.
godot --path .

# Straight into the game, skipping the menu: resume the save if there is one,
# otherwise a new Warden on seed 1337 -- exactly how a launch behaved before
# the menu existed. `--profile` implies this, so the profiling commands below
# are unchanged.
godot --path . -- --skip-menu

# Open the editor
godot --editor --path .

# Full test suite, headless. Exits non-zero if any test fails.
godot --headless --path . -s addons/gut/gut_cmdln.gd -gdir=res://tests -gexit

# Type/parse check a single script. This is the closest thing GDScript has to
# `tsc --noEmit` -- it honours the warnings-as-errors settings below.
godot --headless --path . --check-only --script res://scripts/view/main.gd
```

## Type discipline

GDScript has no compile step, so ARPG_SPEC.md §6's static typing rule is
enforced through `project.godot` instead: `debug/gdscript/warnings/` sets
`untyped_declaration` and the `unsafe_*` family to `2` (error).

Verified: an untyped `var x = 1` fails `--check-only` with
`Parse Error: Variable "x" has no static type. (Warning treated as error.)`
and exits 1.

**`gdscript/warnings/exclude_addons=true` must stay set.** GUT is third-party
and is not fully typed; without that flag the addon itself fails the build and
nothing runs.

## Addons

Both are dev tooling and ship in neither the game nor the export.

| Addon | Version | Purpose |
|---|---|---|
| `addons/gut` | 9.7.1 | Test framework. Tests live in `tests/`, named `test_*.gd`, extending `GutTest`. |
| `addons/godot_ai_bridge` | 0.1.0 | Editor-side half of godot-mcp. Opens a WebSocket on **6550**. |

Enabled via `[editor_plugins]` in `project.godot`.

## godot-mcp

The MCP server lives **outside** this repo at
`C:\Users\alfre\.local\share\godot-mcp` (built from
`github.com/alexmeckes/godot-mcp`, `npm install && npm run build`). Wired up in
[.mcp.json](.mcp.json).

Note the npm package literally named `godot-mcp` is a **different, unrelated
project**. Do not `npm i godot-mcp` expecting this one; the correct package name
is `@genai-gametools/godot-mcp`.

For live editor tools (`godot_connect`, `godot_editor_*`) the Godot editor must
be **open** with the AI Bridge plugin enabled. File-based tools work without it.

`.mcp.json` contains absolute paths for this machine. Anyone cloning this repo
will need to rewrite them.

## Gotchas already hit

- **Git Bash vs Windows paths in hooks.** `pwd` returns `/c/Users/...` but hook
  payloads carry `C:/Users/...`, and `godot.exe` cannot read the former.
  `.claude/hooks/verify_gd.sh` converts with `cygpath -m` up front. An earlier
  version silently exited 0 on every edit because the prefix match never fired —
  a gate that always passes looks exactly like a gate that works. If you touch
  that hook, re-run its failure tests in
  [.claude/hooks/README.md](.claude/hooks/README.md).
- **`ERROR: 1 resources still in use at exit`** on `--editor --quit` is the AI
  Bridge's WebSocket server not releasing on a forced quit. Exit code is still
  0. Benign; editor-quit only, never during tests or gameplay.
- **Cloning GUT's full repo fails on Windows** with `Filename too long` in
  `test/resources/`. Use a sparse checkout of `addons/gut` only.
- **A new `class_name` is invisible to `--check-only` until the project is
  rescanned.** It reports `Could not find type "X"` for a type that is
  perfectly valid. Run `godot --headless --path . --editor --quit` to refresh
  the global class cache. `verify_gd.sh` now detects that specific error and
  rescans-and-retries once by itself, so the hook no longer cries wolf every
  time a class is added — but a genuine typo still fails on the second pass.
- **A test file that fails to parse is skipped, and the suite still passes.**
  GUT logs the `SCRIPT ERROR` and moves on, the run exits 0, and the only sign
  is that the test count did not go up. `tests/test_hud_text.gd` was first
  written passing `Dictionary` values straight to `assert_eq`, which the
  warnings-as-errors settings reject ("requires the subtype Variant"), and 11
  tests vanished from a green run. **After adding tests, check the "Passing
  Tests" count moved**, or run the file alone with `-gtest=res://tests/<file>.gd`.
  Assign a dictionary value to a typed local before asserting on it.
- **A recording tool once saved its throwaway character over the owner's
  game.** The game saves whenever its window is closed (by design), and the
  `tools/*_show.tscn` recordings open a real window on the owner's desktop for a
  minute or so. On 2026-11-14 one was closed mid-recording and seed 2 / depth 9
  replaced the owner's save, which had no backup. Recording worlds are now
  passed as `GameStart.request(world, true)` and `main.gd::_save()` refuses
  them, by every route. **A new tool that hands a world to main.tscn must pass
  `true`.** Back up `%APPDATA%\Godot\app_userdata\Isometric ARPG\savegame.json`
  somewhere that survives (not the scratchpad) before anything that runs the game.
- **GUT's comparison assertions are `assert_lte` / `assert_gte`,** not
  `assert_le` / `assert_ge`. The wrong name is a parse error, not a silent
  no-op, so the suite catches it — but it costs a round trip.
- **`World.step()` descends on its own** the tick the player stands on the
  exit, and registers a death at the top of the *following* tick. Anything
  driving the simulation from outside (a bot, a test) must not also call
  `descend()` — that silently skips a floor — and must step once more after
  life hits zero before reading `player_deaths`. Both cost real time in
  `tools/bench_balance.gd`; see NOTES.md.
- **`hero.attack` is the weapon, not the character's damage.**
  `Hero._build_attack` copies the weapon's damage range and its haste-adjusted
  cooldown and stops. Flat added damage, the DAMAGE_PERCENT bucket and Might's
  melee contribution are all applied later inside `Damage.resolve`, and the
  non-physical flat rolls land as *separate rider hits* from
  `World._apply_elemental_riders`. So anything judging an item by reading
  `hero.attack` is blind to most of what the item does — every FLAT_* roll,
  every DAMAGE_PERCENT roll, and by extension every RESIST_* roll on the other
  side. The balance probe scored gear that way and quietly stopped finding
  upgrades around depth 5; `tests/test_progression.gd` pins the invariant.
- **A monster that is off cooldown and out of reach keeps its swing.**
  `Combatant.start_cooldown()` runs inside `strike()`, so nothing charges while
  an attack is merely *unavailable* — the monster holds it and lands it on the
  first tick the player is back in range. Combined with there being no
  projectile and no wind-up anywhere in `scripts/sim/` outside `BossRules`,
  every attack in the game resolves in the tick it is declared. **Moving between
  swings therefore delays damage rather than avoiding it**, which is why the
  balance probe's `--kite` bot changes how long a fight takes and not what it
  costs. `tests/test_combat.gd` pins this; read the note there before adding a
  wind-up to anything.
- **A wall can only ever cover a 9x14 px corner of an actor.** Worth knowing
  before anyone proposes rebuilding the renderer around per-actor y-sorted
  nodes: walls are lifted 14 px out of a 32 px-tall diamond, so only the two
  side-adjacent tiles overlap an actor at all and the diagonal overlaps
  nothing. `OccluderView` handles those two; see NOTES.md for the arithmetic.
- **`PanelContainer`'s panel style is transparent in the fallback theme.** A
  panel converted from a hand-drawn `Control` shows the game straight through
  it until a `StyleBoxFlat` is set on `theme_override_styles/panel`.
- **Connect a button to `_activate.bind(row)`, never to a lambda closing over
  the loop variable.** The lambda captures the variable, not its value, so every
  button in the loop ends up activating the last row.
- **Hit-test `_gui_input` against the event's position, never the live
  cursor.** `OptionsPanel` read `get_local_mouse_position()`, which is the same
  point for a human and a different one for a synthetic click: `driver.ps1`
  posts the button event without the cursor reliably standing there when the
  frame is handled. The panel found no row under the cursor, declined the
  event, and let it fall through to `main.gd` — so clicking a pause-menu row
  did nothing *and* walked the character across the floor with the menu open.
  It cost most of an afternoon because it presents as the driver being
  inaccurate. `InputEventMouseButton.position` is already control-local inside
  `_gui_input`; use it. `tests/test_shell.gd` and `tests/test_main_menu.gd`
  now drive both panels by synthetic event, which is only possible because of
  this. `tests/test_inventory.gd` drives `InventoryPanel` the same way.
  **`StashPanel` and `VendorPanel` were still carrying this bug** and were fixed
  after the fact — they were the only two panels no test had ever clicked, which
  is not a coincidence: reaching the shop by hand needs gold and a loaded bag, so
  the panel that was hardest to exercise is the one that kept the defect. When
  adding a panel, drive it from a test *before* trusting it on screen;
  `tests/test_town_panels.gd` is the pattern. Note that `_process` hover and a
  cursor-following tooltip should keep polling the live cursor — only a click has
  a position of its own.
- **A method whose name matches a parameter's is a parse error, not a shadow
  warning.** `ItemDrag` had an accessor `item()` and three functions taking an
  `item` parameter; the error reads "The local function parameter ... is
  shadowing an already-declared function", pointing at the parameter rather than
  at the accessor. Renamed to `held_item()`. Worth knowing before naming any
  getter after the noun it returns.
- **`push_input` in a headless test needs the root viewport sized first, and
  even then only delivers to the left half.** The headless root is **64x64**, so
  every pushed point outside it is outside the *window* and the GUI drops it
  before asking any control. Set `get_tree().root.size = Vector2i(1280, 720)`.
  After that, presses land up to **x=640** and are dropped from x=700 on, while
  y is fine to at least 600 — measured, not guessed. The event simply never
  arrives, so a test aimed past the limit asserts against a control that was
  never touched and blames the control; `tests/test_inventory.gd` asserts the
  point is deliverable rather than pushing into the void, and places its panel
  at (100, 60) so the equipment column stays inside the limit.
- **The first synthetic keypress after `driver.ps1 launch` is unreliable.** A
  sequence that opens a panel with `key` and then clicks inside it will click
  the *floor* instead when that key is lost — which presents as the panel
  ignoring the click, and cost most of a session. Spend a throwaway key on a
  harmless toggle first (`key c` twice), and screenshot the panel before aiming
  at anything inside it.
- **A synthetic keypress that does nothing may mean the desktop is locked, not
  that the binding is wrong.** `CopyFromScreen` throwing "The handle is invalid"
  and `key` silently not landing are the same condition, and the screenshot
  failure is the louder of the two — check `shot` before debugging an input
  path. Test with a bare 100x100 `CopyFromScreen`; if that throws, nothing about
  the game is at fault.
- **An enum named after a built-in class silently loses to it.** `enum Button`
  in `main_menu.gd` parsed fine, and then every `func f(b: Button)` resolved
  `Button` to Godot's *node* class instead of the enum — reported as
  `argument 1 should be "Button" but is "MainMenu.Button"`, which reads like
  the enum is wrong rather than the name being taken. Renamed to `Action`. The
  same trap is waiting on `Label`, `Timer`, `Range`, `Skeleton` and friends.
- **The verify hook runs a whole suite per edit, so quick edits run suites
  concurrently.** Anything a test writes to a fixed `user://` path is shared
  between them: `test_shell.gd` failed "the save did not load" because another
  run's `after_each` deleted its file between save and load. Test files now carry
  the process id. A test that writes to disk must do the same.
- **`JSON.parse_string` on malformed input pushes an engine error,** and GUT
  reports any engine error as a failed test even when the code under test
  handles it exactly as designed. Test the malformed-save path at the
  dictionary level (`SaveGame.restore({...})`, as `test_shell.gd` does) rather
  than by writing broken JSON to a file.
- **`assert_almost_eq` cannot compare `Color`.** It compares with `>=`, which
  Color does not define, so the test fails as an "Unexpected Error" naming an
  invalid operator rather than as a readable assertion failure. Compare the
  channels as floats — `tests/test_tile_atlas.gd::assert_colour` does. Note that
  an atlas is `FORMAT_RGBA8`, so 0.44 reads back as 112/255 = 0.4392 and the
  tolerance has to clear one 8-bit step.
- **PowerShell blocks `driver.ps1` under the default execution policy.** Running
  it from the agent's shell fails with `running scripts is disabled on this
  system`. Pass `-ExecutionPolicy Bypass` to `powershell.exe` alongside
  `-NoProfile`. Godot itself is on PATH and needs no such flag, so this only
  bites the driver.
- **`godot` is reachable from WSL as `powershell.exe -NoProfile -Command ...`.**
  CLAUDE.md's older note that it "does not resolve in the Bash tool" is about a
  bare `godot`; going through `powershell.exe` works and is how this session ran
  the suite, the type checks and the profiler.
- **`Camera2D` + `physics_interpolation`.** Godot forces the camera into
  physics process mode and interpolates its transform itself. Set its position
  from `_physics_process` using the raw tick position, never from `_process`.
  `process_callback = 0` is set explicitly in `main.tscn` so the mode is
  declared rather than overridden with a warning.
- `physics/common/physics_interpolation=true` is set in `project.godot` and the
  game now renders and runs at a steady 60 fps / 16.67 ms. A screenshot cannot
  prove interpolation *smoothness*, so treat that specific claim as unproven.
- **Run the game through the `run-arpg` skill, not by hand.** Every naive way of
  launching and capturing it on this machine fails silently rather than loudly:
  the `godot.cmd` shim makes `Start-Process -PassThru` return cmd.exe instead of
  the game, `SetForegroundWindow` no-ops from a background process, and
  activating the window under the cursor injects a phantom click that makes the
  character walk off on its own. All three produce output that looks like a
  broken game rather than a broken harness. The driver and its SKILL.md carry
  the fixes and the full diagnosis.
- **`godot` does not resolve in the Bash tool** — it is a `.cmd` shim on the
  Windows PATH, so Git Bash reports `command not found`. Use the PowerShell tool
  for anything that invokes Godot.
- **Input map keycodes are bare integers, and a wrong one binds silently to the
  wrong key.** `save_game` sat on 4194332 (`KEY_F1`) while the options panel
  advertised F5 (`KEY_F5` is 4194336), so the documented key did nothing and an
  undocumented one saved. Nothing catches this but pressing the key. The options
  panel now derives its labels from the InputMap rather than repeating them, and
  `tests/test_shell.gd` pins the bindings — extend that list when adding an
  action, do not hand-write a key name in the UI.
- **The game no longer outlives a tool call.** The sandbox reaps it, so
  `driver.ps1 launch` and every capture must run in the *same* PowerShell call.
  A launch that is never `stop`ped also leaves an instance behind that the next
  `launch` will find instead of a fresh one — kill strays first, or you will
  screenshot a minutes-old run and read it as the game ignoring your input.
- **`depth % 4 == 0` is a boss floor, and a boss is a different kind of floor.**
  `BossRules.FLOORS_PER_BOSS` is 4, so depths 4 and 8 carry a boss with 1.6x
  damage, 9x life and a telegraphed special worth another 1.8-2.8x. Neither
  composition nor pack count changes at 4 — `min_area_level` puts the next
  archetype at 5 and `pack_count()` gives 4 packs at area levels 1 through 4 —
  so a difficulty jump there is the boss and nothing else. Before reading depth
  4 or 8 as a scaling problem, check whether the boss is what moved.
- **A telegraphed special is a mechanic, not damage.** `World._resolve_special`
  misses outright past `BossRules.SPECIAL_RADIUS`, and the floor is painted to
  say so. Anything driving the game that cannot walk out of it — a bot, a probe
  — is not measuring the fight the player is in, and will report the first boss
  floor as a cliff for every class.
- **An order that sets intent without clearing the path does nothing until you
  arrive.** `World.request_attack` set `_target` and returned;
  `_step_player_intent` re-paths only while the player is idle, so a new attack
  order was ignored until the walk to the *previous* target finished. Clicking a
  second monster mid-walk kept walking to the first. `request_move` had always
  replaced the path immediately — the two orders simply did not have the same
  contract, and only a bot switching targets ten times a second made it visible.
  `tests/test_combat.gd` pins both halves now. When adding an order, decide
  explicitly what it does to the path in flight.
- **`life_regen_percent` is not comparable between classes.** It multiplies
  `max_life`, so absolute recovery is `base_life x pct` and the same percentage
  buys a small-pool class less. The original 2.5 / 2.0 / 1.6 against pools of
  130 / 96 / 88 expressed an intended 1 : 0.80 : 0.64 and delivered
  1 : 0.59 : 0.43 — the percentage amplified the pool spread instead of being
  independent of it, and `--burst` found that to be the largest single term in the
  class death-rate spread. **Convert to life-per-second before comparing two
  classes or changing one.** Both the field's doc comment and the header of
  `class_table.tres` now say so.
- **A `FloorRow` accumulates across attempts, so anything summed per tick is
  contaminated by the death rate.** A floor retried three times contributes three
  attempts to one row, and a retry only happens because the last attempt failed —
  so a class that dies more *measures* as more pressed for reasons downstream of
  dying. `--crowd` and `--pull` therefore record the **first attempt only**
  (`_attempt_index`), which is unbiased because every floor contributes exactly
  one attempt whatever its outcome. Filtering afterwards to cleared or death-free
  floors is *not* a fix — it swaps the bias for survivorship, and that proved the
  more misleading of the two. Two sessions' worth of conclusions died here. The
  main table's `took/s` still pools attempts and was left alone on purpose, so its
  cross-session values stay comparable; read it as an upper bound.
- **Count monster deaths by disappearance from `living_monsters()`, never by
  `target_died` on a combat event.** One death flags the `died` bool on several
  events — `_report_status_damage` emits one per damage type and puts it on each —
  and the event-based count came in 44% low for the Emberwright, inverting the
  kill-rate ordering of the three classes. The check that catches it: on a floor
  cleared without dying, kills must equal the floor's population.
- **Every `world.step()` in the probe goes through `_step()`.** `--pull` samples
  each tick, and the waking happens while *walking* — so an instrumented combat
  loop with bare `world.step()` calls in the travel, loot and respawn helpers
  measures aggro inflow with the bot standing still, which is near zero by
  construction. If you add a stepping site, route it through the helper. The
  check that it has not perturbed the run is the floors/deaths columns, which
  must reproduce exactly.
- **"Damage landed" in `World.events` is three different things.** A swing, an
  elemental rider (one swing emits an event per elemental flat-damage type), and
  a status report (`_report_status_damage` stands in for half a second of damage
  over time with one event). The view only draws them so it never cared;
  anything *counting* them must read `CombatEvent.kind`, or the hit rate
  inflates and the mean hit deflates, and a burning character reads as being hit
  twice a second for 1-3. `tests/test_combat.gd` pins all three tags — a new
  emission site that forgets to set `kind` defaults to `SWING` silently.
- **A "nothing is happening" detector must not count healing as something
  happening.** The probe's stalemate check was written `life_after !=
  life_before`, and life regen lands a whole point every ~30 ticks while below
  max — so the timer reset forever and the branch was dead code. Every stalled
  floor burned the full 120s and reported "timeout". Compare with `<`, not `!=`.
- **A fixed travel budget in the bot reads as a difficulty cliff.** The balance
  probe gave every walk 12 simulated seconds, which buys `12 x speed` tiles —
  51.6 for the Warden, 61.2 for the Kestrel — while `_place_stairs` puts the exit
  in the room *furthest* from the entrance on a 56x56 floor. So the mandatory
  walk was the longest one, and it expired as a function of floor size and class
  speed. It reported "could not reach the stairs on depth 1" for the two slower
  classes on a map the Kestrel crossed comfortably, and that was read as the
  slower classes being too weak for floor one. `_travel_budget()` now measures
  `Actor.remaining_path()` instead. Before believing any probe row, check whether
  the bot's own limits could have produced it.
- **`Select-Object -First N` kills the upstream pipeline,** so
  `godot ... | Tee-Object -FilePath f | Select-Object -First 30` writes a
  30-line `f` and silently discards the rest of the run. A "before" capture taken
  that way looks complete and is not. Tee to the file in one call and filter the
  file afterwards, or put `Select-Object` before the `Tee-Object`.
- **The player walking off on its own during a driver run is a person's real
  clicks, not the game.** Whoever owns the machine may be using it, possibly
  through Chrome Remote Desktop, while the driver pins the game topmost over
  their terminal. A low-level mouse hook showed those presses as *hardware*
  input, and the game received every one. `driver.ps1 stop` now ends with a
  `guard:` line. On `WARNING`, do not trust frames of a moving scene taken after
  the first listed press. See NOTES.md, "Resolved: unrequested clicks".
- **`CopyFromScreen` throwing "The handle is invalid" is the desktop, not the
  code.** A lock screen or a disconnected monitor ends screen capture and
  synthetic input while `driver.ps1 hud` still reports a healthy 1280x720
  window. Check the session before debugging the driver.

## Profiling

```powershell
# Simulation cost per tick, headless, across depths and forced entity counts.
godot --headless --path . --script res://tools/bench_sim.gd

# Park a save on a deep floor so the game launches straight into a busy level.
godot --headless --path . --script res://tools/stage_floor.gd -- 25

# Balance: a bot plays the descent and reports what each floor costs.
# The optional argument is the deepest floor to attempt. Deterministic, so the
# numbers are reproducible; ~20s for depth 8.
godot --headless --path . --script res://tools/bench_balance.gd -- 8

# ... and why a floor stalled: dumps the player, every monster left, and
# whether the pathfinder can reach each one, at the moment a floor is called a
# stalemate. This is what found both of the bugs above; a row marked `*` in the
# table says only *that* a floor was abandoned.
godot --headless --path . --script res://tools/bench_balance.gd -- 18 --why

# Widen the sample. Three seeds is enough to see a cliff and not enough to
# believe a difference: the Emberwright's depth read 8 across three seeds and
# 14 across twelve.
godot --headless --path . --script res://tools/bench_balance.gd -- --seeds 12

# The bot steps out of a pack between its own swings instead of standing in it.
# Off by default, because every number written down in NOTES.md was measured
# without it. Always report which bot produced a table -- the run prints it.
godot --headless --path . --script res://tools/bench_balance.gd -- --seeds 12 --kite

# Why the character is or is not keeping up: bag occupancy, loot walked over and
# left where it lay, how many carried items were tried and rejected, and the
# bot's own power against what the monsters have scaled to. This is what found
# the scoring bug -- the `worn` column going to 0.0 said only *that* the bot
# stopped upgrading.
godot --headless --path . --script res://tools/bench_balance.gd -- 10 --seeds 3 --gear

# What `took/s` is made of: attackers in reach on an average combat tick, how
# many are awake, the share of ticks swarmed by three or more, swings landed per
# second, the mean swing, the share of damage that was not a swing at all, and
# the dodge chance. `took/s` says only *that* one class bleeds faster; this tells
# "more of them reach it" apart from "each hit is bigger".
godot --headless --path . --script res://tools/bench_balance.gd -- 10 --seeds 12 --crowd

# Why `awake` differs between classes: ground covered, monsters woken per minute
# and per 100 tiles walked, and how long the average monster stays awake. `awake`
# is a stock, so this says whether it is filled faster or drained slower. Sampled
# on every tick, not just combat ticks. Read the `cleared only` line, not the
# table -- an abandoned floor skips the empty walk to the stairs and inflates
# pulls per tile for a reason that is not about the class.
godot --headless --path . --script res://tools/bench_balance.gd -- 10 --seeds 12 --pull

# The tail rather than the average: worst damage in any 1s and 2s window as a
# share of the life pool, how much of a floor is spent below a quarter and a tenth
# of it, and how much healing is actually realised. This is what found that deaths
# are attrition and not bursts. Read `at full` and `regen below full`; `net
# drain/s` is confounded by deaths and says so on the line.
godot --headless --path . --script res://tools/bench_balance.gd -- 10 --seeds 12 --burst

# Frame time. --novsync is not optional for a real number (see below).
# --profile skips the main menu on its own; a profiling run cannot click Begin.
godot --path . --quit-after 600 -- --profile --novsync
```

**Always profile with `--novsync`.** With vsync on, every scene reports a
multiple of the refresh interval, so a floor with 300 fps of headroom and one
that barely makes 60 read identically. Worse, an **occluded** window gets
throttled by DWM: running the game from the agent's terminal, where it sits
behind the console, produced a reproducible 21 fps at depth 25 that all three
metrics agreed on and that was pure measurement artifact. The same scene with
vsync off renders in 13.5 ms. `driver.ps1` avoids this by pinning the window
topmost; a bare `godot --path .` does not.

Measured on this machine: the simulation costs 0.27 ms/tick at 43 aggro'd
monsters and 2.1 ms at 250, so it is never the constraint. A monster costs
~28 us to draw. The static tile layer used to cost ~12 ms/frame and now costs
almost nothing — see the performance notes below.

## Performance notes

- **The static tile layer was ~90% of the frame, and `_draw()` running once is
  not the same as it costing nothing.** `WorldView` only re-ran `_draw()` when
  the grid was bound, but Godot replays the canvas item's *command list* every
  frame — so a 56x56 floor re-issued ~3136 `draw_colored_polygon` calls 60 times
  a second whether or not anything changed, and there was no viewport culling,
  so ~85% of them were off screen. That was 12 ms of a 16.67 ms budget.
  **Fixed** by section 4.1's `TileMapLayer` (`TileAtlas` + `WorldView`), which
  batches into a mesh and culls by viewport. Same staged floors, vsync off:

  | floor | monsters | mean before | mean after | 1% low before | 1% low after |
  |---|---|---|---|---|---|
  | town | 0 | 1.67 ms | 0.68 ms | 3.70 ms | 8.49 ms |
  | depth 25 | 43 | 14.18 ms | 1.56 ms | 20.42 ms | 4.11 ms |
  | depth 45 | 48 | 12.81 ms | 2.15 ms | 23.75 ms | 4.99 ms |
  | depth 65 | 48 | 12.06 ms | 2.14 ms | 21.67 ms | 4.68 ms |
  | depth 90 | 41 | 8.99 ms | 1.70 ms | 19.02 ms | 5.50 ms |

  Entities were never the problem (~28 us each); do not optimise `EntityView`.
- **The town's 1% low "regression" in that table (3.70 → 8.49 ms) was sample
  noise, not a hitch.** At ~1,400 fps a 600-frame run lasts half a second, so its
  1% low is the mean of 5 frames. Measured over 8,000 frames it is 3.87 ms, and
  the tile layer's mesh build happens in frame 0, which the warmup drops.
  **Profile a fast scene with a larger `--quit-after`** (8000 for the town), or
  the 1% low is mostly whatever the OS did during that half second.
- **Godot anchors an isometric cell half a tile away from where `Iso` does.**
  `map_to_local` on a DIAMOND_DOWN tileset returns `Iso.tile_to_world(t) +
  (TILE_W/2, TILE_H/2)` — the basis vectors match exactly, only the origin
  differs, at every coordinate including negatives. `TileAtlas.align_to_iso()`
  translates the layer to reconcile them, and
  `tests/test_iso.gd::test_tile_map_layer_agrees_with_iso_projection` pins it.
  Without that the floor renders half a tile off from every actor standing on
  it, with no error raised anywhere.
- **`draw_polyline` is the expensive call in the tile view.** A 56x56 generated
  floor is 3136 tiles; an antialiased outline per floor tile and per wall top
  cost roughly a third of the frame and put the game under 40fps. Both were
  removed. Before adding any per-tile outline back, measure it.
- **Do not emit a combat event per tick of anything.** Damage over time did, and
  a single burning creature produced a floating "1" three times a second — a
  visible column of rising ones, and 43fps in a staged fight. Status damage is
  applied every tick but *reported* every half second. Any future per-tick
  effect wants the same treatment.
- **GDScript charges heavily for method calls on hot paths.** The 500-level
  invariant sweep went from 69s to 5s without changing a single algorithm's
  complexity — the wins were hoisting `TileGrid.get_cell`/`is_walkable` into
  `PackedByteArray` lookups and not re-allocating a full-grid mask per region.
  If generation feels slow, look for per-cell method calls before rewriting the
  algorithm.

## Content data

Item bases and affixes are `.tres` under `resources/`, per ARPG_SPEC.md §3:

| File | Holds |
|---|---|
| `resources/affixes/affix_pool.tres` | Every rollable affix, incl. legendary powers |
| `resources/items/item_bases.tres` | Every item base |
| `resources/classes/class_table.tres` | The three classes and all 36 skills |
| `resources/monsters/monster_table.tres` | Every monster type and both bosses |

**Enums serialise as raw integers in `.tres`.** `stat = 5` is `ARMOR`; `stat = 4`
is `MAX_LIFE`. A wrong number loads perfectly and modifies the wrong stat, and
nothing at runtime will tell you. The mapping is written at the top of each
file, and `tests/test_items.gd` enforces that every member of an affix `family`
agrees on its `stat` and `kind` — that consistency check is the only thing that
catches a typo, so keep families multi-tier where you can.

**Array order in those files is part of the seed contract.** Generation picks
from the filtered list by index, so reordering changes what every existing seed
rolls. Append; do not reorder.

## Balance

The tuning knobs, all reached by `tools/bench_balance.gd`. They are **not**
independent of each other — change one, re-run the probe, and write the numbers
down in NOTES.md.

| Where | What |
|---|---|
| `ClassDef.life_regen_percent` | The only life recovery in the game outside levelling, dying and a Mending shrine. **`--burst` identifies this as the lever behind the class death-rate spread** — see below. It multiplies `max_life`, so the class with the smallest pool gets the smallest absolute recovery, and the percentages (2.5 / 2.0 / 1.6) are ordered the same way as the pools. |
| `Monster.LIFE_PER_TIER` / `DAMAGE_PER_TIER` / `ARMOR_PER_TIER` | How a monster scales per floor. |
| `MonsterSpawner.LEVELS_PER_EXTRA_PACK` | How fast monster *count* grows. Compounds roughly quadratically into damage taken. |
| `Attributes.*_PERCENT` / `VIGOR_LIFE` | How fast the player scales per level. |
| `LevelCurve.xp_reward` | How fast the player levels relative to depth. |
| `min_area_level` in `monster_table.tres` | Which archetypes are in the mix at a given depth. Composition caused a bigger difficulty spike than scaling did. |
| `BossRules.FLOORS_PER_BOSS` | How often a boss floor comes round. At 4 it is the single largest difficulty step in the first eight floors — bigger than any scaling constant. |

**Compare classes on `median`, never on `deepest`, and never at twelve seeds.**
`deepest` is a maximum over the seeds, so it reports the luckiest descent: a
baseline reading 16 / 8 / 11 hid that the Warden's and the Emberwright's *median*
descents both read 8 at twelve seeds — and at 48 seeds the Emberwright's median is
**4.5** against the Warden's 8.0, so even that reading was wrong. The honest
three-way spread is 8.0 / 4.5 / 2.0 (Warden / Emberwright / Kestrel) at 48 seeds,
depth cap 10. `on boss` is the share of descents ending on a `depth % 4 == 0`
floor, and it separates two ceilings that do not share a fix — a class stopped by
bosses has run out of the hardest set piece, and a class stopped on ordinary
floors never reached it.

**Twelve seeds cannot tell two values of a balance constant apart.** A per-seed
outcome is *chaotic* in the constant, because changing it changes when the
character dies and that changes every floor, respawn and fight after it — seed
20261224 gave up on depth 1 at regen 2.0, depth 8 at 2.7 and depth 1 again at 3.4.
At twelve seeds the Kestrel read 41 / 55 / 49 floors across those three values,
non-monotonically. **Measure a balance change at 48 seeds with a paired test over
the per-seed stop depths, never off a twelve-seed table.** The 2.0→2.7 change came
out at p = 0.023 (Wilcoxon and permutation; the conservative sign test is
inconclusive at 0.09) — real, and about half the size twelve seeds had implied.

**The authoritative class comparison is 48 seeds, depth cap 10.** Current, with
dodge at 0.8 (2026-11-01):

| class | floors | deaths/floor | median | on boss | stops at ≤4 |
|---|---|---|---|---|---|
| Warden | 342 | 0.48 | 8.0 | 77% | 10 of 48 |
| Emberwright | 307 | 0.54 | 8.0 | 67% | 18 of 48 |
| Kestrel | 224 | 0.78 | 4.0 | 40% | 29 of 48 |

On the outdoor bands (forest 1-4, 2026-11-15), same seeds and bot -- the
first four floors changed from dungeon to forest and nothing else:

| class | floors | deaths/floor | median | on boss | stops at ≤4 |
|---|---|---|---|---|---|
| Warden | 344 | 0.44 | 8.0 | 71% | 12 of 48 |
| Emberwright | 326 | 0.55 | 8.0 | 65% | 14 of 48 |
| Kestrel | 209 | 0.86 | 4.0 | 46% | 33 of 48 |

The open forest did not change the class picture. It is not a paired test, so
read the small shifts (Kestrel 29 → 33 early stops) as noise until one is run.

**With healing draughts (2026-11-16), same seeds and bot, which now buys a full
belt and drinks below half life:** medians **10.0 / 10.0 / 10.0** (Warden /
Emberwright / Kestrel), deaths per floor 0.20 / 0.17 / 0.23, and 25 / 30 / 30 of 48
seeds reach the depth-10 cap -- so the cap now binds and these medians are a
floor, not a measurement. Compare classes at a deeper cap from here on. See
NOTES.md, "Healing draughts".

**At depth cap 20, with draughts and boss swing wind-ups (2026-11-18):** medians
**16.5 / 14.0 / 14.0** (Warden / Kestrel / Emberwright), deaths per floor 0.23 /
0.25 / 0.25, cap reached by 10 / 9 / 4 of 48. This is the current authoritative
comparison; measure at cap 20 from here on.

**With castle 13-16 and mountain 17-20 (2026-11-23):** medians **17.0 / 16.0 /
14.0** (Warden / Kestrel / Emberwright), deaths per floor 0.19 / 0.22 / 0.25,
cap reached by 15 / 14 / 7 of 48 -- about half a floor easier than the dungeon
and forest they replaced. This is now the authoritative table.

Before the dodge change (dodge 0.5), kept because the numbers below refer to it.
The Kestrel never passed 8, so the cap is free for its row and quarters the
runtime:

| class | floors | deaths/floor | median | on boss | stops at ≤4 |
|---|---|---|---|---|---|
| Warden | 334 | 0.49 | 8.0 | 79% | 11 of 48 |
| Emberwright | 294 | 0.59 | 8.0 | 71% | 18 of 48 |
| Kestrel | 180 | 0.97 | 4.0 | 46% | 38 of 48 |

Only 4 / 3 / 1 seeds of 48 reach the depth-10 cap, so the cap is a free four-times
speedup and not a ceiling being measured.

**Two balance changes have been made, both validated at 48 paired seeds**, and both
were repairs of the `life_regen_percent` defect above rather than tuning at a
target: Emberwright 1.6 → 2.4 (median 4.5 → 8.0, p = 0.018) and Kestrel 2.0 → 2.7
(median 2.0 → 4.0, p = 0.023). Absolute recovery is now 3.25 / 2.59 / 2.11 life a
second, the authored 1 : 0.80 : 0.64.

**The decision, taken 2026-11-01: dodge, then accept the rest.**
`Attributes.AGILITY_DODGE_PERCENT` 0.5 → 0.8 gives the Kestrel +0.92 floors
(Wilcoxon p = 0.025, permutation 0.050, sign 0.076), and the Warden (+0.17,
p = 0.66) and Emberwright (+0.27, p = 0.35) do not move, since neither raises
Agility. The Kestrel's median is still 4.0 against 8.0 / 8.0. This is as far as
the lever goes: at 1.0 the dodge cap arrives near level 11 and dodge stops
scaling. The variance objection below does not apply, because deaths are
attrition, and over hundreds of hits a dodge chance is a plain damage cut.
**The balance target is now "comparable depth, unequal deaths."** Before
blaming the bot's build, note that `--spread` (spending points across all three
branches instead of by table order) was measured and moves nothing (Kestrel
+0.21, p = 0.46).

**Recovery is exhausted past that.** Kestrel 2.7 → 3.4 buys +0.27 floors at
p = 0.48 — indistinguishable from zero — so the Kestrel's remaining gap is not a
dosage problem. It takes 1.16x the Warden's damage into 0.74x the life, and closing
that needs `base_life` (erases "fast and fragile") or mitigation (armour is inert
and favours the Warden; dodge raises variance). **That is a design decision, not a
measurement, and the balance pass stops there.** Beware `floors` as a progress
metric: at 3.4 the Kestrel plays *more* floors at a *shallower* median, because it
survives ordinary floors long enough to keep replaying the shallow ones.

**The twelve-seed, depth-30 run below is kept as the deep-run reference** — it is
the only sample that reaches depth 16 — but its per-class medians are not reliable
and must not be used to compare classes:

| class | floors | deaths | deaths/floor | abandoned | median | on boss | deepest |
|---|---|---|---|---|---|---|---|
| Warden | 94 | 45 | 0.48 | 11 | 8.0 | 83% | 16 |
| Kestrel | 55 | 49 | 0.89 | 11 | 4.0 | 58% | 8 |
| Emberwright | 79 | 51 | 0.65 | 14 | 8.0 | 92% | 11 |

**The balance target in force is "equal depth, unequal deaths"**: comparable median
depth, with a fragile class allowed to die more.

Reproducible: the same command returns the same table, and it has been checked
across sessions. Three seeds is *not* enough to read a difference from — the
Emberwright's depth read 8 at three seeds and 14 at twelve.

Apart from that one change, these numbers moved by a few floors when `_score` was
fixed (see NOTES.md) and not otherwise. **The character is not the binding constraint**: `--gear` reports
the bot's own power as a multiple of depth 1 against what the monsters have
scaled to, and by depth 8 all three classes are ahead of the curve — 6.5x, 4.5x
and 6.7x against 3.3x. What separates them is how much damage they can absorb,
not how strong they are getting.

**Read the boss floors as a range, not a number.** The bot dodges *every*
telegraph instantly and with perfect information, which is an upper bound on
player skill at the mechanic that matters most; before, it stood in all of them,
which was a lower bound. A real player's depth 4 sits between the two.

**Repositioning has been measured, and it is inert.** `--kite` makes the bot
step out of a pack between its own swings. It changes the pace of a fight and
not its outcome: damage taken per point of damage dealt went 0.34→0.35 for the
Warden, 0.31→0.30 for the Kestrel and 0.27→0.32 for the Emberwright, on a bot
that spent 6-9% of its combat ticks backing off. The reason is the swing-banking
gotcha above, and it means the Kestrel's depth 8 is **not** an artefact of a bot
that cannot play the class. See NOTES.md before treating it as one.

**`--crowd` and `--pull` record the first attempt at each floor only, and the
line to read is `every floor`.** `FloorRow` accumulates across *attempts*, and a
retry only happens because the previous attempt failed — so pooling them makes
every per-tick figure partly a readout of the death rate it is being used to
explain. Filtering to cleared or death-free floors afterwards swaps that for the
opposite bias. One attempt per floor, kept whatever its outcome, has neither;
`cleared only` and `clean clears` are printed below it as cross-checks, not as
answers. Getting this wrong cost two sessions and produced two confident wrong
conclusions in NOTES.md, and the survivorship filter was the *more* misleading of
the two. Kestrel over Warden — pooled / unbiased / clean: monsters awake
1.42x / **1.19x** / 0.97x, gross swings taken 1.59x / **1.45x** / 1.18x, damage
taken per second 1.19x / **1.16x** / 1.02x.

**Two thirds of the Kestrel's problem is the life pool and one third is taking
more damage.** Unbiased, it survives sustained contact 0.64x as long as the
Warden — 17.9s against 28.1s — and that factorises cleanly as life 0.738 x
damage-rate 0.862, making life 1.9x the contributor that exposure is.

**Deaths are attrition, not bursts, and the lever is `life_regen_percent`.**
`--burst` settles the 2.4x death rate that 0.64x survivable contact could not
explain. Not one floor in 207 had a two-second window that could kill from full
(`lethal` 0.0%, all three classes), and burst severity does not even order the
death rate — the Emberwright takes the heaviest hits in the game (worst window
69.4% of its pool, 11.5% of floors carrying one over half) and dies less than the
Kestrel. What orders it is recovery:

    class         <25% life  at full  regen below full  took/s in combat  deaths/floor
    Warden             2.0%    36.8%            5.92/s              4.62          0.48
    Kestrel            7.6%    13.3%            3.96/s              5.36          1.15
    Emberwright        3.7%    19.3%            3.11/s              3.99          0.65

The Kestrel realises **0.67x the Warden's healing while taking 1.16x the damage** —
a factor of 1.7 on whether a floor is survivable. `ClassDef.life_regen_percent` is
the only recovery in the game, it is 2.5 / 2.0 / 1.6, and the pool it multiplies is
130 / 96 / 88, so the Warden has both the larger pool and the larger percentage and
the two stack. **Never quote `net drain/s`** — a death puts a whole pool into the
damage side with no matching heal, so it is partly a restatement of the death rate.
Use `at full` and `regen below full`.

**Different roll-ups answer different questions.** Pressure (damage/s, in reach,
awake) wants `every floor` — dropping failed floors removes the evidence.
Throughput (`kills/min`) wants `clean clears`, because it needs a *complete*
floor: the Kestrel reads 20.59 kills a minute on first attempts and 13.79 over
floors it finished.

**The Emberwright is the fastest killer of the three.** 16.24 kills a minute
against 14.56 and 13.79 on clean clears, which is why fewest monsters are awake
around it (1.01 unbiased, against 1.27 and 1.51) and they dwell least (3.1s). There is no leash mechanic in play —
`pulls/mob` is 1.00 for every class on a clean floor. An earlier note here claimed
the opposite from a kill counter that read combat events; it undercounted the
Emberwright by 44%. **Count deaths by disappearance from `living_monsters()`, not
by `target_died` on an event** — one death flags several events, since
`_report_status_damage` emits one per damage type. The check that catches it: on a
floor cleared without dying, kills must equal the population.

**`base_speed` is not a lever.** Ground actually covered across a floor is
3.98 / 4.47 / 4.55 tiles a second against base speeds of 4.3 / 5.1 / 4.5 — the
ordering does not survive, on either roll-up.

**Armour barely matters in the first eight floors, and `mean hit` proves it.**
Unbiased, the three classes' mean incoming hit is 4.3 / 4.1 / 4.9 against base
armour of 22 / 10 / 8 — flat, and ordered *opposite* to armour. It barely moves
between roll-ups, and it is the one finding that has survived every instrument.
`Damage.ARMOUR_CONSTANT` is 100, so that whole spread is 18.0% against 9.1%
against 7.4% of physical reduction, and `maxi(MIN_DAMAGE, floori(value))`
quantises most of what remains away at a hit size of four. **The Warden's
survivability is its 130 life, not its 22 armour** — armour buys it ~4% on the
size of a hit and life buys it 35%. Anything raising early survivability by
handing out armour will do almost nothing.

**A seventh to a fifth of all damage taken is not a swing.** `--crowd`'s `other`
column is 0% on depth 1 and, unbiased, 13.6-19.2% below it — elemental riders and
damage over time. Tuning `Monster.DAMAGE_PER_TIER` reaches only the rest.

## Character stats

**`Hero.recompute()` is the only place stats are built.** Base statline plus
attributes plus equipment plus skill passives, summed into one `StatMods` bag
and applied once. Never apply a delta on equip and reverse it on unequip — that
compounds silently, and `tests/test_progression.gd` pins it.

Percentages are stored as percentages on affixes and skills, and as *fractions*
on `Stats`. The conversion happens in `recompute()` and nowhere else.

**The class is a constructor argument, not a settable field.**
`World.class_id` is read once, by `_make_player()` during `_init`, and is only
a record of the choice afterwards. Assigning it on a world that already exists
leaves a Warden carrying a Kestrel's id — which then saves as a Kestrel and
loads as a Warden. `SaveGame.restore()` did exactly that, and it was invisible
for as long as Warden was the only class the game could reach. Pass the class
to `World.create_game(seed, class_id)`; `tests/test_main_menu.gd` pins the
round trip for all three classes rather than just the default one.

## Audio

| Where | What |
|---|---|
| `resources/audio/sound_bank.tres` | Every sound: `SoundPatch`es of `SoundVoice` oscillators. `wave` is an int (0 SINE 1 SQUARE 2 SAW 3 TRIANGLE 4 NOISE). |
| `scripts/audio/synth.gd` | Patch → samples → `AudioStreamWAV`. Node-free. |
| `scripts/audio/sound_director.gd` | World state → which sounds this tick, throttled. Node-free. |
| `scripts/view/audio_view.gd` | The only node that plays anything. Buses, player pools, ambience bed. |
| `resources/audio/music/<bed id>.ogg` | Recorded music (ACE-Step 1.5, MIT) that replaces the synthesized bed of the same id, `ambience_town` (menu and town), `ambience_rooms`, `ambience_cavern`, `ambience_forest`, `ambience_desert`, `ambience_castle` (seed 3001), `ambience_mountain` (seed 3002, looped at `--gain -4` to match the others' ~-18 dB): every floor kind has one (2026-11-26). Made by `tools/comfy_music.py` + `tools/music_loop.py`. A bed without a file keeps its pad. |

- **A cue id the bank does not define plays as silence, with no error.**
  `tests/test_audio.gd` lists every id the game can raise. Add a new cue to
  `ALL_CUES` there as well as to the bank.
- **Rendering the bank costs about 3.5-4 s of GDScript** (mostly the music
  loops), so it runs on background threads, once per process, and sounds arrive
  a moment after launch, one-shots first. Keep per-sample
  method calls out of `Synth._add_voice`; the first version took 3.8 s.
- **Anything cast between ticks has its events wiped by the next `step()`.**
  `World.use_skill` runs from input, so main.gd forwards the cast's own events
  to the views straight away (`_cast_at`). Any new action triggered from input
  that produces `events` needs the same treatment, or it is never drawn or
  heard.
- **A playing `AudioStreamPlayer` at exit leaks two ObjectDB instances** (the
  stream and its playback) and makes the process exit 1, intermittently.
  `AudioView._exit_tree` stops and nulls every player, which makes it rarer but
  **does not prevent it**: 3 of 16 windowed game runs still leak at 389f1d8.
  A short pause after stopping and emptying the stream cache were both measured
  and do nothing. Count runs before claiming a fix; 8 clean runs is not one.
- **The rendered bank is static, shared by the menu and the game,** and its
  render threads must be joined before the engine shuts down or it crashes
  (0xC0000005). `_exit_tree` joins them on every exit, since a node cannot tell
  a quit from a scene change (`current_scene` is still set in both). It renders
  on owned `Thread`s: `WorkerThreadPool` lost task ids intermittently.
- **The fighting has its own bus, `Combat`** (2026-12-01): every `hit_*`,
  `rider_*`, hurt cry, death, crit, wind-up and whiff. `gen_sound_bank.py` puts
  them there and lowers them by `COMBAT_DB` (-7 dB) together, because the owner
  found the hits far louder than the music. The pause menu sets Master, Music
  (`Ambience`), Combat and Other effects (`Sfx`) separately, and "Hit sounds"
  picks heavy or light: light plays the bank's `<id>_light` twin
  (`AudioView.variant_id`), the hits from before 2026-11-25.
- **Preferences live in `user://settings.cfg`** (`Settings`), not the save.
  A test that activates an options row sets `OptionsPanel.settings_path` to its
  own file or to `""`, or it overwrites the player's settings.
- **`sound_bank.tres` is generated** by `python3 tools/gen_sound_bank.py resources/audio/sound_bank.tres`. Retune voices there and regenerate rather than hand-editing the .tres.
- **Laptop speakers play nothing under ~150 Hz.** A bed built on low hums
  sounds like static. Put musical content in the mid range.

## Art

| Where | What |
|---|---|
| `_comfyui_generated_assets/` | 1024² ComfyUI renders, named `<id>_se_seed<N>.png`. `.gdignore`d: never imported or exported. |
| `tools/make_sprite.py` | Cutout + scale + feet anchor; writes `resources/sprites/<id>_se.png` and `sprite_table.tres`. Needs Pillow. |
| `resources/sprites/sprite_table.tres` | `SpriteTable`: which ids have art and where their feet are. Generated; `sprite_table.json` beside it is the tool's own record. |
| `scripts/view/actor_sprite.gd` | Node-free facing (mirror for westward, back view when walking away) for one figure. |

- **An id with no table entry draws its capsule, silently.** `tests/test_actor_sprite.gd`
  asserts every class and every monster type has art; a new monster needs a sprite
  or that test fails, which is the point.
- **Run `godot --headless --path . --editor --quit` after making a sprite**, or the
  new PNG has no import and `ActorSprite` falls back to the capsule.
- **ComfyUI hosts and how the art was made are in ART_PIPELINE.md.** Pick the seed
  with the owner; then keep it.

## Architecture reminder

The rule that matters most (ARPG_SPEC.md §3): **simulation code never touches a
`Node`.** Everything under `scripts/sim/`, `scripts/gen/` and `scripts/core/` is
plain `RefCounted`/`Resource`, constructible and steppable in a headless test
with no scene tree. `scripts/view/` reads that state and draws it. If a system
can't be tested headlessly, it's in the wrong folder.

The same split pays off *inside* `scripts/view/` wherever a panel has real
behaviour rather than just drawing. `ItemGridView` (grid arithmetic),
`OccluderView.occluders_for` (which walls hide an actor) and `ItemDrag` (what a
press, a move and a release do to the bag) are all `Node`-free, so the panels
above them are left with geometry and paint and the behaviour is pinned by
ordinary headless tests. It is also the only way any of it gets tested at all
when the desktop is locked and no screenshot can be taken.
