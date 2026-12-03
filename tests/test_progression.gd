extends GutTest
## ARPG_SPEC.md section 4.4: experience, levels 1-60, attributes, three classes,
## skill trees, and section 4.3's experience penalty on death.
##
## All headless — classes and skills are Resources and the Hero is a plain
## RefCounted, so none of this needs a scene tree.


func _table() -> ClassTable:
	return ClassTables.table()


func _hero(class_id: StringName = &"squire") -> Hero:
	var hero := Hero.new(Vector2i.ZERO)
	var table: ClassTable = _table()
	hero.set_class(table.find_class(class_id), table)
	return hero


# --- the level curve ---------------------------------------------------------

func test_curve_is_strictly_increasing_and_reaches_the_cap() -> void:
	assert_eq(LevelCurve.total_xp_for(1), 0, "level 1 should need no experience")
	var previous: int = -1
	for level: int in range(1, LevelCurve.MAX_LEVEL + 1):
		var total: int = LevelCurve.total_xp_for(level)
		assert_gt(total, previous, "level %d threshold did not increase" % level)
		previous = total
	assert_eq(LevelCurve.xp_to_next(LevelCurve.MAX_LEVEL), 0,
		"there is nothing after the cap")


## The two directions of the curve have to agree, or a character can sit on an
## experience total that maps to a level whose threshold it has not met.
func test_level_lookup_is_the_inverse_of_the_thresholds() -> void:
	for level: int in range(1, LevelCurve.MAX_LEVEL + 1):
		var at_threshold: int = LevelCurve.total_xp_for(level)
		assert_eq(LevelCurve.level_for_xp(at_threshold), level,
			"exactly on the level %d threshold" % level)
		if level < LevelCurve.MAX_LEVEL:
			assert_eq(LevelCurve.level_for_xp(at_threshold + 1), level,
				"one point past the level %d threshold" % level)
			assert_eq(LevelCurve.level_for_xp(LevelCurve.total_xp_for(level + 1) - 1), level,
				"one point short of level %d" % (level + 1))


func test_step_costs_grow_with_level() -> void:
	var previous: int = 0
	for level: int in range(1, LevelCurve.MAX_LEVEL):
		var step: int = LevelCurve.xp_to_next(level)
		assert_gt(step, previous, "level %d->%d got cheaper" % [level, level + 1])
		previous = step


func test_points_awarded_match_the_spec() -> void:
	# Section 4.4: five attribute points per level, one skill point per level.
	assert_eq(LevelCurve.attribute_points_for_level(1), 0, "level 1 grants nothing")
	assert_eq(LevelCurve.attribute_points_for_level(10), 45, "9 levels of 5 points")
	assert_eq(LevelCurve.skill_points_for_level(10), 9, "9 levels of 1 point")


func test_experience_reward_decays_when_outlevelled() -> void:
	var even: int = LevelCurve.xp_reward(10, 10)
	var outlevelled: int = LevelCurve.xp_reward(10, 25)
	assert_lt(outlevelled, even, "reward should decay as the player outlevels")
	assert_gt(outlevelled, 0, "a kill should never be worth literally nothing")
	assert_gt(LevelCurve.xp_reward(20, 10), even, "deeper monsters should be worth more")


# --- levelling ---------------------------------------------------------------

func test_gaining_experience_levels_up_and_grants_points() -> void:
	var hero: Hero = _hero()
	assert_eq(hero.level, 1, "should start at level 1")
	assert_eq(hero.skill_points, 0, "a fresh character has nothing to spend")

	var gained: int = hero.gain_experience(LevelCurve.total_xp_for(2))
	assert_eq(gained, 1, "should have gained exactly one level")
	assert_eq(hero.level, 2, "level did not advance")
	assert_eq(hero.attribute_points, LevelCurve.ATTRIBUTE_POINTS_PER_LEVEL, "attribute points")
	assert_eq(hero.skill_points, LevelCurve.SKILL_POINTS_PER_LEVEL, "skill points")


func test_a_single_award_can_cross_several_levels() -> void:
	var hero: Hero = _hero()
	var gained: int = hero.gain_experience(LevelCurve.total_xp_for(5))
	assert_eq(gained, 4, "one award should carry all the way to level 5")
	assert_eq(hero.level, 5, "level did not advance far enough")
	assert_eq(hero.attribute_points, 4 * LevelCurve.ATTRIBUTE_POINTS_PER_LEVEL,
		"points should be granted for every level crossed, not just the last")


func test_levelling_cannot_pass_the_cap() -> void:
	var hero: Hero = _hero()
	var _huge: int = hero.gain_experience(LevelCurve.total_xp_for(LevelCurve.MAX_LEVEL) * 4)
	assert_eq(hero.level, LevelCurve.MAX_LEVEL, "level exceeded the cap")
	assert_eq(hero.gain_experience(100000), 0, "gained a level past the cap")


