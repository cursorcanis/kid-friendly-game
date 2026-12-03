class_name SaveGame
extends RefCounted
## Save and load, as versioned JSON under user://. ARPG_SPEC.md section 4.9.
##
## **JSON, never ResourceSaver.** Section 4.9 is explicit and the reason is
## security: a `.tres` can carry a script reference, and loading one executes
## whatever it points at. A save file is untrusted input — it arrives from a
## disk the game does not control, and a player who edits one, or downloads
## someone else's, must not be handing the game code to run.
##
## Everything here is therefore reconstructed from plain values. Items are
## rebuilt by looking their base and affix ids up in the tables rather than
## being deserialised into objects, so a save naming a base that no longer
## exists loses that item instead of producing a broken one.

## The single save every character shared until 2026-11-23. Read once more, by
## `migrate_legacy()`, which moves it into its class's slot.
const SAVE_PATH: String = "user://savegame.json"

## One save per class since 2026-11-23 (the owner: "for each character played,
## there should be a unique save state"). A Warden, a Kestrel and an
## Emberwright each keep their own game; Continue resumes the class chosen in
## the menu, and Begin overwrites only that class's slot.
static var slot_dir: String = "user://"


static func path_for(class_id: StringName) -> String:
	return "%ssave_%s.json" % [slot_dir, String(class_id)]


## Every class that has a save, with what it says, by class id.
static func slots() -> Dictionary[StringName, Summary]:
	var out: Dictionary[StringName, Summary] = {}
	for definition: ClassDef in ClassTables.table().classes:
		var summary: Summary = peek(path_for(definition.id))
		if summary != null:
			out[definition.id] = summary
	return out


## The class saved most recently, or &"" when there is no save at all. The menu
## opens on it and `GameStart` resumes it when the menu is skipped.
static func latest_class() -> StringName:
	var best: StringName = &""
	var best_time: int = -1
	for definition: ClassDef in ClassTables.table().classes:
		var path: String = path_for(definition.id)
		if FileAccess.file_exists(path) and peek(path) != null:
			var when: int = FileAccess.get_modified_time(path)
			if when > best_time:
				best_time = when
				best = definition.id
	return best


## Moves the old shared save into its class's slot. If that slot is already
## taken, the **newer** of the two wins and the other is kept beside the slot
## as `.old`: a copy of the game built before slots existed still writes the
## shared file when it closes, and that is the latest progress.
static func migrate_legacy(legacy_path: String = SAVE_PATH) -> void:
	if not FileAccess.file_exists(legacy_path):
		return
	var summary: Summary = peek(legacy_path)
	if summary == null:
		return
	var target: String = path_for(summary.class_id)
	var from: String = ProjectSettings.globalize_path(legacy_path)
	var to: String = ProjectSettings.globalize_path(target)
	if FileAccess.file_exists(target):
		if FileAccess.get_modified_time(legacy_path) < FileAccess.get_modified_time(target):
			var _kept: Error = DirAccess.rename_absolute(from, to + ".old")
			return
		var _set_aside: Error = DirAccess.rename_absolute(to, to + ".old")
	var _moved: Error = DirAccess.rename_absolute(from, to)

## Bumped whenever the shape changes. `migrate()` is the only place that knows
## what older shapes looked like.
const CURRENT_VERSION: int = 2

## The first shipped format. Kept so migrate() has something to migrate from,
## and so the migration path is exercised by a test rather than being a claim.
const VERSION_INITIAL: int = 1


# --- reading Variants out of parsed JSON -------------------------------------
#
# JSON is Variant-typed by nature, and the project treats unsafe_* as errors, so
# `int(data.get(...))` will not compile here. These convert through a typed
# local, which is checked at runtime instead — and they double as the place
# where a malformed or hand-edited save is turned into a sane default rather
# than a crash.

static func _dict_int(data: Dictionary, key: String, fallback: int) -> int:
	if not data.has(key):
		return fallback
	var raw: Variant = data[key]
	if raw is int:
		var typed: int = raw
		return typed
	if raw is float:
		# JSON has one number type, so an integer may arrive as a float.
		var as_float: float = raw
		return roundi(as_float)
	return fallback


static func _dict_float(data: Dictionary, key: String, fallback: float) -> float:
	if not data.has(key):
		return fallback
	var raw: Variant = data[key]
	if raw is float:
		var typed: float = raw
		return typed
	if raw is int:
		var as_int: int = raw
		return float(as_int)
	return fallback


static func _dict_string(data: Dictionary, key: String, fallback: String) -> String:
	if not data.has(key):
		return fallback
	var raw: Variant = data[key]
	if raw is String:
		var typed: String = raw
		return typed
	return fallback


