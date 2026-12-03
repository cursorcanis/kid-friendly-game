extends GutTest
## The affix and item-base data tables, and item generation.
## ARPG_SPEC.md sections 3, 4.5 and 4.6.


func _affixes() -> AffixTable:
	return LootTables.affixes()


func _bases() -> ItemBaseTable:
	return LootTables.bases()


# --- the data tables load and are internally consistent ----------------------
#
# The .tres files store enums as raw integers, so a mistyped stat loads happily
# and silently modifies the wrong thing. These tests are the only thing standing
# between a typo and a mystery item.

func test_the_tables_load() -> void:
	assert_not_null(_affixes(), "affix table failed to load")
	assert_not_null(_bases(), "item base table failed to load")
	assert_gt(_affixes().size(), 20, "affix pool is suspiciously small")
	assert_gt(_bases().size(), 10, "item base table is suspiciously small")


func test_every_affix_is_structurally_sane() -> void:
	var seen := {}
	for affix: Affix in _affixes().affixes:
		assert_not_null(affix, "null entry in the affix table")
		if affix == null:
			continue
		var label: String = str(affix.id)
		assert_ne(label, "", "an affix has no id")
		assert_false(seen.has(affix.id), "duplicate affix id %s" % label)
		seen[affix.id] = true
		assert_ne(str(affix.family), "", "%s has no family" % label)
		assert_ne(affix.name_fragment, "", "%s has no name fragment" % label)
		assert_lte(affix.roll_min, affix.roll_max, "%s has an inverted roll range" % label)
		assert_gt(affix.weight, 0, "%s has a non-positive weight" % label)
		assert_gte(affix.tier, 1, "%s has a tier below 1" % label)
		assert_gte(affix.item_level_requirement, 1, "%s has an ilvl below 1" % label)
		assert_lt(int(affix.stat), StatKey.COUNT, "%s has an out-of-range stat" % label)
		assert_gte(int(affix.stat), 0, "%s has a negative stat" % label)


## Every member of a family must agree on the stat it modifies and whether it is
## a prefix. This is what turns a mistyped stat integer into a failing test: the
## tiers of one family would no longer agree with each other.
func test_affix_families_agree_with_themselves() -> void:
	for family: StringName in _families():
		var members: Array[Affix] = _family_members(family)
		var first: Affix = members[0]
		for affix: Affix in members:
			assert_eq(int(affix.stat), int(first.stat),
				"%s modifies a different stat from the rest of family %s" % [
					affix.id, family])
			assert_eq(int(affix.kind), int(first.kind),
				"%s is a different kind from the rest of family %s" % [
					affix.id, family])


## Distinct non-legendary families, in table order. Built by scanning rather
## than with a Dictionary because a Dictionary read comes back as Variant, which
## the project's unsafe_* = error settings reject at the point of use.
func _families() -> Array[StringName]:
	var out: Array[StringName] = []
	for affix: Affix in _affixes().affixes:
		if affix == null or affix.legendary_only:
			continue
		if not out.has(affix.family):
			out.append(affix.family)
	return out


func _family_members(family: StringName) -> Array[Affix]:
	var out: Array[Affix] = []
	for affix: Affix in _affixes().affixes:
		if affix != null and not affix.legendary_only and affix.family == family:
			out.append(affix)
	return out


## Within a family, a higher tier must require a higher item level and roll
## bigger numbers. Otherwise deeper floors would hand out strictly worse gear.
func test_higher_affix_tiers_are_gated_deeper_and_roll_higher() -> void:
	for family: StringName in _families():
		var members: Array[Affix] = _family_members(family)
		members.sort_custom(func(a: Affix, b: Affix) -> bool: return a.tier < b.tier)
		for i: int in range(1, members.size()):
			var lower: Affix = members[i - 1]
			var higher: Affix = members[i]
			assert_gt(higher.item_level_requirement, lower.item_level_requirement,
				"%s (T%d) is not gated deeper than %s (T%d)" % [
					higher.id, higher.tier, lower.id, lower.tier])
			assert_gt(higher.roll_max, lower.roll_max,
				"%s (T%d) does not roll higher than %s (T%d)" % [
					higher.id, higher.tier, lower.id, lower.tier])