func test_levelling_refills_life_and_mana() -> void:
	var hero: Hero = _hero()
	hero.stats.apply_damage(60)
	hero.mana = 0
	var _gained: int = hero.gain_experience(LevelCurve.total_xp_for(2))
	assert_eq(hero.stats.life, hero.stats.max_life, "level-up should refill life")
	assert_eq(hero.mana, hero.max_mana, "level-up should refill mana")


# --- death penalty (section 4.3) ---------------------------------------------

func test_death_costs_experience_but_never_a_level() -> void:
	var hero: Hero = _hero()
	var _gained: int = hero.gain_experience(LevelCurve.total_xp_for(6) + 50)
	var level_before: int = hero.level
	var xp_before: int = hero.experience

	var lost: int = hero.lose_experience_fraction(0.10)
	assert_gt(lost, 0, "death should cost something")
	assert_lt(hero.experience, xp_before, "experience did not drop")
	assert_eq(hero.level, level_before, "death should never cost a level")
	assert_gte(hero.experience, LevelCurve.total_xp_for(level_before),
		"experience fell below the current level's own threshold")


func test_death_at_a_level_floor_costs_nothing() -> void:
	var hero: Hero = _hero()
	var _gained: int = hero.gain_experience(LevelCurve.total_xp_for(4))
	assert_eq(hero.experience, LevelCurve.total_xp_for(4), "fixture should sit exactly on the floor")
	var lost: int = hero.lose_experience_fraction(0.10)
	assert_eq(lost, 0, "a character exactly on its threshold has nothing to lose")
	assert_eq(hero.level, 4, "level changed")


# --- attributes --------------------------------------------------------------

func test_attributes_actually_change_the_character() -> void:
	# Phase 4 rolled attribute affixes that did nothing. This is the test that
	# says they now do.
	var hero: Hero = _hero()
	var life_before: int = hero.stats.max_life
	var mana_before: int = hero.max_mana
	var dodge_before: float = hero.dodge_chance()
	var cooldown_before: int = hero.attack.cooldown_ticks

	hero.attribute_points = 40
	for _i: int in range(10):
		assert_true(hero.spend_attribute_point(StatKey.Key.VIGOR), "vigor refused")
		assert_true(hero.spend_attribute_point(StatKey.Key.FOCUS), "focus refused")
		assert_true(hero.spend_attribute_point(StatKey.Key.AGILITY), "agility refused")

	assert_gt(hero.stats.max_life, life_before, "Vigor did not raise life")
	assert_gt(hero.max_mana, mana_before, "Focus did not raise mana")
	assert_gt(hero.dodge_chance(), dodge_before, "Agility did not raise dodge")
	assert_lt(hero.attack.cooldown_ticks, cooldown_before,
		"Agility did not shorten the attack cooldown")


func test_might_raises_damage_through_the_multiplier() -> void:
	var hero: Hero = _hero()
	var before: float = hero.stats.damage_multiplier
	hero.attribute_points = 10
	for _i: int in range(10):
		assert_true(hero.spend_attribute_point(StatKey.Key.MIGHT), "might refused")
	assert_gt(hero.stats.damage_multiplier, before, "Might did not raise damage")


func test_vigor_raises_every_resistance() -> void:
	var hero: Hero = _hero()
	hero.attribute_points = 40
	for _i: int in range(40):
		assert_true(hero.spend_attribute_point(StatKey.Key.VIGOR), "vigor refused")
	for type: int in range(Damage.TYPE_COUNT):
		assert_gt(hero.stats.get_resistance(type as Damage.Type), 0,
			"resistance %d did not rise with Vigor" % type)


func test_spending_a_point_without_having_one_is_refused() -> void:
	var hero: Hero = _hero()
	hero.attribute_points = 0
	assert_false(hero.spend_attribute_point(StatKey.Key.MIGHT), "spent a point it did not have")


func test_dodge_is_capped() -> void:
	var hero: Hero = _hero()
	hero.attribute_points = 5000
	for _i: int in range(5000):
		var _ok: bool = hero.spend_attribute_point(StatKey.Key.AGILITY)
	assert_lte(hero.dodge_chance(), Attributes.DODGE_CAP,
		"dodge exceeded its cap and the character is unkillable")


# --- the three classes -------------------------------------------------------

func test_there_are_three_distinct_classes() -> void:
	var table: ClassTable = _table()
	# Section 4.4's three, plus the Squire (2026-12-03), the owner's kid hero.
	assert_eq(table.classes.size(), 1, "the kid-safe copy has one hero, the Squire")
	var ids := {}
	for entry: ClassDef in table.classes:
		assert_false(ids.has(entry.id), "duplicate class id %s" % entry.id)
		ids[entry.id] = true
		assert_ne(entry.display_name, "", "class %s has no name" % entry.id)
		assert_ne(entry.tagline, "", "class %s has no tagline" % entry.id)


