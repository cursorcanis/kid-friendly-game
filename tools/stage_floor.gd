extends SceneTree
## Writes a save file parked on a deep floor, so the game can be launched
## straight into a crowded level instead of being clicked down to it.
##
##   godot --headless --path . --script res://tools/stage_floor.gd -- 25
##   godot --headless --path . --script res://tools/stage_floor.gd -- 5 1234   # another world seed
##
## This exists for the renderer half of the section 2 performance target. The
## simulation is measured headlessly by tools/bench_sim.gd, but frame time needs
## a real window, and walking a character down 25 floors through the driver is
## not a reasonable way to set one up.
##
## It leans on the fact that a floor is regenerated from (seed, depth) rather
## than stored (see SaveGame.restore): the save only has to name the depth, and
## the monsters that come back are exactly the ones generation would produce.

const WORLD_SEED: int = 20260811
const DEFAULT_DEPTH: int = 25


func _initialize() -> void:
	var depth: int = DEFAULT_DEPTH
	var args: PackedStringArray = OS.get_cmdline_user_args()
	if args.size() > 0 and args[0].is_valid_int():
		depth = args[0].to_int()
	# A second number picks the world seed, which is what decides whether
	# anything stands near the entrance -- the save keeps no player position,
	# so that is the only way to stage monsters inside the first screen.
	var world_seed: int = WORLD_SEED
	if args.size() > 1 and args[1].is_valid_int():
		world_seed = args[1].to_int()

	var world: World = World.create_game(world_seed)
	while world.depth < depth:
		if not world.descend():
			push_error("could not descend past depth %d" % world.depth)
			quit(1)
			return

	# Enough life to survive being photographed in the middle of a deep floor.
	# Dying would respawn the character in town and stage the wrong scene.
	world.player.stats.max_life = 100000000
	world.player.stats.life = world.player.stats.max_life

	if not SaveGame.save(world):
		push_error("could not write the save file")
		quit(1)
		return

	print("staged depth %d, area level %d, %d monsters, player at %s" % [
		world.depth,
		world.level.area_level if world.level != null else 0,
		world.living_monsters().size(),
		str(world.player.tile()),
	])
	quit(0)
