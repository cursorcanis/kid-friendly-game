class_name ActorSprite
extends RefCounted
## Painted art for one figure -- the player or a monster -- in place of its
## capsule. See ART_PIPELINE.md: the "cheap route", one painted south-east view
## mirrored for the west-facing half of the compass, plus an optional north-east
## view for walking away, all moved by the same `Gait` that moves the capsule.
##
## Node-free, like `Gait`: which art an id has and which way a figure faces are
## decided here, in arithmetic a headless test can assert, and `EntityView` is
## left to paint the result. One instance per actor, because facing is per actor;
## the textures themselves are shared through Godot's resource cache.

## How much of `Gait.squash()` a painted figure takes. The capsule's full 10%
## reads as weight landing on a ball; on a painted figure it reads as rubber.
const SQUASH_SHARE: float = 0.35

## How much ground one walk loop covers, in multiples of the figure's height on
## screen. The loops are two steps long; a stride of about half a body height a
## step is a walk rather than a run. Scaling to height is what keeps a 32 px
## mireling from taking a 92 px boss's strides.
const LOOP_HEIGHTS: float = 1.0

## Screen pixels in one tile of travel along either iso axis: the length of
## (TILE_W / 2, TILE_H / 2).
const PIXELS_PER_TILE: float = 35.78

## A walk loop shows once the gait is at least this far blended in, so a figure
## that starts or stops does not flash one frame of stride.
const WALK_SHOWS_AT: float = 0.5

static var _table: SpriteTable = null
static var _table_loaded: bool = false

var front: Texture2D
var front_feet: Vector2 = Vector2.ZERO
## The north-east view, mirrored for north-west. Null until that art exists, and
## then a figure walking away keeps showing its front.
var back: Texture2D = null
var back_feet: Vector2 = Vector2.ZERO

## Walk loops per view, each a strip of equal frames (see `SpriteTable`). Null
## when that view has none, and the view then walks on its still with the gait's
## bob and squash, as before.
var front_walk: Texture2D = null
var front_walk_feet: Vector2 = Vector2.ZERO
var front_walk_frames: int = 0
## Ground one loop covers, in body heights (`LOOP_HEIGHTS` unless the table says).
## A loop measured off its own feet gets its own figure, or it slides
## (2026-12-05: the Squire's loop of two short steps covers 0.65).
var front_walk_loop: float = LOOP_HEIGHTS
var back_walk: Texture2D = null
var back_walk_feet: Vector2 = Vector2.ZERO
var back_walk_frames: int = 0
var back_walk_loop: float = LOOP_HEIGHTS

## Attack strips per view: one strike, from rest back to rest, played once per
## swing and stretched to fit it (see `pose`). Null when the view has none, and
## the figure then swings on whatever it would otherwise show.
var front_attack: Texture2D = null
var front_attack_feet: Vector2 = Vector2.ZERO
var front_attack_frames: int = 0
var back_attack: Texture2D = null
var back_attack_feet: Vector2 = Vector2.ZERO
var back_attack_frames: int = 0

## Which frame of the current view's loop or strike is showing, or -1 for the
## still. Set by `pose()` once a frame, read by everything below.
var frame: int = -1
## True when `frame` indexes the attack strip rather than the walk loop.
var striking: bool = false

## Which way the figure currently faces. Kept between frames, because an actor
## standing still has no direction of travel and must not snap back to south-east.
var mirrored: bool = false
var away: bool = false

## Separate west-facing art (`front_w` / `back_w` in the table), shown unmirrored
## when the figure faces west. Null for figures that mirror their east view, which
## is every figure but the Squire: mirroring moves a sword to the wrong hand
## (2026-12-05, the owner). Its own `front`/`back` hold the west views.
var west: ActorSprite = null

## Art facing the camera (`front_s` in the table), shown unmirrored when the
## figure walks straight down the screen. Null for every figure but the Squire,
## whose diagonal views read as walking at an angle there (2026-12-07, the owner).
var south: ActorSprite = null
## True while the last direction of travel was within `STRAIGHT_SLANT` of straight
## down. Kept between frames like the other facings.
var facing_south: bool = false
## Art facing straight away (`back_n`), the same for walking straight up.
var north: ActorSprite = null
var facing_north: bool = false

## How far an up or down direction may lean sideways, against its up-down share,
## and still count as straight. An iso diagonal leans 2 : 1, a move along a tile
## diagonal 0 : 1, so anything under 1 separates them with room either side.
const STRAIGHT_SLANT: float = 0.6