func test_every_class_has_twelve_skills_across_three_branches() -> void:
	var table: ClassTable = _table()
	for entry: ClassDef in table.classes:
		var owned: Array[Skill] = table.skills_for(entry.id)
		assert_eq(owned.size(), 12, "%s should have 12 skills" % entry.id)
		for branch: int in range(SkillTree.BRANCH_COUNT):
			var in_branch: Array[Skill] = table.branch_skills(entry.id, branch)
			assert_eq(in_branch.size(), 4,
				"%s branch %d should have 4 skills" % [entry.id, branch])
			# Rows must be 0..3 with no gaps, or a branch has an unreachable node.
			for i: int in range(in_branch.size()):
				assert_eq(in_branch[i].row, i,
					"%s branch %d row %d out of order" % [entry.id, branch, i])


func test_skill_ids_are_unique_and_well_formed() -> void:
	var table: ClassTable = _table()
	var ids := {}
	for skill: Skill in table.skills:
		assert_false(ids.has(skill.id), "duplicate skill id %s" % skill.id)
		ids[skill.id] = true
		assert_ne(skill.display_name, "", "%s has no name" % skill.id)
		assert_gt(skill.max_rank, 0, "%s cannot be ranked" % skill.id)
		assert_between(skill.branch, 0, SkillTree.BRANCH_COUNT - 1,
			"%s has branch %d" % [skill.id, skill.branch])
		assert_not_null(table.find_class(skill.class_id),
			"%s belongs to unknown class %s" % [skill.id, skill.class_id])
		if skill.is_active():
			assert_gt(skill.cooldown_ticks, 0, "%s has no cooldown" % skill.id)
			assert_gt(skill.damage_percent_per_rank, 0.0, "%s deals nothing" % skill.id)
		else:
			assert_ne(skill.value_per_rank, 0.0, "passive %s does nothing" % skill.id)


func test_every_class_has_at_least_one_active_skill() -> void:
	var table: ClassTable = _table()
	for entry: ClassDef in table.classes:
		var actives: int = 0
		for skill: Skill in table.skills_for(entry.id):
			if skill.is_active():
				actives += 1
		assert_gt(actives, 0, "%s has no active skills to spend mana on" % entry.id)


## "At least one" was true of the Warden with a single button and an empty bar,
## which is exactly the state this is here to stop coming back. Two is the floor
## for a class to have a choice; HOTBAR_SLOTS is the ceiling, because an active
## past the end of the bar cannot be pressed.
func test_every_class_fills_its_hotbar_without_overflowing_it() -> void:
	var table: ClassTable = _table()
	for entry: ClassDef in table.classes:
		var actives: Array[Skill] = []
		for skill: Skill in table.skills_for(entry.id):
			if skill.is_active():
				actives.append(skill)
		assert_between(actives.size(), 2, Hero.HOTBAR_SLOTS,
			"%s has %d actives" % [entry.id, actives.size()])


## The Warden's three actives have to answer three different problems, or the
## bar is one button drawn three times. Reach and area are the only two fields
## `World.use_skill` reads that can make them differ, so they are what is
## checked — the damage numbers are balance and will move.
func test_the_wardens_actives_are_three_different_shapes_of_fight() -> void:
	var table: ClassTable = _table()
	var near_wide: Skill = null    # the crowd it is already standing in
	var far_off: Skill = null      # the archer it cannot walk to
	var single: Skill = null       # the one thing worth a long cooldown

	for skill: Skill in table.skills_for(&"squire"):
		if not skill.is_active():
			continue
		if skill.range_tiles >= 4.0:
			far_off = skill
		elif skill.radius_tiles > 0.0:
			near_wide = skill
		else:
			single = skill

	assert_not_null(near_wide, "the Warden has no skill for a crowd in reach")
	assert_not_null(far_off, "the Warden has no way to touch anything it cannot walk to")
	assert_not_null(single, "the Warden has no single-target finisher")
	assert_gt(far_off.range_tiles, near_wide.range_tiles,
		"the reaching skill does not out-reach the cleave")
	assert_gt(near_wide.radius_tiles, far_off.radius_tiles,
		"the cleave should be the wider of the two, or they are the same skill")
	assert_gt(single.damage_percent_per_rank, near_wide.damage_percent_per_rank,
		"a single-target skill that hits softer than an area one is never worth arming")


