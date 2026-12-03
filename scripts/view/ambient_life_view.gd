class_name AmbientLifeView
extends Node2D
## Draws `AmbientLife` (2026-11-25): leaves, birds and their shadows, bats, sand
## and snow, and a sandstorm's haze. Added by main.gd after the other world
## views, so fliers pass over the characters. Draws nothing the simulation
## knows about and takes no input.

var life: AmbientLife = AmbientLife.new(20261125)
const SHADOW := Color(0.0, 0.0, 0.0, 0.22)
const HAZE := Color(0.78, 0.62, 0.40)


func bind_level(level: Level) -> void:
	life.set_kind(level.kind if level != null else Level.Kind.ROOMS)


func _process(delta: float) -> void:
	life.step(delta, _view_rect())
	queue_redraw()


func _view_rect() -> Rect2:
	var to_world: Transform2D = get_viewport().get_canvas_transform().affine_inverse()
	var size: Vector2 = get_viewport_rect().size
	return Rect2(to_world * Vector2.ZERO, Vector2.ZERO).expand(to_world * size)


func _draw() -> void:
	if life.haze > 0.001:
		draw_rect(_view_rect().grow(40.0), Color(HAZE, 0.32 * life.haze))
	# Shadows first, on the ground under each flier, so the birds read as high.
	for m: AmbientLife.Mote in life.motes:
		if m.height > 0.0:
			draw_set_transform(m.pos + Vector2(0.0, m.height), 0.0, Vector2(1.0, 0.45))
			draw_circle(Vector2.ZERO, m.size * (0.6 if m.kind == AmbientLife.Kind.LEAF else 0.9), SHADOW)
			draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	for m: AmbientLife.Mote in life.motes:
		match m.kind:
			AmbientLife.Kind.LEAF: _leaf(m)
			AmbientLife.Kind.BIRD: _wings(m, 7.0, 0.55)
			AmbientLife.Kind.BAT: _wings(m, 16.0, 0.85)
			AmbientLife.Kind.SAND: _streak(m)
			AmbientLife.Kind.SNOW: draw_circle(m.pos, m.size, m.tint)


## A small leaf tumbling: a lozenge that turns and foreshortens as it spins.
func _leaf(m: AmbientLife.Mote) -> void:
	var spin: float = m.age * 3.0 + m.phase
	var flat: float = 0.35 + 0.65 * absf(cos(spin * 0.7))
	draw_set_transform(m.pos, spin, Vector2(1.0, flat))
	var s: float = m.size
	draw_colored_polygon(PackedVector2Array([Vector2(-s, 0.0), Vector2(0.0, -s * 0.45),
		Vector2(s, 0.0), Vector2(0.0, s * 0.45)]), m.tint)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


## A flapping silhouette: two wings from the body, raised and lowered. `rate`
## is flaps a second; `sharp` how much the wings fold at the bottom (a bat's
## stroke is deeper and jerkier than a bird's).
func _wings(m: AmbientLife.Mote, rate: float, sharp: float) -> void:
	var flap: float = sin(m.age * rate + m.phase)
	var lift: float = -flap * m.size * sharp
	var dir: float = signf(m.vel.x) if m.vel.x != 0.0 else 1.0
	var s: float = m.size
	var body: Vector2 = m.pos
	var left := PackedVector2Array([body + Vector2(-s, lift), body + Vector2(-s * 0.45, lift * 0.3 - s * 0.15), body])
	var right := PackedVector2Array([body, body + Vector2(s * 0.45, lift * 0.3 - s * 0.15), body + Vector2(s, lift)])
	draw_polyline(left, m.tint, 2.4, true)
	draw_polyline(right, m.tint, 2.4, true)
	draw_circle(body + Vector2(dir * s * 0.15, 0.0), s * 0.18, m.tint)


func _streak(m: AmbientLife.Mote) -> void:
	var along: Vector2 = m.vel.normalized() * m.size
	draw_line(m.pos - along, m.pos, m.tint, 1.2, true)