static func _dict_dict(data: Dictionary, key: String) -> Dictionary:
	if not data.has(key):
		return {}
	var raw: Variant = data[key]
	if raw is Dictionary:
		var typed: Dictionary = raw
		return typed
	return {}


static func _dict_array(data: Dictionary, key: String) -> Array:
	if not data.has(key):
		return []
	var raw: Variant = data[key]
	if raw is Array:
		var typed: Array = raw
		return typed
	return []


static func _as_dict(value: Variant) -> Dictionary:
	if value is Dictionary:
		var typed: Dictionary = value
		return typed
	return {}


static func _as_string(value: Variant) -> String:
	if value is String:
		var typed: String = value
		return typed
	return ""


# --- writing -----------------------------------------------------------------

static func save_to_dict(world: World) -> Dictionary:
	var hero: Hero = world.player
	return {
		"version": CURRENT_VERSION,
		"seed": world.get_seed(),
		"depth": world.depth,
		"deepest_depth": world.deepest_depth,
		"return_depth": world.return_depth,
		"descents": world.descents,
		"player_deaths": world.player_deaths,
		"class_id": String(world.class_id),
		"character": _character_to_dict(hero),
		"inventory": _inventory_to_dict(hero.inventory),
		"stash": _inventory_to_dict(world.stash),
		"equipment": _equipment_to_dict(hero.equipment),
		"vendor_rotation": world.vendor.stocked_rotation,
	}


## Writes `world` to its class's slot, or to `path` when one is given.
static func save(world: World, path: String = "") -> bool:
	if path == "":
		path = path_for(world.class_id)
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(JSON.stringify(save_to_dict(world), "\t"))
	file.close()
	return true


static func _character_to_dict(hero: Hero) -> Dictionary:
	return {
		"name": hero.display_name,
		"level": hero.level,
		"experience": hero.experience,
		"gold": hero.gold,
		"potions": hero.potions,
		"life": hero.stats.life,
		"mana": hero.mana,
		"attribute_points": hero.attribute_points,
		"skill_points": hero.skill_points,
		"might": hero.allocated_attributes.might,
		"agility": hero.allocated_attributes.agility,
		"focus": hero.allocated_attributes.focus,
		"vigor": hero.allocated_attributes.vigor,
		"skills": _skills_to_dict(hero),
		"selected_slot": hero.selected_slot,
	}


static func _skills_to_dict(hero: Hero) -> Dictionary:
	var out := {}
	if hero.skills == null:
		return out
	for skill: Skill in hero.skills.allocated():
		out[String(skill.id)] = hero.skills.rank_of(skill.id)
	return out


static func _item_to_dict(item: Item, position: Vector2i) -> Dictionary:
	var affixes: Array = []
	for roll: AffixRoll in item.rolls:
		affixes.append({"id": String(roll.affix.id), "value": roll.value})
	var gems: Array = []
	for gem: Item in item.socketed:
		gems.append(String(gem.base.id))
	return {
		"base": String(item.base.id),
		"rarity": int(item.rarity),
		"item_level": item.item_level,
		"sockets": item.sockets,
		"x": position.x,
		"y": position.y,
		"affixes": affixes,
		"gems": gems,
	}


static func _inventory_to_dict(inventory: Inventory) -> Dictionary:
	var items: Array = []
	for i: int in range(inventory.items.size()):
		items.append(_item_to_dict(inventory.items[i], inventory.positions[i]))
	return {"width": inventory.width, "height": inventory.height, "items": items}


static func _equipment_to_dict(equipment: Equipment) -> Dictionary:
	var out := {}
	for i: int in range(Equipment.POSITION_COUNT):
		var item: Item = equipment.get_item(i as Equipment.Position)
		if item != null:
			out[str(i)] = _item_to_dict(item, Vector2i.ZERO)
	return out


# --- reading -----------------------------------------------------------------

## The handful of facts a save can be described by without rebuilding it.
##
## Typed, because the caller is UI and the project treats `unsafe_*` as errors —
## handing the menu a raw Dictionary would push the same Variant unwrapping the
## helpers above exist to contain out into a screen that has no business doing
## it. Nested rather than given its own `class_name`: it is part of how a save
## is read, and it is meaningless away from `peek()`.
class Summary extends RefCounted:
	var class_id: StringName = ClassTables.DEFAULT_CLASS
	var level: int = 1
	var depth: int = 0
	var world_seed: int = 0


## What the save on disk says about itself, or null if there is no usable one.
##
## Deliberately not `restore()`: a menu wants one line of text, and restoring
## costs a town generation, a full item rebuild and a vendor restock. The two
## also disagree on purpose about what "usable" means — `peek` only has to be
## able to describe the file, `restore` has to be able to play it.
static func peek(path: String = SAVE_PATH) -> Summary:
	var data: Dictionary = load_dict(path)
	if data.is_empty() or not data.has("seed"):
		return null
	var character: Dictionary = _dict_dict(data, "character")
	var out := Summary.new()
	out.class_id = StringName(_dict_string(data, "class_id", String(ClassTables.DEFAULT_CLASS)))
	out.level = _dict_int(character, "level", 1)
	out.depth = _dict_int(data, "depth", 0)
	out.world_seed = _dict_int(data, "seed", 0)
	return out


