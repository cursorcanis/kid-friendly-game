class_name KidStyle
extends RefCounted
## The storybook look shared by every screen of the kid-safe copy (2026-12-04,
## the owner: "a completely kid friendly UI/UX"): the rounded Fredoka font,
## cream panels with a sunny border and a soft shadow, dark friendly ink, and
## bright accents. The start menu set the look; the in-game panels follow it.

const PANEL := Color(1.0, 0.98, 0.92, 0.97)
const BORDER := Color(1.0, 0.78, 0.30)
const INK := Color(0.20, 0.22, 0.38)
const INK_DIM := Color(0.40, 0.44, 0.58)
const HEADING := Color(0.28, 0.50, 0.92)
const WARN := Color(0.90, 0.36, 0.30)
const GOOD := Color(0.30, 0.66, 0.30)
const GOLD := Color(0.86, 0.56, 0.06)
const CELL := Color(0.88, 0.93, 1.0)
const CELL_EDGE := Color(0.66, 0.77, 0.94)
const ROW := Color(0.93, 0.96, 1.0)
const ROW_HOVER := Color(0.82, 0.90, 1.0)
const BUTTON := Color(0.36, 0.62, 0.96)
const BUTTON_HOVER := Color(0.46, 0.72, 1.0)

static var _font: Font = null


## Fredoka at a friendly semibold weight, or the engine font if it is missing.
static func font() -> Font:
	if _font == null:
		var base: FontFile = load("res://resources/fonts/Fredoka.ttf") as FontFile
		if base == null:
			return ThemeDB.fallback_font
		var variation := FontVariation.new()
		variation.base_font = base
		var tag: int = TextServerManager.get_primary_interface().name_to_tag("wght")
		variation.variation_opentype = {tag: 560}
		_font = variation
	return _font


## Makes Fredoka the font every `draw_string` and every Control falls back to.
## Called once at start-up, by the menu and by the game scene.
static func install() -> void:
	ThemeDB.fallback_font = font()


static func box(fill: Color, border: Color, radius: int = 22, width: int = 4,
		shadow: bool = true) -> StyleBoxFlat:
	var b := StyleBoxFlat.new()
	b.bg_color = fill
	b.border_color = border
	b.set_border_width_all(width)
	b.set_corner_radius_all(radius)
	b.anti_aliasing = true
	if shadow:
		b.shadow_color = Color(0.10, 0.15, 0.30, 0.22)
		b.shadow_size = 8
		b.shadow_offset = Vector2(0.0, 4.0)
	return b


## A cream panel with a sunny rounded border and a soft shadow.
static func panel(canvas: CanvasItem, rect: Rect2) -> void:
	canvas.draw_style_box(box(PANEL, BORDER), rect)


## Rounded, bright buttons for a Button node (the pause menu).
static func style_button(button: Button) -> void:
	button.add_theme_stylebox_override("normal", box(BUTTON, BUTTON.darkened(0.2), 18, 3, false))
	button.add_theme_stylebox_override("hover", box(BUTTON_HOVER, BUTTON.darkened(0.2), 18, 3, false))
	button.add_theme_stylebox_override("pressed", box(BUTTON.darkened(0.1), BUTTON.darkened(0.3), 18, 3, false))
	button.add_theme_color_override("font_color", Color.WHITE)
	button.add_theme_color_override("font_hover_color", Color.WHITE)
	button.add_theme_font_override("font", font())
	button.add_theme_font_size_override("font_size", 20)
