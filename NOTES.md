# NOTES.md

Design decisions and their reasoning, plus known issues and deferred work.
Required by ARPG_SPEC.md section 6.

---

## Phase 1 — Skeleton

### Decisions

**Hand-rolled A* instead of `AStarGrid2D`.**
Section 4.2 permits `AStarGrid2D` behind a wrapper. Written by hand anyway, for
three reasons: the simulation layer stays entirely free of engine types
(section 3); tie-breaking is under our control, so the same request returns a
byte-identical path every time, which replays and shared seeds will depend on;
and the budgeted shared path queue that section 4.2 wants for monster packs is
far easier to build on an A* we own. Cost is ~180 lines we now maintain.

**Corner-cutting is forbidden on diagonal steps.**
A naive 8-way A* will route diagonally through the seam where two wall corners
touch. `PathFinder._can_cut()` requires both orthogonal neighbours to be open.
Section 7 says the character never clips through walls, and this is where that
is actually enforced — `test_diagonal_cannot_squeeze_between_two_wall_corners`
and `test_player_never_occupies_a_wall_while_travelling` both pin it.

**xorshift128, not PCG32.**
Both are permitted by section 3. xorshift128 needs only 32-bit operations, which
stay exact and easy to reason about under GDScript's 64-bit signed ints; PCG32
needs 64-bit unsigned multiply-and-rotate, which requires careful masking to
emulate and is easy to get subtly wrong. Seeds are expanded through a SplitMix
style mixer so that 0, 1 and 2 — the seeds players actually type — produce
uncorrelated streams rather than near-identical ones.

**Position is held in fractional tile coordinates, not pixels.**
`Actor.pos` is a `Vector2` in tile space. The simulation therefore never needs to
know the isometric projection exists; `Iso` is only ever called by the view. This
is what lets `test_world.gd` assert on movement without touching `Iso` at all.

**Movement consumes waypoints inside one tick.**
`Actor.step()` loops while it still has travel budget rather than moving once per
tick. At high speed a single-move-per-tick actor overshoots a corner waypoint and
can end up inside a wall. This is the second half of the no-clipping guarantee.

**Static tiles and moving entities are separate nodes.**
`WorldView` repaints only when the grid is bound; `EntityView` repaints every
frame. Repainting ~1000 diamonds per frame would eat the budget section 2
reserves for 60+ entities.

**The camera is moved on the physics tick, not in `_process`.**
With `physics_interpolation=true`, Godot forces `Camera2D` into physics process
mode and interpolates its transform itself. Writing `camera.position` from
`_process` fights that and judders. `EntityView` still interpolates by hand,
because it paints from simulation state in `_draw()` rather than moving a node
transform. `process_callback = 0` is set explicitly on the camera so the mode is
declared rather than silently overridden.

**Re-pathing happens on the tick, not on mouse motion.**
Hold-to-move (section 4.2) re-paths from `_physics_process`, so the cost is
bounded by tick rate rather than by how fast the mouse moves.

### Known issues

- ~~**Nothing has been confirmed visually.**~~ Resolved during Phase 2 — see
  "Phase 1 finally got looked at" below.
- `physics_interpolation=true` imports and runs clean. Motion is smooth at a
  steady 60 fps / 16.67 ms in the captures, but "smooth in a screenshot" is not
  a real interpolation check; a stutter test still wants a human eye or a
  frame-time trace.
- The FPS readout reports `Engine.get_frames_per_second()`, which is an average.
  Section 7 asks for stable *frame time*; a proper frame-time graph with a 1%-low
  figure would show stutter that this number hides.

### Deferred

- **Depth sorting between entities and walls** (section 4.1). With one actor on
  a map whose walls are drawn back-to-front, nothing currently overlaps wrongly.
  Needs solving before Phase 2 puts monsters behind pillars.
- **`TileMapLayer` and a real isometric `TileSet`** (section 4.1). Phase 1 draws
  diamonds directly in `_draw()`. That was the right call for placeholder art
  and exact control, but section 4.1 specifies a `TileSet`, and Phase 3's
  generators will want one. Revisit when there is real tile art to place.
- **Budgeted shared path queue** for monster packs (section 4.2). The pathfinder
  is ready for it; there is nothing to schedule yet.
- Path smoothing uses a conservative sampled line-of-sight walk. It is correct
  but O(steps) per check; if profiling shows it mattering, swap in a proper
  supercover line.

---

## Phase 1 finally got looked at

Phase 1 shipped with "nothing has been confirmed visually" as its headline known
issue. It has now been confirmed, during Phase 2, and the renderer was fine —
but getting an image of it took longer than expected, because the screenshot
harness was broken in three independent ways that all failed *quietly*.

**The driver was screenshotting the desktop, not the game.** `Resolve-Godot`
preferred the `godot.cmd` shim, and `Start-Process -PassThru` on a `.cmd` hands
back the **cmd.exe interpreter**, not the game. Everything downstream then
operated on a hidden 0x0 console: `hud` reported `client=0x0`, focus went to a
window nobody could see, and the capture returned whatever was actually on top.
The output looked exactly like a renderer that draws nothing. The lesson is the
same one `verify_gd.sh` taught in Phase 1 — *a check that always passes looks
identical to a check that works* — so the driver now treats a 0x0 client rect as
a hard error instead of carrying on.

**Detaching the process and knowing its pid pulled in opposite directions.**
Launching the `.exe` directly gives the right pid, but the game becomes a child
of the agent's shell and is reaped when the tool call ends. Launching the shim
survives precisely *because* the game is an orphaned grandchild — and that is
why the original bug hid for so long. `Win32_Process.Create` gives both: spawned
by the WMI service, so it is in no job object of ours, and it still returns the
real pid.

**`SetForegroundWindow` is a no-op from a background process.** Windows refuses
foreground activation to a process that does not already own it, and does so
without raising. Combined with cropping, that produces a screenshot of the
editor with the game's exact dimensions. `SetWindowPos(HWND_TOPMOST)` needs no
such rights.

### The one that was a real game bug

Activating a window under the cursor makes Godot observe a left-button press
that nobody made. `main.gd` latches hold-to-move on that press — so the act of
screenshotting the game made the character walk off and start killing things,
and several minutes went into believing the player was auto-attacking.

The sim was innocent (`test_player_never_acts_without_an_order` now pins that),
but the latch itself was genuinely unsafe: `_routing` was edge-triggered with no
path to clearing except a matching button-up. Any focus change mid-drag hands
that button-up to whatever took focus, and the character then walks at the
cursor forever with nothing touching the mouse. A real player alt-tabbing hits
this. `main.gd` now clears `_routing` on focus-out.

Worth keeping in mind for Phase 4's UI: input state that is *derived* from
events needs an explicit reset path, or it eventually gets stuck.

### What was actually confirmed on screen

Isometric map with correct diamond tiles, lifted walls and both pillars; the
corridor dog-leg; player and monsters with shadows; monster life bars appearing
only once damaged; floating damage numbers including yellow crits; corpses;
the target ring and the A* path polyline bending around a pillar; a click on
pillar tile (8,8) refused with the player unmoved; death and respawn cycling 22
times without drift; a steady 60 fps / 16.67 ms.

---

## Phase 2 — Combat

### Decisions

**`Combatant extends Actor`, and `Monster extends Combatant`.**
Section 3 allows a "component-ish structure" and explicitly forbids a general
ECS. Everything that fights also moves, so inheritance is honest here rather
than a composition ceremony over a two-deep hierarchy.

**Per-type stats live in `PackedInt32Array`, not `Dictionary`.**
A `Dictionary` lookup returns `Variant`, and the project's `unsafe_*` = error
settings reject that at every call site. Indexing by `Damage.Type` keeps the
values statically typed and the array dense at five entries.

**The crit roll is always drawn, even at 0% crit chance.**
Drawing it conditionally would make the RNG stream depend on the attacker's
stats, so two runs of the same seed would diverge the moment a character's crit
chance changed. Seed reproducibility is player-facing (section 3), so the roll
is unconditional and the result discarded.

**`DamageResult` carries every intermediate value, not just the total.**
Combat bugs are almost always "which of the six steps went wrong", and a result
that only reports the final number cannot answer that. It also gives Phase 4's
combat log something to read.

**Armour uses diminishing returns; resistances are capped.**
`armour / (armour + 100)` capped at 75%, so each point is worth less than the
last and 100% mitigation is unreachable. Section 4.3 mandates the pipeline
order, not the mitigation curve, so this is a choice — but an uncapped linear
curve makes armour either worthless or absolute, with almost no band in between.

**Combat is recorded as `CombatEvent` data, drained by the view.**
The simulation never calls into the view. `World.events` is cleared at the start
of each `step()` and `Main` drains it once per tick into `EntityView`, which is
what lets the whole of combat run headlessly.

**Monsters get a `RETURN` state rather than leashing straight to `IDLE`.**
The original leash set `IDLE` and stopped the monster where it stood. Since
`IDLE` re-aggros any player inside its radius on the very next tick, a leashed
monster oscillated `IDLE -> APPROACH -> IDLE` forever and never went home. The
test that was supposed to catch this spawned the monster two tiles away, where
it reached attack range after 0.6 tiles and so never tripped a 1.0 leash at all
— it asserted on a code path it never executed. `RETURN` ignores the player
entirely until it arrives, which is what makes the loop impossible.

`leash_radius` must stay comfortably larger than `aggro_radius` (14 vs 7). If it
were smaller, a player standing outside the leash but inside aggro range would
make the monster pendulum out and back forever.

**Player death is registered in `World.step()`, not by the attack that caused
it.** Registering it at the damage site means any *other* route to zero life
leaves `respawn_countdown` at 0, and `_step_dead_player` then decrements it
straight past zero and revives the player on the next tick. Every damage-over-
time effect in section 4.3 has exactly that shape, so `step()` owns the
transition and each death gets the same respawn cycle regardless of source.

**Only damaged monsters draw a life bar.** A screen of full bars is noise. The
player's bar is always drawn, because the player's health is the one number that
always matters.

### Known issues

- **The player has no attack input other than clicking a monster.** There is no
  attack-in-place, no facing, and no way to swing at empty air. Section 4.8's
  named input actions are still not wired up — `main.gd` reads
  `MOUSE_BUTTON_LEFT` directly, which section 4.8 forbids. Phase 4 owns the UI
  and should fix the input map at the same time.
- **`request_attack` targets by tile,** so a monster standing between two tiles
  is briefly unclickable. Fine at one monster per tile; a pack packed shoulder to
  shoulder will feel imprecise. Wants a radius test against fractional positions.
- **Monsters do not collide with each other** and will stack on the same tile
  while converging on the player. Nothing in Phase 2 requires separation, but
  packs will look wrong until they get it.
- **No status effects.** Section 4.3 wants burn, chill, shock and poison. The
  damage types and per-type resistances exist and are tested; the effects
  themselves are Phase 6.
- The respawn is to the level's spawn tile, not a town hub, and costs no
  experience — there is no town until Phase 7 and no experience until Phase 5.

### Deferred

- **Depth sorting between entities and walls** (section 4.1) — still open, and
  now actually reachable: monsters can stand behind a pillar. Confirmed on
  screen that they draw over it. Next phase that touches the renderer should
  take it.
- Ranged, caster, charger and support archetypes (section 4.7) — Phase 6.
- Pack cohesion and line-of-sight aggro (section 4.7). Aggro is currently a
  plain radius check that sees through walls.
- The budgeted re-path queue exists (`REPATH_BUDGET_PER_TICK`) but is a fixed
  count per tick, not a real priority queue. Five monsters cannot stress it;
  revisit when Phase 3 spawns real packs.

---

## Phase 3 — Generation

### Decisions

**Connectivity is guaranteed differently by each generator, and checked the same
way for both.** `RoomCorridorGen` cannot produce an orphan: every BSP node joins
its two children with a corridor, so the recursion tree is itself a spanning
tree over the rooms. `CavernGen` has no such property — cellular automata
routinely pinch a passage shut — so it needs a real connectivity pass. Both are
then put through the identical `LevelValidator`, because "guaranteed by
construction" is a claim about code, and code rots.

**Flood fill uses the pathfinder's movement rules, not its own.**
`PathFinder._can_cut` became public precisely so `GridRegions` could call it. A
flood fill even slightly more permissive than the pathfinder would report a
floor as fully connected that the player cannot cross — the validator would then
certify exactly the levels it exists to reject, and it would do so silently.
`GridRegions` later inlined the rule for speed, so
`test_connectivity_uses_the_same_corner_rule_as_the_pathfinder` pins the two
together against a sealed corner seam.

**Each floor derives its own RNG stream from (world seed, depth).** The obvious
design — one long-lived generator that the dungeon draws from as you descend —
makes floor 7 depend on how much RNG floors 1-6 consumed, so a fight on floor 3
silently relocates the stairs on floor 7. Deriving per floor means a floor is
identical whether you walked to it or a test asked for it directly.
Monsters get a second stream derived from the first for the same reason, so
populating a floor cannot shift its geometry.
`test_fighting_does_not_change_the_next_floor` pins it.

**The connectivity pass fills scraps before it tunnels, not as it goes.**
Doing both in one loop lets a fill land on cells a tunnel has already carved: a
scrap pocket lying between the trunk and a larger pocket gets walled back in on
top of the tunnel, severing the connection just made. Two passes, fills first.

**Tunnels are carved three cells wide.** A one-wide diagonal tunnel is legal to
look at and unwalkable in practice, because the corner rule refuses the seam
between two touching wall corners. Since `GridRegions` applies that same rule,
a thin tunnel produces a level that fails its own validation.

**Generators alternate by depth rather than rolling for one.** Floor 1 is always
rooms so a new game opens somewhere legible, then it alternates. Section 4.6
only asks that both exist and look different; alternating guarantees a player
meets both within two floors, and makes "what should floor N be" answerable in
a test without reproducing a dice roll.

**Descending is not a heal.** Taking the stairs at low life stays a decision.
Phase 7's town hub is the thing that restores you.

**Packs keep clear of the entrance.** Arriving already inside a pack's aggro
radius is an ambush with no counterplay, and on a chain of descents it can
kill repeatedly.

### The 500-level sweep went from 69s to 5s

Section 4.6 asks for 500 generated levels with the invariants asserted. Written
naively that test took 69 seconds, which is enough to stop anyone running the
suite. Three changes, in order of what they bought:

- **The automaton ran on `TileGrid`.** Five smoothing passes over 56x56 is
  ~125k neighbour reads per level, each going through `get_cell`'s bounds
  check, times 500 levels. It now runs on a raw `PackedByteArray` and only
  becomes a grid once it has settled. Counting wall neighbours by summing bytes
  depends on `WALL` being 1 and `FLOOR` being 0, which is now pinned by a test
  rather than left as a comment — flipping the enum would quietly produce
  inside-out caves.
- **`regions()` allocated a full-grid mask per region.** It called
  `reachable_mask()` for each region and scanned the whole result for set bits;
  a rough cavern has dozens of regions. It is now a single flood fill that
  collects members as it goes.
- **Flood fill went through `is_walkable()` eight times per cell.** Walkability
  is now hoisted into a byte mask once per call and the diagonal rule inlined.

Worth remembering the shape of this: none of it was algorithmic. The work was
already O(cells); it was method-call overhead on a hot path, and GDScript
charges a lot for that.

### Frame time on a generated floor

A 56x56 floor is 3136 tiles against Phase 1's hand-authored 1024, and that was
enough to miss the 60fps target in section 2 — 47fps on arrival, 39fps once
un-excavated rock was given a fill. The cost was almost entirely
`draw_polyline`: an antialiased outline per floor tile and per wall top. Both
are gone. The checkerboard already reads as a grid, and wall tops are separated
by their own lit and shaded side faces, so the outlines were drawing lines
through what should read as one continuous wall. Back to a steady 60fps /
16.67ms, and the walls look better for it.

Rock behind the visible wall faces now gets a flat diamond. Phase 2 skipped it
entirely, which was right for a small map, but on a generated floor the
un-excavated mass is most of the screen and the window background showing
through made solid stone read as a hole in the map.

### Known issues

- **Stairs are one-way.** There is no way back up. Section 4.6 only describes
  descending, but a player who descends at low life has no retreat, and Phase 7
  needs a route to town anyway.
- **The exit triggers on contact, with no confirmation.** Walking over the
  stairs descends immediately, so a path that happens to cross them takes them.
  It wants either a click-to-use or a prompt.
- **`MIN_STAIR_SEPARATION` is enforced by the validator but only *sought* by the
  generators**, which place stairs on the furthest-apart pair they sampled. On a
  cramped cavern those two facts could disagree and the sweep would fail rather
  than the generator retrying. It has not fired in 500 levels; if it ever does,
  the fix is a retry in `CavernGen`, not a lower bound.
- **Cavern stair placement and pocket tunnelling both sample rather than compare
  every pair.** Sampling can pick a slightly longer tunnel or a slightly less
  extreme stair pair. That is a deliberate cost trade, not an oversight.
- Area level equals depth. Section 4.6 wants set-piece and boss floors to push
  it independently, which is why `Level` carries both.

### Deferred

- **Set-piece rooms** (treasure vaults, shrine rooms, boss arenas) and **a boss
  every 4 floors** — section 4.6 describes them, section 5 puts them in Phase 6.
- **`TileMapLayer` and a real isometric `TileSet`** — still drawn as polygons in
  `_draw()`. Now that generators exist and floors are 3136 tiles, this is the
  next thing that will matter for both performance and looks.
- **Depth sorting between entities and walls** — carried over from Phase 2 and
  more visible now that caverns have irregular overhangs.
- Monster archetypes beyond the melee shambler, and rare modifiers that change
  behaviour rather than only statlines.

---

## Phase 4 — Loot

Section 4.5 says this is the heart of the game and asks for the most care on it,
so this phase got the most tests: 55 of the suite's 174.

### Decisions

**Affixes are data in one `.tres`, not a directory of files.** Both satisfy
section 3, but a directory has to be enumerated at load time and directory order
is not guaranteed stable across machines — which would quietly break section 3's
promise that a seed rolls the same loot everywhere, since the filtered pool is
selected from by index. One ordered array has one order, always. The array order
is therefore part of the seed contract: append, never reorder.

**Every affix declares a `family`, and that does two jobs.** Generation refuses
two affixes from one family on one item, so nothing drops carrying "Sturdy +8
Armour" and "Adamant +44 Armour" as separate lines. And because every member of
a family must agree on its `stat`, a mistyped stat index shows up as a family
disagreeing with itself.

That second job matters more than it sounds. Enum fields serialise as raw
integers, so `stat = 5` in a hand-written file is `ARMOR` and `stat = 4` is
`MAX_LIFE`, and getting it wrong produces an affix that loads perfectly and
modifies the wrong thing. Nothing else would catch it. The very first probe of
the file format got exactly this wrong, which is why the guard exists.

**The legendary "fixed special modifier" is itself an affix**, flagged
`legendary_only` and excluded from the ordinary pool. It therefore goes through
the same filtering, rolling, tooltip and stat-summing code as everything else,
rather than being a second path that could disagree with the first.

**`Hero.stats` is rebuilt from `base_stats` plus gear, never mutated.** Applying
a delta on equip and reversing it on unequip compounds: equip a ring twice,
unequip once, keep half the bonus forever. `test_repeated_equip_cycles_do_not_compound`
runs five cycles and asserts nothing drifted.

**Life carries across a gear change as an absolute, then clamps.** Carrying the
*fraction* instead would let a player top up by equipping and unequipping a
+life item. This way removing gear can leave you on a sliver but never heals.

**A swap that has nowhere to put the displaced piece is refused outright.**
Swapping gear must never destroy an item. Note that a swap *from the bag* can
never actually fail today — taking the incoming item out frees exactly the
footprint the displaced one needs, because every base in a given slot is the
same size. The guard is for items arriving from outside the bag, which is what
Phase 7's vendor will do. Both cases are pinned, so a future base with an odd
footprint turns the first into a real case rather than a surprise.

**Loot rolls draw from the combat RNG stream, level layout does not.** A drop is
a consequence of a fight, so it belongs on the same stream the fight uses. Floor
geometry has its own stream precisely so it cannot be shifted by how a fight
went (Phase 3).

**`ItemTooltip` is a text builder with no Node in it.** The comparison is the
part with real logic — which stat moved, by how much, against which of two ring
slots — so keeping it out of the scene tree means it is asserted in a headless
test rather than eyeballed. A new ring compares against the *weaker* of the two
worn; comparing against the stronger would report a genuine upgrade as a
downgrade.

### Known issues

- **The four attributes do nothing yet.** Might, Agility, Focus and Vigor
  accumulate from affixes and are shown in tooltips, but nothing reads them —
  section 4.4 assigns them to Phase 5. They are in the pool from the start on
  purpose: adding a "+Might" suffix two phases later would invalidate every item
  already rolled. Until Phase 5, an item whose only affix is an attribute is
  effectively blank, which is a real dead roll a player would notice.
- **Elemental flat damage is summed but never dealt.** `FLAT_FIRE` and friends
  land on `Stats.flat_added`, and the pipeline adds them for the matching damage
  type — but the player's attack is always physical, so only `FLAT_PHYSICAL`
  currently reaches a hit. Phase 6's status effects are where elemental hits
  become their own thing.
- **No way to drop or destroy an item.** The bag fills and the only relief is
  descending, which discards the floor rather than the bag. Phase 7's stash and
  vendor are the intended outlet.
- **Items cannot be moved within the bag from the UI.** `Inventory.move()`
  exists and is tested; nothing calls it yet, because dragging needs a
  drag-and-drop layer the panel does not have.
- **Mouse routing still bypasses the input map.** `toggle_inventory` is a proper
  named action per section 4.8, but `main.gd` still reads `MOUSE_BUTTON_LEFT`
  directly. Carried over from Phase 1 and still outstanding.
- Rarity weights are guesses. Nothing has been balanced against how long a floor
  actually takes to clear.

### Deferred

- **Sockets and socketable gems** (section 4.5) — section 5 puts them in Phase 6.
- **Stash and the town vendor** (sections 4.5, 4.7) — Phase 7.
- Item art. Bag entries are the first letter of the base name on a
  rarity-coloured square, which is legible but obviously placeholder.
- Section 4.5's "rotating random stock" needs the vendor, so the pieces that
  would serve it — weighted base selection by slot — exist but are unused.

---

## Phase 6 — Depth

Built in two sittings. Part 1 was the simulation, committed at a deliberate
pause point with nothing drawn; part 2 is the rendering, the two set-piece
behaviours, and the visual verification part 1 lacked.

### Done, working, and tested

- **Status effects** (section 4.3). One per damage type: burn (fire, damage over
  time), chill (cold, slow), shock (lightning, increased damage taken), poison
  (stacking damage over time), and bleed for physical — the spec asks for one
  per type and names only the four elemental ones. `StatusEffect` /
  `StatusSet` / `StatusRules` under `scripts/sim/status/`.
- **Elemental damage is finally dealt.** Phase 4's `FLAT_FIRE` and friends were
  a known dead stat: a weapon swing is physical, so only `FLAT_PHYSICAL` ever
  reached a hit. `World._apply_elemental_riders()` now sends one extra pass
  through the pipeline per element the attacker adds, each as its own damage
  type so resistances apply and the matching status lands.
- **Monsters are data** (section 3). `MonsterDef` / `MonsterTable` and
  `resources/monsters/monster_table.tres`, with all five of section 4.7's
  archetypes: melee swarm, ranged skirmisher, caster with summons, charger, and
  a support type that buffs nearby allies. `Monster.make_shambler()` is kept so
  the pre-Phase-6 tests still build a monster without a table.
- **AI states** (section 4.7): idle → alerted → approach → attack → reposition →
  flee, plus the RETURN state Phase 2 added. Aggro now requires **line of
  sight** as well as radius, and packs wake together.
- **Bosses** (section 4.6): every fourth floor, three phases driven by remaining
  life, and a telegraphed special that can be walked out of. `BossRules`.
- **Set-piece rooms** (section 4.6): treasure vaults, shrines and boss arenas,
  stamped by `SetPiecePlacer` after generation and before validation. They only
  ever carve, never wall, so neither generator's connectivity guarantee is at
  risk.
- **Sockets and gems** (section 4.5): `ItemBase.max_sockets`, `Item.sockets` /
  `socketed`, five gem bases, rolling at generation, and socketing from the bag
  by clicking a gem in the inventory panel.

### Bugs found and fixed while building it

- `MonsterSpawner._scatter` never re-checked the entrance safe radius, so a pack
  member scattered off its anchor could land inside it. Latent since Phase 3;
  the RNG shift from adding set-pieces is what exposed it.
- A set-piece touching open floor only at a **corner** of its ring came out
  orphaned, because the pathfinder refuses that diagonal. Same failure 1-wide
  tunnels caused in CavernGen. The touch test now requires an orthogonal edge.
- `SetPiecePlacer` compared `position + size` (one past the last cell) against
  the border, rejecting rooms that ended legally on `width - 2`. That is exactly
  where the clamp puts a boss arena, so **boss floors were generating with no
  arena and no boss at all**.

### Part 2: rendering and the set-piece behaviours

- **The boss telegraph is drawn** as a ring on the floor that fills as the
  wind-up completes. Drawn as a *flattened* ellipse, not a circle: the world is
  isometric, so a screen-round shape is not a round patch of ground, and a
  player judging "am I clear of it" from a circle would be judging the wrong
  area. This was the most important missing piece — a telegraph nobody can see
  is not a telegraph, and the mechanic was unverifiable by a human until it
  existed.
- **Status effects are visible** two ways: the combatant's body is washed
  towards the effect's colour, and a row of pips sits under its life bar. The
  tint answers "something is on me" at a glance; the pips say how many and
  which.
- **Bosses render larger** with their own colour and a permanent life bar,
  since a boss's life is the fight's clock. Rares get their own edge colour too.
- **Set-piece floors are tinted** per kind, with a pillar for a shrine and a
  cache mark for a vault. A used shrine greys out rather than disappearing, so
  the player can see they already took it.
- **Shrines do something** (`ShrineRules`): four boons — mending, focusing,
  fury, warding. The boon is derived from the shrine's tile rather than rolled,
  so a seed always offers the same one and *finding* a shrine does not shift the
  RNG stream. Timed boons expire; the same boon refreshes rather than stacking.
- **Treasure vaults hold loot**, placed as ordinary ground items so pickup, a
  full bag and rarity colouring all work exactly as they do anywhere else. A
  vault is a good place to find loot, not a second loot system.
- **Gems come back out.** Clicking a socketed equipped piece pulls its gems to
  the bag rather than unequipping it — unequipping straight to the bag would
  carry the gems along with no way to recover them, since socketing only ever
  reads from the bag.
- **Descending is a clean slate**: statuses, the chill multiplier and shrine
  boons are all dropped on arrival.

### The bug the screenshots caught

Damage over time emitted a combat event **every tick it dealt a whole point**.
Burning at ~21 damage per second is a point roughly every third tick, so a
burning target produced a floating "1" three times a second — and since numbers
rise as they age, the screen showed a *vertical column of ones* above every
affected creature. It also cost real frame time: the staged scene ran at 43fps.

