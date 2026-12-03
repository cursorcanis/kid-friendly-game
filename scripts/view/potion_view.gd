class_name PotionView
extends RefCounted
## How a healing draught looks, wherever it is drawn: on the floor, on the
## life orb's belt counter, on the trader's shelf (2026-11-16). Geometry only --
## a round-bellied flask with a neck and a cork -- so it stays one picture in
## three places and needs no art file.

const RED := Color(0.78, 0.10, 0.14)
const RED_BRIGHT := Color(1.0, 0.42, 0.40)
const GLASS := Color(0.86, 0.84, 0.80, 0.85)
const CORK := Color(0.55, 0.38, 0.22)


## A flask centred on its belly at `centre`, `radius` the belly's radius.
## `fill` is how full it looks, 0 to 1: the belt counter empties it during the
## cooldown so the wait is visible.
static func draw_flask(canvas: CanvasItem, centre: Vector2, radius: float, fill: float) -> void:
	var neck := Rect2(centre + Vector2(-radius * 0.32, -radius * 1.75), Vector2(radius * 0.64, radius * 0.9))
	canvas.draw_rect(neck, Color(GLASS, 0.5))
	canvas.draw_rect(Rect2(neck.position + Vector2(-radius * 0.06, -radius * 0.32),
		Vector2(neck.size.x + radius * 0.12, radius * 0.38)), CORK)
	canvas.draw_circle(centre, radius, Color(0.06, 0.03, 0.04, 0.9))
	var level: float = clampf(fill, 0.0, 1.0)
	if level >= 0.999:
		canvas.draw_circle(centre, radius * 0.86, RED)
	elif level > 0.0:
		# The liquid: the part of an inner circle below the waterline, as the
		# arc's own points plus the two ends of the chord, sorted round the
		# centre. A polygon with repeated or collinear points fails to
		# triangulate and draws nothing at all, which is what the first
		# version did.
		var inner: float = radius * 0.86
		var water: float = centre.y + inner - 2.0 * inner * level
		var points: Array[Vector2] = []
		for i: int in range(32):
			var p: Vector2 = centre + Vector2.from_angle(TAU * float(i) / 32.0) * inner
			if p.y > water:
				points.append(p)
		var half: float = sqrt(maxf(inner * inner - (water - centre.y) * (water - centre.y), 0.0))
		points.append(Vector2(centre.x - half, water))
		points.append(Vector2(centre.x + half, water))
		points.sort_custom(func(a: Vector2, b: Vector2) -> bool:
			return (a - centre).angle() < (b - centre).angle())
		if points.size() >= 3:
			canvas.draw_colored_polygon(PackedVector2Array(points), RED)
	if level > 0.0:
		canvas.draw_circle(centre + Vector2(-radius * 0.32, -radius * 0.05 + (1.0 - level) * radius * 0.6),
			radius * 0.18, Color(RED_BRIGHT, 0.7))
	canvas.draw_arc(centre, radius, 0.0, TAU, 32, GLASS, maxf(1.0, radius * 0.12), true)
