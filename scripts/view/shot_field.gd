class_name ShotField
extends RefCounted
## What flies through the air when something attacks from a distance: a
## slinger's stone, a warlock's bolt, a chanter's lightning, a hero's ranged
## skill (2026-11-15).
##
## Presentation only. Every attack in `scripts/sim/` resolves on the tick it is
## declared -- there is no projectile in the simulation (CLAUDE.md, "a monster
## that is off cooldown and out of reach keeps its swing") -- so before this a
## ranged monster hurt the player with nothing visible between them. A shot here
## is a short-lived picture of a hit that has already landed; it can never miss,
## be dodged or be outrun, and nothing reads it but `EntityView`.
##
## Node-free, so what launches, where it is and when it is gone are asserted
## headlessly. Positions are world pixels, the space `Iso.tile_to_world_f`
## returns.

## An attack counts as ranged from this reach, in tiles. The longest melee reach
## in the game is 1.8 (the bosses) and the shortest ranged one is 5.0.
const RANGED_AT: float = 3.0

## World pixels a second, and the least time a shot is on screen: a point-blank
## shot would otherwise be over inside a frame.
const SPEED: float = 620.0
const MIN_LIFETIME: float = 0.12
## Lightning does not travel: the whole bolt is there at once and flickers out.
const BOLT_LIFETIME: float = 0.16
## How high a thrown stone climbs at mid-flight, as a share of the distance.
const LOB: float = 0.12
## How long a streak a moving shot leaves behind it, as a share of its flight.
const TAIL: float = 0.28

## Indexed by Damage.Type.
const COLOURS: Array[Color] = [
	Color(0.86, 0.82, 0.72),  # PHYSICAL: a bone-pale stone
	Color(1.00, 0.55, 0.18),  # FIRE
	Color(0.62, 0.88, 1.00),  # COLD
	Color(1.00, 0.96, 0.62),  # LIGHTNING
	Color(0.58, 0.92, 0.36),  # POISON
]

## Painted art for each shot, indexed by Damage.Type (2026-11-27): a barbed
## stone, a fireball, an ice shard, a venom glob. Each is painted lying on its
## side and pointing right, so it is turned along its flight; lightning has none
## and stays a jagged bolt. An id with no sprite falls back to the dot.
const ART_IDS: Array[StringName] = [&"shot_stone", &"shot_fire", &"shot_frost", &"", &"shot_poison"]
## A thrown stone tumbles, in turns a second; the rest point where they fly.
const STONE_SPIN: float = 2.5

class Shot extends RefCounted:
	var from: Vector2
	var to: Vector2
	var type: Damage.Type
	var age: float = 0.0
	var lifetime: float

	func _init(start: Vector2, end: Vector2, damage_type: Damage.Type) -> void:
		from = start
		to = end
		type = damage_type
		if is_bolt():
			lifetime = ShotField.BOLT_LIFETIME
		else:
			lifetime = maxf(ShotField.MIN_LIFETIME, start.distance_to(end) / ShotField.SPEED)

	func is_bolt() -> bool:
		return type == Damage.Type.LIGHTNING

	## 0 at launch, 1 on arrival.
	func progress() -> float:
		return clampf(age / lifetime, 0.0, 1.0)

	## Where the shot is `t` of the way along its flight. A stone is lobbed; the
	## rest fly straight.
	func point_at(t: float) -> Vector2:
		var p: Vector2 = from.lerp(to, t)
		if type == Damage.Type.PHYSICAL:
			p.y -= sin(t * PI) * from.distance_to(to) * ShotField.LOB
		return p

	func head() -> Vector2:
		return point_at(progress())

	func tail() -> Vector2:
		return point_at(maxf(0.0, progress() - ShotField.TAIL))

	func colour() -> Color:
		return ShotField.COLOURS[type]

	func art_id() -> StringName:
		return ShotField.ART_IDS[type]

	## Which way the painted art should point, in radians: along the flight
	## (so a lobbed stone noses up and then down), or tumbling for a stone.
	func angle() -> float:
		if type == Damage.Type.PHYSICAL:
			return age * TAU * ShotField.STONE_SPIN
		var t: float = progress()
		var ahead: Vector2 = point_at(minf(1.0, t + 0.01))
		var behind: Vector2 = point_at(maxf(0.0, t - 0.01))
		return (ahead - behind).angle()


var shots: Array[Shot] = []


static func is_ranged(attack: AttackSpec) -> bool:
	return attack != null and attack.range_tiles >= RANGED_AT


func launch(from: Vector2, to: Vector2, type: Damage.Type) -> void:
	shots.append(Shot.new(from, to, type))


## Ages every shot and drops the ones that have arrived.
func advance(delta: float) -> void:
	if shots.is_empty():
		return
	var kept: Array[Shot] = []
	for shot: Shot in shots:
		shot.age += delta
		if shot.age < shot.lifetime:
			kept.append(shot)
	shots = kept


func clear() -> void:
	shots.clear()