Damage is still applied every tick — that part was correct — but it is now
accumulated in `StatusSet` and reported once every half second, or immediately
if it lands the kill. Numbers became readable ("7", "4", "10" rather than a
stack of "1"s) and the staged scene went 43 → 53fps, with normal play at 59.

Worth remembering the shape of it: the simulation was right and the *reporting*
was wrong, and no test would ever have caught it because every assertion about
damage over time was about damage, not about how often it was announced.

### Known issues

- **`Monster.make_shambler()` is a second source of truth** for a monster that
  also exists in the data table. Only older tests reach it, but it will drift
  from the table entry eventually.
- **The boss telegraph was verified with a staged boss**, not by descending to
  floor 4 and fighting one. The drawing path is identical, but the fight itself
  has never been played through.
- Support monsters buff by overwriting `damage_multiplier` rather than adding a
  tracked modifier, so two supports do not stack and the buff expires on a
  refresh timer rather than when the support dies.
- Vault contents are rolled from the same generator as any drop, just with a
  luck multiplier. Nothing guarantees a vault contains anything *interesting* —
  three unlucky commons is a possible vault.
- Shrine boons are not shown anywhere but a one-line announcement. There is no
  indicator that a timed boon is currently active or how long is left.

### Deferred beyond Phase 6

- Section 4.7's "reposition" is implemented as backing away to preferred range;
  there is no flanking or circling.
- Phase 7 is the remaining phase: town hub, vendor, stash, save/load, minimap,
  options, balance pass, performance profiling. Note that section 4.9's save
  format has to be JSON, not `ResourceSaver` — a `.tres` can carry a script
  reference and a save file is untrusted input.

---

## Phase 5 — Progression

### Decisions

**One rebuild path, `Hero.recompute()`.** Attributes, equipment and skill
passives all feed the same `StatMods` bag and are applied in one place. The
alternative — each system applying its own delta on change and reversing it on
removal — compounds, and the failure is silent: equip a ring twice, unequip
once, keep half the bonus forever. `test_repeated_recomputes_do_not_compound`
runs six rebuilds and asserts nothing drifts.

That also means skill points and affixes reach the character through identical
machinery. Neither can be applied twice, and the character sheet cannot disagree
with the damage the player actually deals, because both read the same rebuild.

**The level table is derived from a formula, not typed out.** Sixty hand-written
thresholds is sixty chances to fat-finger one, and a non-monotonic threshold
makes a level unreachable in a way that is easy to miss. The formula is the
authored artefact. Both directions of the curve are then asserted against each
other at every level, since a lookup that disagrees with its own thresholds lets
a character sit at a level it has not paid for.

**Dodge sits outside section 4.3's damage pipeline.** That six-step order is
fixed by the spec and this is a different question — whether the hit happens at
all — asked before any damage is rolled. The roll is always drawn so the RNG
stream does not depend on who is being attacked, the same reasoning as the crit
roll. Dodge is also capped at 60%: an uncapped avoidance stat eventually removes
the game rather than winning it.

**Death costs experience but never a level.** Section 4.3 asks for a percentage
of experience. Dropping a level would also have to claw back the attribute and
skill points it granted, which means taking away a skill the player has been
using — a worse punishment than the death, and a much worse one to implement
correctly. Experience is floored at the current level's own threshold.

**Levelling refills life and mana.** Not in the spec. A level-up mid-fight that
raises maximum life while leaving current life where it was reads as a
punishment for the thing that just went well.

**Mana regeneration carries a fractional remainder.** Regen is a percentage of
maximum per second, which at 60 Hz is well under one point per tick. Truncating
each tick rounds it to zero and mana never comes back — the kind of bug that
looks like a balance problem. `test_mana_regenerates_despite_being_a_fraction_per_tick`
asserts the fixture is genuinely sub-1 per tick before checking it recovers.

**The three classes differ in statline, weapon and opening skill.** A class
whose only difference is its numbers is not a different playstyle, so each opens
with a different weapon base (two were added for this) and a different active:
the Warden cleaves in a radius, the Kestrel poisons a single target, the
Emberwright throws fire at range. Tests assert all three differ in life, speed
and mana rather than trusting the data file.

**Skill gating is `blocked_reason`, returning a string.** A bool would make the
UI reimplement the rules to explain a refusal, and a UI that reimplements
allocation rules eventually disagrees with the simulation about what is legal.

### Known issues

- **Class choice is not exposed.** All three exist, are tested, and the Hero
  applies any of them, but `World` always builds `ClassTables.DEFAULT_CLASS`.
  Picking one belongs to a main menu, which is Phase 7's shell.
- **Only the first allocated active is usable.** `selected_active()` returns it
  and `[Q]` casts it at the current attack target. A hotbar with cooldown pips
  is section 4.8 work that belongs with Phase 6's other actives.
- **A skill cannot be aimed.** It goes at whatever the player is already
  fighting, so a ranged Emberwright cannot open with one at distance — they have
  to click a monster first. The range check is real and enforced; the aiming is
  what is missing.
- **Might's "carry" half is unimplemented.** Section 4.4 gives Might melee
  damage *and* carry. There is no weight or capacity system to attach carry to —
  the bag is a fixed grid — so only the damage half exists.
- **Attribute points cannot be refunded** and neither can skill points.
  `SkillTree.reset()` exists for tests but nothing offers a respec.
- Level 60 is reachable in principle but the curve has never been played
  against real kill rates, so the pacing is a guess.

### Deferred

- Section 4.4's skill *trees* are three independent branches with a
  points-per-row gate. There are no cross-branch prerequisites or capstones;
  the gate is the only structure.
- Passive skills all modify a `StatKey`. Skills that change behaviour rather
  than a number — the interesting half of a tree — need Phase 6's status
  effects to have anything to modify.

---

## Phase 7 — Shell

Built across two sittings. The first wrote the simulation and the panels and was
paused mid-flight when the session expired; the second — this one — verified the
whole thing on screen for the first time and fixed what that turned up.

### Decisions

**The town is hand-authored, and it is the only level that is.** Every other
floor is generated, but the one place the player returns to over and over is the
one place they should be able to learn the shape of. A procedurally different
town each visit makes "where is the stash" a question that has to be re-answered
every time, which is a cost with no matching payoff.

**The portal is the town's `level.exit`, not a second kind of transition.**
Walking onto it descends through exactly the code path a staircase uses. The
alternative — a `town_portal` case beside the `stairs` case — is two
transition paths that have to agree with each other forever, and the second one
is only exercised on one level in the game. Only the *drawing* differs:
`WorldView` paints a standing ring rather than a hole, because a staircase
graphic in a paved plaza reads as a hole in the ground the player is standing
next to.

**Loading happens at startup, not from a menu row.** `_ready()` calls
`SaveGame.load_game()` and falls back to a new game when it returns null, so
there is exactly one path into a `World` and the "resume or new" question is
answered by whether a file exists. A Load row would let a player discard a live
run with one misclick, and would need a confirmation step to be safe.

**Quitting saves first, and `auto_accept_quit` is off to make that possible.**
Godot closes the window the instant [X] is clicked, which would mean the run is
gone before anything could write it. Taking the notification over turns the
close into a request that arrives while the `World` is still intact.

**Escape means "back" before it means "menu".** `_close_open_panels()` runs
first and the options menu only opens if nothing was open. A player who opened
the trader by mistake should not have to learn which key closes it.

**The options panel derives its key labels from the InputMap.** See below — this
started as a hand-written list and the list was wrong.

### The bug the screenshots caught

The controls list advertised **"F5 save"**. `save_game` was bound to
`physical_keycode` **4194332**, which is `KEY_F1`; `KEY_F5` is 4194336. So the
key the game told the player to press did nothing, and an undocumented key saved
silently. Pressing F5 and watching no file appear is the only way this surfaces:
it is not a parse error, not a runtime error, and every headless test passed
throughout.

This is the same failure mode as the `.tres` enum values in Phase 4 — a binding
that serialises as a bare integer, where a wrong number loads perfectly and does
the wrong thing. The fix was not just the keycode. The panel now reads each
label back out of the InputMap at draw time (`OptionsPanel.key_label`), so the
list can only be wrong about a key by the game genuinely listening for that key.
The hand-written label was a second source of truth for something that already
lived in `project.godot`, and the two drifted the first time it was tried.

`test_save_is_bound_to_the_key_the_panel_advertises` pins it, and was confirmed
to fail — `["F1"] expected to equal ["F5"]` — by putting the old keycode back
before it was trusted. Two companions came with it: every advertised row must
name a real, bound action, and no two actions may share a key.

### What was confirmed on screen

Town with the portal, stash chest and vendor stall all drawn distinctly and the
[F] prompt changing per fixture; the stash panel with bag 60/60 and stash
120/120; the trader with eight stocked items, gold prices and "pays 35% of
value", its rows greyed out at 0 gold; the pause menu with fullscreen and vsync
rows and a green "saved" confirmation; Escape closing an open panel rather than
opening the menu; walking into the portal arriving on depth 1 (rooms) with 12
monsters and the minimap reset to 2% mapped; and a full save → quit → relaunch
round trip restoring depth 1, tile (10,8) and the identical floor.

A steady 60 fps / 16.67 ms throughout, including with a panel open.

**The 43 fps on the first capture was not real.** `Engine.get_frames_per_second()`
is an average and the shot was taken 1.3 s after launch, so it was still
carrying the startup frames. Five seconds in it reads a flat 60. This is the
known-issue caveat from Phase 1 biting an actual measurement — worth remembering
before treating any early FPS reading here as a regression.

### Known issues

- **The minimap reports "31% mapped" in a town the player can see all of.** The
  fraction is over the whole grid including un-excavated rock, so a small level
  can never approach 100%. It is not wrong, but it does not mean what a player
  would read it to mean.
- **The stash and vendor were only ever seen empty.** A level 1 character has no
  loot and no gold, so moving an item between bag and stash, buying, and selling
  have been exercised by tests but never by a hand. The panels' click routing is
  the least-proven code in the phase.
- **Mouse routing still bypasses the input map.** Carried since Phase 1 and now
  the last thing standing between this project and section 4.8. Every keyboard
  binding is a named action; `main.gd` still reads `MOUSE_BUTTON_LEFT` directly.
- **Class choice is still not exposed** (carried from Phase 5). The shell now
  exists to hang a main menu on, which is where it belongs.
- **Balance and profiling, the remaining two items in the phase, are untouched.**
  60 fps is confirmed on a town and on floor 1 with 12 monsters; nothing has been
  measured on a boss floor, and no number in the game has been tuned against how
  long a floor actually takes to clear.

### Harness notes

Two things about this machine changed under the driver and cost time:

- **The game no longer survives past the end of a tool call.** `Win32_Process.Create`
  was chosen in Phase 2 precisely so the process would outlive the shell, and it
  did then. It does not now — the sandbox reaps it. Launch and capture therefore
  have to happen inside a *single* call. Worse, a launch that is never stopped
  leaves an instance running, and the next `launch` finds *that* window: one
  capture showed tick 7640 and a player standing where a previous run had left
  him, which looks exactly like a game that ignored the input just sent to it.
  Kill stray instances before trusting a screenshot.
- **`CopyFromScreen` fails with "The handle is invalid"** once the desktop
  session stops being interactive — a lock screen or a disconnected monitor does
  it. It is not the driver and not the game: a bare `CopyFromScreen` on a 100x100
  bitmap fails identically while `hud` still reports a healthy 1280x720 client.
  Synthetic keystrokes stop landing at the same moment. If captures start
  failing mid-session, check the desktop before debugging anything else.

### Deferred beyond Phase 7

- Drag-and-drop within the bag. `Inventory.move()` has been tested since Phase 4
  and still has no caller.
- Depth sorting between entities and walls — carried since Phase 2 and now the
  oldest open item in the file.
- `TileMapLayer` and a real isometric `TileSet`, also carried since Phase 1.
- A main menu: class choice, seed entry, and a real new-game/continue split.

### Performance profiling

Section 5 lists profiling as a Phase 7 deliverable and section 2 sets the bar:
60 fps with 60+ active entities. Neither had ever been measured. Three tools now
exist for it — `tools/bench_sim.gd` (headless, simulation only),
`tools/stage_floor.gd` (writes a save parked on a deep floor, so the game can be
launched straight into a crowded level), and a `--profile` flag on the game
itself that reports mean, median, 99th, 1% low and worst frame time on exit.

**The simulation is not the bottleneck, by two orders of magnitude.**

| entities | state | avg tick | share of a 16.67 ms frame |
|---|---|---|---|
| 43 (depth 25) | aggro | 0.27 ms | 1.6% |
| 60 (forced)   | aggro | 0.54 ms | 3.2% |
| 150 (forced)  | aggro | 1.32 ms | 7.9% |
| 250 (forced)  | aggro | 2.14 ms | 12.8% |

**The renderer, with vsync off so the number is not clamped:**

| floor | tiles | monsters | mean | 1% low |
|---|---|---|---|---|
| town | 572 | 0 | 1.19 ms (841 fps) | 3.13 ms |
| depth 25 | 3136 | 49 | 13.54 ms (74 fps) | 15.39 ms (65 fps) |
| depth 45 | 3136 | 82 | 14.57 ms (69 fps) | 16.69 ms (60 fps) |
| depth 65 | 3136 | 112 | 15.27 ms (66 fps) | 17.47 ms (57 fps) |
| depth 90 | 3136 | 147 | 16.30 ms (61 fps) | 18.65 ms (54 fps) |

So section 2's target is **met on the mean** — 82 entities at 69 fps — and
**missed on the 1% low**, which drops under 60 fps from about 80 entities up.

### Where the frame actually goes, and why it matters

Subtracting across those rows: each monster costs about **28 microseconds**, so
all 49 on a depth 25 floor come to 1.4 ms. The other **12 ms is the static tile
layer** — roughly 90% of the frame, spent on the one thing in the scene that
never changes.

`WorldView` only re-runs `_draw()` when the grid is bound, which is why this was
invisible for six phases. But Godot replays a canvas item's *draw command list*
every frame regardless, so ~3136 individual `draw_colored_polygon` calls are
re-issued 60 times a second whether or not anything moved. There is also no
culling: a 1280x720 viewport shows roughly 450 tiles, so about **85% of that
12 ms is drawing floor that is off screen.**

This is the measured argument for the `TileMapLayer` and isometric `TileSet`
that section 4.1 asks for and that has been deferred since Phase 1. A
`TileMapLayer` batches into a mesh and culls by viewport, which is exactly the
two things missing. Until then, every floor costs the same 12 ms whether it is a
corridor or a cavern, and entity headroom is whatever is left of 4 ms.

Worth noting what this does *not* justify: the per-monster cost is already cheap
and nothing about `EntityView` needs attention. The 500-level sweep's lesson
applies again — the expensive thing was not where it looked.

### The measurement that was nearly reported as a catastrophe

The first windowed numbers said 21 fps at depth 25 and 28 fps in an empty town,
reproducible across runs, with the engine's own counter, `delta`, and wall clock
all agreeing. All three were right and the conclusion drawn from them would have
been wrong.

An empty 572-tile town cannot cost 35 ms on a Radeon 890M, and that implausibility
is what saved it. 35.2 ms is two 60 Hz refresh intervals and 47.6 ms is three:
the game was missing the vsync deadline and dropping to 1/2 and then 1/3 of
refresh. The window was launched from the agent's terminal and sat *occluded
behind it*, and DWM throttles presentation for an occluded window. Earlier in
the session the same scene read a true 60 fps, because `driver.ps1` pins the
window `HWND_TOPMOST`.

With vsync disabled the town renders in 1.19 ms — 840 fps, a 30x difference from
the same build minutes earlier. Two lessons worth keeping:

- **Never profile through vsync.** It clamps every scene to the same number and
  cannot distinguish 300 fps of headroom from barely making 60. `--novsync`
  exists for this.
- **Three metrics agreeing does not make them right** when they all measure the
  same run through the same distorted path. The check that worked was a sanity
  argument about the hardware, not a fourth measurement.

---

## Section 4.1 — The `TileMapLayer`

Deferred since Phase 1 as a tidiness item, promoted by Phase 7's profiling to
the highest-value outstanding one, and done here. The static tile layer was
~12 ms of a 16.67 ms frame; it is now under 1 ms on every floor measured.

### What the change actually is

`WorldView._draw()` used to paint the whole grid as individual polygons. It now
paints nothing but the overlays — stairs, the town portal, set-piece marks, the
stash and the vendor — and the tiles live in a `TileMapLayer` child that is
repainted only when a level is bound.

The split is the point, and it is a split by *how often a thing changes*, not by
what it is. The overlays stayed in immediate mode deliberately: there are at
most a few dozen of them, they change state during play (a spent shrine greys
its mark), and their cost is bounded by the level's set-piece count rather than
by its area. Moving them into the tile layer would have bought nothing and cost
the ability to redraw one of them without restamping 3136 cells.

**The atlas is generated, not authored.** ARPG_SPEC.md section 1 forbids
third-party assets, so `TileAtlas` rasterises a 640x48 texture from the same
colour constants the polygon renderer used — ten columns, one per tile kind,
with the checkerboard baked as two columns per floor kind so `floor_tile()` is a
single add. The look is meant to be indistinguishable, and a before/after pair
of screenshots of the town says it is.

### The half-tile offset, which a test caught and an eye would not have

Godot's isometric `DIAMOND_DOWN` layout does **not** agree with `Iso`.
`map_to_local(t)` returns `Iso.tile_to_world(t) + (TILE_W/2, TILE_H/2)`.

This was written into the code as an assumption — the first draft of
`TileAtlas.build()` carried a comment asserting the two were "exactly" equal —
and `test_tile_map_layer_agrees_with_iso_projection` failed on all 289 of its
coordinates immediately. A probe confirmed the delta is a constant
`(32, 16)` at every coordinate including negatives: the basis vectors match, and
only the origin differs, so one translation reconciles the whole map.
`TileAtlas.align_to_iso()` applies it, derived from the tileset rather than
written as a magic constant.

Worth being clear about what would have happened without the test. Every actor,
every click and the camera project through `Iso`; only the tiles went through
Godot. A half-tile offset between them is not a crash and not obviously wrong in
a screenshot of a symmetrical map — it is the floor sliding out from under the
characters standing on it, and it would have been found much later and blamed on
something else.

### Measured, on the same staged floors, vsync off

The Phase 7 table could not be used as the "before" column: it records 147
monsters at depth 90 where the same tool now stages 41, so the two sets are not
comparable. The old renderer was re-measured on today's floors instead.

| floor | monsters | mean before | mean after | 1% low before | 1% low after |
|---|---|---|---|---|---|
| town | 0 | 1.67 ms | 0.68 ms | 3.70 ms | 8.49 ms |
| depth 25 | 43 | 14.18 ms | 1.56 ms | 20.42 ms | 4.11 ms |
| depth 45 | 48 | 12.81 ms | 2.15 ms | 23.75 ms | 4.99 ms |
| depth 65 | 48 | 12.06 ms | 2.14 ms | 21.67 ms | 4.68 ms |
| depth 90 | 41 | 8.99 ms | 1.70 ms | 19.02 ms | 5.50 ms |

Section 2's bar — 60 fps with 60+ active entities — was previously met on the
mean and missed on the 1% low. It is now met on both with roughly a 3x margin,
and the deep floors are no longer the expensive ones: at 1.7-2.2 ms a frame the
tile count has stopped mattering, which is exactly what culling was supposed to
buy.

**One number went the wrong way.** The town's 1% low rose from 3.70 ms to
8.49 ms while its mean more than halved. It is a one-off hitch, most plausibly
the tile layer building its mesh, and 8.49 ms is still half a frame — but it is
a regression and it should not be buried in an otherwise very good table.

### Smaller things that cost time

- **`monsters on the floor: 0`.** Batching five profile runs into one PowerShell
  loop made every run report zero monsters, while the same runs standalone
  reported 43. The frame times were identical between batched and standalone, so
  only that one line was affected — but it looked exactly like the staged save
  failing to load, and it nearly got debugged as one. Read `--profile`'s entity
  count from a standalone run.
- **Integer division is an error here.** `Iso.TILE_W / 2` fails the build under
  `debug/gdscript/warnings/`. Hoisted into `HALF_W` / `HALF_H` with one
  `@warning_ignore` each rather than suppressed at five call sites.
- **`assert_almost_eq` cannot compare `Color`** — it needs `>=`, which Color has
  no operator for, and the failure surfaces as "Unexpected Error: Invalid
  operands" rather than as an assertion. Compare channels as floats, with a
  tolerance wider than one 8-bit step because the atlas is `FORMAT_RGBA8`.

### Still deferred

- Depth sorting between entities and walls. The tile layer is y-sorted now, but
  `EntityView` is still a separate canvas item drawn wholesale on top, so a
  character behind a wall is still drawn in front of it. The oldest open item in
  this file, and the tile layer's y-sorting is the half of it that now exists.
- Drag-and-drop within the bag; `Inventory.move()` still has no caller.
- Mouse routing through the input map (section 4.8).


## The main menu — and the class nobody could play

### What was actually wrong

`class_table.tres` has held three fully authored classes since Phase 5: three
statlines, three starting weapons, three starting skills, and twelve skills each
across three branches. Two of them had never been played. Not because anything
was broken, but because `World.class_id` defaulted to `warden` and there was no
screen anywhere that could set it.

That is the whole justification for this piece of work. Section 4.4 asks for
"three classes with genuinely different playstyles", and the honest status
before today was that the game had one class and 24 unreachable skills.

### The bug that was hiding behind it

Wiring the menu up meant reading `class_id` carefully for the first time, and it
turned out `SaveGame.restore()` did this:

```gdscript
var world: World = World.create_game(world_seed)
world.class_id = StringName(...)          # too late
```

`class_id` is read exactly once, by `_make_player()`, during `_init`. Everything
that makes a class a class — the statline, the skill tree, the starting weapon —
is built there. Assigning the field afterwards changes nothing except the label,
so a saved Kestrel came back as a Warden holding a Warden's axe with a Warden's
tree, and *called itself* a Kestrel. It would then save that way too.

This could not be observed while Warden was the only reachable class, and a
test written against the default class would have passed. `test_main_menu.gd`
loops over all three deliberately, because passing for Warden is precisely what
the broken version did. The fix is to pass the class into the constructor, and
`World._init` now takes it as a fourth (defaulted) argument so every existing
caller keeps producing the Warden it always did.

`_make_player()` also now writes the class it actually built back to
`class_id`. A save naming a class that no longer exists still falls back to the
first one, but the world no longer records an id that its own hero does not
match — otherwise the next save writes the unknown id straight back out.

### Handing a choice across a scene change

`change_scene_to_file` cannot carry an argument: the new root's `_ready()` runs
before any caller can touch it. So the menu builds the `World` itself — either
`World.create_game(seed, class)` or `SaveGame.load_game()` — parks it on
`GameStart`, and `main.gd` collects it on the way up.

`GameStart.take()` falls back, when nothing is parked, to exactly what `main.gd`
used to do inline: resume the save, else start a new game on seed 1337. That
fallback is not a defensive leftover. It is the path taken by
`godot --path . scenes/main.tscn`, by `--skip-menu`, and by every profiling run,
and it is why making the menu the main scene did not invalidate the
`stage_floor` → `--profile` workflow or any of the numbers in this file.

`--profile` implies `--skip-menu`, on the grounds that a profiling run cannot
click Begin. Verified both ways: with the flag the RNG proof prints and the
frame-time block comes out; without it the game sits on the menu and neither
appears.

### Things worth knowing

- **`enum Button` loses to Godot's `Button` node class.** It parses, and then
  every signature mentioning it silently resolves to the *node*. The error —
  `argument 1 should be "Button" but is "MainMenu.Button"` — reads like the
  enum is at fault rather than the name being taken. Renamed to `Action`.
- **Testing a corrupt save file fails GUT even when the code is right.**
  `JSON.parse_string` pushes an engine error on bad input, and GUT counts any
  engine error as a failed test. `load_dict` handles it exactly as intended.
  That path stays tested at the dictionary level in `test_shell.gd`.
- **`SaveGame.peek()` is deliberately not `restore()`.** The menu wants one line
  of text — "Kestrel level 12 depth 7" — and restoring costs a town generation,
  a full item rebuild and a vendor restock. It returns a small typed `Summary`
  rather than a Dictionary, because the caller is UI and this project treats
  `unsafe_*` as errors; handing a screen a raw Dictionary would push Variant
  unwrapping out into the one place that has no business doing it.
- **`max_mana` is not `ClassDef.base_mana`.** The first version of the statline
  test asserted it was, and an Emberwright opens on 104 from a base of 80 —
  `recompute()` adds the Focus contribution. Asserting equality there would have
  been asserting that attributes do nothing.
- **The overwrite warning gets reserved space whether or not it is shown.**
  Starting a new character does not delete the save, but the next save
  overwrites it, and there is one slot. The warning says so. Its room under
  Begin is held open unconditionally, because buttons that move between one
  launch and the next are worse than a little empty space.

### The bug the menu shook out of the pause screen

Adding "Save and exit to menu" to `OptionsPanel` meant clicking a pause-menu row
for the first time from the driver, and it did not work. Worse, it half worked:
the row did nothing and the character walked off across the floor with the pause
menu still open.

`_gui_input` was hit-testing `get_local_mouse_position()`. For a human that is
the same point the click carries. For a synthetic click it is not — the driver
posts the button event without the cursor reliably standing on that point when
the frame is handled — so `_row_under()` returned -1, the panel declined the
event without calling `accept_event()`, and it fell straight through to
`main.gd`'s move order.

This is pre-existing and predates the menu; it has been in `OptionsPanel` since
Phase 7 and was never noticed because no test and no session had clicked a row.
It cost a long time to find because every symptom points at the driver: clicks
that land correctly one run and not the next look exactly like the drift the
skill file already warns about. Two runs *did* work, which made it look
intermittent rather than wrong.

Both panels now read `InputEventMouseButton.position`, which Godot has already
made control-local by the time `_gui_input` sees it. The real payoff is that a
click became something a test can deliver: `test_shell.gd` now drives every
pause row by synthetic event and asserts one signal each, and
`test_main_menu.gd` does the same for the class cards and for the gap between
them. That is a far better guarantee than a screenshot of a cursor.

### Still not done here
- One save slot. `peek()` takes a path, so multiple slots are mostly a screen.
- No keyboard navigation on the menu — `choose()` exists and is public, which is
  the half of it that would be fiddly later.


## The balance pass, part 1 — measuring it

Phase 7's last untouched deliverable. Nothing in this game had ever been tuned
against how long a floor actually takes to clear, because nothing had ever
measured it. `tools/bench_balance.gd` measures it: a bot plays the descent
headlessly, three seeds per class, and reports clear time, deaths, lowest life,
damage dealt and taken, and how much gear it managed to put on.

It is not a GUT test, for a different reason than `bench_sim.gd` is not one.
`bench_sim` measures wall-clock, which a slower machine would fail for reasons
unrelated to the code. This measures the simulation, which is deterministic, so
an assertion would be *legitimate* — there just isn't a correct answer to
assert. "Floor 20 takes 90 seconds" is neither pass nor fail until someone
decides what the game is supposed to feel like.

### The result

No class gets past floor 2. Not on any of the three seeds.

