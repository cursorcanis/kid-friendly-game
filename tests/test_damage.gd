extends GutTest
## ARPG_SPEC.md section 4.3 / Phase 2: full unit tests on the damage pipeline.
##
## Each of the six steps is pinned independently. Where a test needs a known
## roll it pins the weapon to a single value (min == max) so the RNG cannot
## make the assertion ambiguous.


func _attacker(crit: float = 0.0) -> Stats:
	var s := Stats.new(100)
	s.crit_chance = crit
	s.crit_multiplier = 2.0
	return s


func _defender(armour: int = 0) -> Stats:
	var s := Stats.new(100)
	s.armor = armour
	return s


func _fixed(amount: int, type: Damage.Type = Damage.Type.PHYSICAL) -> AttackSpec:
	return AttackSpec.new(amount, amount, type)


# --- step 1: base roll -------------------------------------------------------

func test_base_roll_stays_within_weapon_range() -> void:
	var rng := Rng.new(7)
	var spec := AttackSpec.new(5, 9)
	for _i: int in range(300):
		var r: DamageResult = Damage.resolve(spec, _attacker(), _defender(), rng)
		assert_between(r.base_roll, 5, 9, "base roll left the weapon range")


func test_base_roll_covers_both_ends_of_the_range() -> void:
	var rng := Rng.new(11)
	var spec := AttackSpec.new(5, 9)
	var low: bool = false
	var high: bool = false
	for _i: int in range(400):
		var r: DamageResult = Damage.resolve(spec, _attacker(), _defender(), rng)
		if r.base_roll == 5:
			low = true
		if r.base_roll == 9:
			high = true
	assert_true(low, "never rolled the weapon minimum")
	assert_true(high, "never rolled the weapon maximum")


# --- step 2: additive flat ---------------------------------------------------

func test_flat_modifier_adds_after_the_roll() -> void:
	var attacker: Stats = _attacker()
	attacker.set_flat_added(Damage.Type.PHYSICAL, 7)
	var r: DamageResult = Damage.resolve(_fixed(10), attacker, _defender(), Rng.new(1))
	assert_eq(r.base_roll, 10, "base roll")
	assert_eq(r.after_flat, 17, "flat modifier should add to the roll")


func test_flat_modifier_is_per_damage_type() -> void:
	var attacker: Stats = _attacker()
	attacker.set_flat_added(Damage.Type.FIRE, 50)
	var r: DamageResult = Damage.resolve(_fixed(10), attacker, _defender(), Rng.new(1))
	assert_eq(r.after_flat, 10, "fire bonus leaked onto a physical hit")


# --- step 3: multiplicative percentage ---------------------------------------

func test_multiplier_applies_after_the_flat_adder() -> void:
	# Order matters: (10 + 10) * 2 = 40, not 10 + (10 * 2) = 30.
	var attacker: Stats = _attacker()
	attacker.set_flat_added(Damage.Type.PHYSICAL, 10)
	attacker.add_multiplier(2.0)
	var r: DamageResult = Damage.resolve(_fixed(10), attacker, _defender(), Rng.new(1))
	assert_almost_eq(r.after_multiplier, 40.0, 0.001, "flat must be added before multiplying")


func test_multipliers_compound_rather_than_sum() -> void:
	# ARPG_SPEC.md section 4.3 step 3 is explicitly multiplicative: two +50%
	# sources give 2.25x, not 2.0x.
	var attacker: Stats = _attacker()
	attacker.add_multiplier(1.5)
	attacker.add_multiplier(1.5)
	assert_almost_eq(attacker.damage_multiplier, 2.25, 0.0001, "multipliers should compound")
	var r: DamageResult = Damage.resolve(_fixed(100), attacker, _defender(), Rng.new(1))
	assert_almost_eq(r.after_multiplier, 225.0, 0.001, "compounded multiplier not applied")


# --- step 4: critical strike -------------------------------------------------

func test_zero_crit_chance_never_crits() -> void:
	var rng := Rng.new(3)
	for _i: int in range(300):
		var r: DamageResult = Damage.resolve(_fixed(10), _attacker(0.0), _defender(), rng)
		assert_false(r.was_critical, "crit occurred at 0% chance")


func test_guaranteed_crit_multiplies_damage() -> void:
	var attacker: Stats = _attacker(1.0)
	var r: DamageResult = Damage.resolve(_fixed(10), attacker, _defender(), Rng.new(1))
	assert_true(r.was_critical, "should have critted at 100%")
	assert_eq(r.amount, 20, "crit multiplier of 2.0 on a 10 hit")


func test_crit_roll_is_drawn_even_when_it_cannot_succeed() -> void:
	# The pipeline must consume the same number of RNG values regardless of the
	# attacker's stats, or two runs of one seed diverge the moment crit chance
	# changes. Compare stream positions after equal numbers of attacks.
	var a := Rng.new(99)
	var b := Rng.new(99)
	for _i: int in range(10):
		Damage.resolve(_fixed(10), _attacker(0.0), _defender(), a)
		Damage.resolve(_fixed(10), _attacker(1.0), _defender(), b)
	assert_eq(a.next_u32(), b.next_u32(),
		"crit chance changed how many RNG values the pipeline consumed")


func test_crit_rate_is_roughly_the_configured_chance() -> void:
	var rng := Rng.new(2024)
	var crits: int = 0
	var trials: int = 4000
	for _i: int in range(trials):
		if Damage.resolve(_fixed(10), _attacker(0.25), _defender(), rng).was_critical:
			crits += 1
	var rate: float = float(crits) / float(trials)
	assert_between(rate, 0.22, 0.28, "25%% crit produced %.3f over %d trials" % [rate, trials])


