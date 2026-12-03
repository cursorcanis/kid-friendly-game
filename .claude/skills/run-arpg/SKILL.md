---
name: run-arpg
description: Build, run, screenshot, and test the Isometric ARPG Godot game. Use when asked to run, launch, start, or screenshot the game, to check a change in the real app rather than only in tests, or to run the GUT suite or type-check GDScript. Covers the headless test/typecheck commands and the Windows screenshot driver.
---

# Running the Isometric ARPG

Godot 4.7.1 project on **native Windows**. There is no xvfb and no container
here — the game opens a real window on the desktop, and screenshots come from a
Win32 screen grab.

Paths below are relative to the **project root** (the directory holding
`project.godot`). The driver is at
`.claude/skills/run-arpg/driver.ps1`.

## Prerequisites

Godot 4.7.1, installed via:

```powershell
winget install --id GodotEngine.GodotEngine --exact --source winget --accept-package-agreements --accept-source-agreements
```

WinGet cannot create its `godot` alias without admin rights, and the packaged
exe carries the version in its filename. A shim was added at
`%LOCALAPPDATA%\Microsoft\WinGet\Links\godot.cmd` (that directory is already on
the user PATH) which resolves whatever `Godot_v*_win64.exe` is installed. Check
that shim first if `godot` stops resolving after an engine upgrade.

Verify:

```powershell
godot --version    # -> 4.7.1.stable.official.a13da4feb
```

No build step. GDScript is interpreted; there is nothing to compile.

## Test and type-check (headless, verified)

These are the workhorses. All three run without a window.

```powershell
# Full GUT suite. Exits non-zero if any test fails.
godot --headless --path . -s addons/gut/gut_cmdln.gd -gdir=res://tests -gexit

# Type-check one script. The closest thing GDScript has to `tsc --noEmit`:
# project.godot sets untyped_declaration and the unsafe_* warnings to error,
# so this fails on untyped code.
godot --headless --path . --check-only --script res://scripts/core/rng.gd

# Rescan the project. Needed after adding a new `class_name` (see Gotchas).
godot --headless --path . --editor --quit

# Run the game headless for N idle frames, then quit. Good for checking
# startup output and runtime errors without a window.
godot --headless --path . --quit-after 180
```

## Run with a window (agent path)

```powershell
$d = ".claude\skills\run-arpg\driver.ps1"

& $d launch                      # start detached, wait for a real window
& $d launch -GameArgs "--skip-menu"    # ... and skip the main menu
& $d hud                         # pid, hwnd, client size
& $d shot  -Out shot.png         # screenshot the client area -> open the file
& $d shot  -Out shot.png -NoCrop # whole virtual desktop, for capture debugging
& $d click -X 480 -Y 300         # click, client-area coords
& $d click -X 480 -Y 300 -HoldMs 800   # long hold; see the drift gotcha
& $d press -X 120 -Y 200         # a drag: press, then move, then release
& $d move  -X 300 -Y 260         # ... interpolated, so the game sees the travel
& $d release -X 300 -Y 260
& $d key   -Key escape           # escape esc f1 f5 space f m i c q
& $d stop                        # ... and prints the guard line, see below
& $d watch -Seconds 10           # log every mouse event on the desktop

& $d smoke -Out shot.png         # launch -> shot -> click -> shot -> stop
```

**`launch` opens the MAIN MENU, not the game.** Since the character select
landed, `run/main_scene` is `scenes/main_menu.tscn`. To screenshot actual
gameplay you must first click into it — `Begin` at client (149, 480) starts a
new character of the selected class, `Continue` at (149, 424) resumes the save
and is greyed out when there is none. Class cards sit at y 196-384, centred on
x 169 / 437 / 705 for Warden / Kestrel / Emberwright.

To bypass the menu entirely, pass `-GameArgs "--skip-menu"` to `launch`. Prefer
this for any screenshot of actual gameplay: a click on Continue that drifts onto
Begin starts a fresh character in town instead, which looks exactly like a save
that failed to load. That boots straight into the save, or a new Warden
on seed 1337 if there is none — which is what `launch` used to do.

**Put `launch` and every capture in ONE PowerShell call, and always `stop`.**
The game no longer survives the end of a tool call (see the reaping gotcha), and
an instance left running will be picked up by the *next* `launch`.

A worked sequence — start a Kestrel, walk to the stash, open it, photograph it,
clean up. Note the two extra clicks and the longer wait: the menu has to be got
through before any of the gameplay coordinates mean anything.

