class_name ResourceOrb
extends Control
## A life or mana globe. ARPG_SPEC.md section 4.8's "health and mana orbs".
##
## Custom `_draw()` rather than a `ProgressBar` or a `TextureProgressBar`, and
## that is not a violation of section 4.8's "use containers rather than absolute
## positions" — the containers rule is about *layout*, and this widget is placed
## by one. What it draws inside its own rect is a filled circle, which no built-in
## Control produces and which section 1 forbids solving with a downloaded asset.
##
## Everything here is derived from `size`, so the orb is whatever the container
## makes it and nothing needs re-tuning when the layout moves.

## What the orb is showing. The two differ only in colour and label, so they are
## one widget rather than two near-identical ones.
enum Kind { LIFE, MANA }

@export var kind: Kind = Kind.LIFE

const LIFE_FULL := Color(0.72, 0.13, 0.15)
const LIFE_EMPTY := Color(0.16, 0.05, 0.06)
const MANA_FULL := Color(0.16, 0.34, 0.74)
const MANA_EMPTY := Color(0.05, 0.07, 0.16)

const RIM_COLOR := Color(0.62, 0.60, 0.68)
const TEXT_COLOR := Color(0.95, 0.95, 0.98)
const TEXT_SHADOW := Color(0.0, 0.0, 0.0, 0.75)

## Segments in the circle. 48 is smooth at the sizes this is drawn at and cheap;
## the orb redraws only when the numbers change, not per frame.
const SEGMENTS: int = 48

## How far the low-life pulse dims the rim at its darkest, and the fraction of
## life below which it starts. A player watching the floor, not the corner of
## the screen, needs the orb to move to be noticed.
const PULSE_BELOW: float = 0.3
const PULSE_DEPTH: float = 0.45

## The belt of healing draughts, shown on the life orb's shoulder (2026-11-16):
## how many, and how far through the cooldown. -1 hides it (the mana orb).
var _potions: int = -1
var _potion_wait: float = 0.0
## The key that drinks one, as the options panel would name it.
var potion_key: String = ""

var _current: int = 0
var _maximum: int = 1
## Seconds, advanced only while pulsing. Kept off the frame counter so the
## animation does not depend on how long the game has been open.
var _pulse_time: float = 0.0
## Seconds since the orb appeared; drives the waves, swirl and bubbles.
var _time: float = 0.0
## The level drawn, easing toward `fraction()`.
var _shown: float = 1.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	# Always animating since the orbs became glass (2026-11-25): the liquid
	# swirls whether or not the numbers change. Two small polygons a frame.
	set_process(true)


## Called by the HUD whenever the numbers change. Redraws only on a real change:
## the HUD samples four times a second, and an orb that repainted on every
## sample would be the same waste the FPS label was.
func show_values(current: int, maximum: int) -> void:
	var safe_max: int = maxi(maximum, 1)
	var safe_current: int = clampi(current, 0, safe_max)
	if safe_current == _current and safe_max == _maximum:
		return
	_current = safe_current
	_maximum = safe_max
	queue_redraw()


func show_potions(count: int, cooldown_fraction: float) -> void:
	var wait: float = snappedf(clampf(cooldown_fraction, 0.0, 1.0), 0.02)
	if count == _potions and is_equal_approx(wait, _potion_wait):
		return
	_potions = count
	_potion_wait = wait
	queue_redraw()


func fraction() -> float:
	return float(_current) / float(maxi(_maximum, 1))


func _should_pulse() -> bool:
	return kind == Kind.LIFE and _current > 0 and fraction() < PULSE_BELOW


func _process(delta: float) -> void:
	_pulse_time += delta
	_time += delta
	# The level eases toward the true fraction, so a hit makes it slosh down
	# rather than jump.
	_shown = move_toward(_shown, fraction(), delta * maxf(0.6, absf(fraction() - _shown) * 4.0))
	queue_redraw()


# --- drawing ------------------------------------------------------------------

func _radius() -> float:
	return minf(size.x, size.y) * 0.5


func _centre() -> Vector2:
	return size * 0.5


## A ball of glass with liquid in it (the owner, 2026-11-25: "balls of glass
## filled with moving liquid ... swirling inside"). Drawn back to front: the
## dark inside of the glass, the liquid up to its rolling surface, the swirling
## currents and rising bubbles inside it, then the glass itself -- rim, a window
## highlight and a soft reflection -- over everything.
func _draw() -> void:
	var radius: float = _radius()
	if radius <= 1.0:
		return
	var centre: Vector2 = _centre()
	var inner: float = radius - 2.5
	draw_circle(centre, radius, Color(0.03, 0.03, 0.04, 0.9))
	draw_circle(centre, inner, _empty_colour())
	var liquid: PackedVector2Array = _liquid_shape(centre, inner)
	if liquid.size() >= 3:
		draw_colored_polygon(liquid, _full_colour())
		_draw_depth(centre, inner)
		_draw_swirl(centre, inner)
		_draw_bubbles(centre, inner)
		_draw_surface(centre, inner)
	_draw_glass(centre, radius)
	_draw_rim(centre, radius)
	_draw_label(centre, radius)
	_draw_belt(centre, radius)


