extends Node2D
## Phase 1 bootstrap: builds the world, drives the fixed tick, routes input.
##
## This is the seam between the engine and the simulation. Everything below
## _world is a plain object (ARPG_SPEC.md section 3); everything here is allowed
## to touch Nodes, input and the camera — and nothing here may contain game
## rules.

## Seeds printed at startup to demonstrate reproducibility, per ARPG_SPEC.md
## section 7: the same two sequences must appear on every reload.
const PROOF_SEEDS: Array[int] = [1337, 90210]
const PROOF_LENGTH: int = 6

## The FPS readout is sampled rather than written every frame; updating a Label
## 60 times a second is itself a measurable cost.
const HUD_INTERVAL: float = 0.25

@onready var _world_view: WorldView = $WorldView as WorldView
@onready var _entity_view: EntityView = $EntityView as EntityView
@onready var _occluders: OccluderView = $OccluderView as OccluderView
@onready var _silhouettes: SilhouetteView = $SilhouetteView as SilhouetteView
@onready var _ambience: AmbienceView = $AmbienceView as AmbienceView
@onready var _gloom: GloomView = $HUD/GloomView as GloomView
@onready var _audio: AudioView = $AudioView as AudioView
@onready var _camera: Camera2D = $Camera2D as Camera2D
@onready var _fps_label: Label = $HUD/FpsLabel as Label
@onready var _inventory: InventoryPanel = $HUD/InventoryPanel as InventoryPanel
@onready var _character: CharacterPanel = $HUD/CharacterPanel as CharacterPanel
@onready var _minimap: Minimap = $HUD/Minimap as Minimap
@onready var _stash_panel: StashPanel = $HUD/StashPanel as StashPanel
@onready var _vendor_panel: VendorPanel = $HUD/VendorPanel as VendorPanel
@onready var _options: OptionsPanel = $HUD/OptionsPanel as OptionsPanel
@onready var _life_orb: ResourceOrb = $HUD/BottomBar/LifeOrb as ResourceOrb
@onready var _mana_orb: ResourceOrb = $HUD/BottomBar/ManaOrb as ResourceOrb
@onready var _hotbar: Hotbar = $HUD/BottomBar/Hotbar as Hotbar
var _life: AmbientLifeView = null

var _world: World
## A throwaway world from a recording tool: never written to the save
## (`GameStart.request`'s `scratch`).
var _scratch: bool = false
var _routing: bool = false
var _last_requested: Vector2i = Vector2i(-1, -1)

## Floor the static tile view was last painted for. The simulation descends on
## its own tick when the player reaches the stairs, so the view has to notice
## the floor changed rather than being told.
var _shown_depth: int = 0
## Starts at a full interval rather than 0. At 0 the first _process frame fires
## _update_hud() before Engine.get_frames_per_second() has any samples, and the
## HUD opens on a bogus "1 fps / 1000.00 ms".
var _hud_timer: float = HUD_INTERVAL

## Frame times under `--profile`, and the report printed at exit (`FrameProfiler`).
## Null unless the flag is given, so a normal run records nothing:
##
##   godot --path . --quit-after 900 -- --profile
var _profiler: FrameProfiler = null
## Wall clock across the whole profiled run; see `FrameProfiler.report`.
var _profile_started_ms: int = 0


