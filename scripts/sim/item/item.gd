class_name Item
extends RefCounted
## A generated item: a base, an item level, a rarity, and the affixes that
## actually rolled on it. ARPG_SPEC.md section 4.5.
##
## A plain RefCounted, not a Resource. Bases and affixes are shared data loaded
## from .tres; an item is one rolled instance of them and is never saved as a
## resource — section 4.9 requires save files to be JSON precisely because a
## .tres can carry a script reference and a save file is untrusted input.

## Section 4.5's tiers, with the affix counts they carry.
enum Rarity {
	COMMON,
	ENCHANTED,
	RARE,
	LEGENDARY,
}

var base: ItemBase
var rarity: Rarity = Rarity.COMMON

## Section 4.5: item level derives from monster/area level and gates affix
## tiers. Stored because a tooltip shows it and the vendor prices against it.
var item_level: int = 1

var rolls: Array[AffixRoll] = []

## The legendary's fixed special modifier, if this is one. It is also present in
## `rolls`, so stat summing does not have to special-case it.
var legendary_power: AffixRoll = null

## ARPG_SPEC.md section 4.5's sockets. `sockets` is how many this item rolled;
## `socketed` holds the gems set into them, so `sockets - socketed.size()` is
## how many are still free.
var sockets: int = 0
var socketed: Array[Item] = []


func _init(from_base: ItemBase, level: int = 1) -> void:
	base = from_base
	item_level = maxi(level, 1)


static func rarity_name(tier: Rarity) -> String:
	match tier:
		Rarity.COMMON: return "Common"
		Rarity.ENCHANTED: return "Enchanted"
		Rarity.RARE: return "Rare"
		Rarity.LEGENDARY: return "Legendary"
	return "Unknown"


func slot() -> ItemSlot.Slot:
	return base.slot


func category() -> ItemSlot.Category:
	return base.category


func is_weapon() -> bool:
	return base.is_weapon()


func grid_size() -> Vector2i:
	return base.grid_size


# --- stats -------------------------------------------------------------------

## Everything this item contributes, affixes plus the base's own armour.
##
## Base armour is folded in here rather than added separately by Equipment, so
## there is exactly one place that answers "what does wearing this give me" and
## the tooltip and the character sheet cannot disagree.
func mods() -> StatMods:
	var out := StatMods.new()
	if base.armor != 0:
		out.add(StatKey.Key.ARMOR, float(base.armor))
	for roll: AffixRoll in rolls:
		out.add(roll.affix.stat, roll.value)
	# Socketed gems contribute through the same bag as affixes, so a gem and an
	# affix granting the same stat cannot be applied by two different routes.
	for gem: Item in socketed:
		out.add(gem.base.gem_stat, gem.base.gem_value)
	return out


# --- sockets -----------------------------------------------------------------

func is_gem() -> bool:
	return base.is_gem()


func free_sockets() -> int:
	return maxi(sockets - socketed.size(), 0)


func has_free_socket() -> bool:
	return free_sockets() > 0


## Sets `gem` into a free socket. Returns false when it is not a gem or there is
## no room, so a caller that took the gem out of the bag can put it back.
func socket(gem: Item) -> bool:
	if gem == null or not gem.is_gem() or not has_free_socket():
		return false
	socketed.append(gem)
	return true


## Pulls every gem back out. Returns them so the caller can bag them.
##
## All-or-nothing rather than per-socket: with no way to target one gem in the
## UI, removing "the last one" would be the only reachable behaviour anyway, and
## a partial removal that silently picks for the player is worse than an honest
## empty-it-out.
func unsocket_all() -> Array[Item]:
	var removed: Array[Item] = socketed.duplicate()
	socketed.clear()
	return removed


## Weapon damage after flat physical affixes. Elemental flat damage is a
## separate damage type and is not folded in here — Phase 6 resolves those as
## their own hits, which is why they stay in mods().
func damage_range() -> Vector2i:
	if not is_weapon():
		return Vector2i.ZERO
	var flat: float = mods().get_value(StatKey.Key.FLAT_PHYSICAL)
	return Vector2i(
		base.damage_min + roundi(flat),
		base.damage_max + roundi(flat))


func affix_count() -> int:
	return rolls.size()


func has_family(family: StringName) -> bool:
	for roll: AffixRoll in rolls:
		if roll.affix.family == family:
			return true
	return false


# --- naming ------------------------------------------------------------------

## Prefix fragment + base name + suffix fragment.
##
## Only the first prefix and first suffix are used. A rare carries up to five
## affixes and stringing them all together produces names nobody can read, so
## the rest live in the tooltip where their numbers are anyway.
func display_name() -> String:
	if legendary_power != null and legendary_power.affix.unique_name != "":
		return legendary_power.affix.unique_name

	var prefix: String = ""
	var suffix: String = ""
	for roll: AffixRoll in rolls:
		if roll.affix.legendary_only:
			continue
		if roll.affix.is_prefix():
			if prefix == "":
				prefix = roll.affix.name_fragment
		elif suffix == "":
			suffix = roll.affix.name_fragment

	var out: String = base.display_name
	if prefix != "":
		out = "%s %s" % [prefix, out]
	if suffix != "":
		out = "%s %s" % [out, suffix]
	return out


# --- value -------------------------------------------------------------------

## Gold value. Scales with rarity and affix count so a rare is visibly worth
## more than the common it dropped next to. Phase 7's vendor buys at a fraction
## of this.
func value() -> int:
	var multiplier: float = 1.0
	match rarity:
		Rarity.ENCHANTED: multiplier = 1.8
		Rarity.RARE: multiplier = 3.2
		Rarity.LEGENDARY: multiplier = 7.5
	var level_scale: float = 1.0 + 0.12 * float(item_level - 1)
	return maxi(1, roundi(float(base.base_value) * multiplier * level_scale))


func describe() -> String:
	var lines := PackedStringArray()
	lines.append("%s [%s, ilvl %d]" % [display_name(), rarity_name(rarity), item_level])
	if is_weapon():
		var damage: Vector2i = damage_range()
		lines.append("  %d-%d physical damage" % [damage.x, damage.y])
	for roll: AffixRoll in rolls:
		lines.append("  %s" % roll.describe())
	return "\n".join(lines)
