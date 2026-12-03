class_name LootGen
extends RefCounted
## Rolls items. ARPG_SPEC.md section 4.5 — the part the spec asks for the most
## care on.
##
## Everything is driven by the passed-in Rng and the passed-in tables. Nothing
## here reads a global, so a seed reproduces a drop exactly (section 3), and a
## test can hand it a two-affix table and assert on the result.

## Rarity weights. Deliberately not a smooth curve: commons have to be the
## overwhelming majority for a rare to feel like anything.
const WEIGHT_COMMON: int = 1000
const WEIGHT_ENCHANTED: int = 420
const WEIGHT_RARE: int = 130
const WEIGHT_LEGENDARY: int = 9

## Section 4.5's affix counts per tier.
const ENCHANTED_MIN: int = 1
const ENCHANTED_MAX: int = 2
const RARE_MIN: int = 3
const RARE_MAX: int = 5

## A legendary's fixed special modifier plus this many rolled affixes.
const LEGENDARY_EXTRA_MIN: int = 2
const LEGENDARY_EXTRA_MAX: int = 4

## Item level is the area level, nudged either way, so a floor drops a spread
## rather than one flat tier.
const ITEM_LEVEL_JITTER: int = 1


## The full drop. `luck` multiplies the odds of the better tiers — a rare
## monster's boosted loot roll (section 4.6) comes through here.
static func roll_item(
	bases: ItemBaseTable,
	affixes: AffixTable,
	area_level: int,
	rng: Rng,
	luck: float = 1.0
) -> Item:
	var item_level: int = _roll_item_level(area_level, rng)

	# The gem roll is drawn first and always, so whether a drop is a gem does not
	# depend on which gear base happened to come up.
	var gem_roll: float = rng.next_float()
	var base: ItemBase = _pick_base(bases, item_level, rng, gem_roll < GEM_CHANCE)
	if base == null:
		return null

	var item := Item.new(base, item_level)
	if base.is_gem():
		# A gem is what it is. Affixes and rarity on a socketable would mean
		# "Sturdy Cinder Shard of the Ox", which is not a thing section 4.5
		# describes and would make the socket bonus unreadable.
		item.rarity = Item.Rarity.COMMON
		return item

	item.rarity = roll_rarity(rng, luck)
	_roll_affixes(item, affixes, rng)
	item.sockets = roll_sockets(base, item_level, rng)
	return item


## Share of drops that are gems rather than gear.
const GEM_CHANCE: float = 0.12


## How many sockets an item rolls. Always drawn, even for a base that can carry
## none, so the RNG stream does not depend on which base came out of the pick.
static func roll_sockets(base: ItemBase, item_level: int, rng: Rng) -> int:
	var roll: float = rng.next_float()
	if base.max_sockets <= 0:
		return 0
	# Deeper items are likelier to be socketed, and never past the base's cap.
	var chance: float = minf(SOCKET_BASE_CHANCE
		+ SOCKET_CHANCE_PER_LEVEL * float(item_level - 1), SOCKET_MAX_CHANCE)
	if roll >= chance:
		return 0
	return rng.next_range_i(1, base.max_sockets)


## Chance an eligible base rolls any sockets at all.
const SOCKET_BASE_CHANCE: float = 0.22
const SOCKET_CHANCE_PER_LEVEL: float = 0.02
const SOCKET_MAX_CHANCE: float = 0.55


static func _roll_item_level(area_level: int, rng: Rng) -> int:
	var jitter: int = rng.next_range_i(-ITEM_LEVEL_JITTER, ITEM_LEVEL_JITTER)
	return maxi(1, area_level + jitter)


## Picks a base of the requested kind. Gems and gear are drawn from disjoint
## pools so the gem rate is a stated number rather than an accident of how many
## gem bases happen to exist.
static func _pick_base(
	bases: ItemBaseTable,
	item_level: int,
	rng: Rng,
	want_gem: bool
) -> ItemBase:
	var candidates: Array[ItemBase] = []
	for base: ItemBase in bases.candidates(item_level):
		if base.is_gem() == want_gem:
			candidates.append(base)
	if candidates.is_empty():
		# No gem bases at this level, or no gear. Fall back to anything rather
		# than dropping nothing.
		candidates = bases.candidates(item_level)
	if candidates.is_empty():
		return null
	return candidates[rng.next_range_i(0, candidates.size() - 1)]


