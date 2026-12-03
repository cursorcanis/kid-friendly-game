class_name HotbarSlot
extends Control
## One square on the hotbar: the skill, the key that arms it, its mana cost, and
## how much of its cooldown is left.
##
## The cooldown is drawn as a dark wedge sweeping off the square, which is the
## one thing here that has to be custom-drawn — no built-in Control produces a
## radial sweep, and section 1 forbids downloading one. Everything about *where*
## the slot sits is the parent `HBoxContainer`'s business.

## Set by Hotbar when it builds the row. Which hotbar position this is, which
## fixes both the key label and the skill it shows.
var index: int = 0

const BG_EMPTY := Color(0.10, 0.10, 0.13, 0.85)
const BG_READY := Color(0.17, 0.17, 0.22, 0.92)
const BG_UNAFFORDABLE := Color(0.15, 0.11, 0.12, 0.92)
const SWEEP_COLOR := Color(0.02, 0.02, 0.03, 0.72)
const BORDER := Color(0.38, 0.36, 0.44)
const BORDER_ARMED := Color(0.98, 0.82, 0.35)
const NAME_COLOR := Color(0.90, 0.90, 0.95)
const KEY_COLOR := Color(0.72, 0.72, 0.80)
const COST_COLOR := Color(0.45, 0.62, 0.95)
const COST_SHORT := Color(0.92, 0.45, 0.42)
const COOLDOWN_COLOR := Color(0.98, 0.82, 0.35)

const SWEEP_SEGMENTS: int = 32
## Rounded corners (owner, 2026-11-28: "more rounded so that they look softer
## and more in tune with the rest of the UI"), for the slot and its key badges.
const CORNER_RADIUS: int = 10
const BADGE_RADIUS: int = 5
## Steps per rounded corner when the slot's outline is needed as a polygon.
const CORNER_STEPS: int = 6
const NAME_FONT_SIZE: int = 11
const BADGE_FONT_SIZE: int = 12
const KEY_BADGE_BG := Color(0.05, 0.05, 0.07, 0.95)
const KEY_BADGE_TEXT := Color(0.95, 0.95, 1.0)
const CAST_BADGE_BG := Color(0.35, 0.26, 0.06, 0.95)
const CAST_BADGE_TEXT := Color(1.0, 0.86, 0.45)

var _skill: Skill = null
var _armed: bool = false
var _cooldown_left: int = 0
var _cooldown_total: int = 1
var _affordable: bool = true
## False only when something *is* targeted and this skill cannot reach it. With
## nothing targeted every skill is in range, because the question has not been
## asked yet — a bar that reads "far" while the player walks an empty room is
## noise.
var _in_reach: bool = true


func _ready() -> void:
	# The bar is a readout, not a target: arming is done with the number keys,
	# which section 4.8 requires to exist anyway ("the game must be playable
	# without menus"). Ignoring the mouse also keeps the bar from swallowing a
	# click meant for the floor behind it.
	mouse_filter = Control.MOUSE_FILTER_IGNORE


## Reads everything this slot shows off the hero in one go, and redraws only if
## something actually changed.
func show_state(hero: Hero, target_distance: float = -1.0) -> void:
	var skill: Skill = hero.hotbar_skill(index)
	var armed: bool = hero.selected_slot == index and skill != null
	var left: int = hero.skill_cooldown_remaining(skill.id) if skill != null else 0
	var total: int = maxi(skill.cooldown_ticks, 1) if skill != null else 1
	var affordable: bool = skill == null or hero.mana >= skill.mana_cost
	var in_reach: bool = skill == null or target_distance < 0.0 \
		or hero.skill_reaches(skill, target_distance)

	if skill == _skill and armed == _armed and left == _cooldown_left \
			and total == _cooldown_total and affordable == _affordable \
			and in_reach == _in_reach:
		return
	_skill = skill
	_armed = armed
	_cooldown_left = left
	_cooldown_total = total
	_affordable = affordable
	_in_reach = in_reach
	queue_redraw()


