class_name LootTables
extends RefCounted
## Loads the item and affix tables once and hands them out.
##
## The paths live here rather than in World or LootGen so that a test can build
## a world without touching the real data — every consumer takes the tables as
## arguments, and this is only the default supplier.
##
## Cached because load() on an already-loaded resource still costs a path lookup
## and a lock, and monster deaths call into this.

const AFFIX_PATH: String = "res://resources/affixes/affix_pool.tres"
const BASE_PATH: String = "res://resources/items/item_bases.tres"
const MONSTER_PATH: String = "res://resources/monsters/monster_table.tres"

static var _affixes: AffixTable = null
static var _bases: ItemBaseTable = null
static var _monsters: MonsterTable = null


static func monsters() -> MonsterTable:
	if _monsters == null:
		_monsters = load(MONSTER_PATH) as MonsterTable
	return _monsters


static func affixes() -> AffixTable:
	if _affixes == null:
		_affixes = load(AFFIX_PATH) as AffixTable
	return _affixes


static func bases() -> ItemBaseTable:
	if _bases == null:
		_bases = load(BASE_PATH) as ItemBaseTable
	return _bases


## Drops both tables so a test can force a reload after swapping the files.
static func clear_cache() -> void:
	_affixes = null
	_bases = null
	_monsters = null
