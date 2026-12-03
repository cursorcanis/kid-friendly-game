class_name ItemTooltip
extends RefCounted
## Builds tooltip text for an item, including the comparison against whatever
## is already worn in that slot. ARPG_SPEC.md section 4.5.
##
## Deliberately a plain text builder rather than a Control. The comparison is
## the part with actual logic in it — which stat went up, by how much, against
## which of two ring slots — and keeping it out of the scene tree means it can
## be asserted on in a headless test instead of eyeballed.

const RARITY_NAMES: Array[String] = ["Common", "Enchanted", "Rare", "Legendary"]


## Full tooltip for `item`. When `equipment` is supplied, a comparison block is
## appended for the slot this item would go into.
static func build(item: Item, equipment: Equipment = null) -> String:
	if item == null:
		return ""
	var lines := PackedStringArray()
	lines.append(item.display_name())
	lines.append("%s  %s  ilvl %d" % [
		RARITY_NAMES[item.rarity],
		ItemSlot.slot_name(item.slot()),
		item.item_level,
	])

	if item.is_weapon():
		var damage: Vector2i = item.damage_range()
		lines.append("%d-%d damage   %.2f/sec" % [
			damage.x, damage.y, _attacks_per_second(item)])

	if item.base.armor > 0:
		lines.append("%d armour" % item.base.armor)

	# A gem's whole point is the bonus it grants once set, so that is what the
	# tooltip leads with rather than the empty stat block a gem otherwise has.
	if item.is_gem():
		lines.append("Set into a socket: %s %s" % [
			StatKey.format_value(item.base.gem_stat, item.base.gem_value),
			StatKey.display_name(item.base.gem_stat),
		])

	for roll: AffixRoll in item.rolls:
		var marker: String = "* " if roll.affix.legendary_only else "  "
		lines.append("%s%s" % [marker, roll.describe()])

	if item.sockets > 0:
		lines.append("Sockets: %d used of %d" % [item.socketed.size(), item.sockets])
		for gem: Item in item.socketed:
			lines.append("  o %s  %s %s" % [
				gem.base.display_name,
				StatKey.format_value(gem.base.gem_stat, gem.base.gem_value),
				StatKey.display_name(gem.base.gem_stat),
			])

	lines.append("Worth %d gold" % item.value())

	if equipment != null:
		var comparison: String = compare(item, equipment)
		if comparison != "":
			lines.append("")
			lines.append(comparison)
	return "\n".join(lines)


static func _attacks_per_second(item: Item) -> float:
	var ticks: int = maxi(item.base.attack_cooldown_ticks, 1)
	return float(World.TICK_RATE) / float(ticks)


## The stat-by-stat difference against what is currently worn.
##
## For a ring, the comparison is against the *weaker* of the two worn rings —
## that is the one the player would actually replace, so comparing against the
## stronger one would tell them a genuine upgrade is a downgrade.
static func compare(item: Item, equipment: Equipment) -> String:
	var against: Item = _comparison_target(item, equipment)
	if against == null:
		return "(nothing equipped in that slot)"
	if against == item:
		return "(currently equipped)"

	var mine: StatMods = item.mods()
	var theirs: StatMods = against.mods()
	var lines := PackedStringArray()
	lines.append("vs %s:" % against.display_name())

	var any: bool = false
	for i: int in range(StatKey.COUNT):
		var key: StatKey.Key = i as StatKey.Key
		var delta: float = mine.get_value(key) - theirs.get_value(key)
		if is_zero_approx(delta):
			continue
		any = true
		lines.append("  %s %s" % [
			StatKey.format_value(key, delta),
			StatKey.display_name(key),
		])

	if item.is_weapon() and against.is_weapon():
		var damage_delta: int = item.damage_range().y - against.damage_range().y
		if damage_delta != 0:
			any = true
			lines.append("  %+d top-end damage" % damage_delta)

	if not any:
		lines.append("  (identical)")
	return "\n".join(lines)


## The worn item this one would replace.
static func _comparison_target(item: Item, equipment: Equipment) -> Item:
	var positions: Array[Equipment.Position] = Equipment.positions_for(item)
	if positions.is_empty():
		return null

	var weakest: Item = null
	for position: Equipment.Position in positions:
		var worn: Item = equipment.get_item(position)
		if worn == null:
			# An empty slot is what the item would go into, so there is nothing
			# to compare against and no reason to keep looking.
			return null
		if weakest == null or worn.value() < weakest.value():
			weakest = worn
	return weakest