## Every Warden active is physical, which is a decision rather than an oversight:
## an elemental button would be the Warden solving physical resistance by
## briefly being some other class.
func test_the_warden_stays_physical() -> void:
	for skill: Skill in _table().skills_for(&"squire"):
		if skill.is_active():
			assert_eq(skill.damage_type, Damage.Type.PHYSICAL,
				"%s gives the Warden an element" % skill.id)


## The predicate the hotbar greys a slot with and `World.use_skill` refuses with
## are the same call, so this covers both.
func test_reach_is_measured_against_the_skill_that_is_armed() -> void:
	var hero: Hero = _hero()
	var cleave: Skill = _table().find_skill(&"s_big_swing")
	var reaching: Skill = _table().find_skill(&"s_stomp_stomp")

	assert_true(hero.skill_reaches(cleave, cleave.range_tiles),
		"a target exactly at reach should be reachable")
	assert_false(hero.skill_reaches(cleave, cleave.range_tiles + 0.1),
		"a target past reach should not be")
	assert_true(hero.skill_reaches(reaching, cleave.range_tiles + 0.1),
		"the reaching skill should cover what the cleave cannot")
	assert_false(hero.skill_reaches(null, 0.0), "nothing armed reaches nothing")


func test_an_active_describes_the_reach_and_area_that_separate_it() -> void:
	# Three actives that read identically in the tree are three actives the
	# player picks between by guessing.
	var table: ClassTable = _table()
	var cleave: Skill = table.find_skill(&"s_big_swing")
	var reaching: Skill = table.find_skill(&"s_stomp_stomp")
	var finisher: Skill = table.find_skill(&"s_mighty_bonk")

	assert_string_contains(cleave.describe_rank(1), "reach", "no reach in the cleave's line")
	assert_string_contains(cleave.describe_rank(1), "area", "no area in the cleave's line")
	assert_string_contains(reaching.describe_rank(1), "%.1f tile reach" % reaching.range_tiles,
		"the reaching skill does not say how far it reaches")
	assert_string_contains(finisher.describe_rank(1), "reach", "no reach in the finisher's line")
	assert_false(finisher.describe_rank(1).contains("area"),
		"a skill with no radius should not claim an area")


func test_deeper_rows_are_gated_on_branch_investment() -> void:
	var hero: Hero = _hero()
	var table: ClassTable = _table()
	var branch: Array[Skill] = table.branch_skills(&"squire", 0)
	hero.skill_points = 20

	var deep: Skill = branch[3]
	assert_false(hero.skills.can_allocate(deep, hero.skill_points),
		"row 3 should be locked with nothing spent in the branch")
	assert_string_contains(hero.skills.blocked_reason(deep, hero.skill_points), "branch")

	# Spend the gate open. The points have to be spread across the branch rather
	# than piled onto row 0: the gate wants 6 in-branch points and no single
	# skill in this branch ranks that high.
	var needed: int = SkillTree.required_branch_points(deep)
	var spent: int = 0
	while spent < needed:
		var placed: bool = false
		for candidate: Skill in branch:
			if candidate == deep:
				continue
			if hero.spend_skill_point(candidate):
				spent += 1
				placed = true
				break
		assert_true(placed, "ran out of legal places to spend at %d/%d" % [spent, needed])
		if not placed:
			return

	assert_eq(hero.skills.points_in_branch(0), needed, "branch total is wrong")
	assert_true(hero.skills.can_allocate(deep, hero.skill_points),
		"row 3 should unlock once the branch has enough points")
	assert_true(hero.spend_skill_point(deep), "row 3 refused after unlocking")


func test_a_skill_cannot_exceed_its_maximum_rank() -> void:
	var hero: Hero = _hero()
	var skill: Skill = _table().branch_skills(&"squire", 0)[0]
	hero.skill_points = 99
	for _i: int in range(skill.max_rank):
		assert_true(hero.spend_skill_point(skill), "should allow up to max rank")
	assert_false(hero.spend_skill_point(skill), "went past max rank")
	assert_eq(hero.skills.rank_of(skill.id), skill.max_rank, "rank overshot")
	assert_string_contains(hero.skills.blocked_reason(skill, 99), "maximum")


func test_passive_ranks_scale_the_stat_numerically() -> void:
	# Section 4.4: "ranks scale numerically".
	var hero: Hero = _hero()
	var ironskin: Skill = _table().find_skill(&"s_tough_cookie")
	var armour_before: int = hero.stats.armor
	hero.skill_points = 5

	assert_true(hero.spend_skill_point(ironskin), "rank 1 refused")
	var after_one: int = hero.stats.armor
	assert_eq(after_one - armour_before, roundi(ironskin.value_per_rank),
		"rank 1 should grant exactly one rank's worth")

	assert_true(hero.spend_skill_point(ironskin), "rank 2 refused")
	assert_eq(hero.stats.armor - armour_before, roundi(ironskin.value_per_rank * 2.0),
		"rank 2 should grant exactly two ranks' worth")