static func has_save(path: String = SAVE_PATH) -> bool:
	return FileAccess.file_exists(path)


static func delete_save(path: String = SAVE_PATH) -> void:
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


## Reads a save file into a Dictionary, or an empty one if it is missing or not
## valid JSON.
##
## A malformed save is treated as no save rather than as an error to crash on:
## the file is untrusted input, and the worst it should ever do is fail to load.
static func load_dict(path: String = SAVE_PATH) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {}
	var text: String = file.get_as_text()
	file.close()

	var parsed: Variant = JSON.parse_string(text)
	return migrate(_as_dict(parsed))


## Brings an older save forward to CURRENT_VERSION. Section 4.9 asks for a
## versioned format with a migration path, and this is it.
##
## Each step upgrades by exactly one version, so adding version 4 later means
## writing one more step rather than revisiting the others.
static func migrate(data: Dictionary) -> Dictionary:
	var out: Dictionary = data.duplicate(true)
	var version: int = _dict_int(out, "version", VERSION_INITIAL)

	if version < 2:
		# v1 had no town, so no stash and no vendor rotation, and it tracked
		# only `depth` with no memory of how deep the character had been.
		if not out.has("stash"):
			out["stash"] = {"width": World.STASH_WIDTH, "height": World.STASH_HEIGHT,
				"items": []}
		if not out.has("vendor_rotation"):
			out["vendor_rotation"] = -1
		if not out.has("deepest_depth"):
			out["deepest_depth"] = _dict_int(out, "depth", 1)
		version = 2

	out["version"] = version
	return out


## Rebuilds a world from a save. Returns null when the save is unusable.
static func restore(data: Dictionary) -> World:
	if data.is_empty() or not data.has("seed"):
		return null

	var world_seed: int = _dict_int(data, "seed", 0)
	var depth: int = _dict_int(data, "depth", 0)
	# The class has to go in through the constructor. It is what builds the
	# statline, the skill tree and the starting weapon, and all three happen
	# during create_game() — an earlier version assigned `class_id` on the
	# finished world instead, which brought every saved character back as a
	# Warden wearing the right name. That was invisible while Warden was the
	# only reachable class, and became a save-corrupting bug the moment the
	# character select could pick another one.
	var chosen := StringName(_dict_string(data, "class_id", String(ClassTables.DEFAULT_CLASS)))
	var world: World = World.create_game(world_seed, chosen)

	# Put the character on the floor it was saved on. Town is depth 0, and a
	# floor is regenerated from the seed rather than stored — that is the point
	# of a deterministic generator, and it keeps saves small and unable to
	# describe a level that could not have been generated.
	if depth > 0:
		world.load_level(Dungeon.generate(world_seed, depth))

	world.deepest_depth = maxi(_dict_int(data, "deepest_depth", 1), 1)
	# Restored after `load_level` above, which does not touch it. Saving in town
	# after a death and quitting has to bring the return trip back with it, or
	# the penalty the player already paid gets charged again on reload.
	#
	# Absent in a version 2 save, where it defaults to 0 and the stairs lead to
	# floor 1 — exactly what such a save meant when it was written, so no upgrade
	# step is needed for it.
	world.return_depth = maxi(_dict_int(data, "return_depth", 0), 0)
	world.descents = _dict_int(data, "descents", 0)
	world.player_deaths = _dict_int(data, "player_deaths", 0)

	_restore_character(world, _dict_dict(data, "character"))
	_restore_inventory(world, world.player.inventory, _dict_dict(data, "inventory"))
	_restore_inventory(world, world.stash, _dict_dict(data, "stash"))
	_restore_equipment(world, _dict_dict(data, "equipment"))

	world.player.recompute()
	# Life and mana are restored after recompute(), which clamps them to the
	# rebuilt maxima — otherwise a character saved at full life on geared stats
	# would come back capped to its naked maximum.
	var character: Dictionary = _dict_dict(data, "character")
	world.player.stats.life = clampi(_dict_int(character, "life", world.player.stats.max_life),
		1, world.player.stats.max_life)
	world.player.mana = clampi(_dict_int(character, "mana", world.player.max_mana),
		0, world.player.max_mana)

	world.vendor.stocked_rotation = _dict_int(data, "vendor_rotation", -1)
	var _stocked: bool = world.vendor.restock(
		world_seed, world.descents, world.deepest_depth, world.bases, world.affixes)
	return world