func _ready() -> void:
	# The kid-safe copy's rounded font everywhere, and a corner label that reads
	# over grass, sand and stone alike.
	KidStyle.install()
	_fps_label.add_theme_font_override("font", KidStyle.font())
	_fps_label.add_theme_font_size_override("font_size", 19)
	_fps_label.add_theme_color_override("font_color", Color.WHITE)
	_fps_label.add_theme_color_override("font_outline_color", Color(0.12, 0.14, 0.28, 0.9))
	_fps_label.add_theme_constant_override("outline_size", 7)
	_life_orb.potion_key = OptionsPanel.key_label("drink_potion")
	# Phase 3 replaces the hand-authored TestMap with generated floors.
	# TestMap stays in the tree for the tests, which want a layout whose correct
	# answers can be reasoned about by hand.
	# The main menu builds the world — a new character of the chosen class, or
	# the save — and parks it on GameStart, because a scene change cannot carry
	# an argument. Launched without going through the menu, `take()` falls back
	# to resuming the save and otherwise starting a new game in town, which is
	# what this did before there was a menu (ARPG_SPEC.md sections 4.3 and 4.9).
	_world = GameStart.take()
	_scratch = GameStart.took_scratch()
	_shown_depth = _world.depth

	_world_view.bind_level(_world.level)
	_ambience.bind_level(_world.level)
	_ambience.bind_world(_world)
	# Decorative movement (2026-11-25): added last among the world views so
	# birds and bats pass over the characters.
	_life = AmbientLifeView.new()
	_life.name = "AmbientLife"
	add_child(_life)
	_life.bind_level(_world.level)
	_gloom.bind(_world)
	_entity_view.bind(_world)
	_entity_view.silhouettes = _silhouettes
	_occluders.bind(_world)
	_inventory.bind(_world.player)
	_character.bind(_world.player, _world.classes)
	_minimap.bind(_world)
	_stash_panel.bind(_world.player, _world.stash)
	_vendor_panel.bind(_world.player, _world.vendor)
	for panel: Signal in [_inventory.sound_requested, _stash_panel.sound_requested,
			_vendor_panel.sound_requested] as Array[Signal]:
		var _err: int = panel.connect(_audio.play_cue)
	_hotbar.bind(_world.player)
	_options.save_requested.connect(_on_save_requested)
	_options.quit_requested.connect(_on_quit_requested)
	_options.main_menu_requested.connect(_on_main_menu_requested)
	# A sample of the newly chosen hits, so the choice can be heard.
	_options.hit_style_changed.connect(_audio.play_cue.bind(&"hit_physical"))

	# Godot would otherwise close the window the moment the [X] is clicked, and
	# the run would be gone. Taking the quit over means the save happens first.
	get_tree().auto_accept_quit = false

	# Normally already done by the main menu; this covers main.tscn being run
	# on its own. Before --novsync, so a profiling run still gets vsync off.
	Settings.apply_saved_once()
	if OS.get_cmdline_user_args().has("--profile"):
		_profiler = FrameProfiler.new()
	_profile_started_ms = Time.get_ticks_msec()
	# Vsync clamps frame time to the refresh interval, which hides how much
	# headroom the renderer actually has: a scene that could run at 300 fps and
	# one that can only just make 60 both report 16.67 ms. Profiling runs can
	# turn it off to measure the real cost.
	if OS.get_cmdline_user_args().has("--novsync"):
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)

	# Snap the camera on the first frame so the world does not visibly slide
	# into place from the origin on startup.
	_camera.position = Iso.tile_to_world_f(_world.player.pos)
	_camera.reset_smoothing()

	_print_rng_proof()


func _physics_process(_delta: float) -> void:
	# Hold-to-repath (ARPG_SPEC.md section 4.2). Re-pathing is done here on the
	# fixed tick rather than in _input, so the cost is bounded by tick rate
	# instead of by how fast the mouse moves.
	if _routing:
		var hovered: Vector2i = Iso.world_to_tile(get_global_mouse_position())
		# A click on a living monster's figure is an attack order; anywhere
		# else is a move order. Checked here rather than in _unhandled_input so
		# hold-to-move picks up a monster dragged under the cursor too. The
		# figure, not the tile: see EntityView.monster_at_point.
		var monster: Monster = _monster_under_cursor()
		if monster != null:
			if monster != _world.current_target():
				var _attacking: bool = _world.request_attack(monster)
			_last_requested = Vector2i(-1, -1)
		elif hovered != _last_requested:
			_last_requested = hovered
			var _moving: bool = _world.request_move(hovered)
	_world.step()
	_entity_view.absorb_events(_world.events)
	_audio.listen(_world)

	# A used shrine changes the static layer's mark, which only repaints when
	# asked — the world view does not redraw per frame.
	if _world.shrine_taken != "":
		_world_view.refresh()

	if _world.depth != _shown_depth:
		_shown_depth = _world.depth
		_world_view.bind_level(_world.level)
		# The new floor has its own fires in its own rooms.
		_ambience.bind_level(_world.level)
		_life.bind_level(_world.level)
		# The camera would otherwise glide across the whole map to the new
		# floor's entrance, dragging the player's sprite behind it.
		_camera.position = Iso.tile_to_world_f(_world.player.pos)
		_camera.reset_smoothing()
		# Drop the pending click target: it was a tile on the previous floor.
		_last_requested = Vector2i(-1, -1)

	# The camera is moved here, on the tick, and deliberately to the raw
	# (un-interpolated) position. With physics_interpolation enabled Godot puts
	# Camera2D into physics process mode and interpolates its transform itself —
	# writing the position from _process instead fights that and judders.
	# EntityView still interpolates by hand because it paints in _draw() from
	# simulation state rather than moving a node transform.
	_camera.position = Iso.tile_to_world_f(_world.player.pos)