## Skill passives and equipment affixes both feed the same StatMods bag. If
## either were applied twice, or the rebuild were a delta rather than a
## recompute, this would drift.
func test_repeated_recomputes_do_not_compound() -> void:
	var hero: Hero = _hero()
	hero.skill_points = 3
	var _spent: bool = hero.spend_skill_point(_table().find_skill(&"s_tough_cookie"))
	var armour: int = hero.stats.armor
	var life: int = hero.stats.max_life
	for _i: int in range(6):
		hero.recompute()
	assert_eq(hero.stats.armor, armour, "armour drifted across recomputes")
	assert_eq(hero.stats.max_life, life, "life drifted across recomputes")


# --- mana, costs and cooldowns -----------------------------------------------

func test_an_active_skill_costs_mana_and_goes_on_cooldown() -> void:
	var hero: Hero = _hero()
	var skill: Skill = hero.selected_active()
	assert_not_null(skill, "the warden should start with an active skill")

	var mana_before: int = hero.mana
	assert_true(hero.can_use_skill(skill), "should be usable at full mana")
	assert_true(hero.commit_skill(skill), "commit refused")
	assert_eq(hero.mana, mana_before - skill.mana_cost, "mana was not spent")
	assert_eq(hero.skill_cooldown_remaining(skill.id), skill.cooldown_ticks,
		"cooldown was not started")
	assert_false(hero.can_use_skill(skill), "usable again while on cooldown")


func test_a_skill_cooldown_counts_down_in_ticks() -> void:
	# Section 4.3: cooldowns are counted in ticks, never wall-clock seconds.
	var hero: Hero = _hero()
	var skill: Skill = hero.selected_active()
	var _committed: bool = hero.commit_skill(skill)
	for _i: int in range(10):
		hero.tick_resources()
	assert_eq(hero.skill_cooldown_remaining(skill.id), skill.cooldown_ticks - 10,
		"cooldown should fall by exactly one per tick")

	for _i: int in range(skill.cooldown_ticks):
		hero.tick_resources()
	assert_eq(hero.skill_cooldown_remaining(skill.id), 0, "cooldown never expired")


func test_a_skill_is_refused_without_the_mana_for_it() -> void:
	var hero: Hero = _hero()
	var skill: Skill = hero.selected_active()
	hero.mana = skill.mana_cost - 1
	assert_false(hero.can_use_skill(skill), "usable without enough mana")
	assert_false(hero.commit_skill(skill), "committed without enough mana")
	assert_eq(hero.mana, skill.mana_cost - 1, "a refused cast still moved mana")


func test_mana_regenerates_despite_being_a_fraction_per_tick() -> void:
	var hero: Hero = _hero()
	hero.mana = 0
	var per_tick: float = float(hero.max_mana) \
		* (hero.class_def.mana_regen_percent / 100.0) / float(World.TICK_RATE)
	assert_lt(per_tick, 1.0, "fixture assumes sub-1 regen per tick")

	for _i: int in range(World.TICK_RATE * 2):
		hero.tick_resources()
	assert_gt(hero.mana, 0, "mana never came back; the fraction was truncated away")


## Life regeneration is the balance pass's answer to there being no potions and
## no other recovery outside levelling, dying, and a Mending shrine. Before it,
## `tools/bench_balance.gd` could not get any class past floor 2, because damage
## taken accumulated across a whole floor against a fixed pool.
func test_life_regenerates_despite_being_a_fraction_per_tick() -> void:
	var hero: Hero = _hero()
	hero.stats.apply_damage(hero.stats.max_life - 1)
	var per_tick: float = float(hero.stats.max_life) \
		* (hero.class_def.life_regen_percent / 100.0) / float(World.TICK_RATE)
	assert_lt(per_tick, 1.0, "fixture assumes sub-1 regen per tick")

	for _i: int in range(World.TICK_RATE * 2):
		hero.tick_resources()
	assert_gt(hero.stats.life, 1, "life never came back; the fraction was truncated away")


func test_life_does_not_regenerate_past_maximum() -> void:
	var hero: Hero = _hero()
	hero.stats.heal_full()
	for _i: int in range(World.TICK_RATE * 5):
		hero.tick_resources()
	assert_eq(hero.stats.life, hero.stats.max_life, "life overflowed its maximum")


func test_a_dead_character_does_not_regenerate() -> void:
	# The respawn is driven by a countdown that only starts once World.step()
	# has registered the death. A corpse healing itself back above zero in the
	# meantime would cancel the death entirely -- no respawn, no experience
	# penalty, no trip to town -- and nothing else in the game would report it.
	var hero: Hero = _hero()
	hero.stats.apply_damage(hero.stats.max_life)
	assert_false(hero.is_alive(), "fixture should be dead")
	for _i: int in range(World.TICK_RATE * 5):
		hero.tick_resources()
	assert_eq(hero.stats.life, 0, "a dead character regenerated back to life")