```powershell
$d = ".claude\skills\run-arpg\driver.ps1"
& $d launch | Out-Null
Start-Sleep -Seconds 4
& $d click -X 437 -Y 290 | Out-Null      # the Kestrel card
Start-Sleep -Milliseconds 500
& $d click -X 149 -Y 480 | Out-Null      # Begin
Start-Sleep -Seconds 5
& $d click -X 672 -Y 184 -HoldMs 400 | Out-Null
Start-Sleep -Seconds 4
& $d key -Key f | Out-Null
Start-Sleep -Milliseconds 600
& $d shot -Out shot.png | Out-Null
& $d stop | Out-Null
```

**Then actually open the PNG.** A blank or black frame means the capture raced
the window, not that the game is broken.

`shot` crops to the game's client area by default. The full desktop is ~6144px
wide here and the game is a 1280x720 rectangle inside it, which is unreadable
once scaled down.

### Verification status

Be honest about what has been exercised:

| Command | Status |
|---|---|
| menu navigation | **Verified.** Clicking a class card selects it, `Begin` starts that class (a Kestrel reached town with Coated Blade, 111 life and the fenwood dirk's 3-6 damage), and `Continue` restored the saved Kestrel rather than a Warden. |
| `launch`, `shot`, `stop` | **Verified.** Screenshots show the map, pillars, corridor, player, monsters, life bars, floating damage numbers and the HUD. |
| `hud` | **Verified passing** (`client=1280x720`). Previously only ever seen in its `client=0x0` failing state, which was the wrong-process bug below. |
| `click` | **Verified.** Confirmed to land on an intended tile: a click on pillar tile (8,8) was refused with the player unmoved, and a click on floor produced an A* path and movement. Also walked the player to the town stash and vendor by click during Phase 7. Precise tile targeting is still noisy — see the drift and phantom-press gotchas. |
| `key` | **Verified.** `m` toggled the minimap, `f` opened the stash and the trader, `escape` closed a panel and then opened the pause menu, and `f5` wrote a save file while `f1` did not — which is how the Phase 7 keycode bug was pinned down. |
| `press` / `move` / `release` | **Verified.** `press`+`release` at one point unequips like a click; `press`+`move`+`release` photographs a live drag (ghost, green target footprint) and lands the item in the chosen cell. |
| `shot -KeepCursor` | **Verified.** Captured a drag mid-flight with the button still down. |
| `watch` / the `stop` guard | **Verified.** Matched one for one against a temporary `_input` log in the game: every hardware press over the window reached it, and the driver's own `click` shows as `INJECTED`. |
| `smoke` | **Verified** (2026-11-01). It used to open the main menu, so its click only selected a class card, and its fixed 0.38/0.40 offset then hit the town's ring wall, which the game rightly refuses. It now skips the menu unless `-GameArgs` says otherwise, and clicks 96 px left and 64 px below the player. The HUD `tile` went (13,15) → (13,18) between the two shots. |

### Dragging

`click` cannot express a drag, and a drag is not a click with a longer hold: the
inventory panel decides what a press meant from how far the cursor travelled
before the release. Hence three commands rather than one `drag` — a screenshot
can then be taken mid-flight, with the button still down and the ghost following
the cursor, which is the only way to photograph it.

`shot -KeepCursor` is the companion. The default parks the pointer outside the
window and re-focuses before capturing, to dodge the phantom-press bug below;
both of those would end the drag being photographed. A press has already
foregrounded the window, so skipping the focus is safe there and nowhere else.

```powershell
$d = ".claude\skills\run-arpg\driver.ps1"
& $d launch -GameArgs "--skip-menu" | Out-Null
Start-Sleep -Seconds 5
& $d key -Key i | Out-Null                 # open the bag
Start-Sleep -Milliseconds 600
& $d press   -X 320 -Y 300 | Out-Null      # grab the item in that cell
& $d move    -X 500 -Y 380 | Out-Null
& $d shot    -Out mid-drag.png -KeepCursor # ghost + target footprint
& $d release -X 500 -Y 380 | Out-Null
& $d shot    -Out dropped.png
& $d stop    | Out-Null
```

`move` interpolates in eight steps rather than jumping: the panel promotes a
press to a drag from `_process`, so the cursor has to be seen away from where it
started for at least one frame. Focus is taken by `press` only — re-focusing
mid-gesture would inject a second phantom press halfway through the drag.

### Aiming a click

The camera centres the player, so with the player on tile `p` a world point maps
to client coords as:

```
client = (world - Iso.tile_to_world_f(p)) + (640, 360)      # at 1280x720, zoom 1
```

Tile (11,11) with the player at spawn (4,4) is therefore world (0,352) ->
client (640,584). Clicks resolve against the **ground** plane, so aim at a
monster's shadow, not its raised body.

### Getting the game into a state worth photographing

Most things worth checking on screen belong to a character that does not exist
yet — a filled hotbar needs three allocated actives, which needs level 4 and a
branch investment. **Do not grind for it with synthetic clicks.** Patch the save
and relaunch:

```powershell
& $d stop
# %APPDATA%\Godot\app_userdata\Isometric ARPG\savegame.json
#   character.level, .skill_points, .skills { "<skill_id>": rank, ... }
& $d launch -GameArgs "--skip-menu"    # --skip-menu LOADS the save when one exists
```

`SaveGame.restore()` clamps every rank to the skill's own maximum and skips ids
it cannot find, so a bad edit degrades rather than corrupts. It does **not**
enforce the row gate, which is exactly what makes this useful: you can hand a
level-1 character a row-3 capstone to look at it.

Two things to remember:

- **Delete the save afterwards** (and any `.bak`), or the next session's "new
  game" quietly resumes your doctored character.
- **`--skip-menu` resumes rather than starts.** With no save it makes a fresh
  Warden on seed 1337; with one it loads it. That is the difference between a
  reproducible screenshot and a confusing one.

### Anything moving is a race you will lose

The world keeps simulating while you read a screenshot, and reading one costs
tens of seconds of game time. Coordinates taken from a frame are stale by the
time the next command lands: monsters have moved, the hero has been dragged off
by a latched route, and it may be on a different floor entirely.

So **only photograph things that hold still** — panels, the tree, the bar at
rest. A transient state (a skill greyed only while walking into range, a floating
combat number) is not reachably capturable this way, and the honest move is to
assert it in a test and say so, rather than burning an hour on the race.

Panels are the exception and the reason they are worth using: they hold their
state indefinitely, and `key c` / `key i` gets you one in a single round trip.

## Run with a window (human path)

```powershell
godot --path .
```

Opens the window, plays normally, close it to quit. Useless for an agent — you
get no handle on it.

## Gotchas

These all cost real time. None are guessable.

- **Real clicks reach the game, and `stop` tells you when.** The person whose
  machine this is may be using it (through Chrome Remote Desktop, among other
  ways) while you drive the game. The driver pins the game **topmost**, so it
  sits over their terminal and catches clicks meant for it. The player walks off
  on its own, somewhere different every run, and that looks like a simulation
  bug. It is not: a `WH_MOUSE_LL` hook showed each of these presses arriving as
  *hardware* input, and the game logged every one ~30 ms later as `device=32`.
  `launch` now runs `watch` in the background for the whole run, and `stop`
  ends with either `guard: clean` or `guard: WARNING N real mouse press(es)
  reached the game`. **Read that line before trusting any screenshot of a
  moving scene.** On a WARNING, the frames taken after the first listed press
  may show its effect; static panels are still fine. `watch` on its own is the
  instrument: it prints each button event with its source (hardware or
  injected), the window under it and the foreground window. See NOTES.md,
  "Resolved: unrequested clicks".

- **A locked workstation captures pure black, and nothing says so.** If the
  user locks the screen or the display sleeps, the desktop stops being
  composited: `CopyFromScreen` still **succeeds**, `hud` still reports a healthy
  `client=1280x720`, `launch` still returns a live pid, and every PNG is a
  uniform black frame of a few KB. Nothing in the driver, the game, or the
  capture reports an error, so it reads exactly like a rendering regression.

  Check before you start debugging the renderer:

  ```powershell
  # LogonUI running means the workstation is locked -- captures will be black.
  Get-Process -Name LogonUI -ErrorAction SilentlyContinue
  ```

  A 4-5 KB PNG is the tell; a real 1280x720 frame of this game is ~200 KB.
  There is no workaround from inside the session — the pixels do not exist.
  Fall back to headless verification (the suite, `tools/bench_balance.gd`,
  `--profile`, or a `print` in the code under test) and say plainly that the
  visual check was not possible, rather than reporting a black frame as a
  finding.

- **The driver used to track the wrong process entirely.** `Resolve-Godot`
  preferred the `godot.cmd` shim, and `Start-Process -PassThru` on a `.cmd`
  returns the **cmd.exe interpreter**, not the game. Its `MainWindowHandle` is a
  hidden 0x0 console, so `hud` reported `client=0x0`, `Invoke-Focus` foregrounded
  a console nobody could see, and `shot` captured whatever was actually on top —
  producing screenshots of the desktop that looked like a rendering failure. The
  driver now resolves the real `.exe` first and, whatever it launches, finds the
  window by enumerating the whole process tree for a **visible window with a
  non-zero client rect**. A 0x0 rect is now a hard error rather than a silent
  degradation.

- **Launch must be detached AND report the real pid — pick the wrong mechanism
  and you lose one or the other.** `Start-Process` on the `.exe` gives the right
  pid but the game is a child of the agent's shell and is reaped when the tool
  call ends. `Start-Process` on the `.cmd` survives (the game is an orphaned
  *grandchild*) but hands back the interpreter's pid. The driver uses
  `Win32_Process.Create`, which is spawned by the WMI service: it belongs to no
  job object of ours and still returns the real pid.

- **The game is nevertheless reaped at the end of the tool call now.**
  `Win32_Process.Create` bought survival in Phase 2 and no longer does; the
  sandbox the agent's shell runs in takes the process down with it. So `launch`
  plus every `shot`/`click`/`key` that depends on it must go in a **single**
  PowerShell call. The failure is confusing rather than obvious: `launch`
  reports a healthy pid and hwnd, and the *next* call throws
  `not running; ./driver.ps1 launch first` from a stale state file.

- **A launch you never `stop` outlives its usefulness and poisons the next one.**
  Stray instances accumulate, and `launch` will happily settle on an old
  window. One capture during Phase 7 showed tick 7640 with the player standing
  where a run several minutes earlier had left him — indistinguishable from a
  game that ignored every key just sent to it. Kill strays first:
  `Get-Process | Where-Object { $_.ProcessName -like "*odot*" } | Stop-Process -Force`

- **The first `key` after `launch` is unreliable.** Spend it on a harmless
  toggle (`key c` twice) before the one that matters. This bites hardest when a
  sequence opens a panel with `key` and then clicks inside it: the lost key
  leaves the panel closed, the click lands on the floor as a move order, and the
  whole thing reads as a panel that ignores clicks. Screenshot the panel to
  confirm it is open before aiming at anything in it.

- **Check `shot` before debugging any input path.** When the desktop is locked,
  synthetic keystrokes stop landing *silently* while `launch` and `hud` keep
  reporting a healthy window — so a key that does nothing looks exactly like a
  broken binding. The screenshot fails loudly under the same condition, which
  makes it the cheaper test. One session went a while wondering why `i` no
  longer opened the bag; nothing was wrong with the game.

- **`CopyFromScreen` throws "The handle is invalid" when the desktop session is
  not interactive.** A lock screen or an unplugged monitor does it. This is not
  the driver: a bare 100x100 `CopyFromScreen` fails the same way, while `hud`
  still reports a healthy `client=1280x720` and the game runs on. Synthetic
  keystrokes stop landing at the same moment, so a save triggered by `key` will
  also quietly not happen. Check the desktop before debugging anything else.

- **Keys must be sent as scancodes.** `project.godot` binds every action by
  `physical_keycode`, which is what makes the bindings layout-independent. A
  `keybd_event` without `KEYEVENTF_SCANCODE` sets `keycode` but leaves
  `physical_keycode` at 0, so `is_action_pressed` never matches and the key does
  nothing — identical in appearance to a game that ignores it. `Invoke-Key`
  handles this; anything hand-rolled must too.

- **`SetForegroundWindow` silently no-ops.** Windows refuses foreground
  activation requested by a process that does not already own it, so the call
  returns without raising and the game stays buried behind the editor. Cropping
  to the game's rectangle then yields a screenshot of whatever is on top — a
  picture that looks plausible and contains no game. The driver pins the window
  with `SetWindowPos(HWND_TOPMOST)`, which needs no such rights.

- **Activating the window under the cursor injects a phantom left-click.** Godot
  observes a left-button press that nobody made, which latches `main.gd`'s
  hold-to-move on and sends the character walking at the cursor — so the act of
  screenshotting the game *changes* it. This burned a lot of time looking like
  the player was auto-moving and auto-attacking. The driver now parks the cursor
  off the window before every focus, including before the window is created at
  launch, so a phantom press resolves to an out-of-bounds tile and is refused.
  The game side is hardened too: `main.gd` clears `_routing` on focus-out.
  If you see the player acting without an order, suspect this before the sim —
  `tests/test_combat.gd::test_player_never_acts_without_an_order` pins that the
  simulation never self-acts.

- **A single `SetCursorPos` jump does not produce a hover.** Godot tracks the
  pointer from motion events, and one teleport of the cursor onto a Control can
  leave `get_local_mouse_position()` reporting the old spot — so a UI tooltip
  looks broken when only the harness is. Step the cursor across several
  positions with short sleeps between, then capture. Note that `shot` parks the
  cursor off the window before focusing, so a hover screenshot has to grab the
  screen itself rather than going through `shot`.

- **A held click drifts across tiles.** The cursor is fixed on screen but the
  camera pans as the player walks, so the world point under it moves. A long
  `-HoldMs` re-issues an order every tick at a *different* tile. That is correct
  hold-to-move behaviour, but it means the tile you land on is not necessarily
  the tile you aimed at — check the HUD, not your arithmetic.

- **`PrintWindow` returns a black frame.** Godot renders through OpenGL and the
  surface is GPU-composited. Use `Graphics.CopyFromScreen` instead.

- **Screen grabs are offset without `SetProcessDPIAware()`.** On a scaled or
  multi-monitor setup, `GetWindowRect` reports DPI-virtualised pixels while the
  screen is physical, and the capture lands in the wrong place. The driver
  calls `SetProcessDPIAware()` up front and grabs the whole virtual desktop
  rather than a per-window rect.

- **A 0x0 client rect means the wrong window, not just a minimised one,** and
  `ClientToScreen` then maps everything to `(0,0)`, sending clicks to the corner
  of the desktop. `ShowWindow(SW_RESTORE)` is still called, but the real defence
  is refusing to accept such a window at all: `launch` polls until it finds one
  with a non-zero rect, and `Invoke-Focus` throws if it ever sees 0x0.

- **`Process.MainWindowHandle` is unusable here** — 0 on re-fetch (`Get-Process`
  hands back a snapshot where .NET decided there is no "main" window), and
  actively *wrong* for a shim launch, where it is the interpreter's console. The
  driver never reads it: it enumerates windows by process tree and persists the
  winner to `$env:TEMP\arpg_driver_pid.txt` as `<pid> <hwnd>`, storing the pid
  that **owns the window** so `stop` kills the game rather than a shim.

- **`MainWindowTitle` is empty** for this window even when it is fine, so the
  game cannot be found by title either — enumeration is the only way. (The
  visible title bar does read `Isometric ARPG (DEBUG)`.)

- **A fast click may not register a move.** `main.gd` only re-paths from
  `_physics_process` while the button is held. A press+release inside one
  16.6 ms tick is dropped. The driver holds for 150 ms (`-HoldMs`). This is a
  real robustness bug in the game, not just a driver quirk — see NOTES.md.

- **A new `class_name` is invisible to `--check-only` until the project is
  rescanned.** It reports `Could not find type "X"` for a perfectly valid type.
  Run `godot --headless --path . --editor --quit`. The `verify_gd.sh` hook
  detects this specific error and rescans-and-retries once by itself.

- **GUT's comparison assertions are `assert_lte` / `assert_gte`,** not
  `assert_le` / `assert_ge`.

- **`ERROR: 1 resources still in use at exit`** on `--editor --quit` is the
  Godot AI Bridge addon's WebSocket not releasing on a forced quit. Exit code is
  still 0. Benign.

## Troubleshooting

| Symptom | Cause and fix |
|---|---|
| `driver.ps1 launch` throws `no window after 15s` | Godot failed to start. Run `godot --headless --path . --quit-after 60` to see the real error without a window. |
| Screenshot is the desktop/terminal, not the game | The window was not foregrounded. `& $d hud` — if `client` is `0x0` the window is minimised. |
| `click` lands at screen `(0,0)` | 0x0 client rect; same minimised-window cause as above. |
| `throw "not running"` after a launch that worked | The state file went stale. `& $d stop`, then relaunch. |
| Tests fail with `Could not find type` | Rescan: `godot --headless --path . --editor --quit`. |
