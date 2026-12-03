class_name SoundCue
extends RefCounted
## A request to play one sound: which, and where on the floor.

var id: StringName
## Tile-space position, for a spatial patch. Ignored by a non-spatial one.
var at: Vector2


func _init(cue_id: StringName, position: Vector2 = Vector2.ZERO) -> void:
	id = cue_id
	at = position