## Weighted rarity roll. `luck` scales the three better tiers; commons take
## whatever is left, so luck cannot push the total above 1.
static func roll_rarity(rng: Rng, luck: float = 1.0) -> Item.Rarity:
	var scale: float = maxf(luck, 0.0)
	var enchanted: float = float(WEIGHT_ENCHANTED) * scale
	var rare: float = float(WEIGHT_RARE) * scale
	var legendary: float = float(WEIGHT_LEGENDARY) * scale
	var total: float = float(WEIGHT_COMMON) + enchanted + rare + legendary

	# Rolled from the rarest end down, so a bigger `luck` can only ever move
	# weight towards better outcomes.
	var pick: float = rng.next_float() * total
	if pick < legendary:
		return Item.Rarity.LEGENDARY
	pick -= legendary
	if pick < rare:
		return Item.Rarity.RARE
	pick -= rare
	if pick < enchanted:
		return Item.Rarity.ENCHANTED
	return Item.Rarity.COMMON


static func affix_count_for(rarity: Item.Rarity, rng: Rng) -> int:
	match rarity:
		Item.Rarity.ENCHANTED:
			return rng.next_range_i(ENCHANTED_MIN, ENCHANTED_MAX)
		Item.Rarity.RARE:
			return rng.next_range_i(RARE_MIN, RARE_MAX)
		Item.Rarity.LEGENDARY:
			return rng.next_range_i(LEGENDARY_EXTRA_MIN, LEGENDARY_EXTRA_MAX)
	return 0


static func _roll_affixes(item: Item, affixes: AffixTable, rng: Rng) -> void:
	if item.rarity == Item.Rarity.LEGENDARY:
		var power: AffixRoll = _roll_legendary_power(item, affixes, rng)
		if power != null:
			item.legendary_power = power
			item.rolls.append(power)

	var wanted: int = affix_count_for(item.rarity, rng)
	var pool: Array[Affix] = affixes.candidates(item.category(), item.item_level)

	for _i: int in range(wanted):
		var choice: Affix = _pick_weighted(pool, item, rng)
		if choice == null:
			# The pool is exhausted of families this item does not already
			# carry. Stopping short is correct: the alternative is a duplicate
			# family, which reads as a bug on the tooltip.
			break
		item.rolls.append(AffixRoll.new(choice, choice.roll(rng)))


static func _roll_legendary_power(item: Item, affixes: AffixTable, rng: Rng) -> AffixRoll:
	var powers: Array[Affix] = []
	for affix: Affix in affixes.affixes:
		if affix == null or not affix.legendary_only:
			continue
		if not affix.allows_category(item.category()):
			continue
		if not affix.allows_item_level(item.item_level):
			continue
		powers.append(affix)
	if powers.is_empty():
		# Nothing legendary fits this base, so it stays a rare rather than
		# becoming a legendary with no special modifier at all.
		item.rarity = Item.Rarity.RARE
		return null
	var chosen: Affix = powers[rng.next_range_i(0, powers.size() - 1)]
	return AffixRoll.new(chosen, chosen.roll(rng))


## Weighted pick from `pool`, skipping legendary-only affixes and any family the
## item already carries.
##
## The filtering happens here rather than by mutating the pool, so `pool` stays
## the same list across all of one item's rolls and the RNG sequence depends
## only on the seed and the table — not on how many affixes have landed so far.
static func _pick_weighted(pool: Array[Affix], item: Item, rng: Rng) -> Affix:
	var total: int = 0
	for affix: Affix in pool:
		if affix.legendary_only or item.has_family(affix.family):
			continue
		total += affix.weight
	if total <= 0:
		return null

	var pick: int = rng.next_range_i(0, total - 1)
	for affix: Affix in pool:
		if affix.legendary_only or item.has_family(affix.family):
			continue
		pick -= affix.weight
		if pick < 0:
			return affix
	# Unreachable while the weights above summed to `total`; returning the last
	# eligible affix is safer than returning null and silently dropping a roll.
	for i: int in range(pool.size() - 1, -1, -1):
		if not pool[i].legendary_only and not item.has_family(pool[i].family):
			return pool[i]
	return null