static func load_game(path: String = SAVE_PATH) -> World:
	return restore(load_dict(path))


static func _restore_character(world: World, character: Dictionary) -> void:
	var hero: Hero = world.player
	hero.level = clampi(_dict_int(character, "level", 1), 1, LevelCurve.MAX_LEVEL)
	hero.experience = maxi(_dict_int(character, "experience", 0), 0)
	hero.gold = maxi(_dict_int(character, "gold", 0), 0)
	# A save from before draughts existed restores with the starting belt.
	hero.potions = clampi(_dict_int(character, "potions", Hero.POTIONS_START), 0, Hero.POTIONS_MAX)
	hero.attribute_points = maxi(_dict_int(character, "attribute_points", 0), 0)
	hero.skill_points = maxi(_dict_int(character, "skill_points", 0), 0)
	hero.allocated_attributes = Attributes.new(
		maxi(_dict_int(character, "might", 0), 0),
		maxi(_dict_int(character, "agility", 0), 0),
		maxi(_dict_int(character, "focus", 0), 0),
		maxi(_dict_int(character, "vigor", 0), 0))

	# Restored after the skill ranks below, because select_slot() refuses a slot
	# that holds no skill and the tree is empty until they are granted.
	var wanted_slot: int = _dict_int(character, "selected_slot", 0)

	var ranks: Dictionary = _dict_dict(character, "skills")
	if hero.skills != null:
		hero.skills.reset()
		for skill_id: String in ranks.keys():
			var skill: Skill = world.classes.find_skill(StringName(skill_id))
			if skill == null:
				continue
			# Granted rank by rank through the same path a point takes, and
			# clamped by the skill's own maximum, so an edited save cannot
			# produce rank 99 of anything.
			var wanted: int = clampi(_dict_int(ranks, skill_id, 0), 0, skill.max_rank)
			for _i: int in range(wanted):
				hero.skills.grant(skill)

	# An out-of-range or now-empty slot is refused and leaves slot 0 armed,
	# which is what selected_active() falls back to anyway.
	var _armed: bool = hero.select_slot(wanted_slot)


## Rebuilds one item, or null if its base no longer exists.
static func _item_from_dict(world: World, entry: Dictionary) -> Item:
	var base: ItemBase = world.bases.find(StringName(_dict_string(entry, "base", "")))
	if base == null:
		return null
	var item := Item.new(base, maxi(_dict_int(entry, "item_level", 1), 1))
	item.rarity = clampi(_dict_int(entry, "rarity", 0), 0,
		Item.Rarity.LEGENDARY) as Item.Rarity
	item.sockets = clampi(_dict_int(entry, "sockets", 0), 0, base.max_sockets)

	for roll_entry: Variant in _dict_array(entry, "affixes"):
		var roll_data: Dictionary = _as_dict(roll_entry)
		var affix: Affix = world.affixes.find(StringName(_dict_string(roll_data, "id", "")))
		if affix == null:
			continue
		# Clamped to the affix's own range: a save is untrusted, and an edited
		# value is the easiest cheat there is.
		var value: float = clampf(_dict_float(roll_data, "value", affix.roll_min),
			affix.roll_min, affix.roll_max)
		var rolled := AffixRoll.new(affix, value)
		item.rolls.append(rolled)
		if affix.legendary_only:
			item.legendary_power = rolled

	for gem_id: Variant in _dict_array(entry, "gems"):
		var gem_base: ItemBase = world.bases.find(StringName(_as_string(gem_id)))
		if gem_base != null and gem_base.is_gem():
			var _socketed: bool = item.socket(Item.new(gem_base, item.item_level))
	return item


static func _restore_inventory(world: World, inventory: Inventory, data: Dictionary) -> void:
	inventory.clear()
	for entry: Variant in _dict_array(data, "items"):
		var item_data: Dictionary = _as_dict(entry)
		var item: Item = _item_from_dict(world, item_data)
		if item == null:
			continue
		var at := Vector2i(_dict_int(item_data, "x", 0), _dict_int(item_data, "y", 0))
		if not inventory.place(item, at):
			# The saved position no longer fits — a grid resized between
			# versions, or an edited file. Falling back to first-fit keeps the
			# item rather than dropping it on the floor of a level that is gone.
			var _added: bool = inventory.add(item)


static func _restore_equipment(world: World, data: Dictionary) -> void:
	for key: String in data.keys():
		var position: int = key.to_int()
		if position < 0 or position >= Equipment.POSITION_COUNT:
			continue
		var item: Item = _item_from_dict(world, _dict_dict(data, key))
		if item == null:
			continue
		# equip_at refuses an item whose slot does not match the position, so an
		# edited save cannot put a two-handed axe on a finger.
		var _displaced: Item = world.player.equipment.equip_at(
			item, position as Equipment.Position)