## Height of the liquid's surface at `x`, in local pixels: the level, rolled by
## two travelling waves so it never sits still.
func _surface_y(x: float, centre: Vector2, inner: float) -> float:
	var level: float = centre.y + inner - 2.0 * inner * clampf(_shown, 0.0, 1.0)
	var amp: float = inner * 0.05 * (1.0 - absf(_shown - 0.5) * 0.8)
	return level + sin(x * 0.11 + _time * 2.2) * amp + sin(x * 0.053 - _time * 1.3) * amp * 0.8


## The liquid: the circle below the rolling surface. Walks the circle and keeps
## each point below the surface there, replacing the rest by the surface itself.
func _liquid_shape(centre: Vector2, inner: float) -> PackedVector2Array:
	var points := PackedVector2Array()
	if _shown <= 0.002:
		return points
	for i: int in range(SEGMENTS + 1):
		var angle: float = TAU * float(i) / float(SEGMENTS)
		var p: Vector2 = centre + Vector2(cos(angle), sin(angle)) * inner
		var top: float = _surface_y(p.x, centre, inner)
		points.append(Vector2(p.x, maxf(p.y, top)) if p.y > top - inner * 2.0 else p)
	# Drop the points squashed onto the surface beyond the circle's width there,
	# which would leave a sliver above the glass.
	var kept := PackedVector2Array()
	for p: Vector2 in points:
		if (p - centre).length() <= inner + 0.5:
			kept.append(p)
	return kept


## Darker toward the bottom, like a liquid seen through glass.
func _draw_depth(centre: Vector2, inner: float) -> void:
	var deep: Color = _full_colour().darkened(0.45)
	for k: int in range(4):
		var r: float = inner * (0.95 - float(k) * 0.12)
		var at: Vector2 = centre + Vector2(0.0, inner * (0.25 + float(k) * 0.08))
		var shape: PackedVector2Array = _clip_to_liquid(_ellipse(at, Vector2(r, r * 0.55), 28), centre, inner)
		if shape.size() >= 3:
			draw_colored_polygon(shape, Color(deep, 0.16))


## Currents: a few lighter bands curling round the middle of the liquid, turning
## slowly and changing shape, so the contents look stirred.
func _draw_swirl(centre: Vector2, inner: float) -> void:
	var light: Color = _full_colour().lightened(0.45)
	for band: int in range(3):
		var points := PackedVector2Array()
		var start: float = _time * (0.55 + 0.2 * float(band)) + float(band) * 2.1
		for i: int in range(22):
			var t: float = float(i) / 21.0
			var a: float = start + t * PI * 1.3
			var r: float = inner * (0.25 + 0.5 * t) * (0.85 + 0.15 * sin(_time * 0.9 + float(band)))
			var p: Vector2 = centre + Vector2(cos(a), sin(a) * 0.8) * r
			if (p - centre).length() < inner - 1.5 and p.y > _surface_y(p.x, centre, inner) + 1.5:
				points.append(p)
			elif points.size() >= 2:
				draw_polyline(points, Color(light, 0.22), maxf(1.5, inner * 0.07), true)
				points = PackedVector2Array()
		if points.size() >= 2:
			draw_polyline(points, Color(light, 0.22), maxf(1.5, inner * 0.07), true)


## Small bubbles drifting up through the liquid and vanishing at the surface.
func _draw_bubbles(centre: Vector2, inner: float) -> void:
	for i: int in range(7):
		var seed_x: float = fposmod(float(i) * 0.618, 1.0)
		var rise: float = fposmod(_time * (0.18 + 0.05 * float(i % 3)) + float(i) * 0.37, 1.0)
		var x: float = centre.x + (seed_x - 0.5) * inner * 1.3 + sin(_time * 2.0 + float(i)) * 2.0
		var y: float = centre.y + inner - rise * inner * 2.0
		var at := Vector2(x, y)
		if (at - centre).length() < inner - 3.0 and y > _surface_y(x, centre, inner) + 2.0:
			draw_circle(at, maxf(1.0, inner * 0.035), Color(1.0, 1.0, 1.0, 0.35))


## A bright line along the surface, where the light catches it.
func _draw_surface(centre: Vector2, inner: float) -> void:
	if _shown >= 0.995:
		return
	var points := PackedVector2Array()
	for i: int in range(33):
		var x: float = centre.x - inner + 2.0 * inner * float(i) / 32.0
		var p := Vector2(x, _surface_y(x, centre, inner))
		if (p - centre).length() < inner - 0.5:
			points.append(p)
	if points.size() >= 2:
		draw_polyline(points, Color(_full_colour().lightened(0.6), 0.75), 1.5, true)


