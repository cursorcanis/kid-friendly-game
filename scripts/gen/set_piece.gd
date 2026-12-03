class_name SetPiece
extends RefCounted
## A hand-shaped room stamped into a generated floor. ARPG_SPEC.md section 4.6:
## "set-piece rooms: treasure vaults, shrine rooms, boss arenas".
##
## Plain data on the Level, like everything else generation produces. The view
## paints it and World reads it for the shrine's effect; nothing here knows
## either of those exist.

enum Kind {
	TREASURE_VAULT,   ## a guaranteed cache of loot, guarded
	SHRINE,           ## a one-use buff the player can walk onto
	BOSS_ARENA,       ## the open ground a boss is fought in
}

var kind: Kind = Kind.TREASURE_VAULT

## The carved room, in tiles.
var room: Rect2i = Rect2i()

## The interesting tile: the cache, the shrine itself, or where the boss stands.
var focus: Vector2i = Vector2i(-1, -1)

## Shrines are consumed on use. Vaults are marked looted when opened.
var used: bool = false


func _init(of_kind: Kind, at: Rect2i, focus_tile: Vector2i) -> void:
	kind = of_kind
	room = at
	focus = focus_tile


func kind_name() -> String:
	match kind:
		Kind.TREASURE_VAULT: return "treasure vault"
		Kind.SHRINE: return "shrine"
		Kind.BOSS_ARENA: return "boss arena"
	return "unknown"


func centre() -> Vector2i:
	return room.get_center()


func contains(tile: Vector2i) -> bool:
	return room.has_point(tile)