func test_legendary_powers_are_named_and_excluded_from_the_normal_pool() -> void:
	var legendaries: int = 0
	for affix: Affix in _affixes().affixes:
		if affix == null or not affix.legendary_only:
			continue
		legendaries += 1
		assert_ne(affix.unique_name, "",
			"legendary power %s has no unique name" % affix.id)
	assert_gt(legendaries, 0, "no legendary powers in the pool")

	# The ordinary pool must never surface one.
	var pool: Array[Affix] = _affixes().candidates(ItemSlot.Category.WEAPON, 99)
	var item := Item.new(_bases().find(&"notched_hatchet"), 99)
	for _i: int in range(200):
		var picked: Affix = LootGen._pick_weighted(pool, item, Rng.new(_i))
		if picked != null:
			assert_false(picked.legendary_only,
				"legendary power %s leaked into the ordinary pool" % picked.id)


## Section 4.5 lists ten equipment positions. If a slot has no base available at
## item level 1, that slot is unfillable on floor 1, which reads as a bug rather
## than as scarcity.
func test_every_equipment_position_can_be_filled_at_item_level_1() -> void:
	for i: int in range(Equipment.POSITION_COUNT):
		var position: Equipment.Position = i as Equipment.Position
		var slot: ItemSlot.Slot = Equipment.slot_for(position)
		var options: Array[ItemBase] = _bases().candidates_for_slot(slot, 1)
		assert_gt(options.size(), 0,
			"nothing can fill %s at item level 1" % Equipment.position_name(position))


func test_every_item_base_is_sane() -> void:
	var seen := {}
	for base: ItemBase in _bases().bases:
		assert_not_null(base, "null entry in the base table")
		if base == null:
			continue
		var label: String = str(base.id)
		assert_false(seen.has(base.id), "duplicate base id %s" % label)
		seen[base.id] = true
		assert_gt(base.grid_size.x, 0, "%s has no width" % label)
		assert_gt(base.grid_size.y, 0, "%s has no height" % label)
		assert_gt(base.base_value, 0, "%s is worth nothing" % label)
		if base.is_weapon():
			assert_gt(base.damage_max, 0, "weapon %s deals no damage" % label)
			assert_lte(base.damage_min, base.damage_max,
				"weapon %s has an inverted damage range" % label)
			assert_gt(base.attack_cooldown_ticks, 0,
				"weapon %s has a non-positive cooldown" % label)
		else:
			assert_eq(base.damage_max, 0, "non-weapon %s carries damage" % label)


# --- filtering ---------------------------------------------------------------

func test_affixes_are_filtered_by_category() -> void:
	var weapon_pool: Array[Affix] = _affixes().candidates(ItemSlot.Category.WEAPON, 99)
	var armour_pool: Array[Affix] = _affixes().candidates(ItemSlot.Category.ARMOUR, 99)
	for affix: Affix in weapon_pool:
		assert_true(affix.allows_category(ItemSlot.Category.WEAPON),
			"%s should not be in the weapon pool" % affix.id)
	for affix: Affix in armour_pool:
		assert_true(affix.allows_category(ItemSlot.Category.ARMOUR),
			"%s should not be in the armour pool" % affix.id)

	# Flat physical damage is weapon-only, so it separates the two pools.
	var jagged: Affix = _affixes().find(&"phys_1")
	assert_not_null(jagged, "expected a flat physical prefix in the pool")
	assert_true(weapon_pool.has(jagged), "weapon pool is missing weapon damage")
	assert_false(armour_pool.has(jagged), "armour pool contains weapon damage")


func test_affixes_are_gated_by_item_level() -> void:
	var shallow: Array[Affix] = _affixes().candidates(ItemSlot.Category.ARMOUR, 1)
	var deep: Array[Affix] = _affixes().candidates(ItemSlot.Category.ARMOUR, 30)
	assert_gt(deep.size(), shallow.size(), "deeper items should reach more affixes")
	for affix: Affix in shallow:
		assert_lte(affix.item_level_requirement, 1,
			"%s should not be reachable at item level 1" % affix.id)


