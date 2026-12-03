extends GutTest
## Cover: whether a tree or bush in front of a figure paints over it, so its
## outline is drawn through the foliage (2026-12-01).


## A 40x60 prop with an opaque 20x30 block in its middle and air around it.
func _bush(top_left: Vector2, foot_y: float) -> Cover.Occluder:
	var image := Image.create(40, 60, false, Image.FORMAT_RGBA8)
	image.fill(Color(0, 0, 0, 0))
	image.fill_rect(Rect2i(10, 15, 20, 30), Color(0.2, 0.5, 0.2, 1.0))
	return Cover.Occluder.new(image, top_left, foot_y)


func test_a_figure_behind_painted_leaves_is_covered() -> void:
	# The block spans world x 10..30, y 15..45; a 40 px figure standing at
	# (20, 50) has its waist and chest inside it.
	var bushes: Array[Cover.Occluder] = [_bush(Vector2.ZERO, 60.0)]
	assert_true(Cover.is_covered(Vector2(20.0, 50.0), 40.0, bushes))


func test_the_air_round_a_tree_hides_nothing() -> void:
	var bushes: Array[Cover.Occluder] = [_bush(Vector2.ZERO, 60.0)]
	# Inside the prop's box but left of its painted block.
	assert_false(Cover.is_covered(Vector2(3.0, 50.0), 12.0, bushes))


func test_a_prop_behind_the_figure_never_covers_it() -> void:
	# The bush's foot is above the figure's: it was painted first.
	var bushes: Array[Cover.Occluder] = [_bush(Vector2.ZERO, 40.0)]
	assert_false(Cover.is_covered(Vector2(20.0, 50.0), 40.0, bushes))


func test_a_figure_far_from_any_prop_is_not_covered() -> void:
	var bushes: Array[Cover.Occluder] = [_bush(Vector2.ZERO, 60.0)]
	assert_false(Cover.is_covered(Vector2(300.0, 300.0), 40.0, bushes))