| class | deepest floor | deaths | floors abandoned |
|---|---|---|---|
| Warden | 2 | 6 | 2 of 5 |
| Kestrel | 1 | 9 | 3 of 3 |
| Emberwright | 2 | 10 | 3 of 4 |

The clearest single row is the Warden's floor 1, the one floor anything cleans
up: 12 monsters, 49.5 seconds, 6.2 damage dealt per second, 3.5 taken per
second, and a low-water mark of 16% life. Multiply it out — 3.5 x 49.5 is 173
damage taken against a 157 life pool. **Clearing the first floor costs more
than a full life bar**, and it only survives because reaching level 2 refills
it. Floor 2 is 15.5 monsters and 5.4 taken per second; the arithmetic stops
being close.

### Why, precisely

Three numbers, and the third is the one that matters:

1. Player damage is around 6/second at level 1. A floor-1 monster has 34 life
   behind 12 armour, so a monster takes about six seconds to kill.
2. A monster deals about 5 per swing every 0.8s, so a pack of three out-damages
   a Warden's mitigation faster than the Warden kills one of them.
3. **There is no way to get life back.** `heal_full()` is called on exactly
   three occasions: setting a class, levelling up, and respawning. A Mending
   shrine gives 45%, once, if the floor has one and the boon rolls that way.
   There are no potions — the spec never mentions any, and section 4.8's
   "health and mana orbs" are the HUD readout, not consumables.

So damage taken is cumulative across an entire floor while the life pool is
fixed. That is the whole problem. Points 1 and 2 are ordinary tuning; point 3
is structural, and no amount of tuning the other two hides it — it only moves
the floor at which the character runs out.

`ClassDef` already carries `mana_regen_percent`, and mana does regenerate. That
there is no `life_regen_percent` beside it looks much more like an omission than
a decision.

### What the probe cost to get right

Four separate bugs, all mine, all of which produced *plausible* numbers:

- **`World.step()` descends by itself** the tick the player stands on the exit.
  The bot also called `world.descend()`, so it skipped every other floor and
  reported depth 2 numbers under depth 1 — while also logging "could not reach
  the stairs" on every seed, because the player had already been moved off the
  floor the walk was aiming at.
- **A death is registered at the top of the *following* tick**, deliberately, so
  that damage over time and a sword swing take the same route to the respawn.
  The bot broke out of its loop the moment life hit zero, one tick early, and
  counted zero deaths on floors the character had visibly died on. It read as
  "survived at 1% life" for a while, which is a much more interesting and
  entirely fictional result.
- **The bot only looted floors it cleared**, and it was not clearing any, so it
  fought every floor in starting gear. That is a difficulty no player would ever
  experience.
- **A rejected trial equip left the slot empty.** Equipping displaces the worn
  item into the bag; the revert took the trial piece off but never put the
  displaced one back. An empty slot then made that displaced item an upgrade
  again on the next pass, forever. The hill climb cycled, and the probe hung —
  8+ minutes on a run that now takes 19 seconds. A strictly increasing score
  cannot cycle, so the loop cap that caught it also proves the score was not the
  pure function of the worn set it was written to be.

The lesson worth keeping: every one of those produced a *readable table*. None
crashed. A probe that plays the game is a program that can be confidently wrong,
and its output has to be distrusted exactly as much as the thing it measures.

### While in there: pathfinding cost

`PathFinder.find_path` on a 56x56 floor, by distance, averaged over 100 calls:

| tiles apart | raw A* | with smoothing | raw waypoints |
|---|---|---|---|
| 4 | 0.09 ms | 0.11 ms | 5 |
| 11 | 0.24 ms | 0.39 ms | 12 |
| 25 | 1.98 ms | 2.11 ms | 29 |
| 38 | 0.72 ms | 1.50 ms | 39 |
| 57 | 6.98 ms | 8.20 ms | 77 |

A* dominates; smoothing adds 15-100%. A corner-to-corner path costs half a
frame. This is **not** currently a gameplay problem — the player can only click
what is on screen, which caps a click at roughly 20 tiles and 1-2 ms, and
monster repathing is already rate-limited by `MONSTER_REPATH_INTERVAL` and
`REPATH_BUDGET_PER_TICK`. It is recorded because it is not obvious from reading
the code, it is invisible in the frame-time profile (which runs with no input),
and it is what made an early version of the probe unusably slow: re-issuing
`request_move` on a timer rather than only when the actor had stopped turned
pathfinding into the entire cost of the run.


## The balance pass, part 2 — changing it

Part 1 measured the descent and found no class getting past floor 2. The cause
was structural: no life recovery, so damage taken accumulated across a floor
against a fixed pool. The chosen fix was life regeneration on `ClassDef`,
mirroring the `mana_regen_percent` that was already there, with a target of
"steady attrition" — floors are survivable but cost something, roughly a death
every 5-10 floors, life dipping below 40% on most floors.

### What changed, and why each one

| Knob | Was | Now | Why |
|---|---|---|---|
| `ClassDef.life_regen_percent` | — | 2.5 / 2.0 / 1.6 | The whole point. Percentage of maximum, so it keeps pace with a life pool that grows with Vigor and gear. Warden highest, Emberwright lowest. |
| `Monster.LIFE_PER_TIER` | 0.35 | 0.15 | Monster life grew 35% a floor against player damage growing ~4% a level, so time-to-kill grew without bound. |
| `Monster.DAMAGE_PER_TIER` | 0.22 | 0.09 | Same shape, other direction. |
| `Monster.ARMOR_PER_TIER` | 4 | 2 | Compounds with life into effective life faster than it reads, because armour has diminishing returns. |
| `MonsterSpawner.LEVELS_PER_EXTRA_PACK` | 2 | 4 | Monster count costs a floor twice — more to kill, and longer spent being hit — so it compounds roughly quadratically into damage taken. |
| `Attributes.MIGHT_DAMAGE_PERCENT` | 0.8 | 1.4 | Player damage now roughly keeps pace with the monster curve from levels alone; gear is what gets you *ahead* of it. |
| `Attributes.FOCUS_SPELL_DAMAGE_PERCENT` | 1.0 | 1.5 | Same, smaller factor — Focus already bought more per point, and mana besides. |
| `Attributes.VIGOR_LIFE` | 3.0 | 4.0 | Life is what stands between a character and a floor's cumulative damage, and it now also sets the regeneration rate. |
| `Attributes.AGILITY_DODGE_PERCENT` | 0.22 | 0.5 | See below. |
| `LevelCurve.xp_reward` | 8 + 5/lvl | 14 + 8/lvl | Characters were arriving at depth 4 still around level 4, meeting tier-3 monsters with a level-4 statline. |
| `gravehound` / `fen_warlock` / `pale_chanter` min area level | 3 / 4 / 5 | 5 / 7 / 9 | The depth 3-4 difficulty spike was composition, not scaling: `took/s` doubled where these arrive. |

**The Agility one is not a tuning change, it is a bug.** At 0.22% per point the
Kestrel — the class whose own description is "dodges what it cannot", and which
starts with the most Agility of the three — had a 2.4% chance to avoid anything
at level 1. Its defensive identity did nothing at all, while its statline still
charged for it in the life and armour it does not have. `DODGE_CAP` at 0.60 was
already there to stop avoidance running away; nothing was ever close to it.

### Where it landed

Warden, averaged over three seeds, before and after:

| depth | clear before | deaths before | life low before | clear after | deaths after | life low after |
|---|---|---|---|---|---|---|
| 1 | 49.5s | 0.00 | 16% | 46.2s | 0.00 | 82% |
| 2 | 123.9s* | 3.00 | 1% | 53.3s | 0.00 | 55% |
| 3 | — | — | — | 58.3s | 0.00 | 36% |
| 4 | — | — | — | 89.7s* | 3.00 | 1% |

Floors 1-3 now clear with no deaths and a properly descending attrition curve —
82%, 55%, 36% — which is the shape "steady attrition" asks for. The Kestrel
reaches depth 5 and the Emberwright depth 4, both from a previous best of 1-2.

### What is still wrong

**Depth 4 is a cliff, not a slope.** The Warden goes from clearing floor 3
without dying to three deaths on floor 4, and `took/s` jumps from 5.3 to 9.5.
Staggering the archetypes moved the cliff from depth 3 to depth 4; it did not
remove it. Something about that band is still discontinuous and it has not been
run down.

**Nothing past depth 7 has been measured at all.** The bot cannot get there, so
every number above depth 5 in this game remains exactly as unverified as it was
before the balance pass started. The deep-floor scaling constants are now
*defensible* rather than *tested*.

**One seed per class still ends in "could not reach the stairs"**, which is the
probe failing rather than the game, and it truncates that seed's run. Averages
in the tables above are therefore over fewer samples at depth than at the top.

**The death penalty was much larger than section 4.3 says — fixed.** The spec
asks for "lose a percentage of experience". What happened was that, plus losing
the entire descent: `descend()` from town always went to depth 1 and there were
no waypoints, so dying on floor 20 meant walking back down twenty floors. It was
recorded here as probably the single largest remaining balance problem, because
unlike the experience penalty it compounded — every death multiplied the cost of
the next one. See "Death costs the floor, not the descent" below.

### On tuning several things at once

Everything in the table above was changed across four measured iterations, not
one at a time, so the individual attributions are reasoned rather than measured.
The two that were isolated well enough to be confident about are
`LEVELS_PER_EXTRA_PACK` (the single change that moved floors 3-10 from
unclearable to survivable) and the archetype staggering (which moved the cliff
by exactly one floor). The rest move together and should be re-derived if any of
them is revisited.


## The UI pass — section 4.8

Three of section 4.8's bullets were outstanding together, and they turned out to
be one piece of work rather than three: you cannot build a hotbar with cooldown
sweeps out of hand-computed rectangles, and rebuilding a panel on containers
deletes its hand-rolled hit test, which is what the input-routing bullet was
really about.

### Health and mana orbs

`ResourceOrb` is one widget with a `kind`, because a life orb and a mana orb
differ only in colour. The fill is a horizontal slice rising from the bottom of
the circle — a globe that drains, not a bar bent into a ring — built as a polygon
of the circle's own points below the waterline, so the orb's edge clips the fill
for free.

The one subtlety: those points come off the circle in angular order and the two
ends of the flat top are appended last, so they have to be re-sorted by angle
around the centre or the polygon self-intersects into a bowtie. That is the sort
of thing that looks fine at 100% and 0% and wrong at every value between, so it
was checked at 42% and 21% rather than by eye on a full orb.

Below 30% life the rim breathes on a sine. Not a blink: something that flashes
reads as a rendering fault, something that breathes reads as a warning.

### Hotbar

`Hotbar` is an `HBoxContainer` that builds `Hero.HOTBAR_SLOTS` children in code
rather than having four authored into `main.tscn`. How many slots there are is a
simulation fact, and a scene file that hardcoded four would be a second source of
truth for it — the same trap the options panel's key labels fell into in Phase 7.

Each slot shows its key (read from the InputMap, never typed in), the skill name,
the mana cost, and the cooldown as a dark wedge sweeping off the square. Two
passes on the name were needed: at a 52px slot even "Emberbolt" fell back to
initials, and "CB" in a box reads as a missing icon rather than as a name. Slots
are 68px now, names wrap to two lines, and a single word too long to break is
clipped with an ellipsis ("Conflagrati.") rather than reduced to "C".

The bar ignores the mouse. Arming is done with the number keys, which section 4.8
requires to exist anyway ("the game must be playable without menus"), and it
keeps the bar from swallowing a click meant for the floor behind it.

### The skill choice it drives

`Hero.selected_active()` returned `actives[0]` under a comment reading "Phase 6's
hotbar makes this a choice". It is a choice now: `selected_slot`, `select_slot()`
and `hotbar_skill()`, with the slot persisted in the save.

`select_slot` refuses an empty or out-of-range slot rather than arming nothing,
and `selected_active()` falls back to the first active when the armed slot has
emptied — which is what happens to a character who armed slot 3 and then reset
their tree. Both silent failures would present as the cast key being broken.

### Input, finally

`primary_action` carries `MOUSE_BUTTON_LEFT`, and the seven hardcoded
`MOUSE_BUTTON_LEFT` comparisons across `main.gd` and six panels are gone. This
was the last item on section 4.8's "all input goes through named actions, never
hardcoded", carried since Phase 1.

The mouse is a *latch* rather than a one-shot, so `main.gd` checks both
`is_action_pressed` and `is_action_released`. A latch that only ever clears on
one edge is one lost event away from the character walking at the cursor forever,
which this file already records happening once.

### Containers rather than absolute positions

The pause menu is now a `PanelContainer` holding a `VBoxContainer` of real
`Button`s. That is worth more than tidiness: the old version hit-tested its rows
by hand and got it wrong, declining real clicks and letting them fall through to
the game as move orders. **A `Button` cannot have that bug, because it does not
do its own hit-testing.** The tests changed shape to match — they drive
`activate_row()` and assert on the signals, because Button's hit-testing is
Godot's to test and not this project's.

Watch for two things when converting a panel:

- `PanelContainer`'s style in the fallback theme is **transparent**. The first
  build of the menu had the dungeon showing straight through it.
- Connect with `signal.connect(_activate.bind(row))`, not a lambda closing over
  the loop variable. A lambda captures the variable, so every button ends up
  activating the last row.

**What deliberately stays custom-drawn**, and why this is not the rule being
dodged: the containers rule is about *layout*, and every one of these is placed
by a container or an anchor. What they draw *inside* their own rect is a widget
no built-in Control produces, and section 1 forbids solving that with a
downloaded asset — a filled globe, a radial cooldown sweep, a grid where items
occupy several cells at once (which no `GridContainer` models), a minimap, and a
skill tree that is a graph rather than a list. The inventory, stash, vendor,
character sheet and main menu are still immediate-mode inside, and their chrome
could reasonably become containers later; that is tidiness, not a bug.

### A content gap this exposed — since closed

The **Warden had exactly one active skill in its entire twelve-skill tree.**
Kestrel has two, Emberwright three. So the Warden's hotbar could never have more
than one slot filled, and the class the game opens on was the one that showed
the new feature worst. Section 4.4 asks for "twelve skills across three
branches", which was satisfied numerically, and for "genuinely different
playstyles", which arguably was too — but eleven passives and one active is a
thin melee class, and it is why `test_progression.gd`'s hotbar fixtures use the
Emberwright. It was left alone for two phases rather than invented around,
because adding actives to a class is content design rather than a UI task, and
that was a decision to put to the owner of the game rather than to make.

**It has now been closed, on the owner's go-ahead.** See "Giving the Warden a
kit" below.


## Giving the Warden a kit

A skill tree is exactly twelve skills — `test_progression.gd` asserts it, and
four rows per branch is what makes the row gate legible. So **every active is a
passive that is not there**, and the question was never "what should we add" but
"what are these worth losing".

Two passives were converted, chosen for being the most redundant of the twelve:

| Was | Did | Now |
| --- | --- | --- |
| `w_hardened` b2 r1 | +2 Vigor per rank | **Tremor**, `w_tremor` |
| `w_executioner` b1 r3 | +12% crit multiplier per rank | **Executioner**, now an active |

Vigor was the softest passive in the tree: levelling already hands out attribute
points, and Vigor is where a Warden puts them anyway, so the skill was a slower
second route to something the player was getting regardless. Executioner's crit
multiplier was the better passive of the two, but it sat at branch 1 row 3 —
the capstone of the weapon branch, six points deep, described as "Finish what
the first blow started". That is an active's description written on a passive.

### Three buttons, three problems

The kit is deliberately one skill per shape of fight rather than three swings:

| Skill | Where | Reach | Area | Answers |
| --- | --- | --- | --- | --- |
| Cleaving Blow | b1 r0, starting skill | 1.7 | 1.9 | the crowd it is already standing in |
| Tremor | b2 r1 | 5.2 | 1.4 | the archer it cannot walk to |
| Executioner | b1 r3 | 1.7 | — | the one thing worth a long cooldown |

**Reach and area are the axes, not damage type.** `World.use_skill` reads
exactly four fields — range, radius, damage percent and type — so those are the
only places a difference can be real rather than flavour text. Damage type was
left alone on purpose: giving the Warden an element would let it solve physical
resistance by briefly being some other class, and `test_the_warden_stays_physical`
holds that line. The compensation is that a 375% physical hit clears
`StatusRules.BLEED_THRESHOLD` comfortably, so Executioner bleeds what it does
not kill without needing a mechanic of its own.

**Placement matters as much as the numbers.** Tremor sits at branch 2 row 1 —
two points into a branch the Warden was not otherwise drawn to — so the second
button arrives around level 3 rather than at the end of a build. Executioner
stays six points deep in the weapon branch, where its cooldown and its 16 mana
are affordable. All three are physical, all three scale off weapon damage, so
gear improves the whole kit rather than one branch of it.

### What the balance probe can and cannot say about this

`tools/bench_balance.gd` reports the Warden's summary row **byte-identical**
before and after: 9 floors, 6 deaths, 2 abandoned, deepest depth 4, level 5, 9.0
minutes. That is not a null result, it is the probe declining to answer. The bot
"spends every skill point on the shallowest available skill", so at level 5 with
four points it never reaches row 1 or row 3 and never allocates either new
skill. The identical numbers are positive evidence that nothing else moved, and
no evidence at all about the actives themselves.

The probe was **not** changed to favour actives. A bot rewritten to allocate the
thing being measured would report on the rewrite. Measuring this kit needs the
bot to reach the depths where a Warden has six points in a branch, which is the
same depth-7 ceiling recorded below — the two problems are one problem.

### The reach the bar had to start showing

Three actives at three reaches made an existing silent failure load-bearing.
`World.use_skill` returns false out of range and `main.gd` discards it, so a
Warden with Executioner armed and a target three tiles away pressed the key and
got nothing — no message, no sound, a lit and affordable square. That was
survivable while every Warden skill reached 1.7 and you were always in melee.
With Tremor on the same bar at 5.2 it is a bar that lies.

So the slot now says **`far`** where it would say the mana cost, and paints the
unaffordable background. Three decisions inside that:

- **The predicate lives on `Hero`,** as `skill_reaches(skill, distance)`.
  `World.use_skill` refuses with it and the bar greys with it, so they cannot
  disagree. A bar computing its own arithmetic is a second opinion, and the
  version that promises a cast the key press then refuses is the one the player
  believes.
- **A word, not a number.** A number in that corner already means mana; `5.2`
  there reads as a cost.
- **Nothing targeted means nothing is far.** The question has not been asked
  yet, and a bar reading `far` while the player walks an empty room is noise.

`tests/test_hotbar.gd` is new and covers this, including
`test_the_bar_agrees_with_what_the_key_press_will_do`, which arms every slot in
turn against one monster and asserts the square and the cast reached the same
verdict.

### Verified on screen

The skill tree shows three actives in the Warden's twelve, Tremor at branch 2
row 1 and Executioner at branch 1 row 3, both labelled `active`. The hover line
reads `Rank 1: 48% weapon damage   11 mana   1.8s cooldown   5.2 tile reach
1.4 tile area   (needs 2 points in this branch (have 0))` — reach and area were
added to `Skill.describe_rank` for exactly this, because without them the three
actives read identically in the tree and a player would be choosing blind. The
hotbar shows all three squares filled with their right costs (8, 16, 11).

The **`far` marker itself was not caught on screen** — it only shows while the
hero is walking to a target it cannot yet reach, and every attempt to photograph
that window lost the race between reading a screenshot and the world moving on.
It is covered by six assertions across `test_hotbar.gd` and `test_progression.gd`
instead, which is better evidence than one frame would have been, but it is
assertion rather than eye and is recorded here as such.


## Entities and terrain — section 4.1's last clause

Section 4.1 asks for `y_sort_enabled` "so entities and terrain interleave
correctly". Terrain has sorted against itself since the `TileMapLayer` landed;
what was still wrong is that `EntityView` is a separate canvas item drawn after
`WorldView`, so every actor painted over every wall — including the walls
standing between the actor and the camera.

### Measuring it before rebuilding anything

The obvious fix is to put actors and tiles in one y-sorted tree, which means a
node per actor and a rewrite of the most performance-sensitive code in the
project. Before doing that it was worth asking how much of an actor a wall can
actually cover, given that a wall is lifted only `TileAtlas.WALL_LIFT` = 14 px
out of a 64x32 diamond and a player body is 18x24 px:

| wall at | overlap with the actor |
|---|---|
| +(1,0) | 9 x 14 px — 29% of the body |
| +(0,1) | 9 x 14 px — 29% of the body |
| +(1,1) | none: its drawn top starts 2 px *below* the actor's feet |
| +(2,0), +(0,2), +(2,1), +(1,2) | none |

So the complete set of possible occluders is **two tiles per actor**, and each
can only ever cover one lower corner. The general solution would buy nothing
beyond what those two tiles give, which turns a renderer rewrite into a loop
over two offsets.

That is the whole reason this is a fifty-line node rather than a refactor. It is
also why the artefact went unnoticed for seven phases: it is a 9x14 px corner,
not a character floating in front of a wall.

### What it does

`OccluderView` is a second `TileMapLayer` sharing `WorldView`'s tileset,
positioned identically and drawn *after* `EntityView`, holding only the wall
cells currently standing in front of an actor. It restamps only when that set
changes, and the set is sorted and de-duplicated so it compares equal frame to
frame while actors move within a tile.

Drawn from the same tileset rather than by re-drawing the wall shape by hand: a
second implementation of the wall's faces and shading would drift, and the
symptom would be an adjacent wall that looks subtly unlike every other wall.

Cost at depth 8 with 18 monsters: 0.88 ms mean, 2.92 ms 1% low — unchanged.

The pure part is `OccluderView.occluders_for(grid, tiles)`, static and Node-free,
and `test_iso.gd` pins the cases that matter: a wall in front occludes, a wall
*behind* does not (redrawing that one would put a wall on top of a character
standing in front of it), the diagonal does not, two actors sharing a wall
report it once, and the order does not depend on which actor was seen first.

### Floor decals, and the wall that was painted over the wrong actor

Floor decals — set-piece marks, stairs, the town portal, the stash and vendor —
were drawn by `WorldView` over the whole tile layer, so a wall in front of a
staircase did not cover it. **Fixed with the same two-offset trick:**
`OccluderView.fixture_tiles(level)` lists every tile `WorldView._draw()` puts a
mark on (no up staircase in town, no focus mark on a boss arena, and in town the
exit *is* the portal), and those tiles join the actors as reasons to stamp.

Fixing that exposed a defect the original version already had. A restamped wall
is drawn over *everything*, so with one monster behind a wall and another in
front of it, stamping the wall to hide the first painted it across the second.
A wall's lifted faces reach the occupant of +(1,0), +(0,1) and — by its bottom
corner, 5 px into the top of the body — +(1,1). `OVERLAPPED_OFFSETS` holds those
three, and a wall with anything drawn on one of them is never stamped. When both
apply, the actor in front wins: one layer cannot be both above and below a wall,
and a corner of a body showing through is a smaller artefact than a wall drawn
across a character plainly standing before it.

`test_iso.gd` pins each overlapped offset separately, that a wall two steps
ahead is still stamped, the stairs case, and that `fixture_tiles` mirrors what
the view draws.

**Seen on screen (2026-11-01), before and after.** Depth 1 never qualifies — in
400 seeds no entrance has a wall at an occluding offset — but deeper floors do:
over seeds 1-100 x depths 1-8, 50 entrances and 80 exits have one, and no
set-piece focus does. Seed 3, depth 6 (cavern) puts the up staircase at (7,3)
with a wall at (8,3). With the player ten tiles away, so the stairs were the only
reason to stamp, the fixed build draws the wall block across the staircase's
right corner; the pre-fix `occluder_view.gd` on the same save paints the whole
pale diamond over the wall. The "actor in front wins" half is still pinned by
tests only.

## Harness: passing arguments to the game

`driver.ps1 launch` now takes `-GameArgs`, appended after `--`. The main scene
is the menu, so every screenshot of actual gameplay previously had to begin by
clicking Continue — and synthetic clicks on this machine are not reliable enough
to be a precondition for every screenshot. This session lost two runs to a click
that landed on Begin instead of Continue and quietly started a new character in
town, which looks exactly like a save that failed to load.

```powershell
& $d launch -GameArgs "--skip-menu"     # straight into the save
```

## Dragging items in the bag — the caller `Inventory.move()` never had

`Inventory.move()` has existed since Phase 4 with tests and no caller. That was
not an oversight: nothing in the UI could name a destination cell. Clicking an
item wears it, and every transfer between containers routes through
`Inventory.add`, which picks the cell itself. The only gesture that can say
*where* is a drag, and until now there wasn't one.

### Why this does not contradict the stash panel

StashPanel's header argues against dragging, and that argument still stands. It
is about moving an item **between** two containers, where the destination cell
is arbitrary and `add` chooses better than a human aiming at one — so the ghost,
the drop target and the cancel path all exist to answer a question nobody asked.

Rearranging **within** one bag is the opposite case: the destination cell is the
only thing that changes, so it is the entire point. Same machinery, opposite
verdict, because the two panels are being asked different questions.

### What a drag can do that a click cannot

Three things, and they are the justification for the feature rather than a bonus:

- **Put an item in a chosen cell.** `Inventory.move()`, finally reachable.
- **Replace the *right* ring.** `equip_from_inventory` fills the first *free*
  position and otherwise displaces `positions_for(item)[0]`, which for a ring is
  always the left finger. With both fingers full the right ring could not be
  replaced by any sequence of clicks. `equip_from_inventory_at` takes the
  dropped-on position instead, and refuses a position the item does not belong
  in — dropping a helmet on the boot slot is a miss, not an instruction.
- **Take a piece off into a chosen cell.** `unequip_to_cell`, refused as a whole
  when the footprint is blocked; a half-unequip would leave the item gone from
  the slot and absent from the bag.

### Click and drag out of the same press

A press is either a click or the start of a drag, and which one is unknowable
until the mouse next moves or comes back up — so `_gui_input` decides nothing,
it only records. `ItemDrag.THRESHOLD` (6 px) is what separates them on release.

Without a threshold there is no click any more: a press-release with one pixel
of tremor between them resolves as a drop onto the cell the item is already in,
and clicking a helmet to wear it silently stops working. `test_a_press_that_
barely_moves_is_still_a_click` pins the sub-threshold case specifically.

The grab offset is the other easy thing to get wrong. An item picked up by its
middle must land with *that* cell under the cursor; drop it by its top-left
instead and every item jumps up and left by its own size, which also makes it
refuse near the top edge for no reason the player can see. `ItemDrag` records
which cell of the item the press landed on, and the test uses the 2x3 hatchet
grabbed by its bottom-right corner, since a 1x1 ring cannot detect the bug.

### Where the behaviour lives

`ItemDrag` is `RefCounted`, holds no `Node` and knows nothing about the panel —
it is handed a `Hero` and the two grid origins. So the whole gesture is tested
headlessly against a real `Hero` with no scene tree, and `InventoryPanel` is
left with geometry and drawing. The equipment layout moved to `ItemGridView`
alongside the rest of the grid arithmetic, because the drag hit-tests those
cells and the panel draws them, and that file exists precisely so those two can
never hold separate copies.