## The key that arms this slot, read out of the InputMap rather than written
## here. The options panel learned the hard way that a hand-typed key label is a
## second source of truth for a binding, and that the two drift.
func key_label() -> String:
	return OptionsPanel.key_label("hotbar_%d" % (index + 1))


## Whether this square is currently telling the player the target is too far.
## Public for the same reason `key_label()` is: it is a fact about what the
## square shows, and reading the square's own answer is the only way a test
## cannot drift from what it draws.
func shows_out_of_reach() -> bool:
	return _skill != null and not _in_reach


func _draw() -> void:
	var rect := Rect2(Vector2.ZERO, size)
	draw_style_box(_box(_background(), Color.TRANSPARENT, 0, CORNER_RADIUS), rect)
	if _skill != null and _cooldown_left > 0:
		_draw_cooldown_sweep()
	draw_style_box(_box(Color.TRANSPARENT, BORDER_ARMED if _armed else BORDER, 2 if _armed else 1,
		CORNER_RADIUS), rect)

	var font: Font = ThemeDB.fallback_font
	if font == null:
		return
	_draw_key(font)
	if _skill == null:
		return
	_draw_name(font)
	_draw_cost_or_countdown(font)


func _background() -> Color:
	if _skill == null:
		return BG_EMPTY
	return BG_READY if _affordable and _in_reach else BG_UNAFFORDABLE


## A wedge covering the fraction of the cooldown still to run, sweeping
## clockwise from twelve o'clock so it empties the way a clock face does.
func _draw_cooldown_sweep() -> void:
	var remaining: float = clampf(
		float(_cooldown_left) / float(maxi(_cooldown_total, 1)), 0.0, 1.0)
	if remaining <= 0.0:
		return
	var centre: Vector2 = size * 0.5
	# The square's diagonal, so the wedge covers the corners rather than
	# inscribing a circle inside the slot and leaving them lit.
	var reach: float = size.length()

	var points := PackedVector2Array()
	points.append(centre)
	var start: float = -TAU * 0.25
	for i: int in range(SWEEP_SEGMENTS + 1):
		var t: float = float(i) / float(SWEEP_SEGMENTS)
		var angle: float = start + TAU * remaining * t
		points.append(centre + Vector2(cos(angle), sin(angle)) * reach)
	# Clipped to the rounded slot, or the wedge pokes out past its corners.
	for piece: PackedVector2Array in Geometry2D.intersect_polygons(points, rounded_outline(size, CORNER_RADIUS)):
		draw_colored_polygon(piece, SWEEP_COLOR)


## A rounded rectangle as a polygon, clockwise from the top-left corner's end.
static func rounded_outline(extent: Vector2, radius: float) -> PackedVector2Array:
	var r: float = minf(radius, minf(extent.x, extent.y) * 0.5)
	var centres: Array[Vector2] = [Vector2(extent.x - r, r), Vector2(extent.x - r, extent.y - r),
		Vector2(r, extent.y - r), Vector2(r, r)]
	var out := PackedVector2Array()
	for c: int in range(4):
		var start: float = -TAU * 0.25 + TAU * 0.25 * float(c)
		for i: int in range(CORNER_STEPS + 1):
			var angle: float = start + TAU * 0.25 * float(i) / float(CORNER_STEPS)
			out.append(centres[c] + Vector2(cos(angle), sin(angle)) * r)
	return out


static func _box(fill: Color, border: Color, width: int, radius: int) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = fill
	box.draw_center = fill.a > 0.0
	box.border_color = border
	box.set_border_width_all(width)
	box.set_corner_radius_all(radius)
	box.anti_aliasing = true
	return box


## The keys, made plain (owner, 2026-11-25: "show the skill keys on the
## hotbar"): the slot's own key in a badge on the top left, and on the armed
## slot the key that fires it (`use_skill`) in a gold badge on the top right.
func _draw_key(font: Font) -> void:
	# Set in from the corners, which are rounded now.
	_draw_badge(font, Vector2(4.0, 4.0), key_label(), KEY_BADGE_BG, KEY_BADGE_TEXT, false)
	if _armed and _skill != null:
		_draw_badge(font, Vector2(size.x - 4.0, 4.0), cast_key_label(), CAST_BADGE_BG, CAST_BADGE_TEXT, true)


