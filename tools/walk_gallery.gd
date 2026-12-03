extends Node2D
## Painted figures walking up and down fixed lanes, drawn by the game's own code
## (`EntityView.paint_sprite`, `ActorSprite`, `Gait`) at the game's scale, but
## with no simulation behind them. For reviewing walk loops.
##
##   godot --path . res://tools/walk_gallery.tscn
##   godot --path . res://tools/walk_gallery.tscn --write-movie out/f.png --fixed-fps 30 --quit-after 300
##
## Each lane goes down the screen and back up it, so each figure shows its front
## view (south-east, mirrored for south-west) and then its back. A view with a
## walk loop plays the loop; a view without one bobs and squashes on its still,
## which is how it looks in the game too. A real floor cannot be relied on for
## this: monsters walk wherever the player is, and walking up the screen shows
## a view that may have no loop.
##
## Space toggles 1x / 2x.
##
## `-- --compass` walks each figure round a square of tiles instead, so it shows
## all four facings in turn: south-east, south-west, north-west, north-east.
## There are two painted views per figure (front and back); the west-facing
## half of the compass is the same two mirrored.

## id and speed in tiles a second (the class and monster tables'). Every lane
## runs along +x: down the screen to the right, showing the front, then back up
## to the left, showing the back mirrored.
const FIGURES: Array = [
	[&"warden", 4.3], [&"kestrel", 5.1], [&"emberwright", 4.5],
	[&"husk_shambler", 2.6], [&"bilewretch", 2.9], [&"barbed_slinger", 2.8],
	[&"mireling", 3.2], [&"fen_warlock", 2.5], [&"gravehound", 3.0],
	[&"pale_chanter", 2.4], [&"hollow_sovereign", 2.7], [&"ashmaw", 2.9],
]
const COLUMNS: int = 6
const LANE_TILES: float = 3.0
## Between lanes across the screen, and between the two rows down it, in tiles.
const LANE_GAP: float = 3.0
const ROW_GAP: float = 5.5
const FLOOR_A: Color = Color(0.17, 0.18, 0.22)
const FLOOR_B: Color = Color(0.20, 0.21, 0.26)
const SHADOW: Color = Color(0, 0, 0, 0.35)

class Walker:
	var sprite: ActorSprite
	var gait: Gait = Gait.new()
	var speed: float
	var dir: Vector2
	var start: Vector2
	var t: float = 0.0
	var pos: Vector2
	var facing: Vector2 = Vector2.ZERO


## Tile-space legs of the --compass square, in order.
const COMPASS: Array[Vector2] = [Vector2(1, 0), Vector2(0, 1), Vector2(-1, 0), Vector2(0, -1)]
const CORNER_PAUSE: float = 0.5

var _walkers: Array[Walker] = []
var _camera: Camera2D
var _compass: bool = false


func _ready() -> void:
	_compass = OS.get_cmdline_user_args().has("--compass")
	RenderingServer.set_default_clear_color(Color(0.08, 0.08, 0.1))
	for i: int in range(FIGURES.size()):
		var row: Array = FIGURES[i]
		var id: StringName = row[0]
		var w := Walker.new()
		w.sprite = ActorSprite.for_id(id)
		if w.sprite == null:
			push_error("no art for %s" % id)
			continue
		w.speed = row[1]
		w.dir = Vector2(1, 0)
		# Lanes sit side by side across the screen -- (1, -1) is screen-horizontal
		# on the iso grid -- in rows down it along (1, 1).
		var col: int = i % COLUMNS
		var r: int = floori(float(i) / float(COLUMNS))
		w.start = Vector2(col, -col) * LANE_GAP + Vector2(r, r) * ROW_GAP
		w.pos = w.start
		_walkers.append(w)
	_camera = Camera2D.new()
	add_child(_camera)
	var last: float = float(COLUMNS - 1)
	var rows: float = floorf(float(FIGURES.size() - 1) / float(COLUMNS))
	var mid: Vector2 = Vector2(last, -last) * LANE_GAP * 0.5 + Vector2(rows, rows) * ROW_GAP * 0.5
	_camera.position = Iso.tile_to_world_f(mid + Vector2(LANE_TILES * 0.5, 0.0)) + Vector2(0, -30)


func _unhandled_input(event: InputEvent) -> void:
	var key: InputEventKey = event as InputEventKey
	if key != null and key.pressed and key.physical_keycode == KEY_SPACE:
		_camera.zoom = Vector2.ONE * (1.0 if _camera.zoom.x > 1.5 else 2.0)


func _process(delta: float) -> void:
	for w: Walker in _walkers:
		# Out along the lane and back, with a short stand at each end so the
		# still and the start of the loop can both be seen.
		var leg: float = LANE_TILES / w.speed
		var cycle: float = 4.0 * (leg + CORNER_PAUSE) if _compass else 2.0 * leg + 1.6
		w.t = fposmod(w.t + delta, cycle)
		var along: float = 0.0
		if w.t < leg:
			along = w.t / leg
		elif w.t < leg + 0.8:
			along = 1.0
		elif w.t < 2.0 * leg + 0.8:
			along = 1.0 - (w.t - leg - 0.8) / leg
		var pos: Vector2 = w.start + w.dir * LANE_TILES * along
		if _compass:
			pos = _compass_pos(w)
		var moved: Vector2 = Iso.tile_to_world_f(pos) - Iso.tile_to_world_f(w.pos)
		w.facing = moved if moved.length_squared() > 0.0 else Vector2.ZERO
		w.pos = pos
		w.gait.observe(pos, delta)
	queue_redraw()


## Where a figure is on its square: four legs with a short stand at each corner.
func _compass_pos(w: Walker) -> Vector2:
	var leg: float = LANE_TILES / w.speed
	var step: float = leg + CORNER_PAUSE
	var side: int = int(w.t / step) % 4
	var along: float = minf((w.t - float(side) * step) / leg, 1.0)
	var corner: Vector2 = w.start
	for i: int in range(side):
		corner += COMPASS[i] * LANE_TILES
	return corner + COMPASS[side] * LANE_TILES * along


func _draw() -> void:
	var hw: float = Iso.TILE_W * 0.5
	var hh: float = Iso.TILE_H * 0.5
	for x: int in range(-12, 30):
		for y: int in range(-24, 18):
			var c: Vector2 = Iso.tile_to_world_f(Vector2(x, y))
			draw_colored_polygon(PackedVector2Array([c + Vector2(0, -hh), c + Vector2(hw, 0),
				c + Vector2(0, hh), c + Vector2(-hw, 0)]), FLOOR_A if (x + y) % 2 == 0 else FLOOR_B)
	var order: Array[Walker] = _walkers.duplicate()
	order.sort_custom(func(a: Walker, b: Walker) -> bool:
		return Iso.tile_to_world_f(a.pos).y < Iso.tile_to_world_f(b.pos).y)
	for w: Walker in order:
		var ground: Vector2 = Iso.tile_to_world_f(w.pos)
		draw_set_transform(ground, 0.0, Vector2(1.0, 0.5))
		draw_circle(Vector2.ZERO, 14.0 * w.gait.shadow_scale(), SHADOW)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		EntityView.paint_sprite(self, w.sprite, ground, w.gait, w.facing, Color.WHITE)