Cancelling is an explicit path, not the absence of one: closing the panel and
losing window focus both call `cancel()`. Phase 1 lost an afternoon to a mouse
latch whose only exit was a matching button-up — which a focus change hands to
whatever took focus instead — and that lesson is why every piece of
input-derived state here gets a reset that does not depend on an event arriving.

### Refusals are now reported

Every equip and unequip in this panel used to discard its return value, so a bag
too full to take the displaced piece produced a click that did nothing at all.
`ItemDrag` keeps the reason and the panel prints it, which is the same fix the
stash panel got in Phase 7 for the same reason: a click that silently does
nothing reads as a broken panel.

### The tooltip moved into code

`InventoryPanel` built its tooltip from `$Tooltip/Margin/Text`, which made
`InventoryPanel.new()` impossible in a headless test. It is constructed in
`_ready()` now and gone from main.tscn — one source of truth, same as the
hotbar's slots and the pause menu's rows. It is `MOUSE_FILTER_IGNORE`, or it
would swallow presses meant for the item underneath it.

### Deliberately not done

- **Swapping two items by dropping one on the other.** Diablo does it, and it
  wants a `swap` primitive on `Inventory` with a real edge case behind it: the
  displaced item has to fit in the footprint the dragged one vacated, which for
  two different sizes is a placement search rather than an exchange. A drop onto
  an occupied cell is refused with a reason instead.
- **Dragging between the bag and the stash or the vendor.** Those panels'
  click-to-transfer is the right gesture for a transfer — see above.
- **Dragging an item out of the panel to drop it on the floor.** There is no
  discard anywhere in the game yet; adding one as a side effect of a drag is how
  players lose things by letting go in the wrong place.

### Seen on screen

Verified in the running game, after a detour worth recording. The gesture
photographs as: the item lifted out of its home cells, a green footprint on the
cells it would land in, and the ghost following the cursor — then the drop, with
the tooltip reading the item in its new cell.

The detour: the drag did nothing in the game while a *click* at the same
coordinates worked, which read exactly like a bug in the press/release path. It
was not. Two unrelated things were interfering, and both are now written down —
the desktop session going non-interactive (`CopyFromScreen` throws and synthetic
keys stop landing *silently*, so `i` never opened the bag and the press went to
the floor as a move order), and the headless test harness's own input limit
below.

### The motion source, corrected

The first version promoted a press to a drag from `_process`, polling
`get_local_mouse_position()`. That is wrong regardless of whether it works:
Godot delivers every motion to the control that took the press, in that
control's own coordinates, and a gesture whose entire meaning is *where it
started* and *where it ended* should not mix in a second source of position.
Motion is read in `_gui_input` now, like the buttons.

### Closing the panel, all the ways

The drag's reset hung off `toggle()`. But `main.gd`'s Escape handler closes
panels with `panel.visible = false`, not `toggle()` — so the most obvious way a
player backs out of a drag was the one path that left it live. It hangs off
`visibility_changed` now, which no caller can route around.

### Testing the routing, not just the logic

`ItemDrag` being `Node`-free makes the *behaviour* testable, but it says nothing
about whether Godot delivers the events to the panel in the first place — which
is precisely where the real-game failure appeared to be. Four tests now push
real `InputEvent`s through `get_tree().root.push_input()` and let the viewport
find the control, convert to local space and route the rest of the gesture to
whoever took the press.

Two things make that work headlessly, and neither is guessable:

- **The headless root viewport is 64x64.** Every point outside it is outside the
  window, so the GUI drops the event before asking any control about it. Set
  `get_tree().root.size` first.
- **Even then, only x <= 640 is delivered** at a root width of 1280 — y is fine
  to at least 600. Measured, not guessed. So the test panel sits at (100, 60)
  rather than main.tscn's (290, 140), which keeps its right-hand column of
  equipment slots inside the limit.

The failure mode is the dangerous one: the event simply never arrives, so a test
aimed past the limit asserts against a panel that was never touched and blames
the panel. That is an hour that will not be spent twice — `_push_button` and
`_push_motion` assert the point is deliverable instead.

## Harness: the driver can drag now

`click` cannot express a drag, and a drag is not a click with a longer hold —
the panel decides what a press meant from how far the cursor travelled. The
driver gained `press`, `move` and `release` as three separate commands rather
than one `drag`, so a screenshot can be taken mid-flight with the button still
down, which is the only way to photograph the ghost at all.

`shot -KeepCursor` goes with them: the default parks the pointer outside the
window and re-focuses before capturing (to avoid the phantom-press bug), and
both of those would end the drag being photographed.

```powershell
& $d press   -X 120 -Y 200
& $d move    -X 300 -Y 260
& $d shot    -Out mid-drag.png -KeepCursor
& $d release -X 300 -Y 260
```

**Verified**: `press` + `release` at one point unequips like a click, and
`press` + `move` + `shot -KeepCursor` + `release` photographs a live drag and
lands the item. `move` interpolates in eight steps rather than jumping, so the
travel is actually observed.

One thing to know before blaming them: **the first synthetic keypress after
`launch` is unreliable**, so a sequence that opens a panel with `key` and then
clicks inside it can end up clicking the floor instead — which looks like the
panel ignoring the click. Spend a throwaway key on a harmless toggle first
(`key c` twice), and screenshot the panel before aiming at it.


## Death costs the floor, not the descent

Section 4.3 asks death to cost "a percentage of experience". It also cost the
entire descent, because `descend()` from town always went to depth 1 and there
are no waypoints anywhere in the game. Dying on floor 9 meant walking back down
nine floors, and the cost grew with exactly the progress it was punishing.

**`World.return_depth` is the whole mechanism.** `return_to_town()` records the
floor it is about to discard; `descend()` from town spends that record instead
of starting at 1, then clears it. Twenty-odd lines including the comments.

Four decisions inside it, all of which could reasonably have gone the other way:

- **It records where you were, not how far you have been.** `deepest_depth`
  already existed and was the obvious field to reuse — and is the wrong one. A
  player who reached floor 7, came back to town, descended to 4 and died there
  is *on* 4. Sending them to 7 would hand out progress that dying is not
  supposed to grant, turning a death into a shortcut.
- **It is consumed on use.** Otherwise the portal becomes a permanent bookmark,
  the stairs stop meaning "down", and a player can farm one floor forever
  without ever descending. Taking the portal back to floor 9 and then taking the
  stairs goes to 10.
- **It lives in `return_to_town()`, not `_kill_player()`.** Death is that
  function's only caller today, so the two are equivalent — but the town trip is
  what actually costs the floor, and putting it there means a voluntary trip to
  sell or stash comes back for free rather than needing this solved a second
  time when that button gets added.
- **It persists.** Dying, saving in town and quitting must not charge the
  penalty twice. Absent in a version 2 save it defaults to 0, which is precisely
  what such a save meant when it was written, so `CURRENT_VERSION` did not move
  and no upgrade step was needed.

The town prompt now names the destination — "walk to the portal — back to depth
9" rather than "walk to the portal to descend". A player who is not told this
will assume the descent is gone and play as though it is, which would waste the
change entirely.

### It also un-diverged the balance probe

`tools/bench_balance.gd` regenerates the floor and retries after a death, and
its comment explained at length that this was a *deliberate divergence* from the
game: simulating the real walk back would have measured the absence of a
waypoint system rather than the difficulty of a floor.

That divergence is now gone, and **no probe code had to change** — the loop that
was an approximation is now an accurate simulation. This is the reassuring
outcome rather than a lucky one: it means the per-floor numbers the probe has
been reporting all along were measuring floors, not the missing waypoint, so the
balance tables earlier in this file did not need re-taking.

### What this does not fix

**It does not touch the depth-4 cliff.** It makes dying there much less
punishing without making it less likely, so the cliff is now easier to live with
and exactly as unexplained as before. Anyone reading the deaths column should
know it now costs a floor rather than a run.

**It does not let the probe go deeper.** The ceiling is the bot dying out and
losing the stairs, not the walk back, so "nothing past depth 7 has been
measured" stands unchanged.

## "Could not reach the stairs" was a stopwatch, not a difficulty cliff

The line above is now wrong in an instructive way. Half the reason the probe
could not go deeper was **losing the stairs**, and that was never difficulty: it
was a fixed travel budget expiring on large floors.

`_descend` and `_walk_to` both used `TRAVEL_TIMEOUT_TICKS = 60 * 12` — twelve
seconds of simulated time to walk to a destination, whatever the distance. Its
comment asserted the premise outright: *"A full 56x56 floor crosses in well under
this."* It does not. Twelve seconds buys `12 x speed` tiles:

| class | `base_speed` | tiles the old budget bought |
|---|---|---|
| Warden | 4.3 | 51.6 |
| Emberwright | 4.5 | 54.0 |
| Kestrel | 5.1 | 61.2 |

A 56x56 floor is 79 tiles corner to corner in a straight line, and a *path* bends
around walls. Worse, `room_corridor_gen._place_stairs` picks the two rooms
**furthest apart** on purpose — "so descending always means crossing the floor
rather than stepping sideways onto the next stair." The longest walk on the floor
is therefore the mandatory one, by construction.

### The tell was one seed disagreeing with itself

Seed 90210, depth 1 — the same generated map for every class, since layout comes
from the seed and not from `class_id`:

- Warden: could not reach the stairs
- Emberwright: could not reach the stairs
- Kestrel: walked it, and carried on to depth 5

Three classes, one map, and the only variable that mattered was walking speed
against a fixed clock. A map-shaped, arithmetic-shaped failure that presents in
the table as though the two slower classes were too weak for **floor one**. It
had been read as difficulty for as long as it had been there.

### Measured instead of assumed

`_travel_budget()` now sizes the deadline from the route the pathfinder actually
returned. `Actor.remaining_path()` hands back the smoothed waypoint list, so the
polyline length through it is the real distance to cover; that over the actor's
speed is the real time, times `TRAVEL_SAFETY` (2.5) for being chilled,
body-blocked and stopped to trade hits on the way, plus `TRAVEL_GRACE_TICKS`
(3s) so a two-tile step still survives one interruption. `MIN_BUDGET_SPEED`
floors the divisor so an actor slowed to a crawl cannot ask for an unbounded
budget. `_descend` also checks `_out_of_time()` in its loop now, which it never
did — with a flat 12s that was survivable, with a measured budget it is not.

Same three seeds, `-- 8` both times:

| class | deepest before | deepest after | floors before | floors after |
|---|---|---|---|---|
| Warden | 4 | **8** | 9 | 16 |
| Kestrel | 5 | **8** | 9 | 12 |
| Emberwright | 4 | **8** | 8 | 16 |

"Could not reach the stairs" went from **5 of 9 runs to 1**. All three classes
now reach the requested floor. The one survivor (Kestrel, depth 2, seed 20260813)
is a genuine pathing refusal rather than a timeout and is still open.

### What this exposed, which is not what anyone expected

Depths 5-8 have never been seen before. They are **not** a damage cliff. They are
timeouts with the damage meter near zero:

```
    5    5    120.0s*    0.00       51%     4.0     0.7   14.0  timeout
    6    5    120.1s*    0.00       87%     0.7     0.1   14.0  timeout
    8    8    120.0s*    0.00       82%     0.9     0.1   19.0  timeout   (Kestrel)
```

Zero deaths, 51-87% life still in the bar, and `dps` of 0.1-0.9 against the 9-15
a cleared floor reports. The bot is not losing those floors, it is **not
fighting** on them — and `STALEMATE_TICKS` (20s) plainly is not catching it,
because the floor ran the full 120. That is the next thing to chase, and it is a
bot/AI question, not a tuning knob. Do not tune monster numbers against these
rows; they are not measuring monsters.

### The depth-4 cliff is real and untouched

Worth stating plainly, because the deepest-floor numbers above look like the
cliff moved. It did not. Depth 4 still ends the run on two of three seeds for the
Warden and the Emberwright — "gave up after 3 deaths" — and its `took/s` is the
worst on the table (8.2 and 5.8 against 2.9-4.3 on floors 1-3). Floors 1-3 still
clear cleanly. The cliff is exactly where it was; the probe can now walk past it
on the seeds where it survives, which is why depths 5-8 have rows at all.

**No balance constant was changed.** This was a measurement fix, so the tuning
tables earlier in this file stand as taken.


## The town panels, and the click nobody had ever tested

Phase 7 closed with a known issue that reads like a coverage gap:

> **The stash and vendor were only ever seen empty.** A level 1 character has no
> loot and no gold, so moving an item between bag and stash, buying, and selling
> have been exercised by tests but never by a hand. The panels' click routing is
> the least-proven code in the phase.

It was not a coverage gap. It was a bug, and the coverage gap is why it shipped.

`StashPanel._gui_input` and `VendorPanel._gui_input` both hit-tested
`get_local_mouse_position()` — the **live cursor** — instead of the position
carried by the event they had just been handed. That is exactly the mistake
CLAUDE.md already records against `OptionsPanel`, where it cost most of an
afternoon and produced a pause menu whose rows silently declined every click
that landed on them. `InventoryPanel`, `CharacterPanel` and `MainMenu` were all
corrected at the time. These two were not, because nothing had ever clicked
them.

### Why it survived a whole phase

Three things had to line up, and they did:

- **A human cannot see it.** When a person clicks a mouse, the cursor is sitting
  on the thing they clicked at the moment the event is handled, so the live
  cursor and the event position are the same point and the panel works. The two
  diverge for synthetic input — `driver.ps1` posts a button event without the
  cursor reliably standing there — and for a fast click-and-move, where the
  cursor has already left by the time the frame is processed.
- **The driver could not reach these panels either.** Opening the shop requires
  gold and a bag with something in it; a fresh character has neither. So the one
  harness that *would* have exposed it was blocked by the same missing fixture
  that made the panels "only ever seen empty".
- **The simulation underneath was fully tested.** `Vendor.sell_to`,
  `Vendor.buy_from` and every price rule have had tests since Phase 7, and they
  all passed the whole time. The tests stopped one layer above where the bug
  was — which is the useful lesson here, because a green suite over `Vendor` is
  exactly what made the panel look proven.

The general shape: **the code hardest to reach by hand is where the bug is, and
it is hard to reach by hand for the same reason nobody wrote a test for it.**

### The fix, and what was deliberately left alone

One line in each panel — `button.position` instead of
`get_local_mouse_position()`. The event's position is already control-local
inside `_gui_input`, so there is no conversion to get wrong.

**`_process` and `_draw_tooltip` still poll the live cursor, and should.**
Hovering has no event of its own; it is a question about where the mouse *is
now*, and the tooltip follows the cursor by definition. Only a click has a
position of its own to respect. Changing all four calls because two of them were
wrong would have been the easy over-correction.

### The tests

`tests/test_town_panels.gd`, 13 of them, modelled on the panel section of
`test_inventory.gd`. Every one aims from somewhere the cursor is not, which is
the entire point: a test that moved a real cursor first would pass against the
broken code.

Eight of the thirteen fail against the panels as they were — measured by putting
the bug back, not assumed:

| what it covers | before | after |
|---|---|---|
| bag → stash, stash → bag | fail | pass |
| a full destination refuses *and says so* | fail | pass |
| buy a shelf row, sell a bag item | fail | pass |
| a shelf click with no gold is refused and reported | fail | pass |
| both panels, clicked through a real `Viewport` | fail | pass |
| shelf-row geometry, closed-panel guard, worn gear is unsellable | pass | pass |

The five that pass either way are kept on purpose, and the file says which they
are. They pin the things the other eight stand on — that a row hit-tests to
where it is drawn, that a hidden panel ignores a stale click, that the shop
cannot reach worn gear — and a test that cannot fail against a known bug is
worth keeping only when it is honest about being a guard rather than a catch.

The last two go through `push_input` on the root viewport rather than calling
`_gui_input` directly, so Godot's own routing — which control is under the
point, converted into whose local space — is part of what is under test. The
direct-call tests prove the panel reads the position it is given; only the
routed ones prove it is given one.

### Still not done

**Neither panel has been seen on screen with anything in it.** These tests are
headless, and they close the *click routing* half of the known issue, not the
"only ever seen empty" half. Doing that needs a staged save with gold and a
loaded bag — `tools/stage_floor.gd` is the obvious place to hang it — and the
desktop session has to be interactive for `driver.ps1` to capture anything.

**The refusal strings are asserted by substring** (`"full"`, `"gold"`, `"sold"`)
rather than in full. That is deliberate — pinning the exact wording would make
every copy edit a test failure — but it does mean a refusal that named the wrong
number would still pass.

## The deep floors were never fought

The section above closed by saying floors 5-8 "end in a timeout where the bot
stops fighting" and that this was a bot problem rather than a tuning one. Both
halves turned out to be right, and the bot problem had two causes — one of them
in the game itself.

### Measuring first, because the obvious reading was wrong

The obvious reading of a stalled floor is that the bot cannot get at what is
left. A temporary diagnostic on every stalled attempt reported, for each
remaining monster, whether `request_move` could still path to it:

```
DIAG d6 timeout mobs=12 reachable=12 nearest=13.7 life=89% at_max=false since_progress=28
DIAG d8 timeout mobs=17 reachable=17 nearest=12.0 life=88% at_max=false since_progress=42
```

**Every remaining monster was reachable, in all seven stalls.** Geometry was not
the problem. Two other things fell out of the same line, both of which were:

`since_progress` never exceeded 42 ticks against a `STALEMATE_TICKS` of 1200, so
the stalemate branch was unreachable. The progress test read
`monster_life_after != monster_life_before or life_after != life_before` — with
`!=`, and **healing is a life change**. `Hero._tick_life_regen` carries a
fraction and lands a whole point roughly every 30 ticks while below max life, so
a bot standing still and regenerating reset the timer forever. Note `at_max=false`
on every single stall: the detector could only ever have fired on a character at
exactly full life. Now it counts damage only, in either direction, and a floor
that has stopped is called after 20 seconds instead of running the full 120.

### The bot walked 463 tiles and swung at nothing

A second diagnostic pass added distance travelled, ticks spent moving, and ticks
spent within attack range:

```
DIAG d8 mobs=17 ... moved=463t moving=4766 inrange=56
DIAG d8 mobs=17 ... moved=409t moving=5470 inrange=1
```

Moving for 4766 of 7200 ticks, 463 tiles covered, and **in attack range for 1
tick in 7200**. Not stuck — chasing, and never catching. The correlation across
all seven stalls says why: 5 monsters left gave 380-601 in-range ticks, 17 left
gave 1-56. The more targets, the worse it got.

`_nearest_monster` re-picks the closest monster *every tick*, and the probe
re-issued `request_attack` every 6. That is the trigger. The cause is in
`World.request_attack`:

```gdscript
func request_attack(target: Monster) -> bool:
    ...
    _target = target          # and nothing else
    return true
```

`_step_player_intent` re-paths **only while the player is idle** — a deliberate
guard against a full path search every tick for a moving target. So the new
order changed who the player would swing at and left them walking to the old
one. `request_move`, three lines above it, has always called `player.set_path()`
immediately. The two orders did not have the same contract.

**This is a game bug, not a probe bug.** A player clicking a second monster while
walking to a first kept walking to the first. It is invisible in ordinary play
because a human clicks once and waits, and the bot only made it obvious by
switching targets ten times a second. `tests/test_combat.gd` now pins both
halves: a new order redirects immediately, and re-issuing the *same* order does
not stop the player. Against the old code the first of those fails with the
player's distance to the new target growing from 10.15 to 12.30 — walking away
from what it was just told to attack.

### And the bot now commits

With the order redirecting properly, re-picking the nearest monster every 6
ticks would stop and re-path constantly, so the bot keeps its target until it
dies or another is closer by `TARGET_SWITCH_MARGIN` (3 tiles).

That first draft made the Kestrel *worse* — floor 1 went from 48.6s and no
deaths to 86.5s and 0.67 — because commitment meant walking past an adjacent
monster to reach a chosen one, taking its hits without swinging back. The
fragile class pays most for that. `_choose_target` now never walks past
something already in reach, and floor 1 is back to 47.3s and no deaths.

### Before and after, same three seeds

| class | floors | deaths | abandoned | deepest | minutes |
|---|---|---|---|---|---|
| Warden — before | 16 | 7 | 6 | 8 | 19.6 |
| Warden — after | 16 | 7 | **3** | 8 | **16.4** |
| Kestrel — before | 12 | 6 | 3 | 8 | 13.3 |
| Kestrel — after | 10 | 9 | 3 | **4** | 9.0 |
| Emberwright — before | 16 | 10 | 3 | 8 | 15.2 |
| Emberwright — after | **20** | **4** | 3 | 8 | 14.0 |

Stalled floors across the whole probe went from **15 timeouts to 3**.

### The Kestrel number is not a regression, and is not proven not to be

The Kestrel now stops at depth 4 where it used to reach 8, and that reads badly
until you look at how it used to get there: its floors 6 and 8 were timeouts at
0.9 and 3.9 dps. It "reached" depth 8 by not fighting — the probe abandons a
floor on the timeout and descends anyway, so a bot that never engages descends
safely. Floors 1-3 are now equal or better (floor 2: 1.00 deaths at 34% life
where it used to be 1.33 at 2%), and depth 4 kills it, which is where the other
two classes have always died.

So the honest statement is that **all three classes now hit the same depth-4
cliff**, and the Kestrel's old depth 8 was an artifact of a bot that would not
fight. What is *not* established is that a better bot could not do more with the
Kestrel: it never kites and never retreats, which is exactly how a fragile class
is supposed to be played. Do not read "Kestrel dies at 4" as a statement about
the class until the bot can play it properly.

**No balance constant was changed here either.** Two probe fixes and one
simulation fix.

## The depth-4 cliff was the first boss, and a bot that would not step aside

"Depth 4 is a real cliff for all three classes" had been the outstanding balance
item for several sessions. It is not a balance problem. It is the first boss
floor meeting a bot that cannot do the one thing the fight is built around.

### Two obvious explanations, both wrong

CLAUDE.md's own knob table says composition spikes harder than scaling, so
composition was the first suspect. `min_area_level` across the table:

| archetype | min_area_level |
|---|---|
| Husk Shambler | 1 |
| Bilewretch | 2 |
| Barbed Slinger | 2 |
| Gravehound | 5 |
| Fen Warlock | 7 |
| Pale Chanter | 9 |

**Nothing new arrives at 4.** Depths 2, 3 and 4 draw from the same three types;
the next archetype is a floor later.

Monster count was the second suspect. `MonsterSpawner.pack_count()` is
`BASE_PACKS + (area_level - 1) / LEVELS_PER_EXTRA_PACK` with integer division,
`BASE_PACKS = 4` and `LEVELS_PER_EXTRA_PACK = 4` — so area levels 1, 2, 3 **and
4** all get exactly 4 packs, and the fifth arrives at 5. **Nothing new there
either.**

Meanwhile the measured jump is not subtle. Damage taken per second roughly
doubles at depth 4 while effective life grows by a tenth:

| depth | Warden ehp | Kestrel ehp | Ember ehp | took/s W / K / E |
|---|---|---|---|---|
| 3 | 289 | 226 | 209 | 3.6 / 3.9 / 2.8 |
| 4 | 333 | 235 | 225 | **7.5 / 8.8 / 6.0** |

### `depth % 4 == 0`

`BossRules.FLOORS_PER_BOSS` is 4. Depth 4 is the **first boss floor**, and depth
8 is the second — which is exactly the pair of depths every class fell over on,
including the ones that used to "reach" 8 by timing out.

A boss carries `BOSS_DAMAGE_MULTIPLIER` 1.6 and `BOSS_LIFE_MULTIPLIER` 9.0, and
lands a telegraphed special worth another 1.8x, 2.2x or 2.8x by phase. So a
special is up to 4.5x an ordinary monster's hit, three times a fight, into a
character whose effective life grew 4-15% since the previous floor.

And it is *meant* to be avoidable. From `World._resolve_special`:

```gdscript
if player.pos.distance_to(m.pos) > BossRules.SPECIAL_RADIUS:
```

It misses outright. `EntityView._draw_telegraph` paints the danger area on the
floor and fills it as the wind-up completes for exactly this reason — its
comment says so: "the point is that the player sees the special coming and walks
out". The probe's bot, by its own header, "never kites, never retreats". It
stood in every single one.

So the cliff was a boss fight scored against a player who refuses to move.

### The bot steps out now

`_avoid_telegraph` walks to the nearest reachable tile outside
`SPECIAL_RADIUS + DODGE_MARGIN` and, just as importantly, **holds off attacking
until the special lands**: melee range is 1.5 tiles and the special reaches 3.2,
so resuming the attack mid-wind-up walks straight back into the circle. The step
is ordered once per wind-up rather than per tick, because a failed pathfind is
the expensive one, and it fans to either side of the away-vector because the
direct line out is often into a wall and a boss arena has corners.

Same three seeds, `-- 8`:

| class | floors | deaths | abandoned | deepest |
|---|---|---|---|---|
| Warden — before | 16 | 7 | 3 | 8 |
| Warden — after | **24** | **2** | 7 | 8 |
| Kestrel — before | 10 | 9 | 3 | 4 |
| Kestrel — after | **14** | **7** | 4 | **8** |
| Emberwright — before | 20 | 4 | 3 | 8 |
| Emberwright — after | **24** | **2** | 9 | 8 |

The Warden's depth 4 went from 2.00 deaths to **0.00**, and neither the Warden
nor the Emberwright hit a single "gave up after 3 deaths" anywhere in the run.
24 floors is every floor of every seed — the whole descent, cleanly.

**No balance constant was changed.** That is now three sessions running where a
"difficulty" finding turned out to be the measuring instrument.

### What this costs in honesty

The probe now models a player who dodges **every** telegraph, instantly, with
perfect information. That is an upper bound on skill at the one mechanic that
matters most, where before it was a lower bound. A real player eats some
specials. So the true difficulty of a boss floor is somewhere between the old
numbers and these, and neither end should be quoted as the answer.

The bot still never kites ordinary monsters, never retreats, and never saves a
cooldown — so everything away from a telegraph is unchanged and still reads as
"hard for a player who does not think".

### Still open: the stalemates got more visible, not worse

Abandoned floors rose (Warden 3 to 7, Emberwright 3 to 9), which looks like a
regression and mostly is not: both classes now reach 24 floors instead of 16 and
20, so there is more descent in which to stall. The pattern is the one already
described in the section above — high life, near-zero dps, a handful of
reachable monsters left — and it is unfinished business, not a new fault. The
Emberwright is the worst of it, stalling on 5, 6, 7 and 8 at 0.8-1.0 damage
taken per second with 70-82% of its life bar untouched.

That is the next thing to chase, and it is still a bot problem rather than a
tuning one.

## A full bag turns every drop it cannot carry into a magnet

The stalemates left over from the boss-telegraph work were not the bot failing
to reach anything. Every remaining monster was reachable in every stall, as
before. The diagnostic that found it added, per stalled floor, the committed
target's distance and whether it was in range and in line of sight, plus how
many ticks went into loot detours:

```
d6 stalemate mobs=7  | target d=10.4 inrange=false los=false | loot_t=589 detours=45 | bag=17
d7 stalemate mobs=10 | target d=14.3 inrange=false los=false | loot_t=622 detours=36 | bag=17
d8 stalemate mobs=3  | target d=45.9 inrange=false los=false | loot_t=814 detours=50 | bag=21
```

