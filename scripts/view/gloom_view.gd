class_name GloomView
extends Control
## The dark the fires are pushing back: everything far from the player fades
## towards black.
##
## A screen-space `Control` rather than a world-space node, and the first child
## of the HUD layer so it darkens the dungeon and the actors in it but never the
## panels on top. Living in screen space means it needs no camera zoom
## arithmetic — but it is still centred on the *player*, not on the middle of
## the window, because the camera smooths and the two are not the same point
## while anything is moving.

## How dark it gets at the far edge. Full black would make a dungeon
## unnavigable; this is a mood, not a fog-of-war.
const DARKNESS: float = 0.18  # the kid-safe copy: a whisper of shade, not a crypt (2026-12-04)

## Outdoors it is day (2026-11-14): the dark at the edge of the screen is a
## haze, not the dark of a crypt. Read off the floor kind each frame.
const DAYLIGHT_DARKNESS: float = 0.08

## Screen pixels from the player at which the dark reaches full strength. Beyond
## this the screen is filled flat, so the value is a real limit rather than a
## hint.
const FALLOFF_PX: float = 520.0

## Fraction of the falloff that stays completely clear. Without a clear centre
## the player character itself sits in shadow, which reads as a bug.
const CLEAR_FRACTION: float = 0.34

const TEXTURE_SIZE: int = 256

var _world: World = null
var _ramp: GradientTexture2D = null


func _ready() -> void:
	# Never eat a click. A full-screen Control that takes input is a character
	# that will not walk anywhere, and the cause is invisible on screen.
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ramp = _build_ramp()


func bind(world: World) -> void:
	_world = world
	queue_redraw()


func _process(_delta: float) -> void:
	if _world != null:
		queue_redraw()


func _draw() -> void:
	if _world == null or _ramp == null:
		return
	var screen: Rect2 = Rect2(Vector2.ZERO, size)
	var centre: Vector2 = get_viewport().get_canvas_transform() \
		* Iso.tile_to_world_f(_world.player.pos)
	var span := Vector2(FALLOFF_PX, FALLOFF_PX)
	var patch := Rect2(centre - span, span * 2.0)

	# The ramp is built at full DARKNESS; outdoors the whole of it is scaled down
	# by the modulate, edge and fill alike.
	var depth: float = darkness_for(_world.level)
	var scale: float = depth / DARKNESS
	draw_texture_rect(_ramp, patch, false, Color(1.0, 1.0, 1.0, scale))
	# The ramp only covers `patch`. Everything outside it is past the falloff and
	# so is fully dark — filled flat rather than left bright, which is what a
	# player walking towards the edge of the window would otherwise see.
	for band: Rect2 in _surrounding(screen, patch):
		draw_rect(band, Color(0.0, 0.0, 0.0, depth))


## How dark the edge of the screen gets on this floor.
static func darkness_for(level: Level) -> float:
	return DAYLIGHT_DARKNESS if level != null and level.is_outdoors() else DARKNESS


## The parts of `outer` not covered by `inner`, as up to four rectangles. Empty
## ones are dropped, so a patch larger than the screen produces nothing.
static func _surrounding(outer: Rect2, inner: Rect2) -> Array[Rect2]:
	var clipped: Rect2 = inner.intersection(outer)
	if clipped.size.x <= 0.0 or clipped.size.y <= 0.0:
		return [outer] as Array[Rect2]

	var bands: Array[Rect2] = []
	var top: float = clipped.position.y - outer.position.y
	if top > 0.0:
		bands.append(Rect2(outer.position, Vector2(outer.size.x, top)))
	var bottom: float = outer.end.y - clipped.end.y
	if bottom > 0.0:
		bands.append(Rect2(Vector2(outer.position.x, clipped.end.y),
			Vector2(outer.size.x, bottom)))
	var left: float = clipped.position.x - outer.position.x
	if left > 0.0:
		bands.append(Rect2(Vector2(outer.position.x, clipped.position.y),
			Vector2(left, clipped.size.y)))
	var right: float = outer.end.x - clipped.end.x
	if right > 0.0:
		bands.append(Rect2(Vector2(clipped.end.x, clipped.position.y),
			Vector2(right, clipped.size.y)))
	return bands


## Clear in the middle, dark at the rim. Drawn with ordinary alpha blending, so
## the colour is the darkness itself rather than a light being added.
func _build_ramp() -> GradientTexture2D:
	var ramp := Gradient.new()
	ramp.offsets = PackedFloat32Array([CLEAR_FRACTION, 1.0])
	ramp.colors = PackedColorArray([
		Color(0.0, 0.0, 0.0, 0.0),
		Color(0.0, 0.0, 0.0, DARKNESS),
	])
	var texture := GradientTexture2D.new()
	texture.gradient = ramp
	texture.fill = GradientTexture2D.FILL_RADIAL
	texture.fill_from = Vector2(0.5, 0.5)
	texture.fill_to = Vector2(1.0, 0.5)
	texture.width = TEXTURE_SIZE
	texture.height = TEXTURE_SIZE
	return texture