func _process(delta: float) -> void:
	_entity_view.set_interpolation(Engine.get_physics_interpolation_fraction())
	_entity_view.hovered = _monster_under_cursor()

	if _profiler != null:
		_profiler.record(delta * 1000.0)

	_hud_timer -= delta
	if _hud_timer <= 0.0:
		_hud_timer = HUD_INTERVAL
		_update_hud()


## Printed on the way out, because `--quit-after` gives no other hook and a
## screenshot of the HUD is not a measurement — it reports an average, and on
## this machine screen capture is not always even available.
func _exit_tree() -> void:
	if _profiler == null:
		return
	var elapsed_s: float = float(Time.get_ticks_msec() - _profile_started_ms) / 1000.0
	for line: String in _profiler.report(elapsed_s, Engine.get_frames_per_second(),
			DisplayServer.window_get_vsync_mode() != DisplayServer.VSYNC_DISABLED,
			DisplayServer.window_is_focused(),
			_world.living_monsters().size() if _world != null else 0):
		print(line)


func _unhandled_input(event: InputEvent) -> void:
	# Section 4.8: named action, not a hardcoded keycode.
	if event.is_action_pressed("toggle_inventory"):
		_inventory.toggle()
		_panel_sound(_inventory)
		_stop_routing()
		return
	if event.is_action_pressed("toggle_character"):
		_character.toggle()
		_panel_sound(_character)
		_stop_routing()
		return
	if event.is_action_pressed("toggle_minimap"):
		_minimap.toggle()
		_panel_sound(_minimap)
		return
	if event.is_action_pressed("save_game"):
		_on_save_requested()
		return
	if event.is_action_pressed("toggle_options"):
		# Escape is "back": it closes whatever is open before it opens the menu,
		# so a player who opened the shop by mistake is not made to learn which
		# key closes it.
		if not _close_open_panels():
			_options.toggle()
			_panel_sound(_options)
		else:
			_audio.play_cue(&"ui_close")
		_stop_routing()
		return
	if event.is_action_pressed("interact"):
		_interact()
		_stop_routing()
		return
	for slot: int in range(Hero.HOTBAR_SLOTS):
		if event.is_action_pressed("hotbar_%d" % (slot + 1)):
			# A press at an empty slot is refused by the hero and reported, so
			# the player finds out the slot is empty rather than silently
			# continuing to cast whatever was armed before.
			if not _world.player.select_slot(slot):
				_audio.play_cue(&"refuse")
				return
			_update_hud()
			return

	if event.is_action_pressed("drink_potion"):
		_drink()
		return

	if event.is_action_pressed("use_skill"):
		# The skill goes at whatever the player is already fighting. Phase 6's
		# hotbar turns this into aiming; for now it follows the attack order so
		# it cannot be cast at nothing.
		_cast_at(_world.current_target())
		return

	# Section 4.8: the mouse goes through a named action too, as of the UI pass.
	# This is a latch rather than a one-shot, so both edges matter and
	# is_action_pressed/released are both checked -- `_routing` staying true
	# after a release is what makes the character walk off on its own.
	if event.is_action_pressed("primary_action"):
		_routing = true
		# Reset so a click on the tile we last routed to still registers.
		_last_requested = Vector2i(-1, -1)
	elif event.is_action_released("primary_action"):
		_routing = false


# --- shell -------------------------------------------------------------------

## Casts the armed skill at `target`, or says no.
##
## A cast happens here, between ticks, and its hits go into `World.events` --
## which the next `step()` clears before `_physics_process` reads it. So until
## Phase 8 a skill landing never drew a damage number. The cast's own events are
## handed to the views straight away instead; `tests/test_audio.gd` pins why.
func _cast_at(target: Monster) -> void:
	var before: int = _world.events.size()
	if target == null or not _world.use_skill(target):
		_audio.play_cue(&"refuse")
		return
	var landed: Array[CombatEvent] = _world.events.slice(before)
	_entity_view.absorb_events(landed)
	var cast_type: Damage.Type = landed[0].result.type if not landed.is_empty() else Damage.Type.PHYSICAL
	_entity_view.begin_cast(target, cast_type)
	_audio.play_cue(&"cast")
	_audio.hear_events(landed)


func _panel_sound(panel: Control) -> void:
	_audio.play_cue(&"ui_open" if panel.visible else &"ui_close")


## Opening a panel drops any hold-to-move in progress, so the character does not
## keep walking at a cursor that is now hovering over a menu.
func _stop_routing() -> void:
	_routing = false
	_last_requested = Vector2i(-1, -1)


## Closes every open panel. Returns true if there was one, so Escape can mean
## "back out of this" before it means "open the menu".
func _close_open_panels() -> bool:
	var any: bool = false
	for panel: Control in [_inventory, _character, _stash_panel, _vendor_panel] as Array[Control]:
		if panel.visible:
			panel.visible = false
			any = true
	if _options.visible:
		_options.close()
		any = true
	return any