Two things fell out of it. `inrange_t` and `los_t` were equal in almost every
row, so line of sight was never the blocker — worth ruling out explicitly,
because monsters *do* check it (`world.gd:536`) while `Combatant.in_attack_range`
is pure distance, and that asymmetry looks like a likely culprit until measured.
The Emberwright was also at full mana in every stall, so the ranged class was not
simply out of resources.

What was left is the detour count. Thirty to fifty loot detours on a stalled
floor, against three to eleven on a healthy one, and every high-detour stall had
a bag holding 13-21 items while every low-detour one held 4-15.

### Arriving is not collecting

`World._collect_drops` only removes a drop when `inventory.add` succeeds:

```gdscript
if player.inventory.add(drop.item):
    picked_up.append(drop)
else:
    remaining.append(drop)
```

A full bag therefore leaves the item lying there. The bot's `_refused_loot` list
existed only for tiles it could not *reach*, so a drop it reached and came away
from empty-handed was never remembered. It walked over, failed, headed back
towards the fight, and was pulled in again on the next scan thirty ticks later —
forever. Each detour issues a `request_move`, which clears `World._target`, so
every one of them also cancelled the attack order and restarted the approach.

The result is a bot that is safe, busy, and getting nowhere: no damage in either
direction and no closing on its target, which is exactly what the stalemate
detector is for. It was catching a real condition and naming it correctly; the
condition was self-inflicted.

A tile the bot reached and left empty-handed now goes on the same refusal list.

### What it fixed, and what it did not

| class | floors | deaths | abandoned | deepest |
|---|---|---|---|---|
| Warden — before | 24 | 2 | 7 | 8 |
| Warden — after | 20 | 3 | **5** | 8 |
| Kestrel — before | 14 | 7 | 4 | 8 |
| Kestrel — after | 15 | **13** | 4 | 8 |
| Emberwright — before | 24 | 2 | 9 | 8 |
| Emberwright — after | **24** | **0** | **1** | 8 |

Stalled floors across the probe went from 18 to 6, and detours per stall from
30-51 down to 3-11.

The Emberwright is the unambiguous result: every floor of every seed, no deaths
at all, one abandoned floor in twenty-four. It was the class the magnet hurt
most, because it kills at 5.2 tiles and leaves drops scattered behind it.

**The Warden and the Kestrel moved the wrong way and this is not explained.** The
Warden lost four floors and gained a give-up at depth 4; the Kestrel's deaths
nearly doubled. Two readings fit and the data cannot separate them: either the
bot now spends its time fighting instead of shuttling between drops, and a class
that never kites dies more when it fights more — which is the same trade the
target-commitment change made — or three seeds is simply too small a sample and
this is cascade, since the simulation is deterministic and *any* bot change
re-rolls every floor after the first divergence. Do not quote the Kestrel row as
evidence of anything until the probe runs on more seeds.

### The thing behind the thing

The bot never empties its bag. There is no selling, no dropping, no discarding
of junk, so after roughly twenty items every subsequent drop on the run is lost
— which is why the `worn` column is 0.0 on most floors and why the character's
power curve flattens while monsters keep scaling. A real player walks back to
the vendor. Until the bot does something equivalent, every floor past the point
where the bag fills is being measured against a character who stopped gearing up,
and that is a bigger distortion than anything in this section.

## The stalled floors were two bugs, not difficulty

Phase 7's balance pass was blocked on a number nobody could explain: 22 of the
90 floors the section 5 probe played were abandoned rather than cleared, at
75-80% life, with the bot alive and unhurt. CLAUDE.md recorded it as "the bot
failing to finish floors rather than dying on them" and left it there. Tuning
balance constants against that data would have been tuning against a defect.

Adding `--why` to `tools/bench_balance.gd` — dump the world the instant a floor
is called a stalemate — answered it in one run. Two distinct causes, both real
game bugs rather than bot limitations, and neither of them difficulty.

### One: dodging a boss special cancelled it permanently

`telegraph_ticks` was counted down in `_step_boss`, which only runs from the
ATTACK branch of the monster state machine. Stepping out of the blast is
precisely what leaves attack range. So the moment the player did the one thing
the telegraph exists to invite, the boss dropped to APPROACH and its wind-up
froze mid-count, with `is_telegraphing()` stuck true for the rest of the fight.

The boss then never released another special — dodge once and section 4.6's
whole boss pattern was disarmed by walking — `EntityView._draw_telegraph`
painted the danger ring under it forever, and the probe's bot, which holds its
attacks while a boss telegraphs, stood still until the floor timed out. That
was 11 of the 13 stalls, including floors where the bot was chasing an ordinary
Gravehound thirty tiles away from the boss it was politely waiting for.

The countdown now lives in `_step_monster_ai`, which runs in every state, so a
wind-up is committed once begun. That is what the mechanic already claimed to
be: `_release_boss_special` misses anyone outside `SPECIAL_RADIUS`, so walking
out is how the slam is *beaten*, not how it is cancelled.

**The game got harder when this was fixed, and that is correct.** The
Emberwright's deepest floor fell from 13 to 8. No balance constant was touched;
this is the difficulty section 4.6 always specified, arriving for the first
time. Any earlier depth number in this file was measured against bosses that
could be permanently disarmed by stepping backwards once.

### Two: an actor half a tile over a boundary was untargetable

`Actor.tile()` rounds, so an actor stopped between waypoints can round onto a
wall it is only standing *beside*. The probe caught one exactly: a Barbed
Slinger at rest at pos(37.52, 41.99) — body plainly in tile (37,42) —
reporting tile (38,42), solid rock.

Everything keyed off that tile failed together. A* will not enter a wall, so
`_step_player_intent` found no route, cleared the target and stopped. In the
game that is: you click a monster four tiles away, your character does not
move, nothing says why, and clicking again does nothing. That monster cannot be
reached at all, so the floor can never be cleared. Monsters had the mirror of
it, dropping to IDLE and abandoning a fight because *the player* was straddling
a boundary.

`PathFinder.walkable_tile_at` resolves a float position to a tile that is
genuinely walkable, and both sides route through it. Rounding stands wherever
it already lands somewhere legal, and the repair only ever picks one of the
four tiles the position actually touches.

### Where that leaves the probe

    abandoned floors of 90     22  ->  9
    stalled on something
    unreachable                13  ->  0

The nine that remain are plain 120-second timeouts with the bot fighting
throughout. That is the difference between a difficulty signal and a bug, and
only the first kind is worth tuning against. The balance pass now has data
worth trusting, which it did not have before.

### A test that passed through all of it

`test_walking_out_of_a_telegraph_avoids_it` was green the entire time. It
asserted only that the player took no damage — equally true of a special that
lands and misses, and one that never lands at all. It now also asserts the
wind-up resolved. This is the third time this project has been bitten by the
same shape of thing, and the lesson has not changed: a check that always passes
looks identical to a check that works.

All three new boss tests were run against the old `world.gd` and made to fail
before being trusted.

### What was NOT done, and why

The balance constants are still untouched. The probe now says the Kestrel
reaches depth 8 against the Warden's 16, with 14 deaths across 15 floors, which
looks like a glaring class imbalance and is the obvious thing to "fix".

It should not be fixed from this number. The bot never kites, never retreats
and never saves a cooldown — `bench_balance.gd` says so at the top — and the
Kestrel is the one class explicitly designed around "kills before it is hit,
and dodges what it cannot". The probe therefore understates it by construction,
and by an amount nobody has measured. Buffing it until the bot's numbers look
even would be balancing the game around a bot that plays it wrong.

What is needed first is either a bot that kites, or a human playing a Kestrel
to depth 10 and saying how it felt. Until one of those exists, the honest
position is that the Kestrel's number is not yet evidence.

### Screenshots were not available for this work

The workstation was locked while this ran. A locked session stops compositing
the desktop, so `CopyFromScreen` succeeds, `hud` reports a healthy
`client=1280x720`, and every capture is a uniform black 5 KB PNG with no error
anywhere. It looks exactly like a rendering regression. Recorded as a gotcha in
the run-arpg skill, with `Get-Process LogonUI` as the check. Everything above
was verified headlessly instead.

### Twelve seeds, and what they settled

`--seeds N` now widens the sample. On current HEAD, depth cap 30:

    class         floors  deaths  abandoned  deepest  end lvl  minutes
    Warden            97      50         12       16       16    114.3
    Kestrel           41      44         12        8        8     41.5
    Emberwright       80      47         13       14       13     71.5

Two results, and they point opposite ways.

**The Emberwright's depth 8 was noise.** At three seeds it stopped at 8; at
twelve it reaches 14. Anything previously concluded from that row — including
the reading that the boss fix had cost it five floors — was reading a sample of
three. It had not.

**The Kestrel's depth 8 is not noise.** It holds at 8 across twelve seeds, at
1.07 deaths per floor against the Warden's 0.52 and the Emberwright's 0.59. It
gave up on depth 2, 3, 4 and 8 on different seeds. That is a stable signal, and
the earlier "wait for more seeds" caveat is now answered: the sample was not the
problem.

**It is still not evidence of a balance problem**, and this is the part worth
being careful about, because the number now looks solid enough to act on.

The bot is melee-only in its behaviour: it closes to attack range and stays
there. Compare the two squishy classes — the Emberwright has *less* base life
than the Kestrel (88 against 96) and is slower (4.5 against 5.1), and it goes
six floors deeper with fewer deaths per floor. The difference is not durability.
It is that the Emberwright attacks from range, so a bot that never repositions
still plays it roughly correctly, while the same bot plays the Kestrel — the one
class whose tagline is "kills before it is hit, and dodges what it cannot" —
about as badly as that class can be played.

So the twelve-seed run has separated two questions that were tangled together:

  - Is the Kestrel's number stable? Yes. Settled.
  - Does the number measure the Kestrel, or the bot? Still the bot.

Buffing the Kestrel until this table evens out would balance the game around a
bot that cannot use it. What would actually settle it is a bot that kites — and
that is worth building for its own sake, because the probe currently has no way
to measure *any* repositioning mechanic — or one human playing a Kestrel to
depth 10 and describing it.

### The measurement debt that remains

Unchanged from the previous section, and still the largest: the bot never
empties its bag, so past roughly twenty items it stops gearing up while the
monsters keep scaling. The `worn` column is 0.0 on nearly every floor below ten.
Every depth figure in this file is measured against a character who stopped
improving partway down. Selling to the vendor between floors would cost the bot
a town trip, which shows up in `minutes`, so it changes what the probe means and
is worth deciding deliberately rather than in passing.

## The bot that kites, and what it actually found

The previous section left one question open: the Kestrel's depth 8 is stable
across twelve seeds, but is it a fact about the Kestrel or about a bot that
cannot reposition? The answer written down then was "what would settle it is a
bot that kites". So that bot now exists, behind `--kite`, and it settles it —
though not in the direction that sentence was expecting.

### What the flag does

`--kite` makes the bot step away from a pack while its own swing is on cooldown
and walk back in to land it. Two gates:

  - **It backs off only while more cooldown remains than it would take to walk
    back into reach** (`_ticks_to_reach`), so the retreat can never cost a
    swing. This is computed, not a constant, and it has to be. The first version
    used a fixed threshold, walked out further than it could return from, and
    turned the Warden's depth 4 on seed 20260813 from a 69-second clear into a
    305-second one with two deaths it did not otherwise have.
  - **It backs off only from two or more melee attackers in reach.** Against one
    the manoeuvre is worthless, for the reason the whole section turns on.

Ranged archetypes are excluded: they hold their own preferred range and back
away when closed on, so retreating from an archer is walking into what it wants.

It is deliberately not clever — it does not bait swings, count monster
cooldowns, or pick which one to pull. It is the floor of competent movement, not
the ceiling.

### The result

Twelve seeds, depth cap 30, against the identical baseline run. Both tables are
reproducible and the baseline reproduced the previous section's numbers exactly.

    class          floors  deaths  deepest  |  floors  deaths  deepest
                   ------ stand ---------   |  ------- kite --------
    Warden             97      50       16  |      80      39        8
    Kestrel            41      44        8  |      45      49        8
    Emberwright        80      47       14  |      70      37        8

And the measurement that matters, restricted to **depths 1-8, the range both
bots actually played** — comparing across different depth ranges is how I first
misread this, because deeper floors carry better gear and a higher dps:

    class          dps         damage taken/s    taken per point dealt
    Warden         12.0 → 11.4    5.0 → 4.0         0.41 → 0.35
    Kestrel        16.4 → 16.2    5.0 → 4.9         0.31 → 0.30
    Emberwright     9.9 →  9.9    3.6 → 3.2         0.36 → 0.32

Kiting is worth something: about a sixth off the Warden's damage trade and a
ninth off the Emberwright's, for almost no damage output. It is worth **nothing
to the Kestrel** — and the Kestrel is the class that did it most, backing off on
10.8% of its combat ticks against the Warden's 7.9% and the Emberwright's 5.9%.
So "the bot never got the chance" is not available as an explanation.

### Why the ceiling is so low

Nothing in `scripts/sim/` has a projectile or a wind-up except `BossRules`.
Every other attack resolves in the tick it is declared, and
`Combatant.start_cooldown()` runs *inside* `strike()` — so a monster that comes
off cooldown while the player is away does not lose the swing. It holds it and
lands it on the first tick the player is back in reach.

Stepping away therefore **delays** a hit; it never avoids one. The only thing a
retreat can buy is that fewer attackers are in reach at once, which is why the
gain scales with how crowded the bot is and not at all with how fast it moves —
and why the slow, armoured Warden benefits most from a manoeuvre that reads like
it should belong to the fast one.

`tests/test_combat.gd` now pins this as a characterization test. It is not a
requirement — nothing says the game *should* work this way — but if a wind-up is
ever added to a normal attack, that test failing is the signal that
repositioning has become real and every number here needs re-taking. It was
written twice: the first version asserted that the monster's cooldown restarted,
which a wind-up would also do, so it passed on exactly the change it existed to
catch. Adding a temporary `start_cooldown()` on arrival, watching it pass
anyway, and rewriting it to measure damage actually taken is the only reason it
is worth anything.

### So: is the Kestrel's number about the Kestrel?

Yes. The caveat is discharged. The one manoeuvre it was missing has been built,
measured, and shown to help it less than it helps either other class.

And with that out of the way the numbers say something specific, which is worth
stating carefully because it is the input to a balance decision that is **not
mine to make**:

    class         life  armor  taken/s  ~seconds from full  deaths/floor
    Warden         130     22      5.0                26            0.52
    Kestrel         96     10      5.0                19            1.07
    Emberwright     88      8      3.6                24            0.59

The Kestrel already has the *best* damage trade of the three (0.31 against 0.41
and 0.36). It is not fighting inefficiently. What it does not have is a margin:
it takes damage at the Warden's rate into two thirds of the Warden's life pool,
which is the shortest survival window of the three classes, and one bad exchange
is the whole difference between 0.52 and 1.07 deaths per floor.

Note the Emberwright is the counter-example to the obvious fix. It has *less*
life and *less* armour than the Kestrel and still dies half as often, because it
takes 3.6 damage a second rather than 5.0 — it is doing damage from range while
it walks in, so it spends less of each fight inside the pack. That points at two
different levers with two different consequences, and choosing between them is a
design decision:

  - Give the Kestrel more margin (life, armour, or Vigor scaling). Simple, and
    it makes it less "fragile", which is half its stated identity.
  - Give it a reason to be somewhere else — anything that resolves on a delay
    and can therefore be walked out of. That would make the tagline "dodges what
    it cannot [kill]" describe a manoeuvre rather than an Agility stat roll, and
    would give `--kite` something to measure. It would also change every number
    in this file.

**No balance constant has been touched.** The probe now supports the argument;
it does not settle it.

### Why --kite stays off by default

Every table in this file was measured by the standing bot, and a probe that
quietly changed how it fights would make its own history incomparable rather
than better. The run prints which bot produced it, so a pasted table always says
what it is. `--kite` is a second instrument, not an upgrade to the first.

### Still open

The bot never empties its bag, unchanged and still the largest measurement debt
in this file. See the previous section.

## The bag was not the problem, and neither was the loot

The debt this file has carried longest was written down as: *the bot never
empties its bag, so past roughly twenty items it stops gearing up while the
monsters keep scaling.* The `worn` column going to 0.0 from about depth 5 was
the evidence. `--gear` now reports what is actually happening, and the first
thing it did was falsify that sentence.

### What the diagnostic says

    depth  bag cells   left behind  tried  refused  worse  worn
        5   33/60          0.0        9.0     0.0     9.0   0.0
        6   40/60          0.0       11.5     0.0    11.5   0.0
        7   42/60          1.5       13.0     0.0    13.0   0.0

`refused` counts items `Hero._equip_into` would not take for lack of room to put
the displaced piece. It is **zero** through depth 7, on a bag still a third
empty. Nothing was being blocked by space. Every carried item was picked up,
tried on, and judged worse — `worse` equals `tried`, floor after floor.

The bag does eventually bind, at depth 9 and below, and the Emberwright reaches
60/60. That is real but it is not what the `worn` column was reporting.

### What was actually wrong

The bot's `_score` read `hero.attack`. `Hero._build_attack` puts only the
*weapon's* damage range and its haste-adjusted cooldown there; flat added
damage, the DAMAGE_PERCENT bucket and Might's melee contribution are applied
later, inside `Damage.resolve`, and the non-physical flat rolls land as separate
rider hits from `World._apply_elemental_riders`. On the defensive side the score
read `armor` and `max_life` and never looked at a resistance.

So the score was blind to every FLAT_* roll, every DAMAGE_PERCENT roll, every
RESIST_* roll, and the damage half of every attribute roll — which is to say
most of what an item is *for* past the first few floors, and exactly the affixes
that get more common with depth.

The dump makes it concrete. At depth 7 on seed 20260813 the Warden was wearing
an item level 3 ring and carrying an item level 6 one, and scored the swap at:

    Copper Band                  ilvl  6    +0.0%
    Corded Belt                  ilvl  5    +0.0%

Exactly zero. Not "slightly worse" — *invisible*. A second, smaller bug sat on
top: `_try_equip` accepted only a strict improvement, so a piece that would fill
an **empty** slot at +0.0% was refused, and a ring finger could stay bare for a
whole descent.

`_score` now follows `Damage.resolve` step for step, values resistance against
armour using the damage mix that can actually spawn at that depth, and counts
the skill the bot casts as well as the swing. `tests/test_progression.gd` pins
the invariant that made the bug possible — that `hero.attack` is the weapon and
not the character.

### And it barely changed the numbers

Twelve seeds, four versions of the score:

    class          original   +pipeline  +depth mix  +skill term
    Warden          97 / 50   105 / 48    99 / 47     94 / 45
    Kestrel         41 / 44    41 / 47    41 / 47     41 / 47
    Emberwright     80 / 47    71 / 47    71 / 47     79 / 51

Floors and deaths. The fix works — at depth 8 the Kestrel now wears the best
item it owns (ilvl 9 against a best-in-bag of 9, where before it wore 6 and
carried 9) — and the headline numbers move by a few floors in either direction.

Two of those columns are worth keeping as a warning. Making the *swing* model
faithful while still ignoring skills cost the Emberwright nine floors, because
`World.use_skill` scales its damage off `player.attack`, so weapon base damage
drives the skill too and a half-fixed score undervalued weapons for the class
that leans on them hardest. And the depth-independent damage mix was wrong for a
reason I talked myself into: I argued a score that changed meaning with depth
would be worse than a rough one that did not, which is nonsense — `_score` only
ever compares two items at the same instant. Nothing in this game deals fire at
all, and cold and lightning do not appear until `min_area_level` 7 and 9, so a
flat mix had the bot buying resistance against monsters that do not exist yet.

### So the debt is retired, and the answer is "no"

The worry was that *every depth figure in this file is measured against a
character who stopped improving*. It is now measurable, and it is not the case.
`--gear` reports the bot's power as a multiple of depth 1 against what the
monsters have scaled to:

    class          power by depth 8   monsters at depth 8
    Warden               6.5x                3.3x
    Kestrel              4.5x                3.3x
    Emberwright          6.7x                3.3x

All three are ahead of the curve, and they were roughly ahead of it before the
fix too. **The character was never the binding constraint**, which is why
repairing the single largest measurement debt in this file moved the table by
about as much as noise. That is a boring result and it is worth having written
down, because it was cited for two sessions as a reason to distrust every number
above it.

### The Kestrel, from a fourth angle

Worth noting what this does to the one open balance question. The Kestrel now
gears correctly, and its power outpaces the monsters (4.5x against 3.3x) — and
it still dies 1.15 times per floor against the Warden's 0.48.

That is now four independent things ruled out. It is not that the bot cannot
kite (measured: kiting helps it least of the three). It is not that it fights
inefficiently (it has the best damage-taken-per-damage-dealt of the three). It
is not that it fails to keep pace (it is ahead of the scaling curve). It is not
that it is under-geared (it wears the best it owns).

What is left is the thing named two sections ago: it takes damage at the
Warden's rate into two thirds of the Warden's life. **No balance constant has
been touched.**

### Still open

The bag genuinely does fill from depth 9, and from there `left behind` climbs —
5.5 drops walked over and abandoned on depth 10. Selling between floors would
cost a town trip that shows up in `minutes`. That is now a much smaller question
than it looked, because it only bites below the depth most runs reach at all.

## `took/s` was one number hiding three, and the Kestrel is an exposure problem

Four explanations for the Kestrel's 1.15 deaths a floor had been ruled out by the
previous three sections: it is not that the bot cannot kite, not that it fights
inefficiently, not that it fails to keep pace with the scaling, and not that it
is under-geared. What was left written down was a sentence rather than a
measurement — *"it takes damage at the Warden's rate into two thirds of the
Warden's life"* — and that sentence came entirely from `took/s`, which is damage
taken divided by seconds of combat. One number. A class can arrive at the same
`took/s` because more monsters reach it, because each hit is bigger, or because
it spends longer in the fight, and those three have nothing to do with each
other and opposite fixes.

`--crowd` splits it. One row per depth, weighted by combat ticks rather than
averaged per floor, so a two-minute death counts for more than a ten-second
clear:

    crowd  in reach  awake   swarmed  swings/s  mean hit  other  dodge

`in reach` is how many monsters could land a hit on the character on an average
combat tick — using `Combatant.in_attack_range`, the sim's own predicate, not a
re-derived one, because a probe that measures reach its own way can disagree with
the fight it is watching. `awake` is how many are alerted and coming. `swarmed`
is the share of combat ticks with three or more in reach at once.

### The measurement bug, found before believing the measurement

The first version counted every player-targeted `CombatEvent` with damage on it
as a hit. That is wrong, and wrong in a way that would have produced a
confident, plausible, useless table. Three unrelated things arrive in
`World.events` as "damage landed on somebody":

  - a **swing** — a monster's attack, a skill, a boss special;
  - a **rider** — `_apply_elemental_riders` sends every elemental flat-damage
    type through the pipeline as its own hit, so one swing can emit four events;
  - a **status report** — `_report_status_damage` turns accumulated damage over
    time into *one* event per damage type every half second, standing in for 30
    ticks of burning.

Counting all three as hits inflates the rate and deflates the size of a hit,
which is exactly backwards for the question being asked. A burning character
would have read as two extra hits a second of 1-3 damage each, and the `mean
hit` column — the one that tells "it is hit more often" apart from "each hit is
bigger" — would have been dominated by whether the class had been set on fire.

So `CombatEvent` now carries a `kind`. The view only ever drew these events and
never had to care; anything *counting* them does. `tests/test_combat.gd` pins
all three tags, because a new emission site that forgets to set one is otherwise
completely silent.

The `other` column is what that bought: the share of damage taken that was not a
swing at all. It is **0% on depth 1 and 20-30% from depth 2 down**, for every
class. A quarter of all incoming damage is riders and damage over time. That was
not known before and it is not small.

### Twelve seeds, depth cap 10, unweighted mean of depths 1-8

    class         in reach  awake  reach/awake  swings/s  gross  mean hit  dodge
    Warden            0.86   1.30         0.66      0.90   0.94      4.39   4.6%
    Kestrel           1.19   1.71         0.70      1.13   1.38      4.59  17.9%
    Emberwright       0.59   1.07         0.55      0.70   0.74      5.16   5.2%

`swings/s` is swings that *landed*; `gross` divides out the dodge to get swings
thrown at the character. Then damage taken per second of combat is `swings/s`
times `mean hit`, and against base life:

    class         dmg/s  base life  seconds of combat to die
    Warden         3.93        130                     33.1
    Kestrel        5.20         96                     18.5
    Emberwright    3.63         88                     24.3

**The Kestrel survives 56% as long as the Warden under sustained contact, and it
is two multipliers stacking, not one.** It is swung at 1.47x the Warden's rate
and has 0.74x the life. Neither alone would be remarkable.

### Mean hit is flat across the three classes, and that is the surprise

4.39, 4.59, 5.16. The Kestrel's mean hit is 5% above the Warden's and 11% *below*
the Emberwright's, against base armour of 22, 10 and 8. On depth 1 specifically,
where nothing has been found or levelled into yet, it is 3.4 / 3.8 / 3.9 for a
2.75x spread in armour.

The mechanism is `ARMOUR_CONSTANT = 100`. Reduction is `armour / (armour + 100)`,
so the entire spread across the three classes is 18.0% against 9.1% against 7.4%
— about eleven percentage points end to end — and then step 6 of the pipeline is
`maxi(MIN_DAMAGE, floori(value))`, which at a hit size of four quantises most of
what is left into nothing.

So **the Warden's survivability is its 130 life, not its 22 armour.** Armour is
buying it roughly 4% on the size of a hit and life is buying it 35%. The class
tagline says it "trades speed for armour and staying power"; measured, the
staying power is doing essentially all of the work. This is a statement about the
first eight floors, where hits are small enough for the damage floor to matter;
it is not a claim about armour at depth 30.

### The exposure is a headcount, not a position

`reach/awake` — the share of awake monsters that are actually in reach — is
0.66, 0.70 and 0.55. The Warden and the Kestrel are within 6% of each other.
Whatever the Kestrel is doing wrong, it is not standing in a worse place: it has
the same *fraction* of its attackers on it as the Warden does. It simply has
**1.32x as many awake at once**, and that carries straight through to 1.39x as
many in reach and 18.1% of its combat spent swarmed against the Warden's 11.4%.

This shows up on **depth 1**, where almost nothing dies and so no selection is
possible: 1.14 in reach and 1.68 awake against the Warden's 0.68 and 1.08. It is
not an artefact of the rows being weighted by the floors the Kestrel died on.

And the dodge is doing real work. By depth 8 the Kestrel is at 26% and it is
converting 1.38 gross swings a second into 0.87 landed. Without it the gap would
be substantially worse, which is worth knowing before anyone reaches for
`Attributes.AGILITY_DODGE_PERCENT` as a lever — it is already the only thing
holding the class together.

### What was NOT done, and why

**No balance constant has been touched.** That remains the balance pass proper
and it is still ahead.

