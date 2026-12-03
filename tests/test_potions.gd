extends GutTest
## Healing draughts (2026-11-16): the belt, the drink, the drop, the trader, the
## save, and what a respawn gives back.


func _hero_at(fraction: float) -> Hero:
	var world: World = World.create_dungeon(1337, 1, &"squire")
	var hero: Hero = world.player
	hero.stats.life = roundi(float(hero.stats.max_life) * fraction)
	return hero


func test_a_new_character_carries_the_starting_belt() -> void:
	var world: World = World.create_game(1337, &"squire")
	assert_eq(world.player.potions, Hero.POTIONS_START)
	assert_lte(Hero.POTIONS_START, Hero.POTIONS_MAX)


func test_a_draught_heals_its_share_and_starts_the_cooldown() -> void:
	var hero: Hero = _hero_at(0.2)
	var before: int = hero.stats.life
	var healed: int = hero.drink_potion()
	assert_eq(healed, roundi(float(hero.stats.max_life) * Hero.POTION_HEAL_FRACTION))
	assert_eq(hero.stats.life, before + healed)
	assert_eq(hero.potions, Hero.POTIONS_START - 1)
	assert_eq(hero.drink_potion(), 0, "a second draught inside the cooldown")
	assert_eq(hero.potions, Hero.POTIONS_START - 1, "and it was not spent")


func test_the_cooldown_runs_out_with_the_ticks() -> void:
	var hero: Hero = _hero_at(0.1)
	var _first: int = hero.drink_potion()
	for _i: int in range(Hero.POTION_COOLDOWN_TICKS):
		hero.tick_resources()
	assert_eq(hero.potion_cooldown(), 0)
	assert_gt(hero.drink_potion(), 0)


func test_a_draught_is_not_wasted_on_a_full_pool_or_an_empty_belt() -> void:
	var full: Hero = _hero_at(1.0)
	assert_eq(full.drink_potion(), 0)
	assert_eq(full.potions, Hero.POTIONS_START)
	var dry: Hero = _hero_at(0.3)
	dry.potions = 0
	assert_eq(dry.drink_potion(), 0)


func test_healing_stops_at_the_top_of_the_pool() -> void:
	var hero: Hero = _hero_at(0.9)
	var healed: int = hero.drink_potion()
	assert_eq(hero.stats.life, hero.stats.max_life)
	assert_lt(healed, roundi(float(hero.stats.max_life) * Hero.POTION_HEAL_FRACTION))


func test_the_belt_holds_no_more_than_its_maximum() -> void:
	var hero: Hero = _hero_at(1.0)
	assert_eq(hero.add_potions(10), Hero.POTIONS_MAX - Hero.POTIONS_START)
	assert_eq(hero.potions, Hero.POTIONS_MAX)


func test_walking_over_a_draught_picks_it_up_unless_the_belt_is_full() -> void:
	var world: World = World.create_dungeon(1337, 1, &"squire")
	var here: Vector2i = world.player.tile()
	world.ground.append(GroundItem.of_potion(here, world.tick))
	world.step()
	assert_eq(world.player.potions, Hero.POTIONS_START + 1)
	world.player.potions = Hero.POTIONS_MAX
	world.ground.append(GroundItem.of_potion(here, world.tick))
	world.step()
	assert_eq(world.ground.size(), 1, "a full belt leaves it lying there")


func test_monsters_drop_draughts_and_the_stream_is_unchanged() -> void:
	# The draught reads the gold roll's miss, so the drops that are not
	# draughts must be the ones the same seed always gave.
	var world: World = World.create_dungeon(7, 3, &"squire")
	var monster: Monster = world.living_monsters()[0]
	var draughts: int = 0
	var golds: int = 0
	for i: int in range(2000):
		var rng := Rng.new(1000 + i)
		for drop: GroundItem in DropRoller.roll_drops(monster, world.bases, world.affixes, rng, 0):
			if drop.is_potion():
				draughts += 1
			elif drop.is_gold():
				golds += 1
	var expect: float = 2000.0 * DropRoller.POTION_CHANCE * maxf(monster.loot_bonus, 0.0)
	assert_almost_eq(float(draughts), expect, expect * 0.35, "about POTION_CHANCE of kills")
	assert_almost_eq(float(golds), 2000.0 * DropRoller.GOLD_CHANCE, 90.0, "gold drops as before")


func test_a_draught_on_the_floor_says_what_it_is() -> void:
	var drop: GroundItem = GroundItem.of_potion(Vector2i(3, 3), 0)
	assert_true(drop.is_potion())
	assert_false(drop.is_gold())
	assert_eq(drop.label(), "Healing draught")


func test_the_trader_sells_draughts_for_gold_up_to_a_full_belt() -> void:
	var hero: Hero = _hero_at(1.0)
	var vendor := Vendor.new()
	hero.gold = Vendor.POTION_PRICE - 1
	assert_ne(vendor.sell_potion(hero), "", "too poor")
	hero.gold = Vendor.POTION_PRICE * 10
	assert_eq(vendor.sell_potion(hero), "")
	assert_eq(hero.potions, Hero.POTIONS_START + 1)
	assert_eq(hero.gold, Vendor.POTION_PRICE * 9)
	hero.potions = Hero.POTIONS_MAX
	assert_ne(vendor.sell_potion(hero), "", "the belt is full")


func test_the_belt_survives_a_save_and_reload() -> void:
	var world: World = World.create_game(1337, &"squire")
	world.player.potions = 5
	var restored: World = SaveGame.restore(SaveGame.save_to_dict(world))
	assert_eq(restored.player.potions, 5)
	var old: Dictionary = SaveGame.save_to_dict(world)
	var character: Dictionary = old["character"]
	character.erase("potions")
	var from_before: World = SaveGame.restore(old)
	assert_eq(from_before.player.potions, Hero.POTIONS_START, "a save from before draughts")


func test_drinking_is_bound_to_r() -> void:
	assert_true(InputMap.has_action("drink_potion"))
	assert_eq(OptionsPanel.key_label("drink_potion"), "R")