## [F] at a town fixture. Which fixture — and whether the hero is close enough
## to it — is answered from the level's own tiles, so a hand-authored map with
## no fixtures simply does nothing here.
func _interact() -> void:
	var level: Level = _world.level
	if level == null or not _world.in_town():
		return
	var here: Vector2i = _world.player.tile()
	if level.stash_tile.x >= 0 and TownGen.in_reach(here, level.stash_tile):
		_vendor_panel.close()
		_stash_panel.toggle()
		_panel_sound(_stash_panel)
		return
	if level.vendor_tile.x >= 0 and TownGen.in_reach(here, level.vendor_tile):
		_stash_panel.close()
		_vendor_panel.toggle()
		_panel_sound(_vendor_panel)
		return
	# Standing nowhere useful. Closing whatever is open makes [F] a toggle for
	# the fixture the player walked away from.
	_stash_panel.close()
	_vendor_panel.close()


func _on_save_requested() -> void:
	var ok: bool = _save()
	_options.report("saved" if ok else "could not write the save file")


## Quitting saves first. Losing a run to the quit button is a bug report.
func _on_quit_requested() -> void:
	var _ok: bool = _save()
	get_tree().quit()


## Back to the character select, saving on the way out for the same reason
## quitting does. Nothing is parked on GameStart, so the menu opens fresh and
## reads the save that was just written — which is what makes the run show up
## under Continue rather than being stranded behind a process restart.
func _on_main_menu_requested() -> void:
	var _ok: bool = _save()
	var error: Error = get_tree().change_scene_to_file(MainMenu.MENU_SCENE)
	if error != OK:
		push_error("could not return to the menu: %d" % error)


## Every save goes through here, so a scratch world cannot reach the save file
## by any route -- the save key, the menu, quitting or closing the window.
func _save() -> bool:
	if _scratch:
		return false
	return SaveGame.save(_world)


## Hold-to-move is an edge-triggered latch, and a latch that only ever clears on
## a button-up is one lost event away from being stuck on forever. The release
## genuinely does go missing: alt-tab or any other focus change mid-drag hands
## the button-up to whatever took focus, and the character then walks at the
## cursor indefinitely with nothing touching the mouse. Clearing on focus-out
## costs nothing and removes the stuck state entirely.
func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		_routing = false
	# `auto_accept_quit` is off (see _ready), so closing the window arrives here
	# as a request rather than as a teardown already in progress. The save is
	# written while the World is still intact.
	elif what == NOTIFICATION_WM_CLOSE_REQUEST:
		_on_quit_requested()


func _monster_under_cursor() -> Monster:
	var monster: Monster = _entity_view.monster_at_point(get_global_mouse_position())
	if monster == null:
		monster = _world.monster_at_tile(Iso.world_to_tile(get_global_mouse_position()))
	return monster


## A healing draught, drunk from input between ticks like a skill cast.
func _drink() -> void:
	var healed: int = _world.drink_potion()
	if healed <= 0:
		_audio.play_cue(&"refuse")
		return
	_audio.play_cue(&"drink")
	_entity_view.show_heal(healed)
	_update_hud()


func _update_hud() -> void:
	_fps_label.text = "\n".join(HudText.lines(_world, Engine.get_frames_per_second()))
	var hero: Hero = _world.player
	_life_orb.show_values(hero.stats.life, hero.stats.max_life)
	_life_orb.show_potions(hero.potions, hero.potion_cooldown_fraction())
	_mana_orb.show_values(hero.mana, hero.max_mana)
	_hotbar.refresh(_target_distance())


## How far away what the player is fighting is, in tiles, or -1 when nothing is
## targeted. The hotbar greys a skill that cannot reach that far.
##
## Measured against the same `current_target()` that `use_skill` casts at, so the
## bar cannot disagree with what the key press will do.
func _target_distance() -> float:
	var target: Monster = _world.current_target()
	if target == null or not target.is_alive():
		return -1.0
	return _world.player.pos.distance_to(target.pos)


## Prints two independent seeded sequences. Identical output across runs is the
## Phase 1 acceptance evidence for deterministic RNG.
func _print_rng_proof() -> void:
	print("--- RNG determinism proof (identical on every reload) ---")
	for seed_value: int in PROOF_SEEDS:
		var generator := Rng.new(seed_value)
		var values := PackedStringArray()
		for _i: int in range(PROOF_LENGTH):
			values.append(str(generator.next_u32()))
		print("seed %d -> %s" % [seed_value, ", ".join(values)])
