class_name Ornate
extends RefCounted
## The shell's ornament: plates with cut corners, gilt trim, dividers and a
## serif face, drawn immediate-mode on any CanvasItem (2026-11-15).
##
## The owner asked for a title screen that is "clean and ornate" and belongs to
## the painted game rather than being square boxes. ARPG_SPEC.md section 1
## still rules out third-party UI art, so the ornament is geometry: nothing here
## loads a file. Static and stateless, so any panel can adopt the same look by
## calling it, and the shapes are testable without a scene.

const GILT := Color(0.86, 0.69, 0.33)
const GILT_BRIGHT := Color(1.0, 0.86, 0.50)
const GILT_DIM := Color(0.46, 0.37, 0.20)
const IRON := Color(0.30, 0.28, 0.30)
const PLATE := Color(0.085, 0.075, 0.078, 0.94)
const PLATE_LIT := Color(0.16, 0.125, 0.085, 0.96)
const INK := Color(0.93, 0.89, 0.80)
const INK_DIM := Color(0.62, 0.58, 0.52)

## Serif faces that ship with Windows, macOS and most Linux desktops, tried in
## order; the engine's own font if none is installed. A system font is not an
## asset in the repository, which keeps section 1's rule.
const SERIF_NAMES: Array[String] = ["Palatino Linotype", "Book Antiqua", "Georgia",
	"Cambria", "Times New Roman", "DejaVu Serif", "serif"]

static var _serif: Font = null


static func serif() -> Font:
	if _serif == null:
		var face := SystemFont.new()
		face.font_names = PackedStringArray(SERIF_NAMES)
		face.antialiasing = TextServer.FONT_ANTIALIASING_GRAY
		_serif = face
	return _serif


## The outline of `rect` with each corner cut off at 45 degrees, `cut` pixels
## along each edge. Eight points, clockwise from the top-left cut.
static func cut_corners(rect: Rect2, cut: float) -> PackedVector2Array:
	var c: float = minf(cut, minf(rect.size.x, rect.size.y) * 0.5)
	var a: Vector2 = rect.position
	var b: Vector2 = rect.end
	return PackedVector2Array([
		Vector2(a.x + c, a.y), Vector2(b.x - c, a.y), Vector2(b.x, a.y + c), Vector2(b.x, b.y - c),
		Vector2(b.x - c, b.y), Vector2(a.x + c, b.y), Vector2(a.x, b.y - c), Vector2(a.x, a.y + c),
	])


## A filled plate with cut corners, a trim line, a fainter line inset from it,
## and a small lozenge set into each corner.
static func plate(canvas: CanvasItem, rect: Rect2, fill: Color, trim: Color, cut: float = 10.0,
		width: float = 1.5) -> void:
	var outline: PackedVector2Array = cut_corners(rect, cut)
	canvas.draw_colored_polygon(outline, fill)
	_closed(canvas, outline, trim, width)
	var inner: Rect2 = rect.grow(-4.0)
	if inner.size.x > cut * 2.0 and inner.size.y > cut * 2.0:
		_closed(canvas, cut_corners(inner, cut - 1.5), Color(trim, trim.a * 0.32), 1.0)
	var half: float = cut * 0.5
	for corner: Vector2 in [rect.position + Vector2(half, half), Vector2(rect.end.x - half, rect.position.y + half),
			rect.end - Vector2(half, half), Vector2(rect.position.x + half, rect.end.y - half)]:
		lozenge(canvas, corner, cut * 0.26, trim)


static func _closed(canvas: CanvasItem, points: PackedVector2Array, colour: Color, width: float) -> void:
	var loop: PackedVector2Array = points.duplicate()
	loop.append(points[0])
	canvas.draw_polyline(loop, colour, width, true)


static func lozenge(canvas: CanvasItem, centre: Vector2, radius: float, colour: Color) -> void:
	canvas.draw_colored_polygon(PackedVector2Array([
		centre + Vector2(0.0, -radius), centre + Vector2(radius, 0.0),
		centre + Vector2(0.0, radius), centre + Vector2(-radius, 0.0)]), colour)


## A rule that thins toward both ends, with a lozenge at its centre flanked by
## two smaller ones.
static func divider(canvas: CanvasItem, centre: Vector2, width: float, colour: Color) -> void:
	var half: float = width * 0.5
	var clear := Color(colour, 0.0)
	for side: float in [-1.0, 1.0]:
		var near: Vector2 = centre + Vector2(side * 16.0, 0.0)
		var far: Vector2 = centre + Vector2(side * half, 0.0)
		canvas.draw_polyline_colors(PackedVector2Array([near, far]), PackedColorArray([colour, clear]), 1.5, true)
		lozenge(canvas, centre + Vector2(side * 11.0, 0.0), 2.2, colour)
	lozenge(canvas, centre, 4.5, colour)


## Text centred on `centre.x` with its baseline at `centre.y`, over a soft drop
## shadow so it holds against a busy background.
static func text(canvas: CanvasItem, font: Font, centre: Vector2, label: String, size: int,
		colour: Color, spacing: int = 0) -> void:
	var shown: String = label if spacing <= 0 else spaced(label, spacing)
	var width: float = font.get_string_size(shown, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	var at := Vector2(centre.x - width * 0.5, centre.y)
	canvas.draw_string(font, at + Vector2(0.0, 2.0), shown, HORIZONTAL_ALIGNMENT_LEFT, -1, size,
		Color(0.0, 0.0, 0.0, 0.6 * colour.a))
	canvas.draw_string(font, at, shown, HORIZONTAL_ALIGNMENT_LEFT, -1, size, colour)


## Letter-spacing for a title: thin spaces between the letters, wider between
## words. Fonts here are used through draw_string, which has no tracking.
static func spaced(label: String, gaps: int) -> String:
	var gap: String = " ".repeat(gaps)
	var out: String = ""
	for i: int in range(label.length()):
		out += label[i]
		if i < label.length() - 1:
			out += gap
	return out
