class_name ClassTables
extends RefCounted
## Loads the class and skill table once and hands it out.
##
## Same shape as LootTables: the path lives here rather than in World, so a test
## can build a world against a hand-made table, and this is only the default
## supplier.

const CLASS_PATH: String = "res://resources/classes/class_table.tres"

## Which class a new character starts as when nothing else says. Section 4.4
## wants three; picking one as the default is a Phase 7 main-menu decision, and
## Warden is the statline the earlier phases were balanced against.
const DEFAULT_CLASS: StringName = &"squire"

static var _table: ClassTable = null


static func table() -> ClassTable:
	if _table == null:
		_table = load(CLASS_PATH) as ClassTable
	return _table


static func clear_cache() -> void:
	_table = null
