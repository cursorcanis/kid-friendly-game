class_name AmbienceView
extends Node2D
## The pools of light the fires on a floor throw onto it.
##
## Sits between `WorldView` and `EntityView` so the light lands on the floor and
## actors stand in it rather than under it. Where the lights are and how they
## flicker is `LightField`'s problem, which is Node-free and tested; this node
## does nothing but paint what it is told.
##
## Additive, via a `CanvasItemMaterial` built in code rather than saved in the
## scene, so the blend mode lives next to the drawing that depends on it.

## Peak brightness of a pool at its centre. Deliberately low: this is meant to
## warm the floor, not to blow it out. Additive blending is unforgiving — twice
## this and the tiles under a brazier go white.
const STRENGTH: float = 0.32

## Resolution of the falloff texture. It is a smooth radial ramp with no detail
## in it, so 128 is already more than the screen can show at any pool size.
const TEXTURE_SIZE: int = 128

## Where the ramp has fallen to half. Below 0.5 the pool reads as a hard disc
## with a rim; above it there is no pool at all, just a general lift.
const HALF_LIGHT: float = 0.42

## Peak brightness of the pale pool an awake creature carries. Below the fires:
## it is there to put floor behind a dark shape, not to light the room.
const STIR_STRENGTH: float = 0.24

var _field: LightField = null
var _world: World = null
## How far each source's flare has risen, 1.0 at rest; index-aligned with
## `_field.sources`.
var _kindle: PackedFloat32Array = PackedFloat32Array()
## How far each creature's own pool has risen, 0 to 1. A monster stays in here
## while its pool fades, so a kill dims rather than blinks out.
var _stir: Dictionary[Monster, float] = {}
var _pool: GradientTexture2D = null
var _time: float = 0.0


func _ready() -> void:
	var blend := CanvasItemMaterial.new()
	blend.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	material = blend
	_pool = _build_pool()


## Called on every floor change, alongside `WorldView.bind_level`.
func bind_level(level: Level) -> void:
	_field = LightField.for_level(level)
	_kindle.resize(_field.sources.size())
	_kindle.fill(1.0)
	_stir.clear()
	queue_redraw()


## The world whose creatures stir the light. Optional: without it the fires
## burn as they always did.
func bind_world(world: World) -> void:
	_world = world
	_stir.clear()


func _process(delta: float) -> void:
	if _field == null or _field.sources.is_empty():
		return
	# Only the flicker changes between frames, but it changes every frame, so
	# there is no cheaper redraw policy available here.
	_time += delta
	_step_stir(delta)
	queue_redraw()


## Raises the light round whatever is awake and lets it fall behind them.
func _step_stir(delta: float) -> void:
	if _world == null:
		return
	var awake: Array[Vector2] = []
	for monster: Monster in _world.living_monsters():
		if monster.state != Monster.State.IDLE:
			awake.append(monster.pos)
			if not _stir.has(monster):
				_stir[monster] = 0.0
	for i: int in range(_kindle.size()):
		# A flare spans KINDLE, not 0..1, so it is scaled to take as long as a pool.
		_kindle[i] = LightField.ease(_kindle[i], _field.kindled(i, awake), delta * LightField.KINDLE)
	for monster: Monster in _stir.keys():
		var lit: bool = monster.is_alive() and monster.state != Monster.State.IDLE
		var level: float = LightField.ease(_stir[monster], 1.0 if lit else 0.0, delta)
		if level <= 0.0 and not lit:
			_stir.erase(monster)
		else:
			_stir[monster] = level


func _draw() -> void:
	if _field == null or _pool == null:
		return
	for i: int in range(_field.sources.size()):
		var source: LightField.Source = _field.sources[i]
		var centre: Vector2 = Iso.tile_to_world_f(source.tile)
		# A radius in tiles becomes an ellipse on screen with its vertical axis
		# halved, matching the 2:1 tile — the same convention
		# `EntityView._draw_telegraph` uses to outline a ground area, so a pool
		# and a boss's danger ring of the same stated radius cover the same
		# ground.
		var half_width: float = source.radius * float(Iso.TILE_W) * 0.5
		var half_height: float = half_width * 0.5
		var size := Vector2(half_width * 2.0, half_height * 2.0)
		var tint: Color = source.colour
		tint.a = STRENGTH * _field.flicker(i, _time) * (_kindle[i] if i < _kindle.size() else 1.0)
		draw_texture_rect(_pool, Rect2(centre - size * 0.5, size), false, tint)
	_draw_stirred()


## A pale pool under each awake creature, nearest the player first.
func _draw_stirred() -> void:
	if _world == null or _stir.is_empty():
		return
	var at: Array[Vector2] = []
	var level_at: Dictionary[Vector2, float] = {}
	for monster: Monster in _stir:
		at.append(monster.pos)
		var seen: float = level_at[monster.pos] if level_at.has(monster.pos) else 0.0
		level_at[monster.pos] = maxf(_stir[monster], seen)
	var half_width: float = LightField.STIR_RADIUS * float(Iso.TILE_W) * 0.5
	var size := Vector2(half_width * 2.0, half_width)
	for tile: Vector2 in LightField.nearest(at, _world.player.pos):
		var tint: Color = LightField.STIR
		tint.a = STIR_STRENGTH * level_at[tile]
		draw_texture_rect(_pool, Rect2(Iso.tile_to_world_f(tile) - size * 0.5, size), false, tint)


## A white radial ramp, opaque at the centre and gone at the rim. The colour of
## a light is applied as a modulate at draw time, so one texture serves them all.
func _build_pool() -> GradientTexture2D:
	var ramp := Gradient.new()
	ramp.offsets = PackedFloat32Array([0.0, HALF_LIGHT, 1.0])
	ramp.colors = PackedColorArray([
		Color(1.0, 1.0, 1.0, 1.0),
		Color(1.0, 1.0, 1.0, 0.5),
		Color(1.0, 1.0, 1.0, 0.0),
	])
	var texture := GradientTexture2D.new()
	texture.gradient = ramp
	texture.fill = GradientTexture2D.FILL_RADIAL
	texture.fill_from = Vector2(0.5, 0.5)
	texture.fill_to = Vector2(1.0, 0.5)
	texture.width = TEXTURE_SIZE
	texture.height = TEXTURE_SIZE
	return texture