**The cause of "more awake at once" is not proven.** The Kestrel's `base_speed`
is 5.1 against the Warden's 4.3 and the Emberwright's 4.5, and it swings on a
17-tick weapon cooldown against 26 and 30 — both of which mean it covers a floor
faster and so has more of the floor awake at any moment. That ordering matches
the `awake` column exactly across all three classes, which is suggestive and is
not evidence. What would settle it is aggro events per tile travelled, which
`--crowd` does not measure. **Do not tune `base_speed` on the strength of this
section.**

The depth cap here was 10, not the baseline's 30, because the question lives in
the floors the classes actually reach. `--crowd` only reads the fight, it does
not alter it, and the one row the cap does not truncate confirms that: the
Kestrel came in at 41 floors and 47 deaths, exactly the baseline, because it
never reaches depth 10 anyway. The Warden's 88/38 and the Emberwright's 78/48
are *not* comparable to the baseline's 94/45 and 79/51 — the cap cuts floors
off both — so the headline table in CLAUDE.md stands as measured at depth 30 and
was not re-measured here.

## The speed hypothesis was wrong, and the Emberwright is safe for a mechanical reason

The previous section ended with a caution and an instruction: the Kestrel fights
1.32x as many awake monsters at once as the Warden, the ordering of `base_speed`
(5.1 / 4.5 / 4.3) and weapon cooldown (17 / 30 / 26) matched the `awake` column
exactly, and that match was *suggestive and not evidence* — **"do not tune
`base_speed` on the strength of this section."** What would settle it was named:
aggro per tile travelled.

`--pull` measures it. Good thing, because the hypothesis was wrong.

### What it measures

`awake` is a stock, so it is either filled faster or drained slower.

    pull   tiles/s  pulls/min  per 100t  awake  awake s  kills/min

`pulls` counts asleep-to-awake transitions, so a monster that leashes home and is
woken again counts twice — which is what inflow means. `awake s` is the stock
over the inflow: how long the average monster stays awake. Sampled on **every**
tick, not just combat ticks, because a floor is mostly walking and that is where
the waking happens. Every `world.step()` in the probe now goes through one
`_step()` helper so no phase can be missed; the floors/deaths columns reproduce
the previous section's run exactly, which is the check that the instrumentation
does not perturb what it watches.

Little's law holds to within 4% for all three classes — `awake` against
`pulls/sec x awake s` came out 1.10/1.14, 1.57/1.59 and 0.92/0.92 — which is the
reason to believe the columns at all.

### A confound, predicted and then measured

A cleared floor ends with a long walk across an emptied level to the stairs.
Those tiles cannot pull anything, because there is nothing left to pull. So a
class that clears fewer floors does less of that walking and its `per 100t`
rises for a reason that has nothing to do with the class — and the Kestrel
clears fewest. It is worth roughly 40% of the apparent difference: across all
floors `per 100t` is 6.89 / 8.19 / 6.88 and the Kestrel is 19% clear of both
others, while on cleared floors only it is 6.41 / 7.14 / 6.21 and the Kestrel is
11%. Real, but much smaller than it first read.

Everything below is cleared floors only, twelve seeds, depths 1-10:

    class         tiles/s  pulls/min  per 100t  awake  awake s  kills/min  floors
    Warden           3.81      14.65      6.41   1.09      4.5      12.77      78
    Kestrel          4.22      18.07      7.14   1.45      4.8      15.15      29
    Emberwright      4.44      16.52      6.21   0.87      3.2       9.59      65

### `base_speed` is not the lever

    class         base_speed   tiles/s across a floor
    Warden               4.3                     3.81
    Kestrel              5.1                     4.22
    Emberwright          4.5                     4.44

**The ordering does not survive.** The Emberwright has the second-highest
`base_speed` and covers the most ground; the Kestrel's 1.19x speed advantage over
the Warden shows up as 1.11x of actual ground covered. `tiles/s` is measured over
every tick including the ones spent standing still trading blows, so it is a
statement about how a class *spends a floor*, and that is only loosely coupled to
how fast it walks. Raising or lowering `base_speed` aims at the smaller half of
a small factor.

### The Kestrel's exposure is three small factors, not one big one

    Kestrel vs Warden:  awake 1.33x  =  tiles/s 1.11x  x  per 100t 1.11x  x  dwell 1.07x

That is the whole answer, and it is an unsatisfying one in a useful way: there is
no single lever. Its exposure advantage over the Warden is three independent
~10% effects multiplying. Anything that fixes one of them moves `awake` by about
a tenth, and the class needs 1.33x.

Which points the remedy back at the previous section's finding rather than at
this one: the Kestrel's problem is 1.47x the incoming swing rate into 0.74x the
life, and the 1.33x exposure is *one* contributor to the first half of that.
Life, or mitigation that actually functions at these hit sizes, is a bigger and
blunter lever than anything in this table.

### The Emberwright is safe because monsters lose it

This is the finding nobody was looking for. Against the Emberwright the
decomposition comes out completely differently:

    Kestrel vs Emberwright:  awake 1.67x  =  tiles/s 0.95x  x  per 100t 1.15x  x  dwell 1.50x

Dwell dominates: a monster stays awake 3.2 seconds around the Emberwright and 4.8
around the Kestrel. And the Emberwright has **the lowest kill rate of the three**
— 9.59 a minute against 12.77 and 15.15 — so it is emphatically not draining the
stock by killing.

On a cleared floor every monster dies exactly once, so `pulls / kills` is how
many times the average monster is woken before it falls over:

    class         wakes per monster killed
    Warden                            1.15
    Kestrel                           1.19
    Emberwright                       1.72

**The Emberwright wakes each monster 1.72 times.** It out-ranges them, they lose
it, `leash_radius` (14 against an `aggro_radius` of 7) sends them home, and they
are pulled again on the next approach. Per monster killed that is 0.72 re-wakes
against the Warden's 0.15 — so about four fifths of the Emberwright's churn is
monsters walking away from a fight they could not reach, and the Warden barely
has the phenomenon at all.

That is a mechanical explanation for why the class with 88 life and 8 armour is
not the one dying most, and it has a balance implication that no constant in the
Balance table exposes: **the Emberwright's survivability is partly a leash
mechanic.** Anything that makes monsters more persistent — a longer leash, a
larger aggro radius, a memory of where the player went — takes more from the
Emberwright than from either other class, and would not look like a nerf to it in
any table currently kept.

### What was NOT done, and why

**No balance constant has been touched.** Still.

**The Kestrel's cleared-only row is 29 floors against 78 and 65.** It clears
least, which is the whole problem, so the cleanest comparison is also its
thinnest sample. The three-factor decomposition should be read as "three effects
of roughly a tenth each" and not as 1.11 / 1.11 / 1.07 specifically.

**Why the Kestrel pulls 11% more per tile is still open.** Aggro is radius plus
line of sight and waking one wakes its whole pack (`World._alert_pack`), all of
which are monster and floor properties rather than class ones. So the remaining
11% has to come from the route the bot walks, and nothing here measures routes.
It is the smallest of the three factors and it is the one I cannot explain.

**`awake s` is not time-to-kill.** A monster that leashes stops being awake
without dying. That is the whole point of the Emberwright row above, and it is
worth stating because the obvious misreading of a "dwell" column is that it
measures how long something takes to kill.

## Both previous sections were measuring the death rate they were explaining

This section retracts the headline of the two above it. They are left in place
because the reasoning in them is the reason this was found, but the numbers they
lead with are wrong and the conclusions do not survive.

### What was wrong

`FloorRow` accumulates across *attempts*. A floor that took three tries
contributes three attempts' worth of combat ticks, pulls and damage to one row —
and the extra attempts are, by construction, the ones that went badly. So every
per-tick figure aggregated over all floors is partly a readout of the death rate
it is being used to explain. A class that dies more looks more pressed, for
reasons that are entirely downstream of dying.

Two sections ago I checked for exactly this, looked at depth 1, found the Kestrel
already 1.6x clear of the Warden there, and concluded it was "not an artefact of
the rows being weighted by the floors the Kestrel died on." That check was no
good: depth 1 pools attempts too, and the Kestrel dies on depth 1 as well.

`--crowd` and `--pull` now print three roll-ups: every floor, cleared floors, and
**clean clears** — cleared with no deaths on the row, which is the only set where
one attempt maps to one floor population.

    figure (Kestrel / Warden)      all floors   clean clears
    monsters awake at once              1.42x          1.01x
    monsters in reach                   1.41x          1.06x
    gross swings taken per second       1.59x          1.18x
    damage taken per second             1.19x          1.02x
    pulls per monster on the floor        1.68/1.34     1.01/1.06

**The exposure gap is not a thing.** On floors where the Kestrel does not die it
fights 0.99 monsters awake against the Warden's 0.98, and takes 3.99 damage a
second against 3.90. The 1.32x and the 1.47x that the last two sections lead with
were the retries.

### A second instrument was also wrong

The `kills/min` column counted a death as a combat event with `target_died` set.
That disagreed with a check it should have passed: on a floor cleared without
dying, kills must equal the floor's population. Warden and Kestrel came in ~10%
low; the Emberwright came in **44% low**, reporting 8.1 kills on floors that had
13.9 monsters and were cleared.

Events are the wrong instrument for counting deaths, which is the same lesson as
the `CombatEvent.kind` section two above: one death can raise `target_died` on
several events, because `_report_status_damage` emits one per damage type and
flags each. Deaths are now counted by disappearance from `living_monsters()`,
which is exact, and all three classes reconcile against the population with a
small excess that is the caster minions spawning mid-floor.

That reversal matters, because it inverts the ordering:

    class         kills/min (events)   kills/min (exact)
    Warden                     13.08               14.56
    Kestrel                    13.05               13.79
    Emberwright                 9.13               16.24

**The Emberwright is the fastest killer of the three, not the slowest.** The
previous section's "it has the lowest kill rate and is safe because monsters lose
it and leash home" is wrong twice over: its `pulls/mob` on clean clears is 1.00,
so nothing is leashing and re-pulling at all, and it kills faster than either
other class. The 1.72 wakes per kill was retries, and the leash mechanic it was
attributed to is not in evidence. **Do not use that paragraph.**

### What the corrected numbers actually say

Clean clears, twelve seeds, depths 1-10:

    class         awake  dwell s  kills/min  in reach  gross sw/s  dmg/s  life   sec
    Warden         0.98      4.0      14.56      0.77        0.87   3.90   130  33.3
    Kestrel        0.99      4.3      13.79      0.82        1.03   3.99    96  24.1
    Emberwright    0.77      2.9      16.24      0.51        0.63   3.17    88  27.8

`sec` is base life over damage taken per second of combat: how long sustained
contact is survivable.

It is a much more boring picture than the last two sections painted, and it is
coherent in a way neither of them was:

  - **The Emberwright's low exposure is throughput.** It kills fastest, so fewer
    monsters are awake around it (0.77) and they stay awake for less time (2.9s),
    so it takes the least damage per second (3.17). No mechanic, no leash — it
    just kills them.
  - **The Warden and the Kestrel are the same character under contact.** Equal
    monsters awake, near-equal damage taken per second. The Kestrel's survival
    time is 0.72x the Warden's and its life is 0.738x — **the entire difference
    is the life pool, to within two percent.**
  - So the Kestrel's 2.4x death rate is **not a mean effect**. Its average floor
    is the Warden's average floor with 26% less margin. What kills it is the
    tail, and a 28% thinner margin doubling a tail rate is ordinary.

That reframes the open balance question. It is not "why is the Kestrel under more
pressure" — it is not. It is "is 96 base life enough margin for the same incoming
rate as a 130-life class", and that is a question about variance, not about
averages. Nothing in this probe measures variance yet.

### What survived from the two retracted sections

Not everything went. Two findings were measured on `mean hit`, which barely moves
between roll-ups, and they get *stronger* on the clean sample:

  - **Armour is inert in the first eight floors.** Mean incoming hit is
    3.9 / 4.1 / 4.5 against base armour of 22 / 10 / 8 — still flat, and still
    ordered *opposite* to armour. `ARMOUR_CONSTANT = 100` plus
    `maxi(MIN_DAMAGE, floori(value))` at a hit size of four is the mechanism, and
    it is unaffected by how attempts are pooled.
  - **`base_speed` is not the lever.** Ground covered across a floor is
    3.98 / 4.47 / 4.55 tiles a second against base speeds of 4.3 / 5.1 / 4.5. The
    ordering still does not survive on the clean sample.

### What was NOT done, and why

**No balance constant has been touched.** Still true, and the corrected numbers
change what the first one ought to be.

**Clean clears has the opposite bias to pooling everything.** It keeps only the
floors a class handled, so it understates pressure exactly where a class is weak,
and the Kestrel's row is 21 floors against 72 and 53. The two roll-ups bracket
the truth rather than locating it: exposure is somewhere between 1.01x and 1.42x,
and the honest reading is that it is nearer the bottom of that range than the top.

**The unbiased instrument is first attempts only,** one attempt per floor
regardless of outcome — no retry pooling and no survivorship filter. That needs
the counters snapshotted after the first `_attempt_floor` rather than a floor
filter, which is real plumbing and is not done. It is the single thing that would
retire this whole line of questioning.

**Matched floors would be better still.** A cleared floor at a given seed and
depth is the same generated floor for every class, so the comparison could be
made on the floors all three cleared rather than on each class's own set. Not
done either.

## First attempts only, and the number the bracket was hiding

The section above named the fix and did not build it: **one attempt per floor,
counted whatever its outcome.** Pooling retries biases every per-tick figure *up*
by the death rate; filtering to death-free floors biases it *down* by
survivorship. Neither is the answer, and the section admitted the two only
bracket it.

Built now. `--crowd` and `--pull` record the first attempt at each floor and
nothing else — `_attempt_index` enforces it, and the field carries the reasoning
so the next person does not have to find this the way I did. The roll-up labelled
`every floor` is now the unbiased one; `cleared only` and `clean clears` are kept
below it as survivorship views, because a clean floor is the only place
`pulls/mob` has an exact expected value and that is a free check on the counters.

Retrying is not information the diagnostics were losing, either. A regenerated
floor is `Dungeon.generate(seed, depth)` again, so attempt two is the same floor
over rather than a new sample.

### The bracket, and where the answer actually sits

Kestrel over Warden, twelve seeds, depths 1-10:

    figure                       pooled*   unbiased   clean**
    monsters in reach              1.41x      1.25x     1.06x
    monsters awake                 1.42x      1.19x     0.97x
    gross swings taken/s           1.59x      1.45x     1.18x
    damage taken per second        1.19x      1.16x     1.02x

    *  pools every retry attempt -- biased up by the death rate
    ** first attempt, cleared with no deaths -- biased down by survivorship

**The unbiased column lands between them everywhere, which is the check that the
bracket was a bracket.** And it corrects the section above, which leaned on the
clean column and concluded the exposure gap "is not a thing" and that the
survival difference was "the life pool, to within two percent."

Neither holds. The exposure gap is real and modest — 1.19-1.25x, not 1.01x and
not 1.42x. Note which of the two biased views was further out: for damage taken
per second, pooled reads 1.19x against a true 1.16x while clean reads 1.02x. **The
survivorship filter was the more misleading of the two**, and it is the one the
last section quoted.

### What the unbiased numbers say

    class         in reach  awake  gross sw/s  dmg/s  life   sec
    Warden            0.83   1.27        0.91   4.62   130  28.1
    Kestrel           1.04   1.51        1.32   5.36    96  17.9
    Emberwright       0.57   1.01        0.71   3.99    88  22.1

`sec` is base life over damage taken per second of combat.

The Kestrel survives sustained contact 0.64x as long as the Warden, and that
factorises exactly:

    0.637  =  life 0.738  x  damage-rate 0.862

**Life is 1.9x the contributor that the damage rate is.** Roughly two thirds of
the gap is the 96-against-130 life pool and one third is taking more damage a
second. That is the answer the last three sections were circling, and it is the
first version of it measured on an instrument with no known bias.

### Which roll-up answers which question

Not a detail — it is the thing that went wrong twice.

  - **Pressure** (damage/s, monsters in reach, monsters awake) wants `every
    floor`. Dropping the floors a class failed on removes exactly the evidence.
  - **Throughput** (`kills/min`) wants `clean clears`, because it needs a
    *complete* floor. On first attempts the figure is inflated for a class that
    dies early: the Kestrel reads 20.59 kills a minute on first attempts and
    13.79 over floors it actually finished. The Emberwright remains the fastest
    killer on the honest measure — 16.24 against 14.56 and 13.79.

### Still standing, after three revisions

  - **Armour is inert in the first eight floors.** Unbiased mean incoming hit is
    4.3 / 4.1 / 4.9 against base armour of 22 / 10 / 8. Flat, and still ordered
    opposite to armour. This has now survived every instrument.
  - **`base_speed` is not a lever.** Ground covered 3.86 / 4.17 / 4.43 against
    base speeds 4.3 / 5.1 / 4.5.
  - **The Emberwright's low exposure is throughput, not a leash mechanic.**

### What was NOT done, and why

**No balance constant has been touched.** The target is also still unstated:
ARPG_SPEC.md section 4.4 asks for "genuinely different playstyles" and phase 7
lists "balance pass" with no criterion, so whether the goal is parity of depth
reached, mere viability, or lower difficulty across the board is an open design
question and it decides which constant moves first.

**`took/s` in the main table still pools attempts.** It is the column that
started all of this. It was left alone deliberately: its values are recorded
across several sessions and changing its meaning would invalidate the
reproducibility check that has caught two bugs. Read it as an upper bound.

**1.45x gross swings against 1.25x monsters in reach is unexplained.** Something
is landing 1.16x more swings per attacker per second on the Kestrel than on the
Warden. It could be monster composition, or it could be the swing-banking rule in
CLAUDE.md's gotchas — a monster off cooldown and out of reach keeps its swing and
lands it the first tick the player is back in range, which would reward whatever
moves in and out of reach most. Not measured.

**Nothing measures variance.** If the Kestrel's average floor is now known to be
1.16x as costly with 0.74x the margin, its 2.4x death rate is still a tail
statistic, and no column here describes a tail.

## Deaths are not bursts, and the discriminator is recovery

The section above ended with the one thing three revisions had not touched: the
Kestrel's average floor is 1.16x as costly with 0.74x the margin, which
multiplies to 0.64x the survivable contact — and it still dies 2.4x as often. A
factor of about 1.5 was unaccounted for, and averages cannot account for it,
because dying is a tail event.

`--burst` measures the tail. Worst damage in any one- and two-second window as a
share of the pool at the time, the share of a floor spent below a quarter and a
tenth of it, and — added once the first run made it necessary — how much healing
is actually realised.

### The tail is not where the deaths are

Every floor, first attempt, twelve seeds, depths 1-10:

    class         worst 1s  worst 2s  p-worst 2s   <25%   <10%  2s over half  lethal
    Warden           14.2%     22.0%       50.6%   2.0%   0.9%          1.1%    0.0%
    Kestrel          20.7%     32.2%       58.1%   7.6%   1.6%          7.3%    0.0%
    Emberwright      21.4%     32.6%       69.4%   3.7%   0.8%         11.5%    0.0%

**Not one floor in 207 had a two-second window that could have killed from full.**
`lethal` is 0.0% for all three classes. So no death in this probe is a burst
landing on a healthy character — the hypothesis the section was written to test is
simply false.

