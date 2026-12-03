class_name SpriteTable
extends Resource
## Which painted art exists, keyed by class id or monster id. Written by
## `tools/make_sprite.py`; do not hand-edit `resources/sprites/sprite_table.tres`
## beyond nudging a `feet` value.
##
## A `.tres` rather than a JSON file on purpose: Godot only exports non-resource
## files that an export filter names, and a missing manifest would not fail --
## every figure would silently fall back to its capsule in the shipped game.
##
## Each entry is `{"front": {"path": String, "feet": Vector2}, "back": {...}}`,
## with `back` optional. `feet` is where the figure meets the floor, in the
## texture's own pixels.
##
## A view may also carry `"walk": {"path": String, "feet": Vector2, "frames": int}`:
## a loop of `frames` equal-width frames side by side in one texture, all cut at
## one scale, with `feet` read off the first frame (`make_sprite.py --walk`).

const PATH: String = "res://resources/sprites/sprite_table.tres"

@export var entries: Dictionary = {}
