extends SceneTree
## Writes a save file for a character standing in town with gold, a loaded bag
## and a stocked stash, so the stash and vendor panels can be photographed with
## something in them.
##
##   godot --headless --path . --script res://tools/stage_town.gd -- 12
##
## The optional argument is the item level the loot is rolled at. NOTES.md's
## Phase 7 known issues carried "the stash and vendor were only ever seen empty"
## for months, because a level 1 character has nothing to put in either and
## earning it through the driver means grinding with synthetic clicks.
##
## **Delete the save afterwards** (`SaveGame.delete_save()`, or the file under
## `%APPDATA%\Godot\app_userdata\Isometric ARPG\`), or the next "new game" quietly
## resumes this staged character.

const WORLD_SEED: int = 20261015
const DEFAULT_ITEM_LEVEL: int = 12
const GOLD: int = 4800
const BAG_ITEMS: int = 9
const STASH_ITEMS: int = 6


func _initialize() -> void:
	var item_level: int = DEFAULT_ITEM_LEVEL
	var args: PackedStringArray = OS.get_cmdline_user_args()
	if args.size() > 0 and args[0].is_valid_int():
		item_level = maxi(1, args[0].to_int())

	var world: World = World.create_game(WORLD_SEED)
	world.player.gold = GOLD
	var rng := Rng.new(WORLD_SEED)
	var bagged: int = _fill(world, world.player.inventory, BAG_ITEMS, item_level, rng)
	var stashed: int = _fill(world, world.stash, STASH_ITEMS, item_level, rng)

	if not SaveGame.save(world):
		push_error("could not write the save file")
		quit(1)
		return
	print("staged town: %d gold, %d items in the bag, %d in the stash, ilvl %d"
		% [GOLD, bagged, stashed, item_level])
	quit(0)


## Rolls up to `count` items into `into`, stopping early if it fills. Luck is
## raised so the panels show the rarity colours rather than a wall of commons.
func _fill(world: World, into: Inventory, count: int, item_level: int, rng: Rng) -> int:
	var placed: int = 0
	for i: int in range(count * 3):
		if placed >= count:
			break
		var item: Item = LootGen.roll_item(world.bases, world.affixes, item_level, rng, 3.0)
		if item != null and into.add(item):
			placed += 1
	return placed
