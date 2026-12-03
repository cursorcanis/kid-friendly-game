extends GutTest
## The skill bar. ARPG_SPEC.md section 4.8's "hotbar with skill cooldowns".
##
## The bar only had one thing to say while the Warden had one button. It gained
## a second when the Warden gained a kit: the three actives differ by reach, and
## `World.use_skill` refuses out of range *silently*, so a bar that looks ready
## while the key does nothing is the whole failure this covers.


func _table() -> ClassTable:
	return ClassTables.table()


## A Warden with all three actives allocated, in table order — so slot 0 is the
## cleave, slot 1 the finisher, slot 2 the reaching skill.
func _warden() -> Hero:
	var hero := Hero.new(Vector2i.ZERO)
	var table: ClassTable = _table()
	hero.set_class(table.find_class(&"squire"), table)
	for skill: Skill in table.skills_for(&"squire"):
		if skill.is_active() and hero.skills.rank_of(skill.id) == 0:
			hero.skills.grant(skill)
	return hero


func _bar(hero: Hero) -> Hotbar:
	var bar := Hotbar.new()
	add_child_autofree(bar)
	bar.bind(hero)
	return bar


func _slot(bar: Hotbar, index: int) -> HotbarSlot:
	return bar.get_child(index) as HotbarSlot


func test_the_bar_has_a_square_for_every_slot_the_hero_offers() -> void:
	var bar: Hotbar = _bar(_warden())
	assert_eq(bar.get_child_count(), Hero.HOTBAR_SLOTS,
		"the bar and the hero disagree on how many slots there are")


func test_the_wardens_kit_reaches_the_bar() -> void:
	# The state the Warden could not get to before it had more than one active.
	var hero: Hero = _warden()
	var bar: Hotbar = _bar(hero)
	var named: Array[String] = []
	for index: int in range(Hero.HOTBAR_SLOTS):
		var skill: Skill = hero.hotbar_skill(index)
		if skill != null:
			named.append(skill.display_name)
	assert_eq(named.size(), 3, "the Warden should fill three of the four squares")
	assert_true(named.has("Big Swing"), "the cleave is missing from the bar")
	assert_true(named.has("Stomp Stomp"), "the reaching skill is missing from the bar")
	assert_true(named.has("Mighty Bonk"), "the finisher is missing from the bar")
	assert_eq(bar.get_child_count(), Hero.HOTBAR_SLOTS, "the bar changed size")


func test_nothing_targeted_leaves_every_square_alone() -> void:
	# A bar that reads "far" while the player walks an empty room is noise, and
	# the question has not been asked until something is targeted.
	var bar: Hotbar = _bar(_warden())
	bar.refresh(-1.0)
	for index: int in range(Hero.HOTBAR_SLOTS):
		assert_false(_slot(bar, index).shows_out_of_reach(),
			"slot %d claimed the target was far with nothing targeted" % index)


func test_a_square_says_far_only_when_its_own_skill_cannot_reach() -> void:
	var hero: Hero = _warden()
	var bar: Hotbar = _bar(hero)
	var reaching: Skill = _table().find_skill(&"s_stomp_stomp")
	var cleave: Skill = _table().find_skill(&"s_big_swing")

	# Between the two reaches: the cleave cannot get there and Tremor can, which
	# is the entire point of having both.
	var between: float = (cleave.range_tiles + reaching.range_tiles) * 0.5
	bar.refresh(between)
	for index: int in range(Hero.HOTBAR_SLOTS):
		var skill: Skill = hero.hotbar_skill(index)
		if skill == null:
			continue
		assert_eq(_slot(bar, index).shows_out_of_reach(), between > skill.range_tiles,
			"%s reported the wrong reach at %.1f tiles" % [skill.display_name, between])


func test_walking_closer_clears_the_marker() -> void:
	# The marker has to come back off, or it is a permanent decoration.
	var hero: Hero = _warden()
	var bar: Hotbar = _bar(hero)
	var cleave: Skill = _table().find_skill(&"s_big_swing")

	bar.refresh(cleave.range_tiles + 2.0)
	assert_true(_slot(bar, 0).shows_out_of_reach(), "the cleave should not reach that far")
	bar.refresh(cleave.range_tiles)
	assert_false(_slot(bar, 0).shows_out_of_reach(),
		"a target exactly at reach should be reachable")


func test_the_bar_agrees_with_what_the_key_press_will_do() -> void:
	# The bar and World.use_skill must not be able to disagree: one greys the
	# square and the other refuses the cast, and a player believes the square.
	var hero: Hero = _warden()
	var bar: Hotbar = _bar(hero)
	var grid := TileGrid.new(20, 20, TileGrid.Cell.FLOOR)
	var world := World.new(4242, grid, Vector2i(5, 5))
	world.add_monster(Monster.make_shambler(Vector2i(9, 5)))
	var monster: Monster = world.monsters[0]
	monster.stats = Stats.new(100000)
	monster.aggro_radius = 0.0

	var distance: float = world.player.pos.distance_to(monster.pos)
	world.player.skills.reset()
	for skill: Skill in _table().skills_for(&"squire"):
		if skill.is_active():
			world.player.skills.grant(skill)
	bar.bind(world.player)
	bar.refresh(distance)

	for index: int in range(Hero.HOTBAR_SLOTS):
		var skill: Skill = world.player.hotbar_skill(index)
		if skill == null:
			continue
		assert_true(world.player.select_slot(index), "slot %d refused to arm" % index)
		var refused_by_reach: bool = _slot(bar, index).shows_out_of_reach()
		var cast: bool = world.use_skill(monster)
		assert_eq(cast, not refused_by_reach,
			"%s: the bar said %s and the cast said %s" % [
				skill.display_name,
				"far" if refused_by_reach else "ready",
				"landed" if cast else "refused"])