func test_item_bases_are_gated_by_item_level() -> void:
	for base: ItemBase in _bases().candidates(1):
		assert_lte(base.min_item_level, 1, "%s should not drop at ilvl 1" % base.id)
	assert_gt(_bases().candidates(30).size(), _bases().candidates(1).size(),
		"deeper levels should reach more bases")


# --- generation --------------------------------------------------------------

func test_rarity_affix_counts_match_the_spec() -> void:
	var rng := Rng.new(11)
	var seen_rarities := {}
	for _i: int in range(4000):
		var item: Item = LootGen.roll_item(_bases(), _affixes(), 20, rng)
		assert_not_null(item, "generation returned null")
		if item == null:
			continue
		seen_rarities[item.rarity] = true
		match item.rarity:
			Item.Rarity.COMMON:
				assert_eq(item.affix_count(), 0, "a common rolled affixes")
			Item.Rarity.ENCHANTED:
				assert_between(item.affix_count(), LootGen.ENCHANTED_MIN, LootGen.ENCHANTED_MAX,
					"enchanted affix count out of spec")
			Item.Rarity.RARE:
				assert_between(item.affix_count(), LootGen.RARE_MIN, LootGen.RARE_MAX,
					"rare affix count out of spec")
			Item.Rarity.LEGENDARY:
				assert_not_null(item.legendary_power,
					"a legendary rolled without its special modifier")
				assert_between(item.affix_count(),
					LootGen.LEGENDARY_EXTRA_MIN + 1, LootGen.LEGENDARY_EXTRA_MAX + 1,
					"legendary affix count out of spec")

	assert_true(seen_rarities.has(Item.Rarity.COMMON), "never rolled a common")
	assert_true(seen_rarities.has(Item.Rarity.ENCHANTED), "never rolled an enchanted")
	assert_true(seen_rarities.has(Item.Rarity.RARE), "never rolled a rare")
	assert_true(seen_rarities.has(Item.Rarity.LEGENDARY), "never rolled a legendary")


## Two affixes from one family on one item would show as "+8 Armour" and
## "+44 Armour" on separate tooltip lines, which reads as a bug.
func test_an_item_never_rolls_two_affixes_from_one_family() -> void:
	var rng := Rng.new(77)
	for _i: int in range(3000):
		var item: Item = LootGen.roll_item(_bases(), _affixes(), 25, rng)
		if item == null:
			continue
		var families := {}
		for roll: AffixRoll in item.rolls:
			assert_false(families.has(roll.affix.family),
				"%s rolled family %s twice" % [item.display_name(), roll.affix.family])
			families[roll.affix.family] = true


func test_rolled_affixes_respect_the_items_own_level_and_category() -> void:
	var rng := Rng.new(303)
	for _i: int in range(2000):
		var item: Item = LootGen.roll_item(_bases(), _affixes(), 12, rng)
		if item == null:
			continue
		for roll: AffixRoll in item.rolls:
			assert_lte(roll.affix.item_level_requirement, item.item_level,
				"%s carries %s, which needs ilvl %d but the item is %d" % [
					item.display_name(), roll.affix.id,
					roll.affix.item_level_requirement, item.item_level])
			assert_true(roll.affix.allows_category(item.category()),
				"%s carries %s, which is not allowed on a %s" % [
					item.display_name(), roll.affix.id,
					ItemSlot.category_name(item.category())])


func test_rolled_values_land_inside_their_range() -> void:
	var rng := Rng.new(9)
	for _i: int in range(2000):
		var item: Item = LootGen.roll_item(_bases(), _affixes(), 18, rng)
		if item == null:
			continue
		for roll: AffixRoll in item.rolls:
			assert_between(roll.value, roll.affix.roll_min, roll.affix.roll_max,
				"%s rolled %f outside %f..%f" % [
					roll.affix.id, roll.value, roll.affix.roll_min, roll.affix.roll_max])
			assert_between(roll.quality(), 0.0, 1.0, "quality out of range")


