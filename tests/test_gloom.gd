extends GutTest
## The darkness overlay's one piece of arithmetic: which parts of the screen the
## falloff texture does not cover, and therefore have to be filled flat.
##
## Getting this wrong is not subtle on screen — a missed band is a bright stripe
## down the edge of the window — but it is invisible in a headless test unless
## something asserts it, and the whole point of `_surrounding` being static is
## that something can.

const SCREEN := Rect2(Vector2.ZERO, Vector2(1280.0, 720.0))


## The bands plus the covered part must account for the screen exactly, with no
## overlaps. Area is the cheap way to say that.
func _assert_tiles_the_screen(patch: Rect2, message: String) -> void:
	var bands: Array[Rect2] = GloomView._surrounding(SCREEN, patch)
	var covered: Rect2 = patch.intersection(SCREEN)
	var total: float = covered.size.x * covered.size.y
	for band: Rect2 in bands:
		total += band.size.x * band.size.y
		assert_almost_eq(band.intersection(patch).size.x * band.intersection(patch).size.y,
			0.0, 0.001, "%s: a band overlaps the lit patch" % message)
	assert_almost_eq(total, SCREEN.size.x * SCREEN.size.y, 0.001,
		"%s: the bands and the patch do not add up to the screen" % message)


func test_a_patch_covering_the_screen_needs_no_bands() -> void:
	var bands: Array[Rect2] = GloomView._surrounding(
		SCREEN, Rect2(Vector2(-200.0, -200.0), Vector2(2000.0, 1200.0)))
	assert_eq(bands.size(), 0,
		"a patch larger than the screen still asked for a flat fill")


func test_a_patch_in_the_middle_is_surrounded_on_four_sides() -> void:
	var patch := Rect2(Vector2(400.0, 200.0), Vector2(400.0, 300.0))
	assert_eq(GloomView._surrounding(SCREEN, patch).size(), 4,
		"a patch clear of every edge should need four bands")
	_assert_tiles_the_screen(patch, "centred patch")


## The player near a corner: the patch hangs off two edges, so two bands.
func test_a_patch_against_a_corner_needs_two_bands() -> void:
	var patch := Rect2(Vector2(-100.0, -100.0), Vector2(500.0, 400.0))
	assert_eq(GloomView._surrounding(SCREEN, patch).size(), 2,
		"a patch overhanging two edges should need two bands")
	_assert_tiles_the_screen(patch, "corner patch")


## Nothing lit at all — the whole screen is past the falloff and must be filled,
## not left bright.
func test_a_patch_entirely_off_screen_fills_everything() -> void:
	var bands: Array[Rect2] = GloomView._surrounding(
		SCREEN, Rect2(Vector2(5000.0, 5000.0), Vector2(100.0, 100.0)))
	assert_eq(bands.size(), 1, "an off-screen patch should fill the screen flat")
	assert_eq(bands[0], SCREEN, "the fill should be the whole screen")


func test_a_patch_touching_one_edge_leaves_three_bands() -> void:
	var patch := Rect2(Vector2(-50.0, 200.0), Vector2(300.0, 300.0))
	assert_eq(GloomView._surrounding(SCREEN, patch).size(), 3,
		"a patch overhanging one edge should need three bands")
	_assert_tiles_the_screen(patch, "left-edge patch")


## Swept across the window, the bands must always tile it — this is the case
## that actually happens, since the patch follows the player everywhere.
func test_the_bands_tile_the_screen_wherever_the_player_stands() -> void:
	for x: int in range(-600, 1900, 250):
		for y: int in range(-400, 1200, 250):
			var patch := Rect2(Vector2(float(x), float(y)), Vector2(600.0, 600.0))
			_assert_tiles_the_screen(patch, "patch at %d,%d" % [x, y])
