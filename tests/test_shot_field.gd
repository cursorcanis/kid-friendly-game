extends GutTest
## ShotField: the picture of a ranged hit. Presentation only -- see its header.


func test_only_a_long_reach_counts_as_ranged() -> void:
	var table: MonsterTable = load("res://resources/monsters/monster_table.tres") as MonsterTable
	var ranged: Array[String] = []
	for def: MonsterDef in table.monsters:
		var spec := AttackSpec.new(1, 2, def.damage_type, 30, def.attack_range)
		if ShotField.is_ranged(spec):
			ranged.append(String(def.id))
	ranged.sort()
	var want: Array[String] = ["barbed_slinger", "fen_warlock", "pale_chanter"]
	assert_eq(ranged, want, "the three ranged monsters throw something; nothing else does")
	assert_false(ShotField.is_ranged(null))


func test_a_shot_flies_from_one_end_to_the_other_and_is_then_gone() -> void:
	var field := ShotField.new()
	field.launch(Vector2(0, 0), Vector2(310, 0), Damage.Type.COLD)
	assert_eq(field.shots.size(), 1)
	var shot: ShotField.Shot = field.shots[0]
	assert_almost_eq(shot.lifetime, 0.5, 0.001, "310 px at 620 px/s")
	assert_almost_eq(shot.head().x, 0.0, 0.001)
	field.advance(0.25)
	assert_almost_eq(shot.head().x, 155.0, 0.001)
	assert_lte(shot.tail().x, shot.head().x)
	field.advance(0.3)
	assert_eq(field.shots.size(), 0, "arrived, so no longer drawn")


func test_a_point_blank_shot_still_lasts_long_enough_to_see() -> void:
	var field := ShotField.new()
	field.launch(Vector2.ZERO, Vector2(4, 0), Damage.Type.FIRE)
	assert_almost_eq(field.shots[0].lifetime, ShotField.MIN_LIFETIME, 0.001)


func test_a_stone_is_lobbed_and_a_bolt_of_cold_flies_straight() -> void:
	var stone := ShotField.Shot.new(Vector2.ZERO, Vector2(200, 0), Damage.Type.PHYSICAL)
	var cold := ShotField.Shot.new(Vector2.ZERO, Vector2(200, 0), Damage.Type.COLD)
	assert_lt(stone.point_at(0.5).y, -1.0, "up is negative y")
	assert_almost_eq(cold.point_at(0.5).y, 0.0, 0.001)
	assert_almost_eq(stone.point_at(1.0).y, 0.0, 0.001, "and lands on the target")


func test_lightning_does_not_travel() -> void:
	var near := ShotField.Shot.new(Vector2.ZERO, Vector2(50, 0), Damage.Type.LIGHTNING)
	var far := ShotField.Shot.new(Vector2.ZERO, Vector2(900, 0), Damage.Type.LIGHTNING)
	assert_true(near.is_bolt())
	assert_almost_eq(near.lifetime, far.lifetime, 0.001)


func test_every_damage_type_has_a_colour() -> void:
	assert_eq(ShotField.COLOURS.size(), Damage.TYPE_COUNT)


func test_every_shot_but_lightning_names_its_painted_art() -> void:
	assert_eq(ShotField.ART_IDS.size(), Damage.Type.size(), "one art id per damage type")
	assert_eq(ShotField.ART_IDS[Damage.Type.LIGHTNING], &"", "lightning stays a drawn bolt")
	for type: int in [Damage.Type.PHYSICAL, Damage.Type.FIRE, Damage.Type.COLD, Damage.Type.POISON]:
		assert_ne(ShotField.ART_IDS[type], &"", "damage type %d has painted art" % type)


func test_a_bolt_of_fire_points_where_it_flies() -> void:
	var shot := ShotField.Shot.new(Vector2.ZERO, Vector2(0.0, 300.0), Damage.Type.FIRE)
	shot.age = shot.lifetime * 0.5
	assert_almost_eq(shot.angle(), PI / 2.0, 0.01, "flying straight down the screen points down")
	var left := ShotField.Shot.new(Vector2.ZERO, Vector2(-300.0, 0.0), Damage.Type.COLD)
	left.age = left.lifetime * 0.5
	assert_almost_eq(absf(left.angle()), PI, 0.01, "flying left points left")


func test_a_stone_tumbles() -> void:
	var shot := ShotField.Shot.new(Vector2.ZERO, Vector2(300.0, 0.0), Damage.Type.PHYSICAL)
	var first: float = shot.angle()
	shot.age += 0.05
	assert_ne(shot.angle(), first, "a thrown stone turns over as it flies")