## The glass: a broad soft highlight top-left, a sharp window glint, and a faint
## reflected crescent bottom-right.
func _draw_glass(centre: Vector2, radius: float) -> void:
	var r: float = radius
	draw_colored_polygon(_ellipse(centre + Vector2(-r * 0.28, -r * 0.42), Vector2(r * 0.42, r * 0.22), 24),
		Color(1.0, 1.0, 1.0, 0.16))
	draw_set_transform(centre + Vector2(-r * 0.40, -r * 0.48), -0.6, Vector2.ONE)
	draw_colored_polygon(_ellipse(Vector2.ZERO, Vector2(r * 0.14, r * 0.06), 16), Color(1.0, 1.0, 1.0, 0.55))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	draw_arc(centre, r * 0.82, 0.25, 1.35, 20, Color(1.0, 1.0, 1.0, 0.12), maxf(1.5, r * 0.06), true)


func _ellipse(at: Vector2, radii: Vector2, segments: int) -> PackedVector2Array:
	var points := PackedVector2Array()
	for i: int in range(segments):
		var a: float = TAU * float(i) / float(segments)
		points.append(at + Vector2(cos(a) * radii.x, sin(a) * radii.y))
	return points


## `shape` with every point moved inside the liquid: under the surface and inside
## the glass.
func _clip_to_liquid(shape: PackedVector2Array, centre: Vector2, inner: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	for p: Vector2 in shape:
		var q: Vector2 = p
		var top: float = _surface_y(q.x, centre, inner)
		if q.y < top:
			q.y = top
		var off: Vector2 = q - centre
		if off.length() > inner - 1.0:
			q = centre + off.normalized() * (inner - 1.0)
		out.append(q)
	return out


func _draw_rim(centre: Vector2, radius: float) -> void:
	var rim: Color = RIM_COLOR
	if _should_pulse():
		# A slow sine rather than a blink: something that flashes reads as a
		# rendering fault, and something that breathes reads as a warning.
		var wave: float = (sin(_pulse_time * 6.0) + 1.0) * 0.5
		rim = RIM_COLOR.lerp(_full_colour(), PULSE_DEPTH + wave * PULSE_DEPTH)
	draw_arc(centre, radius - 1.0, 0.0, TAU, SEGMENTS, rim, 2.0, true)


## A flask on the orb's upper right with the count and the key beside it; it
## refills as the cooldown runs out, and greys when the belt is empty.
func _draw_belt(centre: Vector2, radius: float) -> void:
	if _potions < 0:
		return
	var at: Vector2 = centre + Vector2(radius * 0.86, -radius * 0.74)
	var flask: float = clampf(radius * 0.2, 8.0, 12.0)
	draw_circle(at + Vector2(0.0, -flask * 0.3), flask * 2.0, Color(0.03, 0.02, 0.03, 0.82))
	PotionView.draw_flask(self, at, flask, 0.0 if _potions == 0 else 1.0 - _potion_wait)
	var font: Font = ThemeDB.fallback_font
	if font == null:
		return
	var colour: Color = TEXT_COLOR if _potions > 0 else Color(0.55, 0.55, 0.6)
	var label: String = str(_potions)
	draw_string(font, at + Vector2(flask + 4.0, flask * 0.4) + Vector2(1.0, 1.0), label,
		HORIZONTAL_ALIGNMENT_LEFT, -1, 15, TEXT_SHADOW)
	draw_string(font, at + Vector2(flask + 4.0, flask * 0.4), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, colour)
	if potion_key != "":
		draw_string(font, at + Vector2(-flask * 0.9, flask * 2.3), "[%s]" % potion_key,
			HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(TEXT_COLOR, 0.75))


func _draw_label(centre: Vector2, radius: float) -> void:
	var font: Font = ThemeDB.fallback_font
	if font == null or radius < 18.0:
		return
	var text: String = "%d/%d" % [_current, _maximum]
	var font_size: int = clampi(roundi(radius * 0.34), 9, 16)
	var width: float = radius * 2.0
	var at := Vector2(centre.x - radius, centre.y + float(font_size) * 0.35)
	# Drawn twice: the orb's fill colour is close enough to the text that a
	# plain label disappears at the waterline.
	draw_string(font, at + Vector2(1.0, 1.0), text,
		HORIZONTAL_ALIGNMENT_CENTER, width, font_size, TEXT_SHADOW)
	draw_string(font, at, text, HORIZONTAL_ALIGNMENT_CENTER, width, font_size, TEXT_COLOR)


func _full_colour() -> Color:
	return LIFE_FULL if kind == Kind.LIFE else MANA_FULL


func _empty_colour() -> Color:
	return LIFE_EMPTY if kind == Kind.LIFE else MANA_EMPTY
