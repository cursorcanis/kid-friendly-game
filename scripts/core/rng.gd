class_name Rng
extends RefCounted
## Deterministic seeded PRNG (xorshift128).
##
## ARPG_SPEC.md section 3: the same seed must reproduce the same dungeon and the
## same loot rolls, and simulation code must never call randi() or randf().
##
## Godot's RandomNumberGenerator is deliberately not used. Its internals are not
## contract-stable across engine versions, and "this seed gives this dungeon" is
## a player-facing promise here -- it has to survive an engine upgrade.

const _MASK: int = 0xFFFFFFFF

var _x: int
var _y: int
var _z: int
var _w: int


func _init(seed_value: int = 0) -> void:
	set_seed(seed_value)


## Reseeds the generator. Any integer is accepted, including 0.
func set_seed(seed_value: int) -> void:
	# SplitMix-style expansion, so that small nearby seeds (0, 1, 2) still land
	# on well-separated states instead of producing correlated streams.
	var s: int = seed_value & _MASK
	_x = _mix(s + 0x9E3779B9)
	_y = _mix(_x + 0x85EBCA6B)
	_z = _mix(_y + 0xC2B2AE35)
	_w = _mix(_z + 0x27D4EB2F)
	# An all-zero state is a fixed point for xorshift -- it would emit 0 forever.
	if (_x | _y | _z | _w) == 0:
		_x = 0x9E3779B9


static func _mix(value: int) -> int:
	var h: int = value & _MASK
	h = ((h ^ (h >> 16)) * 0x85EBCA6B) & _MASK
	h = ((h ^ (h >> 13)) * 0xC2B2AE35) & _MASK
	return (h ^ (h >> 16)) & _MASK


## Next raw 32-bit value, in [0, 2^32).
func next_u32() -> int:
	var t: int = _x ^ ((_x << 11) & _MASK)
	_x = _y
	_y = _z
	_z = _w
	_w = (_w ^ (_w >> 19) ^ t ^ (t >> 8)) & _MASK
	return _w


## Next float in [0.0, 1.0).
func next_float() -> float:
	return float(next_u32()) / 4294967296.0


## Next integer in [min_value, max_value], inclusive at both ends.
func next_range_i(min_value: int, max_value: int) -> int:
	if max_value <= min_value:
		return min_value
	var span: int = max_value - min_value + 1
	return min_value + (next_u32() % span)


## Next float in [min_value, max_value).
func next_range_f(min_value: float, max_value: float) -> float:
	return min_value + next_float() * (max_value - min_value)


## Independent copy positioned at the current state. Useful when one system
## needs to look ahead without disturbing the shared stream.
func clone() -> Rng:
	var copy: Rng = Rng.new()
	copy._x = _x
	copy._y = _y
	copy._z = _z
	copy._w = _w
	return copy
