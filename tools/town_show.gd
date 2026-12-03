extends Node
## Opens the real game on a fresh character in town, without reading or writing
## the save, and walks the hero round it so a movie shows the ground under the
## figures. For looking at painted grounds (`Level.ground`, resources/tiles/).
##
##   godot --path . res://tools/town_show.tscn --write-movie out/f.png --fixed-fps 30 --quit-after 240
##
## `-- --class kestrel` picks the hero.

const SEED: int = 1337
## Tiles the hero walks to in turn: round the square between the fixtures.
const ROUTE: Array[Vector2i] = [Vector2i(17, 13), Vector2i(17, 17), Vector2i(9, 17), Vector2i(9, 13)]


func _ready() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	var class_id: StringName = &"warden"
	var at: int = args.find("--class")
	if at >= 0 and at + 1 < args.size():
		class_id = StringName(args[at + 1])
	var world: World = World.create_game(SEED, class_id)
	var walker := Walker.new()
	walker.world = world
	get_tree().root.add_child.call_deferred(walker)
	GameStart.request(world, true)
	get_tree().change_scene_to_file.call_deferred("res://scenes/main.tscn")


## Sends the hero to the next corner whenever it stops. Parented to the root, so
## it outlives the change to main.tscn.
class Walker extends Node:
	var world: World
	var _next: int = 0

	func _physics_process(_delta: float) -> void:
		if world.player.remaining_path().is_empty():
			world.request_move(ROUTE[_next])
			_next = (_next + 1) % ROUTE.size()