## How far a direction must lean sideways, against its up-down share, before
## the figure turns round, so walking nearly straight up or down does not
## flicker between the two mirrors.
const TURN_SLANT: float = 0.35


## The table `tools/make_sprite.py` writes, or an empty one when it is missing.
static func table() -> SpriteTable:
	if not _table_loaded:
		_table_loaded = true
		if ResourceLoader.exists(SpriteTable.PATH):
			_table = load(SpriteTable.PATH) as SpriteTable
	return _table


## The art for a class id or monster id, or null when there is none (or its file
## is missing), in which case the caller draws the capsule.
static func for_id(id: StringName) -> ActorSprite:
	var art: SpriteTable = table()
	if art == null or not art.entries.has(id):
		return null
	var raw: Variant = art.entries[id]
	if not raw is Dictionary:
		return null
	var entry: Dictionary = raw
	var sprite := ActorSprite.new()
	if not _read_view(entry, "front", sprite, false):
		return null
	var _has_back: bool = _read_view(entry, "back", sprite, true)
	if entry.has("front_w"):
		var west_art := ActorSprite.new()
		if _read_view(entry, "front_w", west_art, false):
			var _has_west_back: bool = _read_view(entry, "back_w", west_art, true)
			sprite.west = west_art
	if entry.has("front_s"):
		var south_art := ActorSprite.new()
		if _read_view(entry, "front_s", south_art, false):
			sprite.south = south_art
	if entry.has("back_n"):
		var north_art := ActorSprite.new()
		if _read_view(entry, "back_n", north_art, false):
			sprite.north = north_art
	return sprite


# Through typed locals: unsafe_* is an error in this project, so a Variant out of
# the table's Dictionary cannot be used directly.
static func _read_view(entry: Dictionary, key: String, into: ActorSprite, is_back: bool) -> bool:
	if not entry.has(key):
		return false
	var raw: Variant = entry[key]
	if not raw is Dictionary:
		return false
	var view: Dictionary = raw
	var raw_path: Variant = view.get("path", "")
	var raw_feet: Variant = view.get("feet", Vector2.ZERO)
	if not raw_path is String or not raw_feet is Vector2:
		return false
	var path: String = raw_path
	var anchor: Vector2 = raw_feet
	if not ResourceLoader.exists(path):
		return false
	var art: Texture2D = load(path) as Texture2D
	if art == null:
		return false
	if is_back:
		into.back = art
		into.back_feet = anchor
	else:
		into.front = art
		into.front_feet = anchor
	_read_strip(view, "walk", into, is_back)
	_read_strip(view, "attack", into, is_back)
	return true


static func _read_strip(view: Dictionary, key: String, into: ActorSprite, is_back: bool) -> void:
	var raw: Variant = view.get(key, null)
	if not raw is Dictionary:
		return
	var walk: Dictionary = raw
	var raw_path: Variant = walk.get("path", "")
	var raw_feet: Variant = walk.get("feet", Vector2.ZERO)
	var raw_frames: Variant = walk.get("frames", 0)
	if not raw_path is String or not raw_feet is Vector2 or not raw_frames is int:
		return
	var path: String = raw_path
	var frames: int = raw_frames
	if frames < 1 or not ResourceLoader.exists(path):
		return
	var art: Texture2D = load(path) as Texture2D
	if art == null:
		return
	var feet_at: Vector2 = raw_feet
	var raw_loop: Variant = walk.get("loop", LOOP_HEIGHTS)
	var loop: float = LOOP_HEIGHTS
	if raw_loop is float:
		loop = raw_loop
	elif raw_loop is int:
		var whole: int = raw_loop
		loop = float(whole)
	if key == "attack":
		if is_back:
			into.back_attack = art
			into.back_attack_feet = feet_at
			into.back_attack_frames = frames
		else:
			into.front_attack = art
			into.front_attack_feet = feet_at
			into.front_attack_frames = frames
	elif is_back:
		into.back_walk = art
		into.back_walk_feet = feet_at
		into.back_walk_frames = frames
		into.back_walk_loop = loop
	else:
		into.front_walk = art
		into.front_walk_feet = feet_at
		into.front_walk_frames = frames
		into.front_walk_loop = loop


