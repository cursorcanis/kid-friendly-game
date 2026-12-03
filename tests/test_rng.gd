extends GutTest
## ARPG_SPEC.md section 7: RNG determinism across two seeds.


func test_same_seed_gives_same_sequence() -> void:
	var a := Rng.new(1337)
	var b := Rng.new(1337)
	for i: int in range(64):
		assert_eq(a.next_u32(), b.next_u32(), "value %d diverged for seed 1337" % i)


func test_second_seed_also_reproduces() -> void:
	var a := Rng.new(90210)
	var b := Rng.new(90210)
	for i: int in range(64):
		assert_eq(a.next_u32(), b.next_u32(), "value %d diverged for seed 90210" % i)


func test_different_seeds_diverge() -> void:
	var a := Rng.new(1337)
	var b := Rng.new(90210)
	var identical: int = 0
	for _i: int in range(64):
		if a.next_u32() == b.next_u32():
			identical += 1
	# Two independent 32-bit streams colliding even a handful of times over 64
	# draws would mean the seeding collapsed them onto the same state.
	assert_lt(identical, 3, "distinct seeds produced a near-identical stream")


func test_nearby_seeds_are_not_correlated() -> void:
	# Seeds 0, 1, 2 are the ones a player is most likely to type, and a naive
	# state fill would make them produce visibly related streams.
	var first: Array[int] = []
	for seed_value: int in [0, 1, 2, 3]:
		first.append(Rng.new(seed_value).next_u32())
	for i: int in range(first.size()):
		for j: int in range(i + 1, first.size()):
			assert_ne(first[i], first[j], "seeds %d and %d opened identically" % [i, j])


func test_zero_seed_does_not_lock_at_zero() -> void:
	# An all-zero xorshift state is a fixed point that emits 0 forever.
	var generator := Rng.new(0)
	var nonzero: int = 0
	for _i: int in range(32):
		if generator.next_u32() != 0:
			nonzero += 1
	assert_eq(nonzero, 32, "seed 0 collapsed the generator")


func test_float_stays_in_unit_range() -> void:
	var generator := Rng.new(4242)
	for _i: int in range(500):
		var value: float = generator.next_float()
		assert_between(value, 0.0, 1.0, "next_float left [0,1)")
		assert_lt(value, 1.0, "next_float returned exactly 1.0")


func test_range_is_inclusive_and_covers_both_ends() -> void:
	var generator := Rng.new(7)
	var seen_low: bool = false
	var seen_high: bool = false
	for _i: int in range(400):
		var value: int = generator.next_range_i(3, 6)
		assert_between(value, 3, 6, "next_range_i left its bounds")
		if value == 3:
			seen_low = true
		if value == 6:
			seen_high = true
	assert_true(seen_low, "never produced the lower bound")
	assert_true(seen_high, "never produced the upper bound")


func test_degenerate_range_returns_the_bound() -> void:
	var generator := Rng.new(11)
	assert_eq(generator.next_range_i(5, 5), 5, "min == max should return min")
	assert_eq(generator.next_range_i(9, 2), 9, "inverted range should return min")


func test_clone_continues_the_same_stream() -> void:
	var original := Rng.new(555)
	original.next_u32()
	original.next_u32()
	var copy: Rng = original.clone()
	for i: int in range(16):
		assert_eq(original.next_u32(), copy.next_u32(), "clone diverged at %d" % i)


func test_reseed_rewinds() -> void:
	var generator := Rng.new(31337)
	var first: int = generator.next_u32()
	generator.next_u32()
	generator.set_seed(31337)
	assert_eq(generator.next_u32(), first, "set_seed did not restore the stream")