## Section 3: the same seed must produce the same loot rolls.
func test_generation_is_reproducible() -> void:
	var a := Rng.new(2024)
	var b := Rng.new(2024)
	for _i: int in range(200):
		var first: Item = LootGen.roll_item(_bases(), _affixes(), 15, a)
		var second: Item = LootGen.roll_item(_bases(), _affixes(), 15, b)
		assert_eq(first.base.id, second.base.id, "base diverged")
		assert_eq(first.rarity, second.rarity, "rarity diverged")
		assert_eq(first.item_level, second.item_level, "item level diverged")
		assert_eq(first.affix_count(), second.affix_count(), "affix count diverged")
		for j: int in range(first.rolls.size()):
			assert_eq(first.rolls[j].affix.id, second.rolls[j].affix.id, "affix diverged")
			assert_eq(first.rolls[j].value, second.rolls[j].value, "rolled value diverged")


## Section 4.6: a rare monster's boosted loot roll has to actually bias rarity.
func test_luck_biases_rarity_upward() -> void:
	var plain: int = _count_better_than_common(1.0)
	var lucky: int = _count_better_than_common(4.0)
	assert_gt(lucky, plain,
		"luck 4.0 produced %d non-commons against %d at luck 1.0" % [lucky, plain])


func _count_better_than_common(luck: float) -> int:
	var rng := Rng.new(555)
	var count: int = 0
	for _i: int in range(3000):
		if LootGen.roll_rarity(rng, luck) != Item.Rarity.COMMON:
			count += 1
	return count


# --- item behaviour ----------------------------------------------------------

func test_item_level_tracks_the_area_level() -> void:
	var rng := Rng.new(4)
	for _i: int in range(500):
		var item: Item = LootGen.roll_item(_bases(), _affixes(), 10, rng)
		assert_between(item.item_level,
			10 - LootGen.ITEM_LEVEL_JITTER, 10 + LootGen.ITEM_LEVEL_JITTER,
			"item level drifted too far from the area level")


func test_item_names_use_a_prefix_and_a_suffix() -> void:
	var hatchet: ItemBase = _bases().find(&"notched_hatchet")
	var item := Item.new(hatchet, 20)
	item.rarity = Item.Rarity.RARE
	var jagged: Affix = _affixes().find(&"phys_1")
	var ox: Affix = _affixes().find(&"might_1")
	item.rolls.append(AffixRoll.new(jagged, 3.0))
	item.rolls.append(AffixRoll.new(ox, 4.0))

	var name: String = item.display_name()
	assert_string_contains(name, jagged.name_fragment)
	assert_string_contains(name, hatchet.display_name)
	assert_string_contains(name, ox.name_fragment)


func test_a_legendary_uses_its_unique_name() -> void:
	var rng := Rng.new(3)
	for _i: int in range(40000):
		var item: Item = LootGen.roll_item(_bases(), _affixes(), 25, rng, 6.0)
		if item == null or item.rarity != Item.Rarity.LEGENDARY:
			continue
		assert_eq(item.display_name(), item.legendary_power.affix.unique_name,
			"a legendary did not use its unique name")
		return
	fail_test("never rolled a legendary to inspect")


func test_rarer_items_are_worth_more() -> void:
	var base: ItemBase = _bases().find(&"copper_band")
	var common := Item.new(base, 10)
	var rare := Item.new(base, 10)
	rare.rarity = Item.Rarity.RARE
	var legendary := Item.new(base, 10)
	legendary.rarity = Item.Rarity.LEGENDARY
	assert_gt(rare.value(), common.value(), "a rare should be worth more than a common")
	assert_gt(legendary.value(), rare.value(), "a legendary should be worth more than a rare")


func test_weapon_damage_includes_flat_physical_affixes() -> void:
	var hatchet: ItemBase = _bases().find(&"notched_hatchet")
	var item := Item.new(hatchet, 10)
	var bare: Vector2i = item.damage_range()
	item.rolls.append(AffixRoll.new(_affixes().find(&"phys_1"), 4.0))
	var armed: Vector2i = item.damage_range()
	assert_eq(armed.x, bare.x + 4, "flat physical did not raise the minimum")
	assert_eq(armed.y, bare.y + 4, "flat physical did not raise the maximum")


func test_armour_base_value_is_part_of_the_items_mods() -> void:
	var cap: ItemBase = _bases().find(&"riveted_cap")
	var item := Item.new(cap, 1)
	assert_eq(item.mods().get_value(StatKey.Key.ARMOR), float(cap.armor),
		"base armour should be part of what wearing the item gives")
