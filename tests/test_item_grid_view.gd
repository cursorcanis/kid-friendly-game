extends GutTest
## ItemGridView: how a painted item icon is fitted into its cells (2026-11-29).


func test_an_icon_fits_its_cells_without_stretching() -> void:
	var rect := Rect2(10.0, 20.0, 70.0, 106.0)
	var placed: Rect2 = ItemGridView.icon_rect(rect, Vector2(136.0, 204.0))
	assert_true(rect.encloses(placed), "the icon stays inside its cells")
	assert_almost_eq(placed.size.x / placed.size.y, 136.0 / 204.0, 0.01, "proportions kept")
	var wide: Rect2 = ItemGridView.icon_rect(rect, Vector2(200.0, 50.0))
	assert_almost_eq(wide.size.x / wide.size.y, 4.0, 0.01, "a wide picture is letterboxed, not squashed")
	assert_almost_eq(wide.get_center().y, rect.get_center().y, 0.01, "and centred")


func test_a_base_without_art_has_no_icon() -> void:
	var base := ItemBase.new()
	base.id = &"no_such_item_for_tests"
	assert_null(ItemGridView.icon_for(base), "falls back to the letter")
	assert_null(ItemGridView.icon_for(null))


## Every item the game can drop has a painted icon (owner, 2026-11-29). A base
## without one quietly falls back to its letter, so this is the only thing that
## notices a new base added without art -- make one with tools/make_icon.py.
func test_every_item_base_has_an_icon() -> void:
	var missing: Array[String] = []
	for base: ItemBase in LootTables.bases().bases:
		if ItemGridView.icon_for(base) == null:
			missing.append(String(base.id))
	assert_eq(missing, [] as Array[String], "bases with no icon in resources/icons/items/")