## Turns the figure towards a screen-space direction of travel. A zero vector
## (standing still) keeps the last facing. Purely vertical motion keeps the
## current mirror, and so does nearly vertical motion (`TURN_SLANT`), so walking
## up or down the screen does not flicker.
func face(direction: Vector2) -> void:
	if direction.length_squared() < 0.000001:
		return
	if absf(direction.x) > 0.0001 and absf(direction.x) >= TURN_SLANT * absf(direction.y):
		mirrored = direction.x < 0.0
	if absf(direction.y) > 0.0001:
		away = direction.y < 0.0
	facing_south = direction.y > 0.0 and absf(direction.x) < STRAIGHT_SLANT * direction.y
	facing_north = direction.y < 0.0 and absf(direction.x) < STRAIGHT_SLANT * -direction.y
	if west != null:
		west.mirrored = mirrored
		west.away = away


## The art being shown: the camera-facing view when the figure walks straight
## down and has one, else the west views when it faces west and has them
## (keeping the east back view for walking away when there is no west one).
func _view() -> ActorSprite:
	if south != null and facing_south:
		return south
	if north != null and facing_north:
		return north
	if west != null and mirrored and (not away or west.back != null or back == null):
		return west
	return self


func _showing_back() -> bool:
	return away and back != null


func _walk() -> Texture2D:
	return back_walk if _showing_back() else front_walk


func _walk_frames() -> int:
	return back_walk_frames if _showing_back() else front_walk_frames


func _attack() -> Texture2D:
	return back_attack if _showing_back() else front_attack


func _strip_frames() -> int:
	if striking:
		return back_attack_frames if _showing_back() else front_attack_frames
	return _walk_frames()


## Picks the frame for this draw. `swing` is how far through the current swing
## the figure is, 0 to 1, or negative when it is not swinging: a swing plays the
## view's attack strip once across its length, whatever the legs are doing,
## because the strike is what the player asked for. Otherwise the frame comes
## from how far the gait has walked. Call after `face()`, since the strips belong
## to the view being shown. A view with neither, or a figure standing still,
## shows its still (`frame` -1).
func pose(gait: Gait, swing: float = -1.0) -> void:
	if _view() != self:
		_view().pose(gait, swing)
		return
	frame = -1
	striking = false
	if swing >= 0.0 and swing < 1.0 and _attack() != null:
		striking = true
		frame = mini(_strip_frames() - 1, floori(swing * float(_strip_frames())))
		return
	if _walk() == null or gait.stride < WALK_SHOWS_AT:
		return
	var loop_tiles: float = maxf(1.0, (back_feet if _showing_back() else front_feet).y) \
		* (back_walk_loop if _showing_back() else front_walk_loop) / PIXELS_PER_TILE
	var n: int = _walk_frames()
	frame = mini(n - 1, floori(fposmod(gait.distance / loop_tiles, 1.0) * float(n)))


## True while a painted walk or strike frame is showing. Either carries its own
## motion, so the caller leaves out the gait's bob and squash.
func walking() -> bool:
	if _view() != self:
		return _view().walking()
	return frame >= 0


## The texture to draw for the current facing.
func texture() -> Texture2D:
	if _view() != self:
		return _view().texture()
	if striking:
		return _attack()
	if walking():
		return _walk()
	return back if _showing_back() else front


## The part of `texture()` to draw: one frame of a walk strip, or all of a still.
func region() -> Rect2:
	if _view() != self:
		return _view().region()
	var art: Texture2D = texture()
	var size: Vector2 = art.get_size()
	if not walking():
		return Rect2(Vector2.ZERO, size)
	var width: float = floorf(size.x / float(_strip_frames()))
	return Rect2(Vector2(width * float(frame), 0.0), Vector2(width, size.y))


## Where the feet of the current view are, in its own pixels.
func feet() -> Vector2:
	if _view() != self:
		return _view().feet()
	if striking:
		return back_attack_feet if _showing_back() else front_attack_feet
	if walking():
		return back_walk_feet if _showing_back() else front_walk_feet
	return back_feet if _showing_back() else front_feet


## Where the texture's top-left corner goes, relative to the ground point, before
## mirroring and squash. The art is drawn about its feet so both stay planted.
func offset() -> Vector2:
	return -feet()


## How far above the ground the figure's head reaches, for placing bars and pips.
## Always the still's, so the bars do not ride the loop up and down.
func height() -> float:
	if _view() != self:
		return _view().height()
	return back_feet.y if _showing_back() else front_feet.y


## The scale to draw with: the mirror on x, and a share of the gait's squash.
func draw_scale(squash: Vector2) -> Vector2:
	var s: Vector2 = Vector2.ONE if walking() else Vector2.ONE.lerp(squash, SQUASH_SHARE)
	return Vector2(-s.x if mirrored and _view() == self else s.x, s.y)
