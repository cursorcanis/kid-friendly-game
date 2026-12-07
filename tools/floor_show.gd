extends Node
## Opens the real game on a fresh character standing on any floor, without
## reading or writing the save, and walks it toward the exit so a movie shows
## the floor and its props going by. For looking at outdoor floors.
##
##   godot --path . res://tools/floor_show.tscn --write-movie out/f.png --fixed-fps 30 --quit-after 240 -- --depth 9
##
## The player is made unkillable; monsters still come. `--set-piece` stands the
## player in the floor's first set-piece room (a boss floor's arena) and leaves
## them there, for a still of how the room sits on the ground. `--shots` fires
## every kind of painted shot at the player from all round, through the game's
## own EntityView, so a movie shows how they fly (2026-11-28); add `--fight` to
## drop monsters as well, for the dust.

const SEED: int = 2


func _ready() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	var depth: int = 1
	var at: int = args.find("--depth")
	if at >= 0 and at + 1 < args.size():
		depth = int(args[at + 1])
	# `--class <id>` plays another class (2026-12-03: the Squire's animations).
	var class_id: StringName = &"warden"
	var at_class: int = args.find("--class")
	if at_class >= 0 and at_class + 1 < args.size():
		class_id = StringName(args[at_class + 1])
	var world: World = World.create_game(SEED, class_id)
	while world.depth < depth:
		if not world.descend():
			push_error("could not descend past depth %d" % world.depth)
			return
	world.player.stats.max_life = 100000000
	world.player.stats.life = world.player.stats.max_life
	if args.has("--set-piece") and not world.level.set_pieces.is_empty():
		var piece: SetPiece = world.level.set_pieces[0]
		# Not the centre: an arena is stamped round the exit, and World.step
		# descends the tick the player stands on it.
		world.player.pos = Vector2(piece.room.position + Vector2i(2, 2))
		world.player.previous_pos = world.player.pos
		GameStart.request(world, true)
		get_tree().change_scene_to_file.call_deferred("res://scenes/main.tscn")
		return
	if args.has("--behind-tree"):
		_stand_behind_a_tree(world)
	var walker := Walker.new()
	walker.world = world
	walker.fight = args.has("--fight")
	walker.shots = args.has("--shots")
	walker.deaths = args.has("--deaths")
	walker.stay = args.has("--behind-tree")
	walker.turns = args.has("--turns")
	get_tree().root.add_child.call_deferred(walker)
	GameStart.request(world, true)
	get_tree().change_scene_to_file.call_deferred("res://scenes/main.tscn")


## `--behind-tree` (2026-12-01): the player and a few monsters stood just
## behind the first big prop near the entrance, so a still shows the outline
## drawn through the foliage.
func _stand_behind_a_tree(world: World) -> void:
	var best: PropField.Prop = null
	for prop: PropField.Prop in PropField.for_level(world.level):
		var behind: Vector2i = prop.tile - Vector2i(1, 1)
		if not world.level.grid.is_walkable(behind):
			continue
		if best == null or Vector2(prop.tile).distance_to(world.player.pos) < Vector2(best.tile).distance_to(world.player.pos):
			best = prop
	if best == null:
		return
	world.player.pos = Vector2(best.tile - Vector2i(1, 1))
	world.player.previous_pos = world.player.pos
	var spots: Array[Vector2i] = [best.tile + Vector2i(-2, 0), best.tile + Vector2i(0, -2), best.tile + Vector2i(1, 1)]
	var i: int = 0
	for monster: Monster in world.living_monsters():
		if i >= spots.size():
			break
		if world.level.grid.is_walkable(spots[i]):
			monster.pos = Vector2(spots[i])
			monster.previous_pos = monster.pos
		i += 1