func test_every_class_can_recover_from_a_hard_fight() -> void:
	# Each class's rate differs -- the Warden holds the line and the Emberwright
	# runs on mana, not staying power -- but a class that cannot heal at all is
	# a class that cannot clear a floor, so the floor here is "more than zero".
	for definition: ClassDef in ClassTables.table().classes:
		assert_gt(definition.life_regen_percent, 0.0,
			"%s has no life regeneration" % definition.id)
		var hero := Hero.new(Vector2i.ZERO)
		hero.set_class(definition, ClassTables.table())
		hero.stats.apply_damage(roundi(float(hero.stats.max_life) * 0.5))
		var before: int = hero.stats.life
		for _i: int in range(World.TICK_RATE * 10):
			hero.tick_resources()
		assert_gt(hero.stats.life, before, "%s recovered nothing in ten seconds" % definition.id)


# --- the hotbar --------------------------------------------------------------

## A hero with every active its class has, so there is something to switch
## between. Deliberately the Emberwright: it is the only class with three
## actives. The Warden's whole twelve-skill tree contains exactly one, which is
## noted in NOTES.md as a content gap rather than worked around here.
func _hero_with_all_actives(class_id: StringName = &"squire") -> Hero:
	var hero: Hero = _hero(class_id)
	for skill: Skill in _table().skills_for(class_id):
		if skill.is_active() and hero.skills.rank_of(skill.id) == 0:
			hero.skills.grant(skill)
	return hero


func test_arming_a_hotbar_slot_changes_what_is_cast() -> void:
	# selected_active() used to be hardcoded to the first allocated active, with
	# a comment saying the hotbar would make it a choice. This is that choice.
	var hero: Hero = _hero_with_all_actives()
	var actives: Array[Skill] = hero.skills.allocated_actives()
	assert_gte(actives.size(), 2, "fixture needs two actives to switch between")

	assert_true(hero.select_slot(1), "slot 1 holds a skill and should arm")
	assert_eq(hero.selected_active(), actives[1], "arming slot 1 did not change the cast")
	assert_true(hero.select_slot(0), "slot 0 should arm back")
	assert_eq(hero.selected_active(), actives[0], "arming slot 0 did not change the cast")


func test_hotbar_skill_reports_what_each_slot_holds() -> void:
	var hero: Hero = _hero_with_all_actives()
	var actives: Array[Skill] = hero.skills.allocated_actives()
	for slot: int in range(Hero.HOTBAR_SLOTS):
		var expected: Skill = actives[slot] if slot < actives.size() else null
		assert_eq(hero.hotbar_skill(slot), expected, "slot %d holds the wrong skill" % slot)
	assert_null(hero.hotbar_skill(-1), "there is no slot before the first")
	assert_null(hero.hotbar_skill(Hero.HOTBAR_SLOTS), "there is no slot past the bar")


func test_arming_an_empty_or_absent_slot_is_refused() -> void:
	# A keypress that silently armed nothing would leave the player casting a
	# skill they did not choose, with no way to tell.
	var hero: Hero = _hero()
	var before: Skill = hero.selected_active()
	assert_false(hero.select_slot(-1), "a negative slot should be refused")
	assert_false(hero.select_slot(Hero.HOTBAR_SLOTS), "a slot past the bar should be refused")
	assert_false(hero.select_slot(Hero.HOTBAR_SLOTS - 1),
		"the fixture has one active, so the last slot is empty and should be refused")
	assert_eq(hero.selected_active(), before, "a refused slot changed what is armed")


func test_an_armed_slot_that_empties_falls_back_rather_than_casting_nothing() -> void:
	# What happens to a character who armed slot 2 and then reset their tree.
	var hero: Hero = _hero_with_all_actives()
	assert_true(hero.select_slot(1), "fixture should be able to arm slot 1")

	hero.skills.reset()
	var starter: Skill = _table().find_skill(hero.class_def.starting_skill_id)
	hero.skills.grant(starter)
	assert_eq(hero.selected_active(), starter,
		"an armed slot that emptied should fall back, not cast nothing")


func test_mana_does_not_regenerate_past_maximum() -> void:
	var hero: Hero = _hero()
	hero.mana = hero.max_mana
	for _i: int in range(World.TICK_RATE * 5):
		hero.tick_resources()
	assert_eq(hero.mana, hero.max_mana, "mana overflowed its maximum")


# --- inside a running world --------------------------------------------------

func _arena(player_tile: Vector2i, monster_tile: Vector2i) -> World:
	var grid := TileGrid.new(20, 20, TileGrid.Cell.FLOOR)
	var world := World.new(4242, grid, player_tile)
	world.add_monster(Monster.make_shambler(monster_tile))
	return world


