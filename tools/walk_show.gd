extends Node
## Opens the real game with walking monsters in shot, for looking at walk loops.
##
##   godot --path . res://tools/walk_show.tscn
##   driver.ps1 launch -Scene res://tools/walk_show.tscn
##   godot --path . res://tools/walk_show.tscn --write-movie out/f.png --fixed-fps 30 --quit-after 210
##
## The last is how to *watch* a loop: screenshots through the driver come about
## one a second, far too slow to see a step. Movie Maker writes every frame.
##
## A floor's boss sits in the room furthest from the entrance and the save keeps
## no player position, so no staged save ever starts beside one. This builds the
## first boss floor (depth 4: the Hollow Sovereign) on a seed that also has barbed
## slingers, stands the player just inside the boss's aggro radius, pulls the two
## nearest slingers to about the same distance -- so all three spend a few
## seconds walking in -- makes the player unkillable, and hands the world to
## `main.tscn` through `GameStart` exactly as the menu does. Nothing is saved
## unless you press the save key.
##
## For looking at the heroes' attack strips instead, add user arguments:
##
##   godot --path . res://tools/walk_show.tscn -- --fight --class kestrel
##
## `--class` picks the hero, and `--fight` orders it to attack the nearest
## monster every tick, the way holding the mouse on one does, so a movie of the
## run shows swing after swing with no input.

const SEED: int = 2
const DEPTH: int = 4


func _ready() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	var class_id: StringName = &"warden"
	var at: int = args.find("--class")
	if at >= 0 and at + 1 < args.size():
		class_id = StringName(args[at + 1])
	var world: World = World.create_game(SEED, class_id)
	while world.depth < DEPTH:
		if not world.descend():
			push_error("could not descend past depth %d" % world.depth)
			return
	world.player.stats.max_life = 100000000
	world.player.stats.life = world.player.stats.max_life

	var boss: Monster = null
	for m: Monster in world.living_monsters():
		if m.def.id == &"hollow_sovereign":
			boss = m
	if boss == null:
		push_error("no Hollow Sovereign on seed %d depth %d" % [SEED, DEPTH])
		return
	var player_tile: Vector2i = _open_tile_near(world, boss.tile(), 9, true)
	_place(world.player, player_tile)

	var slingers: Array[Monster] = []
	for m: Monster in world.living_monsters():
		if m.def.id == &"barbed_slinger":
			slingers.append(m)
	slingers.sort_custom(func(a: Monster, b: Monster) -> bool:
		return a.pos.distance_to(Vector2(player_tile)) < b.pos.distance_to(Vector2(player_tile)))
	for i: int in range(mini(2, slingers.size())):
		_place(slingers[i], _open_tile_near(world, player_tile, 8 + i * 2))

	if args.has("--fight"):
		var fighter := Fighter.new()
		fighter.world = world
		get_tree().root.add_child.call_deferred(fighter)
	GameStart.request(world, true)
	get_tree().change_scene_to_file.call_deferred("res://scenes/main.tscn")


func _place(actor: Actor, tile: Vector2i) -> void:
	actor.stop()
	actor.pos = Vector2(tile)
	actor.previous_pos = actor.pos


## The first walkable tile on a ring `radius` tiles out, or the centre. The ring
## is searched from its north side, or from its south side when `south` is set.
## The player goes south of the monsters on purpose: they then walk down the
## screen towards it and show their front (south-east) view, which is the one
## with a walk loop. Walking away shows the back, and only the slinger has a
## back loop -- the Sovereign walking north just bobs on his still.
func _open_tile_near(world: World, centre: Vector2i, radius: int, south: bool = false) -> Vector2i:
	for r: int in range(radius, 0, -1):
		var best: Vector2i = centre
		var best_score: int = -1000000
		for dx: int in range(-r, r + 1):
			for dy: int in range(-r, r + 1):
				if maxi(absi(dx), absi(dy)) != r:
					continue
				var t: Vector2i = centre + Vector2i(dx, dy)
				if not world.level.grid.is_walkable(t):
					continue
				# Screen height on an iso grid is x + y; prefer straight below
				# (or above), not off to one side.
				var score: int = (dx + dy if south else -dx - dy) * 4 - absi(dx - dy)
				if score > best_score:
					best_score = score
					best = t
		if best != centre:
			return best
	return centre


## Keeps the player attacking the nearest monster. Parented to the root, so it
## outlives the change to main.tscn.
class Fighter extends Node:
	var world: World

	func _physics_process(_delta: float) -> void:
		var best: Monster = null
		for m: Monster in world.living_monsters():
			if best == null or m.pos.distance_to(world.player.pos) < best.pos.distance_to(world.player.pos):
				best = m
		if best != null and best != world.current_target():
			var _ordered: bool = world.request_attack(best)
