class_name GameStart
extends RefCounted
## How the main menu hands a chosen game to main.tscn.
##
## `change_scene_to_file` gives no way to pass anything to the scene it opens:
## the new root's `_ready()` runs before any caller can touch it. So the menu
## builds the `World` it was asked for — a fresh one of the chosen class, or the
## save — parks it here, and main.gd collects it on the way up.
##
## This lives under `scripts/view/` rather than `scripts/core/` because it only
## exists to work around a scene change, which is a Node-tree fact. It still
## touches no Node itself, so a headless test can drive the whole boot path
## (`tests/test_main_menu.gd` does).
##
## **Nothing here is game state.** The parked world is handed over once and
## dropped; the authority for a game in progress is the `World` main.gd holds.

## The seed a game starts on when nothing chose one. Kept here rather than in
## main.gd because both the menu and the no-menu fallback need the same answer.
const DEFAULT_SEED: int = 1337

static var _pending: World = null
static var _pending_scratch: bool = false
static var _taken_scratch: bool = false


## Called by the menu, immediately before it changes scene. `scratch` marks a
## world that must never be written to the player's save: the recording tools
## (`tools/*_show.gd`) stage throwaway characters, and on 2026-11-14 one of
## them was saved over the owner's real game when its window was closed -- the
## game saves on close by design.
static func request(world: World, scratch: bool = false) -> void:
	_pending = world
	_pending_scratch = scratch


static func has_request() -> bool:
	return _pending != null


## The world the game should open with, cleared as it is handed over so a later
## return to the menu cannot resurrect a stale one.
##
## With no request waiting this boots exactly the way the game did before there
## was a menu: resume the save if there is one, otherwise a new game on the
## default seed. That fallback is not dead code — `godot --path .
## scenes/main.tscn`, `--skip-menu`, and every profiling run take it.
static func take() -> World:
	var chosen: World = _pending
	_pending = null
	_taken_scratch = _pending_scratch and chosen != null
	_pending_scratch = false
	if chosen != null:
		return chosen
	# The most recently played class's save (one slot per class since
	# 2026-11-23), after moving any pre-slot save into its slot.
	SaveGame.migrate_legacy()
	var latest: StringName = SaveGame.latest_class()
	var restored: World = SaveGame.load_game(SaveGame.path_for(latest)) if latest != &"" else null
	return restored if restored != null else World.create_game(DEFAULT_SEED)


## True when the world last handed over by `take()` is a scratch world, which
## main.gd must not save.
static func took_scratch() -> bool:
	return _taken_scratch


## Only for tests, which must not leak a parked world into the next one.
static func clear() -> void:
	_pending = null
	_pending_scratch = false
	_taken_scratch = false