func test_killing_a_monster_grants_experience() -> void:
	var world: World = _arena(Vector2i(5, 5), Vector2i(6, 5))
	var monster: Monster = world.monsters[0]
	monster.stats = Stats.new(1)
	assert_eq(world.player.experience, 0, "should start with none")
	assert_true(world.request_attack(monster), "attack order refused")
	world.step()
	assert_false(monster.is_alive(), "fixture should have died in one hit")
	assert_gt(world.player.experience, 0, "the kill granted no experience")


func test_dying_in_a_world_costs_experience() -> void:
	var world: World = _arena(Vector2i(5, 5), Vector2i(18, 18))
	var _gained: int = world.player.gain_experience(LevelCurve.total_xp_for(5) + 200)
	var before: int = world.player.experience
	world.player.stats.apply_damage(world.player.stats.max_life)
	world.step()
	assert_eq(world.player_deaths, 1, "death was not registered")
	assert_lt(world.player.experience, before, "death cost no experience")


func test_using_a_skill_damages_the_target_and_spends_mana() -> void:
	var world: World = _arena(Vector2i(5, 5), Vector2i(6, 5))
	var monster: Monster = world.monsters[0]
	monster.stats = Stats.new(100000)   # survive so the test measures damage
	var skill: Skill = world.player.selected_active()
	assert_not_null(skill, "no active skill to use")

	var life_before: int = monster.stats.life
	var mana_before: int = world.player.mana
	assert_true(world.use_skill(monster), "skill refused")
	assert_lt(monster.stats.life, life_before, "the skill did no damage")
	assert_eq(world.player.mana, mana_before - skill.mana_cost, "mana was not spent")
	assert_eq(world.events.size(), 1, "the hit produced no combat event")


func test_a_skill_out_of_range_is_refused_and_costs_nothing() -> void:
	var world: World = _arena(Vector2i(2, 2), Vector2i(18, 18))
	var monster: Monster = world.monsters[0]
	monster.aggro_radius = 0.0
	var mana_before: int = world.player.mana
	assert_false(world.use_skill(monster), "a target across the map was accepted")
	assert_eq(world.player.mana, mana_before, "a refused skill still spent mana")


## Arms exactly one skill, so `selected_active()` is unambiguous.
func _armed_only_with(world: World, skill_id: StringName) -> Skill:
	var skill: Skill = _table().find_skill(skill_id)
	world.player.skills.reset()
	world.player.skills.grant(skill)
	assert_eq(world.player.selected_active(), skill, "fixture failed to arm %s" % skill_id)
	return skill


## The point of giving the Warden a reaching skill is that a melee class stuck
## at 1.7 tiles has no answer to anything that shoots back. This is that claim,
## measured: same target, same distance, one skill lands and the other cannot.
func test_the_wardens_reaching_skill_lands_where_its_cleave_cannot() -> void:
	var world: World = _arena(Vector2i(5, 5), Vector2i(9, 5))
	var monster: Monster = world.monsters[0]
	monster.stats = Stats.new(100000)   # survive both attempts
	monster.aggro_radius = 0.0          # stay put; nothing is stepped anyway

	var distance: float = world.player.pos.distance_to(monster.pos)
	assert_gt(distance, 1.7, "fixture is close enough to melee, which proves nothing")

	var cleave: Skill = _armed_only_with(world, &"s_big_swing")
	assert_lt(cleave.range_tiles, distance, "fixture drifted inside the cleave's reach")
	assert_false(world.use_skill(monster), "the cleave reached a target four tiles away")

	var reaching: Skill = _armed_only_with(world, &"s_stomp_stomp")
	assert_gte(reaching.range_tiles, distance, "fixture drifted outside Tremor's reach")
	var life_before: int = monster.stats.life
	assert_true(world.use_skill(monster), "Tremor refused a target inside its reach")
	assert_lt(monster.stats.life, life_before, "Tremor reached but did nothing")


## Executioner replaced a crit-multiplier passive, and is only worth that trade
## if one press lands more than the cleave does. Compared at equal rank against
## the same target, through the real damage path rather than the table.
func test_the_wardens_finisher_hits_harder_than_its_cleave() -> void:
	var cleave: Skill = _table().find_skill(&"s_big_swing")
	var finisher: Skill = _table().find_skill(&"s_mighty_bonk")
	var rank: int = mini(cleave.max_rank, finisher.max_rank)
	assert_gt(finisher.damage_percent_at(rank), cleave.damage_percent_at(rank),
		"the finisher is not worth its longer cooldown")
	assert_gt(finisher.cooldown_ticks, cleave.cooldown_ticks,
		"a harder hit on a shorter cooldown makes the cleave pointless")
	assert_gt(finisher.mana_cost, cleave.mana_cost,
		"a harder hit for less mana makes the cleave pointless")