**And burst severity does not order the death rate.** The Emberwright has the
worst single window seen anywhere (69.4% of its pool), the most floors carrying a
window worth over half the pool (11.5% against the Kestrel's 7.3%), and a mean
worst-2s indistinguishable from the Kestrel's — and it dies 0.65 times a floor
against the Kestrel's 1.15. A class can take the heaviest hits in the game and
not be the one dying.

### What does order it

Two columns do, and they are the same column twice:

    class         <25% life  time at full  deaths/floor
    Warden             2.0%         36.8%          0.48
    Kestrel            7.6%         13.3%          1.15
    Emberwright        3.7%         19.3%          0.65

**The Warden plays 37% of every floor at full health and 2% of it below a
quarter. The Kestrel plays 13% at full and 7.6% below a quarter.** That ordering
is monotonic with deaths across all three classes, and it is a statement about
*recovery*, not about mitigation or burst: the question is not how hard the hits
land, it is whether the bar comes back up between them.

Realised healing, spread over the ticks where healing can do anything at all
(regeneration does nothing at full life, so the nominal rate overstates it):

    class         regen below full   damage taken per second of combat
    Warden                  5.92/s                               4.62
    Kestrel                 3.96/s                               5.36
    Emberwright             3.11/s                               3.99

The Kestrel realises **0.67x the Warden's healing while taking 1.16x the damage**.
That is a factor of 1.7 on the thing that decides whether a floor is survivable,
against the 1.16x the previous section could find, and it is the missing term.

`ClassDef.life_regen_percent` is, per CLAUDE.md's Balance table, the only life
recovery in the game outside levelling, dying and a Mending shrine. So this is one
constant, and it is the one that has never been suspected.

### A confound, named in the tool so it cannot be quoted by accident

`net drain/s` — damage minus healing — reads -0.15 for the Warden, +1.03 for the
Kestrel and +0.67 for the Emberwright, and **must not be used.** A death puts a
whole pool into the damage side with no matching entry on the healing side,
because the respawn refill is deliberately excluded (counting it would report the
class that dies most as the best-healing class in the game). So for a class that
dies often the figure is partly a restatement of the death rate it is being read
to explain — the same error that cost two sessions, in a new place.

The printed line says `(incl deaths)` and the code comment says why. `at full` and
`regen below full` have no such problem: a death does not make a character spend
more of a floor at full health, and the respawn refill is excluded from healing.

### What this does and does not license

It identifies a lever with a mechanism and a measurement, which nothing in the
previous four sections managed. It does not say what to do with it, because
`life_regen_percent` is 2.5 / 2.0 / 1.6 and the pool it multiplies is 130 / 96 /
88 — so the Warden has both the larger pool *and* the larger percentage, and the
two stack. Whether that is a bug or the intended shape of "holds the line" is a
design question, not a measurement one.

### What was NOT done, and why

**No balance constant has been touched.** Fifth section running. The target is
still unstated in ARPG_SPEC.md — section 4.4 asks for "genuinely different
playstyles" and phase 7 lists "balance pass" with no criterion — and with a lever
finally identified, that question is now the only thing in the way.

**The `<25%` threshold is a guess.** 25% and 10% were picked before seeing any
data. They happen to order the classes; a different pair might not, and nothing
was tried.

**Nothing measures *why* the bar does not come back.** Time below a quarter life
could be slow healing, or it could be that the Kestrel gets no quiet moments to
heal in — its floors are the shortest (40.2s against 57.9) and it may simply be
walking into the next pack sooner. Those have different fixes and this does not
separate them.

## The first balance change: the Kestrel's recovery, and the target it needed

Five sections of measurement, and a target: **equal depth, unequal deaths** —
all three classes should get comparably deep, and a fragile class is allowed to
die more getting there. Latitude: formulas as well as constants.

### The target had to be re-read before it could be aimed at

`deepest` is a maximum over twelve seeds, so it reports the luckiest descent. On
the baseline it read 16 / 8 / 11, which looks like the Warden being twice the
Kestrel and the Emberwright sitting between. The median descent tells a different
story:

    class         median stop  on a boss floor  deepest
    Warden                8.0              83%       16
    Kestrel               3.0              33%        8
    Emberwright           8.0              92%       11

**The Warden and the Emberwright were already equal.** Their 16 and 11 each came
from one seed. And the failure *mode* separates them from the Kestrel completely:
83% and 92% of their descents ended on a boss floor (`depth % 4 == 0`), against
the Kestrel's 33%. The other two classes had run out of the game's hardest set
piece; the Kestrel was dying on ordinary floors and never reaching it.

So the Emberwright needed nothing, and I had been about to buff it from 1.6 to
2.4 on the strength of `deepest`. The comparison table now prints `median` and
`on boss`, and prints a line telling the reader not to compare classes on
`deepest`.

### The change

One constant: the Kestrel's `life_regen_percent`, **2.0 to 2.7**. Not chosen to
hit the target — chosen to undo a formulation defect, which is a different and
more defensible thing:

`life_regen_percent` multiplies `max_life`, so absolute recovery is
`base_life x pct`. The original 2.5 / 2.0 / 1.6 against pools of 130 / 96 / 88
*expresses* an intended ratio of 1 : 0.80 : 0.64 and *delivers* 1 : 0.59 : 0.43.
The percentage amplified the pool spread instead of being independent of it. So
2.7 is arithmetic: `130 x 2.5% x 0.80 / 96 = 2.71`.

Deliberately not touched:

  - **`base_life`.** Raising the pool would have fixed the same measured deficit —
    and erased "fast and fragile". The target permits the Kestrel to keep dying;
    it does not permit it to stop being the fragile one.
  - **Armour**, the other measured defect. Making it work at early hit sizes helps
    the class with 22 armour more than the ones with 10 and 8, which moves *away*
    from equal depth. It stays documented and inert.
  - **The Emberwright's 1.6**, per the median above.

### What it bought

    class         floors      deaths/floor   median stop   on boss
    Warden        94 -> 94     0.48 -> 0.48    8.0 -> 8.0   83 -> 83%
    Kestrel       41 -> 55     1.15 -> 0.89    3.0 -> 4.0   33 -> 58%
    Emberwright   79 -> 79     0.65 -> 0.65    8.0 -> 8.0   92 -> 92%

The Warden and Emberwright rows are identical to the digit, `minutes` included,
which is the check that the change touched one class and that the probe is still
deterministic.

**The prediction was median 3 to about 8 and boss share 33% to about 90%. It
came in at 4 and 58%, so roughly half the distance.** The lever is right and the
dose is not enough. Recorded as a miss rather than smoothed over, because the
direction being right is not the same as the size being right.

What did change is the *kind* of ceiling. At 58% on-boss the Kestrel is now
mostly stopped by bosses rather than by trash — but by the **first** boss, depth
4, where the other two clear it and stop at the second. It went from "dies on
ordinary floors" to "boss-limited one wall earlier", which is the shape the target
wants, one step short of the distance.

Deaths per floor fell from 1.15 to 0.89 while floors played rose 34%. That is
allowed — the target only asked for depth — but it is worth noting the change did
not purely trade deaths for depth, it improved both.

### What was NOT done, and why

**The second dose is a separate step and a separate commit.** 2.7 has a
derivation; anything past it is tuning toward a target rather than repairing a
defect, and the two should not be confused in the record.

**Whether more regeneration is even the right second lever is not established.**
The Kestrel now stops at the depth-4 boss: one attacker rather than a pack, 1.6x
damage, 9x life, and a telegraphed special the bot dodges with perfect
information. A long single-target slugfest should be regeneration-sensitive, which
argues for more of the same — but nothing here has measured a boss fight
specifically, and `--crowd`'s pack-pressure columns are close to meaningless
against one enemy.

**The shared wall at depth 8 has not been touched and is not a class problem.**
Two classes stop there at a median, on a boss, having cleared everything before
it. Whether depth 8 should be where an unequipped descent ends is the "lower
difficulty overall" question, which is a different target from the one chosen.

## Twelve seeds cannot measure a balance constant, and the second dose proved it

The section above set a test: raise the Kestrel's `life_regen_percent` again, and
if the median depth moves 4 to 8 the lever was right and the dose was the issue,
and if it barely moves then recovery is exhausted and the ceiling is
boss-specific. 2.7 to 3.4, the equal-absolute-recovery anchor — `96 x 3.4% = 3.26`
life a second against the Warden's `130 x 2.5% = 3.25`.

It went **backwards**:

    kestrel life_regen_percent        2.0     2.7     3.4
    floors                             41      55      49
    median stop                       3.0     4.0     3.5
    on a boss floor                   33%     58%     50%
    deaths per floor                 1.15    0.89    0.88

A further 26% of recovery bought nothing. That reads as a falsification — and the
per-seed breakdown says it is not even that, because the experiment cannot
distinguish any of the three settings.

### The outcome is chaotic in the constant

Same twelve seeds, the depth each descent stopped at:

    seed          2.0   2.7   3.4
    20261224        1     8     1
    999983          1     4     1
    20260827        2     2     8
    55501           8     4     8
    7               2     6     4
    20260813        3     8     3
    42424           3     -     3

Individual seeds swing by seven floors and **non-monotonically**. The mechanism is
obvious in hindsight: recovery changes *when* the character dies, a death
regenerates the floor and restarts it, and every fight, drop and level after that
point is different. A balance constant is therefore not a small perturbation of a
run — it reroutes it.

So 41 / 55 / 49 floors and medians 3.0 / 4.0 / 3.5 are one distribution seen three
times, not a trend. **The previous section's "the lever is right and the dose is
not enough" is withdrawn: nothing in it was measured.** The 2.0-to-2.7 improvement
it reported is no better established than the 2.7-to-3.4 regression reported here.

CLAUDE.md has said since the twelve-seed session that "three seeds is not enough to
read a difference from". It now also says twelve is not enough to read a *balance
change* from, which is a stricter claim about a different question: three seeds was
too few to compare two classes, and twelve is too few to compare two values of one
constant on the same class.

### What is being done about it

`EXTRA_SEEDS` grew from 15 to 45, so `--seeds` reaches 48. **Appended, never
reordered**, so `--seeds 12` still means the same twelve and every table above it
stays comparable. A paired 48-seed comparison of 2.0 against 2.7 at depth cap 10 is
the experiment that can actually answer this — the Kestrel never passes depth 8, so
capping at 10 costs nothing for its row and runs in a quarter of the time.

### What survives

**The one solid result is structural, not numeric.** Across all three settings and
both sample sizes the Kestrel's ceiling is the *first* boss floor while the Warden
and the Emberwright clear it and stop at the second. That is a statement about
which wall each class hits, not about how far a tuning knob moved anything, and it
does not depend on the noise above.

**And the defect repair stands on its own.** 2.7 restores the intended
1 : 0.80 : 0.64 absolute-recovery ratio that the percentage-of-`max_life`
formulation had distorted to 1 : 0.59 : 0.43. That is a correctness argument about
what the authored numbers were trying to say, and it is true whether or not the
change moves the median depth. It is kept for that reason and not because the
depth column endorsed it.

### What was NOT done, and why

**3.4 is reverted.** It had no derivation of its own once the equal-absolute anchor
stopped being an improvement, and it is the value the evidence is most clearly
against.

**Every earlier per-seed observation in this file is now suspect in the same way.**
Sections above quote depth changes of one or two floors after a bug fix as though
they were signal. The bug fixes were real; the floor counts attached to them were
read off twelve seeds or fewer.

### Forty-eight seeds also refute "the Emberwright was already equal"

The control arm alone — `life_regen_percent` back at 2.0, 48 seeds, depth cap 10 —
settles a second question that twelve seeds got wrong, and it is the question the
whole first balance change was scoped on:

    class         median stop (12 seeds)   median stop (48 seeds)   on boss   floors
    Warden                           8.0                      8.0       79%      334
    Kestrel                          3.0                      2.0       38%      145
    Emberwright                      8.0                      4.5       71%      263

At twelve seeds the Warden and the Emberwright both read 8.0, and that is what I
used to decide the Emberwright needed no change and to cancel the 1.6-to-2.4 buff
I had planned for it. **At 48 seeds the Emberwright's median is 4.5.** There is a
clean three-way spread — 8.0, 4.5, 2.0 — and the Emberwright is closer to the
Kestrel than to the Warden.

So the earlier section's "the Warden and the Emberwright were already equal" is
withdrawn along with everything else that rested on twelve seeds. The *reasoning*
in that section stands and was worth having: reading the target off `deepest`
would have been worse still, because at this depth cap `deepest` is 10 / 8 / 10 and
says nothing at all. Median was the right statistic; there was simply not enough of
it.

Note what the two corrections have in common. Twelve seeds did not merely add noise
around the right answer — it produced a *qualitatively* wrong picture twice, once
saying a tuning step worked when it is unmeasurable, and once saying two classes
were level when they are four floors apart. A sample that small does not give a
blurry version of the truth, it gives a confident wrong one.

### And with 48 seeds the change is real after all

Two arms, 48 paired seeds each, depth cap 10, nothing different between them but
the Kestrel's `life_regen_percent`:

    kestrel                      2.0     2.7
    floors played                145     180      +24%
    deaths per floor           1.248   0.967      -22%
    median stop                  2.0     4.0
    mean stop                   3.02    3.75      +0.73 floors
    on a boss floor              38%     46%
    seeds stopping at depth <=2   26      21

The Warden's row (334 floors, 163 deaths, 382.7 minutes) and the Emberwright's
(263, 179, 239.6) are identical to the digit in both arms, which is the check that
the arms differ in one constant and the probe is still deterministic.

Tested properly, because this session has been wrong often enough to earn it. Of
48 pairs, 10 improved, 3 regressed and 35 were unchanged:

    test                                                      p       verdict
    sign test (discards magnitude and the 35 ties)         0.092   not significant
    Wilcoxon signed-rank                                   0.023   significant
    sign-flip permutation on the mean paired difference    0.023   significant

The two magnitude-aware tests agree and the sign test does not, and the reason is
visible in the differences themselves: `[-4, -2, -1, +2, +2, +3, +3, +3, +4, +4,
+5, +7, +9]`. The gains are much larger than the losses, which a sign test throws
away by construction. **Reported as p = 0.023 with the caveat that the most
conservative test available is inconclusive at 0.09** — not as "significant",
full stop.

So the defect repair and the balance outcome agree, which is the good case. It
took 48 seeds and a paired test to see an effect that twelve seeds had reported at
roughly twice its true size, in the same direction, for the wrong reasons.

### Where that leaves the target

    class         median stop   on boss   (48 seeds, depth cap 10)
    Warden                8.0       79%
    Emberwright           4.5       71%
    Kestrel               4.0       46%

**The Kestrel is now level with the Emberwright**, and both sit at about half the
Warden. "Equal depth" is not met, but the shape of what is left has changed: it is
no longer one class lagging two, it is **two classes failing to clear the depth-4
boss while the Warden clears it and stops at the second**.

Which makes the next step the one twelve seeds talked me out of: the Emberwright's
own intended-ratio repair, `1.6` to `2.4` (`130 x 2.5% x 0.64 / 88 = 2.36`). That
was the right call on the arithmetic all along and was cancelled on a median that
turned out to be a small-sample artefact.

## The Emberwright's repair, and the tension the target exposes

Same arithmetic as the Kestrel's, applied to the class twelve seeds had wrongly
cleared: `life_regen_percent` 1.6 to 2.4, because `130 x 2.5% x 0.64 / 88 = 2.36`.

48 paired seeds, depth cap 10, nothing else changed:

    emberwright                  1.6     2.4
    floors played                263     294      +12%
    deaths per floor           0.681   0.588      -14%
    median stop                  4.5     8.0
    mean stop                          +0.65 floors
    better / worse / unchanged          8 / 3 / 37
    permutation p                                0.033
    Wilcoxon p                                   0.018

Warden and Kestrel rows identical to the digit across the arms.

**The depth cap is not compressing any of this.** Only 4, 1 and 3 seeds of 48 reach
depth 10 for the three classes, so every median sits well inside the cap and `cap
10` is a free four-times speedup rather than a ceiling being measured.

### Where the target now stands

    class         median stop   on boss   seeds stopping at <=4   (48 seeds)
    Warden                8.0       79%                      11
    Emberwright           8.0       71%                      18
    Kestrel               4.0       46%                      38

Two of three classes are now level at a median of 8, each stopped by a boss having
cleared everything before it. Both validated changes were repairs of one
formulation defect rather than tuning toward the target, and both moved the target
anyway, which is the outcome worth having.

### The Kestrel's remainder is a design tension, not a missing dose

It is still at half the median, and it is still *differently* stopped: 46% of its
descents end on a boss against 79% and 71%, so more than half of its failures are
ordinary floors that the other two clear.

And the arithmetic says equalising it means breaking the intent. The repair set
absolute recovery to the authored 1 : 0.80 : 0.64, so the Kestrel now recovers at
0.80 of the Warden's rate *by design* — while `--burst` measured it taking **1.16x**
the damage. Net of intake it is still behind, and it will stay behind for as long
as the authored ratio holds. **"Equal depth" and "the Warden has the most staying
power" cannot both be true here**, and no amount of measurement resolves that; it
is a design choice about which the spec says nothing.

### What was NOT done, and why

**Whether more recovery would close it is genuinely open, and the earlier "no" does
not count.** 2.7 to 3.4 was tried and looked slightly worse, but that was a
twelve-seed reading and has been withdrawn along with everything else measured that
way. It needs a 48-seed arm before "recovery is exhausted" can be claimed.

**The depth-4 boss has still never been measured directly.** Two classes stop there
at a median and the third fails before it. `BossRules.FLOORS_PER_BOSS` is 4 and
CLAUDE.md already calls the first boss the largest difficulty step in the first
eight floors — but whether the first boss arrives too early is the "lower difficulty
overall" question, which is a different target from the one chosen, and drifting
into it without saying so is how a balance pass stops being attributable.

## Recovery is exhausted at 2.7, measured this time

The section above left "whether more recovery would close the Kestrel" open and
said explicitly that the earlier twelve-seed "no" did not count. Settled at 48
paired seeds:

    kestrel step        mean change   permutation p   Wilcoxon p   better/worse
    2.0 -> 2.7           +0.73 fl          0.023         0.023        10 / 3
    2.7 -> 3.4           +0.27 fl          0.480         0.421        10 / 7
    2.0 -> 3.4           +1.00 fl          0.0009        0.0021       13 / 1

**The second step is indistinguishable from zero.** The 2.0-to-3.4 result is
significant only because it contains the first step. So recovery does what the
intended-ratio repair says it should and then stops, and `2.7` — the value with a
derivation rather than a target behind it — is also where the returns end. That
coincidence is worth noting: the defensible value and the effective value are the
same number, which is not something the tuning could have been talked into.

3.4 is reverted. Final: Warden 2.5, Kestrel 2.7, Emberwright 2.4, which is
absolute recovery of 3.25 / 2.59 / 2.11 life a second at base, the authored
1 : 0.80 : 0.64.

One detail that reads oddly and should not be mistaken for a win: at 3.4 the
Kestrel plays *more* floors (193 against 180) at a *shallower* median (3.5 against
4.0), and its on-boss share drops from 46% to 35%. More floors at a lower median
means it survives ordinary floors long enough to keep replaying the shallow ones
rather than getting deeper. `floors` is a volume statistic and does not measure
progress.

### So the Kestrel's gap is not a dosage problem

    class         median stop   on boss   stops at <=4   (48 seeds, cap 10)
    Warden                8.0       79%             11
    Emberwright           8.0       71%             18
    Kestrel               4.0       46%             38

Recovery is repaired to intent and exhausted beyond it. What `--burst` measured
still stands: the Kestrel takes **1.16x** the Warden's damage into **0.74x** the
life. Closing that needs the pool or the mitigation, and both carry more of the
class's identity than recovery did:

  - **`base_life` 96.** Fixes the measured deficit directly and erases "fast and
    fragile", which is the one thing the tagline promises.
  - **Mitigation.** Its dodge is already the only thing holding it together (26%
    by depth 8) and armour is measurably inert at these hit sizes, so this means
    either making armour work — which helps the Warden's 22 more than the
    Kestrel's 10, moving away from the target — or raising
    `Attributes.AGILITY_DODGE_PERCENT`, which raises variance rather than lowering
    it.
  - **Accept the spread.** Two classes at a median of 8, one at 4, all three
    reaching the game's first boss.

None of those is a measurement question. **The balance pass is at a decision that
belongs to the design, and it stops here rather than guessing at it.**

### What the pass delivered

Two changes, both repairs of one formulation defect rather than tuning to a
target, both validated at 48 paired seeds:

    class         life_regen_percent   median stop   p
    Warden              2.5 (unchanged)    8.0       --
    Emberwright            1.6 -> 2.4      4.5 -> 8.0   0.018
    Kestrel                2.0 -> 2.7      2.0 -> 4.0   0.023

And a method the project did not have before: `--seeds` to 48, a `median` and an
`on boss` column because `deepest` is a maximum and lies, and the rule that a
balance change is read from a paired test over per-seed stop depths and never off
a twelve-seed table.

## The floor timeout never binds, and `abandoned` is not what it says

The WIP `--floor-timeout` question: boss floors run 107-118s against the 120s
cap, so are some "deaths" really floors cut off on the clock? **No.** 48 seeds,
cap 10, at 120s and at 300s: the two outputs are identical to the byte apart
from the footer line, and all 144 per-seed stop depths pair 0/0/48. Not one
floor reaches the cap.

The single row that ever printed `timeout` was mislabelled: `_choose_target`
returns null only once nothing is alive, but the shrine and loot detours step
the world between the top-of-loop checks and that call, so a last kill landing
mid-detour broke out with the initial "timeout" label, scored the floor as not
cleared and skipped the loot pass. It now `continue`s and lets the checks name
the outcome. Effect at 48 seeds: Emberwright abandoned 47 -> 46, no stop depth
moved.

**`abandoned` counts rows whose last attempt was not cleared, and every
descent ends on one** -- the floor it gave up on after three deaths. At 48
seeds it reads 46 / 47 / 46, i.e. roughly one per seed that did not reach the
cap. It is not a count of stalls, and CLAUDE.md's "nine floors still abandoned
are plain 120-second timeouts" no longer describes anything.

Actual stalls: `--why` reports **7 stalemates in ~800 floors**, and **none of
them moves a stop depth**. The first reading was that the detector measures
progress as crow-flies distance while the route winds, so it was tried with
route length (`remaining_path()` polyline plus the gap to the target).
**Falsified:** 8 stalemates instead of 7, stops 0/0/48, and the route-length
dumps showed what was really happening -- in several, "closest ever" is 0.7 to
1.4 tiles, so the bot *reached* its target and twenty seconds later stands
14-32 tiles off at full life, with the target idle at home. Something walks the
bot away from a target it was in contact with (a leash reset, a loot walk, or a
respawn that keeps `_closest_approach` -- the two depth-3 dumps of one descent
both have the player at (28, 28)). Reverted, since it fixed nothing and
perturbed the reference tables. Not chased further: no outcome depends on it.

## The Kestrel gets its dodge, and Phase 7 closes

The balance pass had stopped at a decision: the Kestrel takes 1.16x the Warden's
damage into 0.74x the life, recovery was used up, and the remaining options were
life pool, mitigation, or accepting the spread. Taken 2026-11-01.

### First, ruling out the bot's build

`_spend_points` puts every point into the shallowest skill and breaks ties by
table order. That is not equally dumb for every class: the first five points go
to the Warden's Ironskin (armour), the Kestrel's Fleet (move speed) and the
Emberwright's Emberbolt (its damage skill). So the class measured as the fastest
killer is the only one whose build starts with offence. `--spread` breaks ties by
lowest rank instead, spreading points across branches. At 48 paired seeds, cap 10:

    class         mean change   b/w/=      perm p   wilcoxon p
    warden           -0.06 fl   7/ 8/33    0.864      0.819
    kestrel          +0.21 fl  10/ 6/32    0.465      0.415
    emberwright      -0.56 fl   8/11/29    0.151      0.077

Nothing. The build is not the gap. The flag stays, off by default, like `--kite`.
The baseline arm reproduced the reference table exactly (334 / 180 / 294 floors).

### Dodge, and why the old objection does not hold

The notes above rejected `AGILITY_DODGE_PERCENT` because it "raises variance
rather than lowering it". But `--burst` had already shown that deaths are
attrition, not bursts: no floor in 207 had a two-second window that could kill
from full. Over the hundreds of hits that make up an attrition death, a dodge
chance is a plain cut in damage taken. It is also the mitigation the tagline
promises ("…and dodges what it cannot"), and it leaves the life pool fragile. The
other two classes keep Agility at 4-5 and the bot never raises it, so the change
lands almost entirely on the Kestrel without a class-specific field.

    AGILITY_DODGE_PERCENT 0.5 -> 0.8, 48 paired seeds, cap 10, --burst
    class         mean change   b/w/=      perm p   wilcoxon p   sign p
    warden           +0.17 fl  13/10/25    0.659      0.576       0.678
    kestrel          +0.92 fl  18/ 8/22    0.0505     0.0249      0.0755
    emberwright      +0.27 fl   8/ 3/37    0.346      0.322       0.227

The Kestrel moves by about as much, and with about the same strength of evidence,
as the 2.0 → 2.7 regen repair did. Its descents stopping at depth 4 or shallower
went from 38 to 29 of 48, and floors played from 180 to 224. Its median is still
4.0.

### Why 0.8 and not more

The Kestrel gets 5 attribute points a level and the bot puts all of them into
Agility. At 0.8 it reaches about 45% dodge by level 10 and `DODGE_CAP` (60%)
around level 14, which is about the deepest any run gets. At 1.0 it would cap
near level 11, and dodge would then stop scaling for the rest of the game: the
"unkillable plateau" the cap's own comment warns about, only arriving earlier. So
0.8 is the most this lever can carry without making the cap the class's whole
late game. It is not tuned to a depth target.

### What was accepted

Medians are 8.0 / 8.0 / 4.0 (Warden / Emberwright / Kestrel). The rest of the gap
is accepted as the price of "fast and fragile". This **amends the balance target
from "equal depth, unequal deaths" to "comparable depth, unequal deaths"**. If a
real player's experience says otherwise, the next lever is `base_life`, and that
is a decision about what the class is, not about the numbers.

### Phase 7's other loose ends

- **The town's 1% low "regression" (3.70 → 8.49 ms) was sample noise.** At
  ~1,400 fps the 600-frame run lasts half a second, so its 1% low averages 5
  frames. Three repeat runs read 3.53 / 4.25 / 5.96 ms, with the slow frames at
  random positions (62, 133, 158, 591) rather than where anything gets built. The
  tile layer's real build is frame 0, at 130-144 ms, and the warmup already drops
  it. Over 8,000 frames (5 s) the 1% low is **3.87 ms**, against 3.70 before.
  Still unexplained: one 27.7 ms frame in those 8,000.
- **`driver.ps1 smoke` is verified.** It used to open the main menu and click a
  class card. It now skips the menu and clicks near the player; the HUD tile went
  (13,15) → (13,18).

The suite passes, 443 of 443. **Phase 7 is closed.**

## Resolved: unrequested clicks reach the game during driver runs

Found while photographing the stairs above. **Resolved 2026-11-01** -- see
"Resolution" at the end of this section. The original write-up follows.

In every launch of a staged depth-6 save the player left the stairs by tick ~400
and walked somewhere different each time. **The simulation is clean**: the same
save stepped headlessly for 400 ticks with no input never leaves (7,3). Temporary
prints in `main.gd` (since removed) showed what the view receives: *genuine
`InputEventMouseButton` press/release pairs*, about 7 ticks apart, arriving while
the driver was asleep inside `Start-Sleep` and sending nothing. Not a stuck
`_routing` latch -- every press had its release -- and no focus-in or focus-out
was logged around them. One run logged four presses, 0.5s apart; another logged
two, at device 32, client (297,542) / screen (3881,1226) and client (338,449) /
screen (3922,1133). So they are not at one fixed screen point.

Ruled out: `godot_ai_bridge/runtime_bridge.gd` can inject clicks, but it is not
an autoload and answers only with an editor debugger attached. Nothing in
`scripts/` calls `parse_input_event` or `warp_mouse`. The system cursor sampled
for 3s with no game running was still.

Not yet ruled out: a person using the machine while the driver pins the game
**topmost** over their work (the window lands at a different screen origin per
run -- x 1280 in one, 3584 in another), or another program clicking. Next step:
log `GetCursorPos` and the foreground window from the driver itself, in a tight
loop alongside the sleep, and see whether the cursor moves to the click point
before each press. Until then, treat any screenshot of a *moving* scene from the
driver as possibly contaminated; static panels are unaffected.

### Resolution (2026-11-01): they are a person's real clicks

The next step above was to poll `GetCursorPos`. A low-level mouse hook
(`WH_MOUSE_LL`) answers more, because its flags say whether each event was
**injected** by a program or came off **hardware**. It is now `driver.ps1 watch`.
With a temporary `_input` print in `main.gd` stamped with
`Time.get_unix_time_from_system()`, the hook and the game share a clock:

- **Every hardware press over the game window reached the game ~30 ms later,
  one for one**, as `device=32` -- the device the original write-up recorded.
  Eight in one 7 s run, ten in another, six in a third.
- They are human: press-to-release 60-140 ms (the "about 7 ticks" above), the
  cursor moving in small steps between them, and in a run where the game was not
  under them, the same hand was clicking Windows Terminal instead.
- Nothing else was injecting: the only `INJECTED` events in any run were the
  driver's own `click`.
- Chrome Remote Desktop's host (`remoting_host`) is running on this machine, so
  the clicks are very likely the user working, or watching, remotely while the
  driver pins the game **topmost** over the terminal. The client area lands at
  screen (1280,684)-(2560,1404), which sits right over where the terminal clicks
  were.

One oddity I have not run down: twice, a hardware press landed on the *exact
pixel* of a driver press shortly after it (31 ms once, 265 ms once). That is
either a person clicking without moving the mouse, so the press lands wherever
the driver left the cursor, or Remote Desktop re-emitting the driver's input. The
game receives it as a second click either way.

**What changed.** Nothing in the game: the simulation was already clean and the
input is genuine. The driver cannot stop someone at the machine from clicking,
so it now reports when they did. `launch` starts `watch` in a hidden background
process, and `stop` prints `guard: clean` or `guard: WARNING N real mouse
press(es) reached the game`, listing each one. A press on a driver press's pixel
is marked, not excused. The earlier advice to "treat any screenshot of a moving
scene as possibly contaminated" is replaced by **reading the guard line**.


## Phase 8: sound, all of it generated

Phase 7 was reviewed on 2026-11-03. The Kestrel's dodge change and the
"comparable depth" target were accepted as they stand, and sound was chosen
over art, a standalone build or content. The spec stops at Phase 7, so this
phase is the user's choice rather than the spec's.

**Every sound is synthesized at startup; there are no audio files.** Section 1
forbids downloaded assets and asks for programmatic placeholder art, and the
same reasoning covers audio. `resources/audio/sound_bank.tres` holds 35
`SoundPatch`es, each a few `SoundVoice` oscillators (sine, square, saw,
triangle or noise, with an exponential pitch sweep, a percussive envelope, a
one-pole lowpass and optional vibrato). `Synth` renders them to 16-bit
`AudioStreamWAV`s at 22.05 kHz. Content data in `.tres`, per section 3, so a
sound is retuned without touching code.

**The layering follows section 3.** `Synth`, `SoundBank` and `SoundDirector`
under `scripts/audio/` are Node-free and tested headlessly. The simulation does
not know sound exists: `SoundDirector.observe(world)` reads the state the view
already reads (`events`, `picked_up`, `levels_gained`, `shrine_taken`) and diffs
the rest from one tick to the next: a monster gone from `living_monsters()` is a
death, a new `GroundItem` is a drop, `IDLE` to anything else is a monster
noticing the player, and `is_telegraphing()` going up and down is a boss's
wind-up and release. `AudioView` is the only node that makes noise. It owns the
buses (`Sfx`, `Ui`, `Ambience`, created at runtime), a pool of 16 positioned
and 6 flat players, and the looping ambience bed for the floor kind.

**Throttling is the director's job and is tested.** Each sound plays at most
once a tick and no closer together than its patch's `min_interval_ticks`, and at
most six sounds start on any tick. A cleave into a pack would otherwise start a
hit, a rider per element and a death per victim at once. Deaths are counted by
disappearance, for the reason CLAUDE.md gives for the probe: one death flags
several events.

**Bug found on the way: skill hits never drew damage numbers.** A skill is cast
from `_unhandled_input`, between ticks. `World.use_skill` appends its hits to
`World.events`, and the next `step()` clears that list before
`_physics_process` hands it to `EntityView`. So no skill landing had ever shown a
number, and it would have been silent too. `main.gd::_cast_at` now passes the
cast's own events (the slice after the pre-cast size, so earlier ones are not
drawn twice) to both views at once. `tests/test_audio.gd` pins the reason.
`World` was left alone: changing when `events` is cleared would change what
every existing test and the balance probe count.

**Rendering cost, measured.** The first synth took 3.8 s to render the bank, in
a headless debug run, and most of that was the ambience loops. Hoisting
everything per-sample out of the loop brought it to 0.6 s for the one-shots and
0.9 s for the loops once those were cut from 6 s to 4 s. That is still too long
to freeze the window for, so `AudioView` renders on `WorkerThreadPool`,
one-shots first, and merges each batch when it is done. On the real audio
driver both batches were in about 2.4 s after process start, the town bed
started, and the game ran at 60 fps.

**Verified, and not verified.** Verified: 23 headless tests (every cue the
director can raise is defined, nothing clips, no one-shot starts or ends on a
step, loops are seamless at the seam, rendering is deterministic, the
mapping, the throttle and the volume row), the full suite at 466 passing, a
clean headless run, and a windowed run with streams loaded and the bed playing.
**Not verified: what any of it sounds like.** Nobody has listened to it. The
patches are first guesses at their own job, and `sound_bank.tres` is where to
fix one that is wrong.

Deferred:

- **Volume does not persist.** The options panel's new Sound row steps the
  Master bus through 100 / 75 / 50 / 25 / off. Fullscreen and V-Sync do not
  persist either, so a settings file should cover all three together rather
  than sound alone.
- **No sound in the main menu, the vendor or the stash.** Opening and closing a
  panel clicks; buying, selling and moving items do not.
- **No footsteps, no music, no per-monster voices.** Every monster shares one
  growl and one death. Footsteps from `Gait` would be the next cheapest thing
  with presence.
- `main.gd` is now 485 lines, past the spec's rough 400. It was 455 before
  this phase. The input routing is the natural piece to split out.

### First listen, and what it changed

The user listened on 2026-11-03. Three complaints, three fixes:

- **"No ambient music, just static and noise."** The beds were filtered noise
  over 41-82 Hz hums, and a laptop speaker reproduces almost nothing under
  ~150 Hz, so what was left was the hiss. They are now slow chord pads
  (triangle through a 1200 Hz lowpass, 1.2 s attack, 4 s a chord with 1 s of
  overlap, a slight vibrato) with sparse sine bells. The town keeps a little
  wind. The user called it "ok".
