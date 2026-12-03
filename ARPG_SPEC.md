# ARPG_SPEC.md — Isometric Action RPG (Diablo-alike)

> Opening instruction: **"Read ARPG_SPEC.md and implement Phase 1. Stop when Phase 1's acceptance criteria pass and wait for my review."**

---

## 1. Project goal

Build a playable, single-player, isometric action RPG in the tradition of late-90s
dungeon crawlers: click-to-move, procedurally generated dungeon levels descending
in difficulty, real-time combat against packs of monsters, randomized loot with
affix-based item generation, and a character that levels up and allocates stats.

**Original content only.** Do not use, reference, or reproduce names, art, audio,
lore, class names, unique item names, or text from any existing commercial game.
All monsters, items, zones, and abilities must be newly invented. Placeholder art
should be generated programmatically (`Polygon2D`, `ColorRect`, `_draw()`, or
`ImageTexture` built at runtime) — no downloading of third-party assets.

> **Amended 2026-11-05 (project owner's decision).** Painted art that the owner
> generates with their own local image models is the owner's asset and may
> replace placeholder art. It lives in `resources/sprites/`, and how each piece is
> made is recorded in `ART_PIPELINE.md`. Every class or creature without such art
> keeps its programmatic placeholder. Downloading third-party art packs is still
> not allowed.

## 2. Tech stack (non-negotiable unless you flag a blocker)

- **Godot 4.x**, version 4.4 or newer. **Pin the exact patch version** and record
  it in `CLAUDE.md`; do not upgrade mid-project without saying so.
- **GDScript**, with static type hints on every declaration, parameter, and
  return.
- **2D renderer** with an isometric `TileSet`. No 3D, no custom `RenderingDevice`
  work.
- **GUT** (Godot Unit Test) as a dev-only addon under `addons/gut/` for tests.
- **No other third-party addons at runtime.** If you think one is unavoidable,
  stop and flag it rather than adding it.
- Target: 60fps with 60+ active entities on screen.

Rationale: Godot gives us a scene system, an isometric `TileSet`, `AStarGrid2D`,
input handling, and UI containers for free — all of which the loot, generation,
and combat systems (the actual substance of this game) would otherwise sit behind.
The two costs of adopting an engine are engine-API version drift and logic that
can only run inside a live editor. Section 3 exists to neutralize both: pin the
version, and keep the simulation in plain classes that never touch a `Node`.

## 3. Architecture requirements

- **Strict separation between simulation and presentation.** All simulation code
  lives in plain `RefCounted` / `Resource` classes that never reference a `Node`,
  never call `get_tree()`, and never touch input or rendering. Scene nodes are
  thin views that read simulation state and draw it. This is the single most
  important rule in this document — it is what makes the game testable.
- The whole simulation must be steppable headlessly: a test can construct a
  world, call `step()` N times, and assert on the result with no scene tree and
  no window. If a system cannot be tested that way, it is in the wrong layer.
- **Fixed simulation tick at 60 Hz.** Set `physics/common/physics_ticks_per_second`
  to 60 and drive the simulation from `_physics_process`. Never advance
  simulation state from `_process`.
- **Interpolated rendering.** If your pinned Godot version exposes 2D physics
  interpolation (`physics/common/physics_interpolation`), enable it. Otherwise
  interpolate view-node transforms manually between the previous and current
  simulation states. Verify which applies and note it in `CLAUDE.md`.
- **Data-driven content.** Monsters, items, affixes, and skills live in typed
  `Resource` subclasses saved as `.tres` under `resources/`, not hardcoded in
  logic. Each gets a `class_name` and `@export`ed fields.
- **Deterministic RNG.** Implement a seeded PRNG yourself (xorshift128 or PCG32)
  as a plain class. The same seed must produce the same dungeon and the same loot
  rolls. Never call `randi()`, `randf()`, or use Godot's `RandomNumberGenerator`
  in simulation code — engine RNG internals are not contract-stable across
  versions, and reproducibility of a seed is a player-facing feature here.
- Entity handling: a simple component-ish structure is fine; do not build a
  general-purpose ECS framework, and do not model every entity as a scene node.

Suggested layout:

```
project.godot
scenes/            # .tscn files — views and UI only
  main.tscn
  world/           # level view, tilemap, camera
  entities/        # player view, monster view, item drop view
  ui/              # inventory, character sheet, hotbar, tooltips, minimap
scripts/
  core/            # seeded RNG, fixed-step driver, math, pathfinding
  sim/             # world state, entities, combat, AI, collision — no Node refs
  gen/             # dungeon generation, loot generation, monster spawning
  view/            # scene scripts that render sim state
  input/           # mouse/keyboard → intents
resources/         # monster/item/affix/skill .tres data tables
addons/gut/        # dev-only test framework
tests/             # GUT test scripts
```

## 4. Core systems

### 4.1 World and camera
- Tile grid with an isometric `TileSet` (2:1 diamond tiles) on a `TileMapLayer`
  (`TileMap` if your pinned version predates it).
- Screen↔world coordinate conversion utilities with unit tests. Write these
  yourself against the tile grid rather than relying solely on
  `map_to_local` / `local_to_map`, so they remain testable headlessly.
- `Camera2D` follows the player with smoothing; use `y_sort_enabled` so entities
  and walls occlude each other correctly by depth.

### 4.2 Movement
- Click-to-move with A* pathfinding on the tile grid, plus path smoothing.
  `AStarGrid2D` is acceptable here; wrap it behind your own interface so the
  simulation layer does not depend on the engine type directly.
- Hold-mouse-down to continuously re-path toward the cursor.
- Monsters use the same pathfinder with a shared, budgeted path queue so a large
  pack doesn't stall the frame.

### 4.3 Combat
- Real-time, tick-resolved. Attack speed, cast speed, and cooldowns in ticks —
  never in wall-clock seconds.
- Damage pipeline, applied in this order and testable in isolation:
  1. base damage roll (weapon min–max)
  2. additive flat modifiers
  3. multiplicative percentage modifiers
  4. critical strike roll
  5. resistance / armor mitigation
  6. floor at 1 damage
- Damage types: physical, fire, cold, lightning, poison. Each has a resistance
  stat and at least one status effect (burn = damage over time, chill = slow,
  shock = increased damage taken, poison = stacking damage over time).
- Player death: drop to a town hub, keep items, lose a percentage of experience.

### 4.4 Character
- Four attributes: Might (melee damage, carry), Agility (attack speed, dodge),
  Focus (spell damage, mana), Vigor (life, resistances).
- Level 1–60 curve, 5 attribute points per level.
- Three classes with genuinely different playstyles and starting skills. Invent
  them; do not reuse familiar class names.
- Skill trees: each class gets 12 skills across 3 branches, one point per level,
  ranks scale numerically.

### 4.5 Items and loot
This is the heart of the game — give it the most care.

- Slots: head, chest, hands, feet, belt, two rings, amulet, main hand, off hand.
- Rarity tiers with increasing affix counts: common (0), enchanted (1–2),
  rare (3–5), legendary (fixed special modifier plus rolled affixes).
- Affix system: each affix is a `Resource` with an id, a stat it modifies, a
  tier, an allowed item-type list, a level requirement, and a roll range. Item
  generation picks affixes from a weighted pool filtered by item type and
  monster level.
- Item level derives from monster/area level; affix tiers gate on item level.
- Sockets and socketable gems that grant flat or percentage bonuses.
- Grid-based inventory where items occupy multiple cells, plus a stash in town.
- Tooltips showing rolled values, and a comparison against the currently
  equipped item in that slot.
- Gold, plus a town vendor that buys, sells, and offers a rotating random stock.

### 4.6 Dungeon generation
- Descending levels, each with an area level driving monster and loot tiers.
- At least two distinct generators with visibly different results:
  - room-and-corridor (BSP or randomly placed rooms with a corridor graph)
  - open cavern (cellular automata, then connectivity pass)
- Generators output a plain tile-grid data structure, not a `TileMapLayer`. The
  view paints the grid afterward. This keeps generation testable headlessly.
- Every generated level must be validated: entrance reachable to exit, no
  orphaned regions, no monsters spawned inside walls. Write a test that
  generates 500 levels across random seeds and asserts these invariants.
- Monster packs scaled to area level, with occasional rare monsters that have
  random modifiers and a boosted loot roll.
- Set-piece rooms: treasure vaults, shrine rooms, boss arenas.
- A boss every 4 levels, with a telegraphed multi-phase attack pattern.

### 4.7 Monster AI
- Simple state machine: idle → alerted → approach → attack → reposition → flee.
- Behavior archetypes: melee swarm, ranged skirmisher, caster with summons,
  charger, and a support type that buffs nearby allies.
- Aggro radius, line of sight, and pack cohesion so groups move as a unit.
- AI runs in the simulation layer. It may not query the scene tree; give it the
  world state it needs as data.

### 4.8 UI
- Built from `Control` nodes on a `CanvasLayer`, using containers rather than
  hardcoded pixel positions.
- Health and mana orbs, hotbar with skill cooldowns, floating damage numbers.
- Inventory, character sheet, skill tree screens.
- Minimap overlay drawn from explored tiles.
- Keyboard shortcuts for everything; the game must be playable without menus.
- All input goes through named actions in the input map, never hardcoded
  keycodes.

### 4.9 Persistence
- Save and load to `user://` as **JSON**: character, inventory, stash, current
  seed, and dungeon progress. Do not use `ResourceSaver`/`load` for save files —
  `.tres` can carry script references, and a save file is untrusted input.
- Save format versioned with a migration path.

## 5. Build phases

Implement **one phase at a time**. At the end of each phase, stop, summarize what
was built, list what you deferred, and wait for review before continuing.

- **Phase 1 — Skeleton.** Godot project set up, fixed 60 Hz simulation driver,
  seeded RNG, isometric renderer drawing a hand-authored test map, click-to-move
  with A*, camera follow, FPS counter, GUT wired up and running headless. No
  combat, no items.
- **Phase 2 — Combat.** Player attack, one melee monster type, damage pipeline,
  health, death, respawn. Full unit tests on the damage pipeline.
- **Phase 3 — Generation.** Both dungeon generators, validation tests, level
  transitions via stairs, monster spawning by area level.
- **Phase 4 — Loot.** Affix system, rarity tiers, item generation, grid
  inventory, equipping, tooltips, gold drops.
- **Phase 5 — Progression.** Experience, levels, attributes, three classes,
  skill trees, resource costs and cooldowns.
- **Phase 6 — Depth.** Remaining monster archetypes, status effects, bosses,
  set-piece rooms, sockets and gems.
- **Phase 7 — Shell.** Town hub, vendor, stash, save/load, minimap, options,
  balance pass, performance profiling.

## 6. Working rules

- GDScript has no `tsc` equivalent, so the type discipline has to be enforced by
  project settings. In `debug/gdscript/warnings/`, enable warnings, turn on
  `untyped_declaration` and `unsafe_*`, and set warnings to be treated as
  errors. A phase is not done while any warning is outstanding.
- After each phase, the headless test suite must pass with zero script errors:
  ```
  godot --headless --path . -s addons/gut/gut_cmdln.gd -gdir=res://tests -gexit
  ```
  Record the exact working command in `CLAUDE.md` once verified.
- Write tests as you go for anything numeric or generative: the damage pipeline,
  affix rolls, coordinate conversion, pathfinding, dungeon validity. Do not write
  tests for rendering or for scene wiring.
- Keep files under roughly 400 lines. Split rather than append.
- Maintain a `CLAUDE.md` with the pinned Godot version, run and test commands,
  the architecture summary, and any gotchas you discover, so future sessions have
  context.
- Maintain a `NOTES.md` logging design decisions and their reasoning, plus a
  running list of known issues and deferred work.
- Commit at each meaningful milestone with a descriptive message.
- If a requirement in this spec turns out to be a bad idea once you're in the
  code, say so and propose an alternative rather than silently deviating.
- Prefer clarity over cleverness. This codebase will be read and extended.

## 7. Definition of done for Phase 1

- The project opens in Godot with no import or script errors, and the main scene
  shows an isometric tile map.
- Clicking a floor tile moves the character there along a sensible path;
  clicking a wall does nothing.
- The character never clips through walls.
- Camera keeps the character centered with smoothing.
- Frame time is stable; a visible counter reports it.
- Two seeds are printed to output and produce identical RNG sequences on reload.
- The GUT suite runs headless and passes, and includes at least: RNG determinism
  across two seeds, screen↔world coordinate round-tripping, and an A* path test
  on a hand-authored grid.
- The simulation steps correctly in a headless test with no scene tree present.