# --- step 5: mitigation ------------------------------------------------------

func test_zero_armour_mitigates_nothing() -> void:
	assert_almost_eq(Damage.physical_reduction(0), 0.0, 0.0001, "no armour")
	assert_almost_eq(Damage.physical_reduction(-50), 0.0, 0.0001, "negative armour")


func test_armour_has_diminishing_returns() -> void:
	var first: float = Damage.physical_reduction(100) - Damage.physical_reduction(0)
	var second: float = Damage.physical_reduction(200) - Damage.physical_reduction(100)
	assert_gt(first, second, "each armour point should be worth less than the last")


func test_armour_reduction_is_capped() -> void:
	assert_almost_eq(Damage.physical_reduction(1000000), Damage.ARMOUR_CAP, 0.0001,
		"armour should cap, not reach 100%")


func test_armour_reduces_physical_damage() -> void:
	# 100 armour -> 100/(100+100) = 50% reduction. 100 damage -> 50.
	var r: DamageResult = Damage.resolve(_fixed(100), _attacker(), _defender(100), Rng.new(1))
	assert_eq(r.amount, 50, "100 armour should halve a 100 hit")
	assert_eq(r.mitigated, 50, "mitigated amount should be reported")


func test_resistance_reduces_elemental_damage() -> void:
	var defender: Stats = _defender()
	defender.set_resistance(Damage.Type.FIRE, 50)
	var r: DamageResult = Damage.resolve(_fixed(100, Damage.Type.FIRE), _attacker(), defender, Rng.new(1))
	assert_eq(r.amount, 50, "50%% fire resistance should halve a 100 fire hit")


func test_resistance_is_capped() -> void:
	assert_almost_eq(Damage.resistance_reduction(500), Damage.RESIST_CAP, 0.0001,
		"resistance should cap at RESIST_CAP")
	var defender: Stats = _defender()
	defender.set_resistance(Damage.Type.COLD, 500)
	var r: DamageResult = Damage.resolve(_fixed(100, Damage.Type.COLD), _attacker(), defender, Rng.new(1))
	assert_eq(r.amount, 25, "capped at 75%% reduction, so 100 -> 25")


func test_negative_resistance_amplifies_damage() -> void:
	var defender: Stats = _defender()
	defender.set_resistance(Damage.Type.LIGHTNING, -100)
	var r: DamageResult = Damage.resolve(_fixed(50, Damage.Type.LIGHTNING), _attacker(), defender, Rng.new(1))
	assert_eq(r.amount, 100, "-100%% resistance should double the hit")


func test_armour_does_not_mitigate_elemental_damage() -> void:
	var r: DamageResult = Damage.resolve(_fixed(100, Damage.Type.FIRE), _attacker(), _defender(500), Rng.new(1))
	assert_eq(r.amount, 100, "armour should not apply to fire")


func test_resistance_does_not_mitigate_physical_damage() -> void:
	var defender: Stats = _defender()
	defender.set_resistance(Damage.Type.PHYSICAL, 90)
	var r: DamageResult = Damage.resolve(_fixed(100), _attacker(), defender, Rng.new(1))
	assert_eq(r.amount, 100, "physical resistance stat should not stand in for armour")


# --- step 6: floor -----------------------------------------------------------

func test_damage_floors_at_one() -> void:
	var defender: Stats = _defender(1000000)
	var r: DamageResult = Damage.resolve(_fixed(1), _attacker(), defender, Rng.new(1))
	assert_eq(r.amount, Damage.MIN_DAMAGE, "a hit must always register at least 1")


func test_every_hit_registers_however_mitigated() -> void:
	var defender: Stats = _defender(500)
	defender.set_resistance(Damage.Type.FIRE, 75)
	var rng := Rng.new(5)
	for type: Damage.Type in [Damage.Type.PHYSICAL, Damage.Type.FIRE]:
		for _i: int in range(50):
			var r: DamageResult = Damage.resolve(_fixed(1, type), _attacker(), defender, rng)
			assert_gte(r.amount, 1, "%s hit rounded to zero" % Damage.type_name(type))


# --- determinism -------------------------------------------------------------

func test_same_seed_produces_the_same_damage_sequence() -> void:
	var a := Rng.new(4242)
	var b := Rng.new(4242)
	var spec := AttackSpec.new(4, 17)
	for i: int in range(200):
		var ra: DamageResult = Damage.resolve(spec, _attacker(0.2), _defender(30), a)
		var rb: DamageResult = Damage.resolve(spec, _attacker(0.2), _defender(30), b)
		assert_eq(ra.amount, rb.amount, "damage diverged at hit %d" % i)
		assert_eq(ra.was_critical, rb.was_critical, "crit diverged at hit %d" % i)


# --- Stats behaviour ---------------------------------------------------------

func test_apply_damage_reports_what_was_actually_removed() -> void:
	var s := Stats.new(10)
	assert_eq(s.apply_damage(4), 4, "should remove 4")
	assert_eq(s.life, 6, "life after 4 damage")
	# Overkill reports only the life that existed, so a damage number never
	# shows more than the target had.
	assert_eq(s.apply_damage(100), 6, "overkill should report only the remaining life")
	assert_eq(s.life, 0, "life should floor at 0, never go negative")
	assert_false(s.is_alive(), "should be dead")


func test_heal_does_not_exceed_maximum() -> void:
	var s := Stats.new(50)
	s.apply_damage(30)
	s.heal(100)
	assert_eq(s.life, 50, "heal overshot the maximum")


func test_life_fraction_tracks_damage() -> void:
	var s := Stats.new(200)
	s.apply_damage(50)
	assert_almost_eq(s.life_fraction(), 0.75, 0.0001, "life fraction after 25%% damage")
