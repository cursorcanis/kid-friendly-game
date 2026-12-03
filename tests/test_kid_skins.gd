extends GutTest
## KidSkins: while the Squire is played no grotesque monster is drawn as itself
## (owner, 2026-12-02).


func test_every_monster_has_a_stand_in_or_is_kept_on_purpose() -> void:
	var table: MonsterTable = load("res://resources/monsters/monster_table.tres") as MonsterTable
	for def: MonsterDef in table.monsters:
		var kept: bool = KidSkins.is_safe_as_is(def.id, KidSkins.CLASS_ID)
		var skinned: bool = KidSkins.sprite_id(def.id, KidSkins.CLASS_ID) != def.id
		assert_true(kept or skinned, "%s would be drawn as itself for the Squire" % def.id)


func test_every_stand_in_has_art() -> void:
	for key: Variant in KidSkins.SKINS:
		var skin: Array = KidSkins.SKINS[key]
		var id: StringName = skin[0]
		assert_not_null(ActorSprite.for_id(id), "stand-in %s has no sprite" % id)


func test_every_stand_in_walks_and_attacks_both_ways() -> void:
	for key: Variant in KidSkins.SKINS:
		var skin: Array = KidSkins.SKINS[key]
		var id: StringName = skin[0]
		var sprite: ActorSprite = ActorSprite.for_id(id)
		assert_not_null(sprite, "%s has no sprite" % id)
		if sprite == null:
			continue
		assert_not_null(sprite.back, "%s back view" % id)
		assert_not_null(sprite.front_walk, "%s front walk" % id)
		assert_not_null(sprite.back_walk, "%s back walk" % id)
		assert_not_null(sprite.front_attack, "%s front attack" % id)
		assert_not_null(sprite.back_attack, "%s back attack" % id)


func test_bones_are_hidden_only_for_the_squire() -> void:
	assert_true(KidSkins.hides_prop(&"desert_bones", &"squire"))
	assert_false(KidSkins.hides_prop(&"desert_scrub", &"squire"))
