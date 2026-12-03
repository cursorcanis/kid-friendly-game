# kid-friendly-game
A version of the Dungeon crawler but made only for kids 7 and up.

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

# Isometric ARPG

A single-player isometric action RPG in the tradition of late-90s dungeon
crawlers: click-to-move, procedurally generated descending dungeon levels,
real-time combat, affix-based randomized loot, and a character that levels up
and allocates stats.

Built with **Godot 4.7.1** and GDScript. All content is original — no assets,
names, or text from any existing commercial game.

> **Status: all seven build phases implemented. 436 tests passing headless,
> clean boot, no outstanding warnings.** The game is playable start to finish:
> main menu, character select, a town hub with vendor and stash, a descending
> dungeon, three classes with skill trees, affix loot, bosses, and save/load.
> What remains is a judgement call rather than a feature — see
> [Where it stands](#where-it-stands).

## Progress

Every phase in [ARPG_SPEC.md §5](ARPG_SPEC.md) is implemented and committed.

| Phase | What it added | State |
|---|---|---|
| 1 — Skeleton | Fixed 60 Hz sim, seeded RNG, isometric renderer, click-to-move A*, camera, GUT | done |
| 2 — Combat | Damage pipeline, melee AI, health, death, respawn | done |
| 3 — Generation | Two dungeon generators, validation, stairs, area levels | done |
| 4 — Loot | Affixes, rarity tiers, grid inventory, equipping, tooltips, gold | done |
| 5 — Progression | Experience, levels, attributes, three classes, skill trees | done |
| 6 — Depth | Monster archetypes, status effects, bosses, set-pieces, sockets and gems | done |
| 7 — Shell | Town, vendor, stash, save/load, minimap, options, profiling, balance probe | done |

Work since then has been correctness and measurement rather than new systems:

- **A `TileMapLayer` renderer** replacing the immediate-mode one, which had been
  ~12 ms of a 16.67 ms frame. Measured on the same staged floors with vsync off,
  mean frame time went 14.18 ms → 1.56 ms at depth 25 and 12.81 ms → 2.15 ms at
  depth 45.
- **A main menu**, orbs and a hotbar, drag-and-drop in the bag, wall occlusion,
  a distance-driven walk cycle, and firelight.
- **A balance probe** (`tools/bench_balance.gd`) that plays the descent
  headlessly and reports what each floor costs, plus flags to ask it *why*:
  `--why` for a stalled floor, `--gear` for whether the character is keeping up.
- **Bugs the probe found**: dodging a boss special cancelled it permanently, so
  one dodge disarmed the boss for the rest of the fight; an actor half a tile
  over a tile boundary became untargetable, which could freeze the character
  completely with no way out; a full bag turned every drop it could not carry
  into a magnet.
- **Bugs only playing found**: the stash and the shop had never actually been
  clicked, so neither of them worked. Worth remembering when a headless suite is
  green — see the screenshot discipline in NOTES.md.

## Where it stands

The one open question is **balance**, and it is deliberately unanswered because
it is a design decision rather than a defect. The probe's twelve-seed baseline:

| class | floors | deaths | deaths/floor | deepest |
|---|---|---|---|---|
| Warden | 94 | 45 | 0.48 | 16 |
| Kestrel | 41 | 47 | 1.15 | 8 |
| Emberwright | 79 | 51 | 0.65 | 11 |

The Kestrel dies roughly twice as often per floor as the Warden. Four
explanations have been measured and ruled out — it is not that the test bot
cannot kite, not that it fights inefficiently, not that it falls behind the
monster scaling curve, and not that it is under-geared. What is left is that it
takes damage at the Warden's rate into two thirds of the Warden's life.

**No balance constant has been changed.** [NOTES.md](NOTES.md) lays out the
evidence and the two levers; picking one is the author's call.

## Documents

| File | What it is |
|---|---|
| [ARPG_SPEC.md](ARPG_SPEC.md) | The specification. Tech stack, architecture rules, core systems, and the 7 build phases. |
| [CLAUDE.md](CLAUDE.md) | Working context: verified commands, engine pin, gotchas already hit. |
| [NOTES.md](NOTES.md) | The running record: what was tried, what was measured, and what turned out to be wrong. |
| [.claude/hooks/README.md](.claude/hooks/README.md) | What the automated guards and verification hooks do. |

## Quick start

Requires Godot 4.7.1 on PATH.

```bash
godot --path .                # run
godot --editor --path .       # open the editor

# tests (headless, exits non-zero on failure)
godot --headless --path . -s addons/gut/gut_cmdln.gd -gdir=res://tests -gexit
```

## Layout

```
scenes/       .tscn views and UI only
scripts/
  core/       seeded RNG, fixed-step driver, math, pathfinding
  sim/        world state, entities, combat, AI  — never touches a Node
  gen/        dungeon and loot generation        — never touches a Node
  view/       scene scripts that render sim state
  input/      mouse/keyboard → intents
resources/    typed .tres data tables (monsters, items, affixes, skills)
tests/        GUT tests
addons/       GUT + Godot AI Bridge (dev tooling only)
```

The central architectural rule: **simulation code never references a `Node`.**
That is what lets the entire game be stepped and asserted on in a headless test
with no scene tree. See ARPG_SPEC.md §3.

## Development

This project is built with Claude Code assistance. `.claude/` carries 28 skills,
two safety guards (credential reads/writes are denied), and a post-edit hook that
type-checks the edited script and runs the test suite.

`.mcp.json` wires up [godot-mcp](https://github.com/alexmeckes/godot-mcp) for
live editor control. It contains absolute paths specific to the machine it was
set up on — **rewrite them after cloning**.

## License

See [LICENSE](LICENSE) and [NOTICE](NOTICE). Bundled addons keep their own
licenses: GUT is MIT (`addons/gut/LICENSE.md`), Godot AI Bridge is MIT.