## A small rounded box holding `text`, anchored by its top-left corner, or by
## its top-right one when `from_right`.
func _draw_badge(font: Font, corner: Vector2, text: String, bg: Color, ink: Color, from_right: bool) -> void:
	var w: float = font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, BADGE_FONT_SIZE).x + 8.0
	var box := Rect2(corner - Vector2(w if from_right else 0.0, 0.0), Vector2(w, 16.0))
	draw_style_box(_box(bg, Color(ink, 0.55), 1, BADGE_RADIUS), box)
	draw_string(font, box.position + Vector2(4.0, 13.0), text, HORIZONTAL_ALIGNMENT_LEFT, -1, BADGE_FONT_SIZE, ink)


## The key that casts the armed skill, as the options panel names it.
static func cast_key_label() -> String:
	return OptionsPanel.key_label("use_skill")


## The skill's name, wrapped across up to two lines rather than shortened.
##
## An earlier version abbreviated to initials as soon as the name overran, which
## turned "Cleaving Blow" into "CB" -- and a two-letter label in a square reads
## as a missing icon rather than as a name. Initials are still the last resort,
## for a single word too long to break.
func _draw_name(font: Font) -> void:
	var text: String = _skill.display_name
	var width: float = size.x - 6.0
	var longest: float = 0.0
	for word: String in text.split(" ", false):
		longest = maxf(longest, font.get_string_size(
			word, HORIZONTAL_ALIGNMENT_LEFT, -1, NAME_FONT_SIZE).x)
	if longest > width:
		# A single word too long to break. Clipped with an ellipsis rather than
		# reduced to initials: "Conflagration" became "C", which is a letter in
		# a box and tells the player nothing, where "Conflag." at least names
		# the skill they are looking at.
		text = _clip_to_width(font, text, width)

	# Two lines at most: a third would collide with the cost line below.
	draw_multiline_string(font, Vector2(3.0, size.y * 0.45), text,
		HORIZONTAL_ALIGNMENT_CENTER, width, NAME_FONT_SIZE, 2, NAME_COLOR)


## Longest prefix of `text` that fits in `width`, with an ellipsis. Measured
## rather than estimated from character count, because the fallback font is
## proportional and "Illume" and "Wraith" are not the same width.
func _clip_to_width(font: Font, text: String, width: float) -> String:
	for length: int in range(text.length(), 1, -1):
		var candidate: String = text.substr(0, length) + "."
		if font.get_string_size(candidate, HORIZONTAL_ALIGNMENT_LEFT, -1,
				NAME_FONT_SIZE).x <= width:
			return candidate
	return text.substr(0, 1)


## The countdown while it is running, "far" when the target is out of reach, the
## mana cost otherwise. One line, so they are ordered by which one the player has
## to fix first: a cooldown outlasts walking closer, and walking closer is free
## where mana is not.
##
## A word rather than the reach in tiles, because a number in this corner already
## means mana — "5.2" here would read as a cost.
func _draw_cost_or_countdown(font: Font) -> void:
	var at := Vector2(4.0, size.y - 5.0)
	if _cooldown_left > 0:
		var seconds: float = float(_cooldown_left) / float(World.TICK_RATE)
		draw_string(font, at, "%.1fs" % seconds,
			HORIZONTAL_ALIGNMENT_CENTER, size.x - 8.0, 11, COOLDOWN_COLOR)
		return
	if not _in_reach:
		draw_string(font, at, "far",
			HORIZONTAL_ALIGNMENT_CENTER, size.x - 8.0, 11, COST_SHORT)
		return
	if _skill.mana_cost <= 0:
		return
	draw_string(font, at, "%d mana" % _skill.mana_cost,
		HORIZONTAL_ALIGNMENT_CENTER, size.x - 8.0, 11,
		COST_COLOR if _affordable else COST_SHORT)