## Heads for the exit, a few tiles at a time so the camera pans over the floor.
class Walker extends Node:
	var world: World
	## `--fight`: go for the nearest monster instead of the exit, hitting hard
	## enough to drop it, so a movie shows ranged shots and falling bodies.
	var fight: bool = false
	## `--shots`: a shot every few ticks, cycling damage type and direction.
	var shots: bool = false
	## `--deaths`: every two seconds a monster is set down beside the player and
	## dropped, so a movie shows bodies falling and their dust (2026-11-28).
	var deaths: bool = false
	var stay: bool = false
	## `--turns` (2026-12-05): walk a square twice -- down-right, down-left,
	## up-left, up-right on screen -- then fight, so one movie shows a hero
	## facing every way (the Squire looked the same going down-left and
	## down-right until his front view was turned).
	var turns: bool = false
	var _leg: int = 0
	var _corner: Vector2i = Vector2i.ZERO
	# The square walks the four diagonals; the last two legs go straight down the
	# screen and back up (a tile diagonal), for the camera-facing view.
	const LEGS: Array[Vector2i] = [Vector2i(4, 0), Vector2i(0, 4), Vector2i(-4, 0), Vector2i(0, -4),
		Vector2i(3, 3), Vector2i(-3, -3)]
	var _side: int = 0
	var _ticks: int = 0
	const TYPES: Array[Damage.Type] = [Damage.Type.PHYSICAL, Damage.Type.FIRE, Damage.Type.COLD,
		Damage.Type.POISON, Damage.Type.LIGHTNING]

	var _alive: Array[Monster] = []

	func _physics_process(_delta: float) -> void:
		_ticks += 1
		# Where and when each monster falls, so a movie's frames can be found.
		var now: Array[Monster] = world.living_monsters()
		for monster: Monster in _alive:
			if not now.has(monster):
				var off: Vector2 = Iso.tile_to_world_f(monster.pos) - Iso.tile_to_world_f(world.player.pos)
				printerr("fell frame=%d screen=%d,%d" % [Engine.get_frames_drawn(), int(off.x) + 640, int(off.y) + 360])
		_alive = now
		if shots and _ticks % 9 == 0:
			_fire()
		if deaths and _ticks % 120 == 60:
			_drop_one()
		if turns and _leg < LEGS.size() * 2 and _walk_square():
			return
		if turns:
			fight = true
		if fight:
			world.player.attack.min_damage = 150
			world.player.attack.max_damage = 220
			if world.current_target() == null:
				var nearest: Monster = null
				for monster: Monster in world.living_monsters():
					if nearest == null or monster.pos.distance_to(world.player.pos) \
							< nearest.pos.distance_to(world.player.pos):
						nearest = monster
				if nearest != null:
					var _ordered: bool = world.request_attack(nearest)
			return
		if shots or deaths or stay:
			return    # stand still, so the camera holds and frames line up
		if world.player.remaining_path().is_empty():
			var _ok: bool = world.request_move(world.level.exit)

	## One leg of the square at a time; true while there is still one to walk.
	func _walk_square() -> bool:
		if not world.player.remaining_path().is_empty():
			return true
		if _leg == 0 and _corner == Vector2i.ZERO:
			_corner = Vector2i(world.player.pos.round())
		while _leg < LEGS.size() * 2:
			_corner += LEGS[_leg % LEGS.size()]
			_leg += 1
			if world.request_move(_corner):
				return true
		return false

	func _fire() -> void:
		var view: EntityView = get_tree().current_scene.get_node_or_null("EntityView") as EntityView
		if view == null:
			return
		@warning_ignore("integer_division")
		var n: int = _ticks / 9
		var type: Damage.Type = TYPES[n % TYPES.size()]
		var dir: Vector2 = Vector2.RIGHT.rotated(float(n) * 0.83)
		var target: Vector2 = Iso.tile_to_world_f(world.player.pos) + Vector2(0.0, -EntityView.CHEST_HEIGHT)
		var from: Vector2 = Iso.tile_to_world_f(world.player.pos + dir * 6.0) + Vector2(0.0, -EntityView.CHEST_HEIGHT)
		view._shots.launch(from, target, type)

	func _drop_one() -> void:
		var living: Array[Monster] = world.living_monsters()
		if living.is_empty():
			return
		var monster: Monster = living[0]
		var offsets: Array[Vector2] = [Vector2(2, 0), Vector2(0, 2), Vector2(-2, 0), Vector2(0, -2)]
		monster.pos = world.player.pos + offsets[_side % offsets.size()]
		monster.previous_pos = monster.pos
		_side += 1
		monster.stats.life = 0