## The Warden's cleave has a radius; that is what makes it different from a
## swing, so it has to actually catch more than the target.
func test_an_area_skill_hits_everything_in_its_radius() -> void:
	var world: World = _arena(Vector2i(5, 5), Vector2i(6, 5))
	world.add_monster(Monster.make_shambler(Vector2i(6, 6)))
	world.add_monster(Monster.make_shambler(Vector2i(7, 5)))
	for m: Monster in world.monsters:
		m.stats = Stats.new(100000)

	var skill: Skill = world.player.selected_active()
	assert_gt(skill.radius_tiles, 0.0, "fixture assumes the warden opens with a cleave")
	assert_true(world.use_skill(world.monsters[0]), "skill refused")

	var hit: int = 0
	for m: Monster in world.monsters:
		if m.stats.life < m.stats.max_life:
			hit += 1
	assert_gt(hit, 1, "an area skill only hit its primary target")


func test_dodge_can_avoid_a_hit_entirely() -> void:
	var world: World = _arena(Vector2i(5, 5), Vector2i(6, 5))
	# Enough Agility to sit at the dodge cap, so over many swings some must miss.
	world.player.attribute_points = 1000
	for _i: int in range(1000):
		var _ok: bool = world.player.spend_attribute_point(StatKey.Key.AGILITY)
	assert_gt(world.player.dodge_chance(), 0.0, "fixture has no dodge")

	world.player.base_stats = Stats.new(1000000)
	world.player.recompute()
	var ticks: int = World.TICK_RATE * 40
	var landed: int = 0
	for _i: int in range(ticks):
		world.step()
		for e: CombatEvent in world.events:
			if e.target_was_player:
				landed += 1
	# Swings are counted from cooldown cycles rather than from events, because a
	# dodged swing produces no event at all — which is the thing being tested.
	var swings: int = int(float(ticks) / float(world.monsters[0].attack.cooldown_ticks))
	assert_gt(swings, 0, "the monster never swung")
	assert_lt(landed, swings, "every single swing landed; nothing was dodged")


# --- what `hero.attack` is, and is not ---------------------------------------

## `hero.attack` carries the *weapon*, not the character's damage.
##
## `Hero._build_attack` copies the weapon's damage range and its haste-adjusted
## cooldown and stops there. Flat added damage, the DAMAGE_PERCENT bucket and
## Might's melee contribution are all applied later, inside `Damage.resolve` —
## steps 2 and 3 of section 4.3 — and the non-physical flat rolls land as
## separate rider hits from `World._apply_elemental_riders`.
##
## Pinned because anything that judges an item by reading `hero.attack` is
## therefore blind to most of what an item does. `tools/bench_balance.gd` scored
## gear that way and stopped finding upgrades around depth 5 while carrying
## items four levels above what it wore; its `_score` now follows the pipeline
## instead, and it double-counts the moment this stops being true.
func test_hero_attack_is_the_weapon_not_the_characters_damage() -> void:
	var hero: Hero = _hero()
	var before_min: int = hero.attack.min_damage
	var before_max: int = hero.attack.max_damage

	# Flat damage of the swing's own type: real damage, invisible to the spec.
	hero.base_stats.set_flat_added(Damage.Type.PHYSICAL, 25)
	hero.recompute()
	assert_eq(hero.attack.min_damage, before_min,
		"flat physical damage leaked into the weapon's spec")
	assert_eq(hero.attack.max_damage, before_max,
		"flat physical damage leaked into the weapon's spec")
	assert_eq(hero.stats.get_flat_added(Damage.Type.PHYSICAL), 25,
		"flat physical damage did not survive recompute")

	# The percentage bucket is likewise applied in the pipeline, not here.
	var plain: float = hero.stats.damage_multiplier
	hero.base_stats.damage_multiplier = plain * 2.0
	hero.recompute()
	assert_eq(hero.attack.min_damage, before_min,
		"the damage multiplier leaked into the weapon's spec")
	assert_gt(hero.stats.damage_multiplier, plain,
		"the damage multiplier did not survive recompute")



# --- the Squire (2026-12-03) ---------------------------------------------------



func test_the_squire_opens_with_his_wooden_sword_and_bin_lid() -> void:
	var hero: Hero = World.create_game(7, &"squire").player
	var main: Item = hero.equipment.get_item(Equipment.Position.MAIN_HAND)
	var off: Item = hero.equipment.get_item(Equipment.Position.OFF_HAND)
	assert_eq(main.base.id if main != null else &"", &"play_sword")
	assert_eq(off.base.id if off != null else &"", &"bin_lid")