- **"The hits sound like a snare drum."** That was literally true: static
  lowpassed noise is how a snare is synthesized. `SoundVoice.lowpass_end_hz`
  now sweeps the cutoff by a constant ratio per sample, and every hit's
  filter falls from bright to dull. A falling filter is the difference
  between a thwack and a tss. `tests/test_audio.gd` checks for the sweep
  against a held-filter control, because the brightness metric saturates
  and an absolute threshold failed on a sweep that was really there.
- **"Swords clanking, or fists into a cured ham."** An armed physical hit is
  now a clank: a low thump, a swept noise body, a short bright "shing" and
  five inharmonic metal partials (1183 to 4870 Hz). A physical hit with an
  empty main hand is `hit_punch`: a low sine thud, dull noise and a gritty saw
  slap. `SoundDirector` reads `main_hand_weapon()` each tick. An unarmed
  elemental hit stays elemental. Being hit (`hurt`) is a punch plus a grunt.
  **The clank and the punch have not been listened to yet.**

**Bug found on the way: two ObjectDB instances leaked at exit, sometimes.**
An `AudioStreamWAV` and its playback, still referenced by a pooled player when
the tree went away, made the game exit 1 intermittently. `AudioView._exit_tree`
now waits for any render task in flight, then stops every player and nulls its
stream. Reproduced with a probe that quit at frame N; four runs were clean
after the fix.

Rendering the bank now takes about 3.5-4 s on the worker, almost all of it the
three music loops, so the bed starts a few seconds after launch. One-shots are
still ready first.

### Clearing the deferred list (2026-11-04)

Four of the five deferred items above are done; `main.gd`'s length is not.

- **Settings persist.** `Settings` (`scripts/view/settings.gd`) keeps
  fullscreen, V-Sync and volume in `user://settings.cfg`, separate from the save
  so deleting a character does not reset the volume. Written the moment a row
  changes, applied once per process by whichever of the menu or the game runs
  first, before `--novsync` so a profiling run still gets vsync off. A bad value
  keeps its default and spares the other keys. `OptionsPanel.settings_path`
  lets tests write elsewhere; empty means do not persist.
- **The interface sounds.** Panels emit `sound_requested(cue)` and main.gd plays
  it: `coins` for a purchase or a sale, `item_place` for a stash move or a bag
  rearrangement, `equip` for wearing, removing or socketing, `refuse` for any
  refusal. `InventoryPanel.cue_for` is the drag-result mapping, static so it is
  tested without a panel. A cancelled drag is silent.
- **Footsteps,** the player's only. `SoundDirector` accumulates distance walked
  and plays one per half of `Gait.STRIDE_TILES`, so a step heard lands with a
  step drawn; a move over a tile in one tick is a teleport and resets it. It is
  listed last each tick, so under the six-cue cap a footstep is what goes.
- **The main menu has sound:** the town bed and a click per card and button.
  Its `AudioView` is authored into `main_menu.tscn`, not built in `_ready`, so
  `MainMenu.new()` in a test renders nothing.

**The rendered bank is now per process, not per scene.** The streams and the
batches still rendering are static, so the menu starts the render and the game
inherits it: no more ~2 s of silent game after Begin. Three things fell out of
getting there:

- **A render thread still running at engine shutdown crashes it** (exit
  0xC0000005 on `--quit-after 400`, both entry points). So `_exit_tree` still
  joins the render, scene change or not -- a node cannot tell the two apart.
  The menu frees its `AudioView` in its own `_ready` when skipping to the game,
  and the render start is deferred so that free happens before it.
- **`WorkerThreadPool` was replaced by a `Thread` per batch.** With the pool, a
  windowed menu run intermittently (3 in 9) logged "Invalid Task ID" every frame
  from ~2.5 s: the id was gone from the pool's table while still pending, and
  nothing here had waited on it. Not root-caused. A static-function callable and
  a `Batch`-method callable both showed it; an owned `Thread` did not, in 15
  windowed runs since.
- **`current_scene` is still set in `_exit_tree` during a scene change,** so it
  cannot be used to tell a quit from one. Measured, with a print.

**The exit leak is older than this phase's fix claimed.** "2 ObjectDB instances
leaked" (an `AudioStreamWAV` and its `AudioStreamPlaybackWAV`, the bed) happens
in **3 of 16** windowed game runs at commit 389f1d8, before any of this, despite
`_exit_tree` stopping and nulling every player. Now: game 2 of 8, menu 2-4 of 8.
Two fixes were tried and measured and neither moved it: emptying the static
cache on every exit but a hand-over, and a 50 ms pause after stopping for the
audio thread to free the playback. Both were removed. It is exit-only, and the
game's own state is saved before it.


## Painted character art, the cheap route (2026-11-05)

Plan and prompts are in `ART_PIPELINE.md`; the ARPG_SPEC.md §1 art rule was
amended to allow the owner's own generated art.

- **Generation.** Flux.1 Schnell (fp8, 4 steps, CFG 1, 1024²) on two machines
  over Tailscale. `alea-nvidia` (RTX 3050, 4 GB) is reached by SSH, and its
  ComfyUI listens only on 127.0.0.1:8000. This ThinkPad's ComfyUI is on
  127.0.0.1:8189 (ROCm). Once the model was loaded the NVIDIA laptop took
  ~34 s an image; the first took 4.5 min and the ThinkPad ~4 min an image.
  The owner picked **seed 1001**.
- **What failed.** Repainting one hand by masked img2img with Schnell: 0 of 4
  usable, at denoise 0.75 and 0.9. Schnell is not an inpainting model.
- **Other angles need a reference image, not just the seed.** A fixed seed
  reproduces an image only for an identical prompt; "facing north-east" redraws a
  different person. The north-east view is being made by Flux.2 Dev with the 1001
  image as a `ReferenceLatent`.
- **Cutout.** The background was a flat (195,195,195) and the drawn shadow a
  cool grey (~72,77,82). A flood fill from the edges through "flat grey or cool
  grey" removes both and stops at the robes (~25) and the skin. The first rule
  ("any neutral grey") also ate the white hair. Detached specks were dropped,
  keeping the largest component.
- **In game.** `HeroSprite` (node-free) maps class to art, keeps the facing
  between frames, mirrors for westward travel and takes 35% of `Gait`'s squash.
  `EntityView` draws it about the feet (17,60 in the 41x64 texture) and keeps
  the capsule for classes without art. Wall occlusion is per tile and is
  unaffected by the taller figure.
- `_comfyui_generated_assets/` and `_text_prompts_to_images_library/` carry a
  `.gdignore`, so Godot neither imports nor exports the 1024 px sources.

### Every figure painted (2026-11-05, later)

- 44 more renders (Warden, Kestrel, seven monsters, two bosses, 4 seeds each) on
  the NVIDIA laptop, ~33 s an image once warm. Picks are provisional except the
  Emberwright's; see ART_PIPELINE.md, "Current art".
- `HeroSprite` became `ActorSprite`, driven by `resources/sprites/sprite_table.tres`
  (a `SpriteTable`), for heroes and monsters alike. A .tres and not JSON because
  Godot exports non-resource files only through an export filter, and a missing
  table fails silently: every figure would draw as a capsule in the shipped game.
- Monsters keep their capsule-era signals: the edge colour that said rare / boss
  / awake is now a flattened ring on the floor, and the shadow widens to the
  painted figure.
- `tools/make_sprite.py` does cutout, scale, feet and table entry. The cutout went
  through four rules, each measured on the preview:
  1. "neutral grey" -- ate white hair;
  2. "cool grey" -- left every warm-ground shadow (most backgrounds are warm);
  3. "the background darkened evenly" -- also took the Barbed Slinger's grey hide;
  4. that, plus "smooth" measured as distance from a blurred copy (a min/max
     range stopped the fill at every soft shadow edge). Plus enclosed pockets of
     background or shadow over 40 px, which the border fill cannot reach.
- The automatic feet anchor is the middle of the lowest fifth's extent. On the
  Emberwright it gives 14 against the 17 checked on screen, so that entry passes
  `--feet 17,60`.
- To see monsters on screen: `stage_floor.gd` now takes a world seed. The save
  keeps no player position and the generator keeps the entrance clear (no seed
  in 400 had a monster within 7 tiles), but seeds 69 / 18 / 24 put three types
  within 11 tiles at depths 5 / 9 / 4.

### `main.gd` split (2026-11-11)

`main.gd` was 493 lines against the spec's rough 400. The two pieces with no
engine or game-rule business in them moved out, both Node-free and now tested
(`tests/test_hud_text.gd`, 11 tests):

- `FrameProfiler` (`scripts/view/frame_profiler.gd`): the `--profile` frame
  times, warmup cut, 1% low and the exit report. `main.gd` passes it the engine
  facts it cannot ask for itself.
- `HudText` (`scripts/view/hud_text.gd`): the top-left text block and the [F]
  prompt.

`main.gd` is 386 lines. The input routing, which this file's earlier note
named as the natural piece, was left alone: it is where every input bug in
NOTES.md lived, and moving it buys length, not testability. Checked with a
real `--profile --novsync` run: the report prints as before.

### The outdoor world: forest and desert bands (2026-11-14)

The owner chose how forests and deserts join the game: **bands of depth in the
one descent**, each ending on its boss floor, and **open ground edged by
nature** rather than dungeon walls. `Dungeon.BANDS` is forest, dungeon, desert,
dungeon, repeating every `BossRules.FLOORS_PER_BOSS` floors: forest 1-4, rooms
and caverns alternating 5-8, desert 9-12, dungeon 13-16, forest 17-20.

`OutdoorGen` (60x60) lays a ragged treeline (`SOLID_BORDER` + `RAGGED_BORDER`),
drops grove clusters (14-20 in a forest, 8-12 smaller outcrops in a desert),
smooths once, connects with `CavernGen._connect`, places the stairs as a cavern
does, and lays a trail through two random waypoints into `Level.trail`. **The
first version scattered obstacles cell by cell and the smoothing erased them**:
an empty field, measured less open than a cavern by floor share. Clusters fixed
it. Floor share is the wrong measure of open: it mostly measures the border.
`tests/test_generation.gd::_open_ground_share` counts floor cells with only
floor within two tiles instead.

Drawing: `Level.ground` / `trail_ground` pick the painted sheets
(`Level.ground_for`), `TileAtlas` has a third source for the trail and
`FOREST_*` / `DESERT_*` obstacle blocks (dark grove, sandstone outcrop) that
stand in until tree and rock sprites exist; `OccluderView` uses the same
blocks. `GloomView.DAYLIGHT_DARKNESS` (0.22 against 0.52) makes outdoors day.
Outdoor floors have no music yet and borrow the town theme
(`AudioView.bed_for`).

**Balance:** the bands change what every seed's first four floors are, so the
48-seed tables in CLAUDE.md predate them. A 3-seed smoke run to depth 8 (stands
and trades bot) has no stalls: Warden / Kestrel / Emberwright median 8.0 / 8.0 /
8.0, deaths 4 / 6 / 12, abandoned 1 / 2 / 3. Three seeds cannot compare classes;
re-run the 48-seed probe before any balance change.

Known gaps: set-piece floors (vault, shrine, boss arena) keep their flat
dungeon colours outdoors; the obstacles are blocks, not trees and rocks.


## Set-piece floors outdoors (2026-11-15)

The vault, shrine and boss arena used to stamp flat dungeon diamonds (gold,
blue, red) over the painted grass and sand, and looked pasted in. On a floor
with a painted ground they now keep the ground (and the trail, where it runs
through) and wash it with the set-piece's colour: `TileAtlas.SET_PIECE_WASH`,
baked as alternative tiles of every ground cell, so a wash costs nothing per
frame. The room's outer ring gets half the wash so it fades into the clearing.
Dungeon floors have no painted ground and keep the flat tints. The owner chose
this over painting each set-piece its own ground; that remains open.
`tools/floor_show.gd -- --depth 4 --set-piece` stands the player in the room
for a still -- off the centre, because an arena is stamped round the exit and
`World.step` descends the tick the player stands on it.

## Balance on the outdoor bands (2026-11-15)

`bench_balance.gd -- 10 --seeds 48`, stand-and-trade bot, after the first four
floors became forest. Medians 8.0 / 8.0 / 4.0 (Warden / Emberwright / Kestrel),
identical to the pre-band table; deaths per floor 0.44 / 0.55 / 0.86 against
0.48 / 0.54 / 0.78; stops at depth 4 or shallower 12 / 14 / 33 against
10 / 18 / 29. The Kestrel stopped on depth 1 in 5 seeds of 48 (Warden 0,
Emberwright 2). No stalls beyond the usual abandoned count. Unpaired against
the old run, so no shift here is established; the bands are balance-neutral to
the resolution of this sample. Log: `_comfyui_generated_assets/_bench_48_bands.log`.

**Is the forest killing the Kestrel on floor 1? No.** Paired test, same 48 seeds,
cap 4, with `Dungeon.BANDS[0]` set to ROOMS for the comparison run (then
restored). Kestrel descents ending on depth 1: forest 5, rooms 6; mean stop
3.12 against 3.15; reaching depth 4: 27 against 29; per seed the forest went
deeper on 10 and shallower on 14. Warden 0 / 0 on depth 1, Emberwright 2 / 4.
The forest is balance-neutral; the Kestrel's depth-1 losses predate the bands.
Logs: `_comfyui_generated_assets/_bench_band1_{forest,rooms}.log`.

## Shots in flight and bodies that fall (2026-11-15)

Two things the screen did not show. A ranged monster (slinger, warlock, chanter)
hurt the player with nothing between them, and a dead monster became a brown
disc. Both are presentation only.

- `ShotField` (view, node-free): when a monster whose reach is `RANGED_AT` (3
  tiles) or more starts a swing, a shot is launched from it to the player --
  a lobbed stone for physical, a straight bolt for fire, cold and poison, a
  jagged flicker for lightning -- coloured by damage type. A hero skill cast
  from that distance throws one too, in the colour of the damage it did. The
  hit has already landed in the simulation; the shot cannot miss or be dodged.
  It is detected off `SwingClock.started` changing, so it needs no new event.
- A corpse with a sprite is the figure itself: it topples about its feet over
  `FALL_SECONDS`, flattens and darkens (`EntityView._draw_corpse`). Monsters
  already dead when a floor is bound are drawn lying, not falling.

Painted projectile sprites and real death animations remain open; these are
drawn shapes and a rotated still. `floor_show.gd -- --depth 9 --fight` records
both. Stills: `_comfyui_generated_assets/_setpiece/shot_stones.png`,
`fallen_corpses.png`.

## The title screen, redrawn (2026-11-15)

The owner asked for a startup menu that is "clean and ornate" and belongs to
the game, not a square box. `Ornate` (scripts/view/ui/ornate.gd) is the shared
ornament: plates with cut corners and gilt trim, a tapering divider, a system
serif face (Palatino / Georgia / ... -- nothing added to the repository).
`MainMenu` draws with it: a dark ground with a faint lattice of the game's own
2:1 diamonds, firelight and rising embers (deterministic from the clock, no
RNG), and the chosen or hovered class standing in an alcove on the right.
The alcove figures are 340 px cuts of each class's own picked still, registered
as `portrait_<class>` by `tools/make_sprite.py`. No rect moved, so the tests
and the driver's click coordinates are unchanged. Approved by the owner on
sight. The in-game panels still use the old flat look; `Ornate` is there for
them.

## Softer floor 1 and a larger Kestrel pool: no measurable effect (2026-11-15)

The owner's call: Kestrel `base_life` 96 -> 108 (regen 2.7% -> 2.4%, so
recovery stays 2.6 life/s and only the pool changed) and
`MonsterSpawner.FIRST_FLOOR_PACKS = 3` (one pack fewer on depth 1, all classes).
48 paired seeds, cap 10, against `_bench_48_bands.log`:

| class | median | mean stop diff | perm. p | stop <= 4 | stop at 1 | deaths/floor |
|---|---|---|---|---|---|---|
| Warden | 8.0 -> 8.0 | -0.23 | 0.59 | 12 -> 13 | 0 -> 0 | 0.44 -> 0.46 |
| Kestrel | 4.0 -> 4.0 | +0.04 | 0.97 | 33 -> 34 | 5 -> 5 | 0.86 -> 0.77 |
| Emberwright | 8.0 -> 8.0 | -0.27 | 0.56 | 14 -> 16 | 2 -> 3 | (see log) |

Nothing moved. The Kestrel dies a little less per floor and gets no deeper, and
the same five seeds still end on depth 1. Kept because the owner asked for
them and they do no harm, not because they were shown to work. Log:
`_comfyui_generated_assets/_bench_48_softer.log`.

## What kills the Kestrel on floor 1 (2026-11-15)

`bench_balance.gd -- 1 --class kestrel --seed-list 606060,90210421,3,6101,68000003 --autopsy`
(the five seeds of 48 that end on depth 1; `--class`, `--seed-list` and
`--autopsy` are new). All 15 deaths are the same death: **a whole pack of Husk
Shamblers in reach at once.** 3 to 6 of them stand on the character at death
(mean 4.3), for 19-39 damage a second on paper into a pool of 128; it lasts
7-14 seconds and has killed 0-5 of them. Every point of damage is a plain
physical swing -- no riders, no status, no ranged. In 7 of the 15 a rare
(2.4x life, sometimes Brutal) is one of them, and on seed 6101 the rare's 121
life is what the bot spends the whole fight failing to chew through.

So the cause is not the pool (+12 life is two more swings against 30 a
second) and not the pack *count* (one fewer pack does not change the size of
the pack you meet). It is `MAX_PACK_SIZE = 5` plus two packs overlapping, with
a 34-life monster the Kestrel needs ~2.5 s each to kill, on a bot that stands
still against monsters that walk at 2.6 to its 5.1. A player who backs off
strings them out; the bot cannot. Candidates: cap floor 1's pack size at 3,
and roll no rares on floor 1. Log: `_comfyui_generated_assets/_autopsy_kestrel.log`.

## Floor 1, settled (2026-11-16)

From the autopsy above: on depth 1, packs are 2-3 monsters instead of 2-5
(`MonsterSpawner.FIRST_FLOOR_MAX_PACK_SIZE`) and nothing is rare. The
"one pack fewer" of 2026-11-15 was taken back out. Three arms, 48 paired seeds
each, cap 10, stand-and-trade bot, against the bands baseline:

| arm | Warden | Kestrel | Emberwright | depth-1 losses W/K/E |
|---|---|---|---|---|
| baseline (bands) | 8.0 | 4.0 | 8.0 | 0 / 5 / 2 |
| 3 packs, Kestrel 108 life | -0.23 (p 0.59) | +0.04 (p 0.97) | -0.27 (p 0.56) | 0 / 5 / 3 |
| 3 small packs, no rares | **-0.92 (p 0.014)** | +0.92 (p 0.11) | +0.06 (p 0.91) | 0 / 0 / 0 |
| **4 small packs, no rares (kept)** | -0.58 (p 0.11) | +0.65 (p 0.19) | -0.38 (p 0.44) | 0 / 0 / 0 |

Cells are mean change in stop depth against the baseline, paired permutation
p. Medians are 8 / 4 / 8 (Emberwright 7.5) in every arm. What the fix does,
and all it reliably does, is end losses on floor 1: 7 of 144 descents to none.
The cost shows up at the first boss: with fewer monsters and no rares on
floor 1 there is less loot, and the Warden reached depth 4 with lower damage
(16.9 against 18.5 per second) and stopped there 15 times rather than 9. Restoring
the fourth pack took that from significant to not (-0.92 to -0.58), and the
four-pack arm is not distinguishable from the three-pack arm for any class
(p 0.30 / 0.58 / 0.32). Kept as the floor that teaches, not as a depth lever.
Logs: `_comfyui_generated_assets/_bench_48_{softer,smallpacks,smallpacks4}.log`.

## What stops the Kestrel at the first boss (2026-11-16)

`bench_balance.gd -- 4 --class kestrel --seed-list <the 15 seeds of 48 that
stop at depth 4> --autopsy`; the autopsy now also prints the boss's life,
phase, distance and whether it was winding up, and the hero's paper damage.
45 deaths on depth 4:

- **13 never reached the boss**: the floor's packs (slingers, bilewretches,
  shamblers) killed it on the way, the boss still at full life 40+ tiles off.
- **32 died fighting the Hollow Sovereign, and lost a damage race.** 783 life
  (9x), 13-26 a swing every 0.87 s = 22.5 damage a second on paper, reach
  1.8. The Kestrel brings ~155 life, ~4/s of regen and a median 19.3 damage a
  second on paper (15-31), so the kill needs ~41 s in melee and it lasts a
  fraction of that. Median boss life left when it fell: 56%; it got the boss
  under a quarter in only 6 of 32.
- **Not once was the boss winding up a special when it died**: the telegraph
  is not the problem; the plain swing is.
- A quarter of the damage taken on the floor is poison (Bilewretch), carried
  into the fight as damage over time.

Every attack in `scripts/sim/` lands on the tick it is declared and a monster
out of reach banks its swing (see CLAUDE.md), so the only defence a class has
against the boss's swing is life, armour and dodge. "Fast and fragile, kills
before it is hit" has no mechanic behind it at a fight that cannot be won
before being hit. Options are design, not tuning: a wind-up on slow heavy
swings (the boss's 0.87 s) so stepping back avoids them, a healing potion
(the game has none; regen is the only recovery), or a softer first boss for
everyone. Log: `_comfyui_generated_assets/_autopsy_kestrel_boss.log`.

## Healing draughts: the class gap closes, and the cap now binds (2026-11-16)

48 paired seeds, cap 10, against the floor-1 arm above. The bot buys a full
belt before every attempt and drinks below 50% life (`_stock_up`,
`_drink_if_hurt`) -- a player who never forgets the key, so an upper bound.

| class | median | mean change | p | deaths/floor | stops at 4 | reach the cap |
|---|---|---|---|---|---|---|
| Warden | 8.0 -> **10.0** | +2.46 | <0.0001 | 0.48 -> 0.20 | 16 -> 0 | 5 -> 25 |
| Kestrel | 4.0 -> **10.0** | +3.85 | <0.0001 | 0.68 -> 0.23 | 15 -> 2 | 6 -> 30 |
| Emberwright | 7.5 -> **10.0** | +2.67 | <0.0001 | 0.51 -> 0.17 | 11 -> 0 | 5 -> 30 |

32-37 of 48 seeds deeper per class, one shallower. The largest change of the
whole balance pass, and the first that moves the Kestrel's median. The three
classes now finish level; the Kestrel still dies a little more per floor, which
is the "comparable depth, unequal deaths" target exactly. **Every median is now
the cap**, so this table no longer says how deep anyone gets: the next
measurement needs a deeper cap (16 or 20). Whether draughts are now too
generous -- 40% a draught, 4 s cooldown, 25 gold -- is a question for that run.
Log: `_comfyui_generated_assets/_bench_48_potions.log`.

## The boss's swing has a wind-up (2026-11-18)

Option 1 of the first-boss analysis, built on the owner's go-ahead. A boss's
ordinary swing is no longer resolved on the tick it is declared: it roots and
raises its weapon for `BossRules.SWING_WINDUP_TICKS` (21, about a third of a
second) and lands only if the player is still within reach + `SWING_GRACE`
(0.2) when it falls. A miss is spent, not banked -- the reverse of every other
attack in the game (CLAUDE.md, "A monster that is off cooldown and out of reach
keeps its swing"), which is still how ordinary monsters behave. Counted down in
`_step_monster_ai` like the special, so stepping out cannot freeze it.

Shown as a red wedge on the floor toward the player, out to the swing's reach,
filling as the blow comes; heard as a rising scrape of steel (`windup`) and a
whoosh when it falls on air (`whiff`). The balance bot steps back out of reach
after `REACTION_TICKS` (9, 0.15 s) -- an upper bound on player skill, like the
special dodge. `tests/test_depth.gd` pins the land, the miss and the spending.

## Depth 20 with draughts and boss wind-ups (2026-11-18)

`bench_balance.gd -- 20 --seeds 48`, every seed completed (no "out of time"):

| class | floors | deaths/floor | median | on boss | reach the cap (20) |
|---|---|---|---|---|---|
| Warden | 770 | 0.23 | **16.5** | 44% | 10 of 48 |
| Kestrel | 665 | 0.25 | **14.0** | 40% | 9 of 48 |
| Emberwright | 671 | 0.25 | **14.0** | 40% | 4 of 48 |

With the cap raised, draughts are not a free pass: descents end spread across
depths 8-20, most of them in the desert band (9-12) and the second dungeon
band (13-16), and the cap binds for a fifth of seeds rather than over half. The
three classes are within 2.5 floors of each other, the "comparable depth"
target, and deaths per floor are nearly equal. **No draught tuning is
indicated.** This run measures draughts and wind-ups together; the wind-up's
own effect is not separated (that would want an arm without it).
Log: `_comfyui_generated_assets/_bench_48_cap20.log`.

## Castle and mountain bands (2026-11-23)

The owner's choice: castle and mountain follow the desert, and the descent is
forest 1-4, dungeon 5-8, desert 9-12, **castle 13-16, mountain 17-20**, dungeon
21-24, then round again from 25 (`Dungeon.BANDS`, six bands). A castle is the
room-and-corridor layout (`RoomCorridorGen`) as `Level.Kind.CASTLE`, lit like a
dungeon and borrowing the dungeon's music; a mountain is `OutdoorGen` laid out
like the desert (fewer, larger outcrops), daylit, outdoors. Both kinds are
appended to the enum. Until the owner picks their art they draw in flat
colour: the castle names `castle_courtyard` / `castle_wall` and the mountain
`mountain_scree` and `PropField.MOUNTAIN` (crag, boulder, pine), none baked
yet, so the view falls back. The generation sweep now covers depths 1-24.
**The cap-20 balance table predates this**: depths 13-20 changed from dungeon
and forest to castle and mountain, so re-measure.

## Balance with castles and mountains (2026-11-23)

`bench_balance.gd -- 20 --seeds 48`, every seed completed, paired against the
pre-castle cap-20 run (`_bench_48_cap20.log`). Floors 1-12 are unchanged and
every descent that stopped there stopped in exactly the same place, as it
should. Castle 13-16 and mountain 17-20 replaced dungeon 13-16 and forest 17-20:

| class | median | mean change | p | reach 20 |
|---|---|---|---|---|
| Warden | 16.5 -> **17.0** | +0.42 | 0.09 | 10 -> 15 |
| Kestrel | 14.0 -> **16.0** | +0.50 | 0.012 | 9 -> 14 |
| Emberwright | 14.0 -> **14.0** | +0.40 | 0.12 | 4 -> 7 |

The new bands are a little easier than the ones they replaced -- about half a
floor for every class, significant only for the Kestrel -- and fewer descents
end in 13-16, which moved from a cramped cavern/rooms dungeon to the castle's
rooms. Deaths per floor 0.19 / 0.22 / 0.25. Still "comparable depth": the
three classes are within three floors. Nothing to tune.
Log: `_comfyui_generated_assets/_bench_48_cap20_castle.log`.
