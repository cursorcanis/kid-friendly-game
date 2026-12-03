class_name Hero
extends Combatant
## The player: a Combatant that carries gear, gold, a class, a level and a skill
## tree. ARPG_SPEC.md sections 4.4 and 4.5.
##
## `base_stats` is the naked class statline and never changes with gear.
## `stats` is rebuilt from it plus attributes plus equipment plus skills, every
## time any of those move. Mutating `stats` in place instead would compound:
## equip a ring twice, unequip it once, and you keep half the bonus forever.
##
## There is exactly one rebuild path, `recompute()`, and everything that can
## change the character calls it. Two rebuild paths is how a character sheet
## ends up disagreeing with the damage the player actually deals.

var equipment: Equipment
var inventory: Inventory

## ARPG_SPEC.md section 4.5. Phase 7's vendor spends it.
var gold: int = 0

# --- healing draughts (2026-11-16) ---------------------------------------------
#
# The only recovery in the game used to be regeneration, and `--autopsy` found
# the Kestrel losing every first-boss fight as a damage race it could not stay
# in (NOTES.md). The owner chose potions: a belt of draughts drunk on a key,
# each restoring a share of the life pool at once, on a cooldown so they cannot
# be chained into immortality. Found on the floor and sold by the trader; a
# respawn tops the belt back up to what a new character starts with.

## Draughts a new character carries, and the most the belt holds.
const POTIONS_START: int = 3
const POTIONS_MAX: int = 5
## Share of maximum life one draught restores.
const POTION_HEAL_FRACTION: float = 0.4
## Ticks before another can be drunk: four seconds.
const POTION_COOLDOWN_TICKS: int = 240

var potions: int = POTIONS_START
var _potion_cooldown: int = 0

## The unequipped, unskilled character.
var base_stats: Stats

## Unarmed attack, used whenever the main hand is empty.
var base_attack: AttackSpec

## Tiles per second before movement-speed modifiers.
var base_speed: float = 4.5

# --- progression -------------------------------------------------------------

var class_def: ClassDef = null
var skills: SkillTree = null

var level: int = 1
var experience: int = 0

## Attributes bought with level-up points. Class starting attributes live in
## `class_def`; gear and skills contribute separately. Kept apart so a respec
## or a gear change can never eat points the player allocated by hand.
var allocated_attributes: Attributes

## Points not yet spent.
var attribute_points: int = 0
var skill_points: int = 0

## Section 4.4: Focus grants mana, and section 4.4's skills spend it.
var mana: int = 0
var max_mana: int = 40

## Fractional life carried between ticks, for the same reason as mana below.
var _life_remainder: float = 0.0

## Fractional mana carried between ticks. Regeneration is a fraction of maximum
## per second, which at 60 Hz is well under one point per tick — truncating each
## tick would round it to zero and mana would never come back.
var _mana_remainder: float = 0.0

## Ticks remaining on each active skill, by skill id.
var _skill_cooldowns: Dictionary = {}

## Temporary stat bonuses with their own expiry, from shrines (section 4.6).
## Held as parallel arrays of key, amount and ticks rather than as a class,
## because they are summed into the same StatMods bag as everything else and
## never inspected individually.
var _timed_keys: Array[StatKey.Key] = []
var _timed_amounts: PackedFloat32Array = PackedFloat32Array()
var _timed_ticks: PackedInt32Array = PackedInt32Array()


func _init(start_tile: Vector2i = Vector2i.ZERO) -> void:
	super(start_tile)
	equipment = Equipment.new()
	inventory = Inventory.new()
	allocated_attributes = Attributes.new()
	base_stats = Stats.new(120)
	base_attack = AttackSpec.new(3, 6, Damage.Type.PHYSICAL, 30, 1.5)


## Applies a class: statline, starting attributes, tree, free starting skill.
func set_class(definition: ClassDef, table: ClassTable) -> void:
	class_def = definition
	skills = SkillTree.new(table, definition.id)
	# Naming belongs to applying the class, not to whoever happened to build the
	# Hero. Leaving it to the caller meant a Hero constructed outside World kept
	# Combatant's placeholder name.
	display_name = definition.display_name

	base_stats = Stats.new(definition.base_life)
	base_stats.armor = definition.base_armor
	base_stats.crit_chance = definition.base_crit_chance
	base_stats.crit_multiplier = definition.base_crit_multiplier
	base_speed = definition.base_speed
	base_attack = AttackSpec.new(
		definition.unarmed_min, definition.unarmed_max, Damage.Type.PHYSICAL,
		definition.unarmed_cooldown_ticks, 1.5)
	max_mana = definition.base_mana

	# Section 4.4: each class opens with a starting skill, free of charge.
	var starter: Skill = table.find_skill(definition.starting_skill_id)
	if starter != null:
		skills.grant(starter)

	recompute()
	stats.heal_full()
	mana = max_mana


## Class starting attributes plus everything allocated by hand. Gear and skill
## contributions are added during recompute() rather than here, so this stays
## the character's own attributes and a stripped character does not lose points.
func total_attributes() -> Attributes:
	var out: Attributes = allocated_attributes.duplicate_attributes()
	if class_def != null:
		out.might += class_def.start_might
		out.agility += class_def.start_agility
		out.focus += class_def.start_focus
		out.vigor += class_def.start_vigor
	return out


## Attributes including what gear and passives grant. This is what derived
## stats are computed from.
func effective_attributes() -> Attributes:
	var out: Attributes = total_attributes()
	var external: StatMods = _external_mods()
	for key: StatKey.Key in Attributes.keys():
		out.add(key, roundi(external.get_value(key)))
	return out


## Equipment plus allocated passives plus timed bonuses, summed once.
##
## Everything that modifies the character arrives through here, so a shrine
## boon goes through the same rebuild as a ring — and expires the same way,
## by no longer being in the sum.
func _external_mods() -> StatMods:
	var out: StatMods = equipment.total_mods()
	if skills != null:
		out.merge(skills.total_mods())
	for i: int in range(_timed_keys.size()):
		out.add(_timed_keys[i], _timed_amounts[i])
	return out


## Adds a temporary bonus, replacing any existing one on the same stat rather
## than stacking. Two shrines of the same kind should refresh, not compound.
func add_timed_bonus(key: StatKey.Key, amount: float, ticks: int) -> void:
	for i: int in range(_timed_keys.size()):
		if _timed_keys[i] == key:
			_timed_amounts[i] = maxf(_timed_amounts[i], amount)
			_timed_ticks[i] = maxi(_timed_ticks[i], ticks)
			recompute()
			return
	_timed_keys.append(key)
	_timed_amounts.append(amount)
	_timed_ticks.append(ticks)
	recompute()


func has_timed_bonus(key: StatKey.Key) -> bool:
	return _timed_keys.has(key)


func timed_bonus_ticks(key: StatKey.Key) -> int:
	var index: int = _timed_keys.find(key)
	return _timed_ticks[index] if index >= 0 else 0


func clear_timed_bonuses() -> void:
	_timed_keys.clear()
	_timed_amounts.clear()
	_timed_ticks.clear()
	recompute()


## Counts down timed bonuses, rebuilding once if any expired. Called per tick.
func _tick_timed_bonuses() -> void:
	if _timed_keys.is_empty():
		return
	var expired: bool = false
	var keys: Array[StatKey.Key] = []
	var amounts := PackedFloat32Array()
	var ticks := PackedInt32Array()
	for i: int in range(_timed_keys.size()):
		var left: int = _timed_ticks[i] - 1
		if left <= 0:
			expired = true
			continue
		keys.append(_timed_keys[i])
		amounts.append(_timed_amounts[i])
		ticks.append(left)
	_timed_keys = keys
	_timed_amounts = amounts
	_timed_ticks = ticks
	# Only rebuild when something actually left the sum; recomputing every tick
	# for a counter that has not changed the total is wasted work.
	if expired:
		recompute()


# --- the single rebuild path -------------------------------------------------

## Rebuilds `stats`, `attack`, `speed` and `max_mana` from base plus attributes
## plus gear plus passives. Everything that changes the character calls this.
func recompute() -> void:
	var mods: StatMods = _external_mods()
	var attributes: Attributes = effective_attributes()
	var previous_life: int = stats.life if stats != null else base_stats.life

	var rebuilt := Stats.new(base_stats.max_life
		+ roundi(mods.get_value(StatKey.Key.MAX_LIFE))
		+ attributes.bonus_life())
	rebuilt.armor = base_stats.armor + roundi(mods.get_value(StatKey.Key.ARMOR))

	for type: int in range(Damage.TYPE_COUNT):
		var damage_type: Damage.Type = type as Damage.Type
		rebuilt.set_resistance(damage_type, base_stats.get_resistance(damage_type)
			+ roundi(mods.get_value(StatKey.resistance_for(damage_type)))
			+ roundi(attributes.resist_percent()))
		rebuilt.set_flat_added(damage_type, base_stats.get_flat_added(damage_type)
			+ roundi(mods.get_value(StatKey.flat_damage_for(damage_type))))

	# Percentages are stored as percentages on affixes and skills, and as
	# fractions on Stats, so they convert here rather than at every read site.
	rebuilt.crit_chance = base_stats.crit_chance + mods.get_value(StatKey.Key.CRIT_CHANCE) / 100.0
	rebuilt.crit_multiplier = base_stats.crit_multiplier \
		+ mods.get_value(StatKey.Key.CRIT_MULTIPLIER) / 100.0
	# Might raises melee damage; the DAMAGE_PERCENT bucket is additive before
	# being applied once, per section 4.3 step 3.
	rebuilt.damage_multiplier = base_stats.damage_multiplier * (1.0
		+ (mods.get_value(StatKey.Key.DAMAGE_PERCENT)
			+ attributes.melee_damage_percent()) / 100.0)

	rebuilt.life = clampi(previous_life, 0, rebuilt.max_life)
	stats = rebuilt

	speed = base_speed * (1.0 + mods.get_value(StatKey.Key.MOVE_SPEED) / 100.0)
	attack = _build_attack(mods, attributes)

	var base_mana: int = class_def.base_mana if class_def != null else 40
	max_mana = base_mana + attributes.bonus_mana()
	mana = clampi(mana, 0, max_mana)


func _build_attack(mods: StatMods, attributes: Attributes) -> AttackSpec:
	var weapon: Item = equipment.main_hand_weapon()
	var source: AttackSpec = base_attack
	var minimum: int = source.min_damage
	var maximum: int = source.max_damage
	var cooldown: int = source.cooldown_ticks
	var reach: float = source.range_tiles

	if weapon != null:
		var damage: Vector2i = weapon.damage_range()
		minimum = damage.x
		maximum = damage.y
		cooldown = weapon.base.attack_cooldown_ticks
		reach = weapon.base.attack_range

	# Attack speed shortens the cooldown. Section 4.3 counts cooldowns in ticks,
	# so this stays an integer tick count and never becomes a rate in seconds.
	var haste: float = 1.0 + (mods.get_value(StatKey.Key.ATTACK_SPEED)
		+ attributes.attack_speed_percent()) / 100.0
	cooldown = maxi(1, roundi(float(cooldown) / maxf(haste, 0.01)))

	return AttackSpec.new(minimum, maximum, Damage.Type.PHYSICAL, cooldown, reach)


## Section 4.4: Agility grants a chance to avoid a hit outright.
##
## Deliberately not part of section 4.3's six-step damage pipeline — that order
## is fixed and this is a different question, asked before any damage is rolled.
func dodge_chance() -> float:
	return effective_attributes().dodge_chance()


# --- experience and levelling ------------------------------------------------

## Awards experience and levels up as far as it carries. Returns how many levels
## were gained, so the view can announce them.
func gain_experience(amount: int) -> int:
	if amount <= 0 or level >= LevelCurve.MAX_LEVEL:
		return 0
	experience += amount
	var new_level: int = LevelCurve.level_for_xp(experience)
	if new_level <= level:
		return 0
	var gained: int = new_level - level
	level = new_level
	attribute_points += gained * LevelCurve.ATTRIBUTE_POINTS_PER_LEVEL
	skill_points += gained * LevelCurve.SKILL_POINTS_PER_LEVEL
	recompute()
	# Levelling refills. Section 4.4 does not say so, but a level-up mid-fight
	# that raises maximum life while leaving current life untouched reads as a
	# punishment for the thing that just went well.
	stats.heal_full()
	mana = max_mana
	return gained


## Section 4.3: dying costs a percentage of experience. Never a level — losing
## a level would also have to claw back spent points, and taking away a skill
## the player has been using is a worse punishment than the death itself.
func lose_experience_fraction(fraction: float) -> int:
	var floor_xp: int = LevelCurve.total_xp_for(level)
	var loss: int = roundi(float(experience) * clampf(fraction, 0.0, 1.0))
	var lowest: int = floor_xp
	var after: int = maxi(experience - loss, lowest)
	var lost: int = experience - after
	experience = after
	return lost


func experience_into_level() -> float:
	return LevelCurve.progress_within_level(experience)


# --- attribute allocation ----------------------------------------------------

func spend_attribute_point(key: StatKey.Key) -> bool:
	if attribute_points <= 0:
		return false
	if not Attributes.keys().has(key):
		return false
	allocated_attributes.add(key, 1)
	attribute_points -= 1
	recompute()
	return true


func spend_skill_point(skill: Skill) -> bool:
	if skills == null or not skills.allocate(skill, skill_points):
		return false
	skill_points -= 1
	recompute()
	return true


# --- mana and skill cooldowns ------------------------------------------------

## Called once per simulation tick.
func tick_resources() -> void:
	_tick_timed_bonuses()
	if _potion_cooldown > 0:
		_potion_cooldown -= 1
	for skill_id: StringName in _skill_cooldowns.keys():
		var remaining: int = _skill_cooldowns[skill_id]
		if remaining > 0:
			_skill_cooldowns[skill_id] = remaining - 1

	_tick_life_regen()

	if mana >= max_mana or class_def == null:
		_mana_remainder = 0.0
		return
	# Fractions are carried rather than truncated: 3% of 40 mana per second is
	# 0.02 per tick, which floors to nothing every single tick.
	_mana_remainder += float(max_mana) * (class_def.mana_regen_percent / 100.0) \
		/ float(World.TICK_RATE)
	var whole: int = floori(_mana_remainder)
	if whole > 0:
		_mana_remainder -= float(whole)
		mana = mini(mana + whole, max_mana)


## Section 4.3's only sustain. Same carry-the-fraction shape as mana: 1.2% of
## 157 life per second is 0.03 per tick, which floors to nothing every tick and
## would regenerate exactly zero.
##
## Only ticks while alive, so a corpse does not heal its way through the respawn
## delay and come back before the death has been registered.
func _tick_life_regen() -> void:
	if class_def == null or not is_alive() or stats.life >= stats.max_life:
		_life_remainder = 0.0
		return
	_life_remainder += float(stats.max_life) * (class_def.life_regen_percent / 100.0) \
		/ float(World.TICK_RATE)
	var whole: int = floori(_life_remainder)
	if whole > 0:
		_life_remainder -= float(whole)
		stats.heal(whole)


func skill_cooldown_remaining(skill_id: StringName) -> int:
	if not _skill_cooldowns.has(skill_id):
		return 0
	var remaining: int = _skill_cooldowns[skill_id]
	return maxi(remaining, 0)


func can_use_skill(skill: Skill) -> bool:
	if skill == null or skills == null or not skill.is_active():
		return false
	if skills.rank_of(skill.id) <= 0:
		return false
	if skill_cooldown_remaining(skill.id) > 0:
		return false
	return mana >= skill.mana_cost


## Whether `skill` could touch something `distance` tiles away.
##
## Separate from `can_use_skill` because distance is the one requirement the hero
## cannot answer alone — it needs a target, which belongs to the world. It lives
## here rather than in either caller so that `World.use_skill` and the hotbar
## agree by construction: a bar that greys a slot on its own arithmetic is a
## second opinion, and the version that promised a cast the key press then
## refused would be the one the player believed.
func skill_reaches(skill: Skill, distance: float) -> bool:
	if skill == null:
		return false
	return distance <= skill.range_tiles


## Spends the cost and starts the cooldown. The caller resolves the damage —
## this only owns the resources, so a skill that finds no target still costs
## what it cost.
func commit_skill(skill: Skill) -> bool:
	if not can_use_skill(skill):
		return false
	mana -= skill.mana_cost
	_skill_cooldowns[skill.id] = skill.cooldown_ticks
	return true


## How many hotbar slots the UI offers. The character can allocate more actives
## than this; the ones past the end simply are not on the bar.
const HOTBAR_SLOTS: int = 4


## Which hotbar slot is armed. Indexes `skills.allocated_actives()`, so it is a
## position on the bar rather than a skill id — a slot that empties because the
## tree was reset falls back rather than dangling.
var selected_slot: int = 0


## Arms a hotbar slot. Returns false, changing nothing, when the slot is out of
## range or holds no skill: a keypress that silently armed nothing would leave
## the player pressing the cast key at a skill they did not choose.
func select_slot(slot: int) -> bool:
	if slot < 0 or slot >= HOTBAR_SLOTS:
		return false
	if hotbar_skill(slot) == null:
		return false
	selected_slot = slot
	return true


## The skill on hotbar slot `slot`, or null if the character has not allocated
## that many actives yet.
func hotbar_skill(slot: int) -> Skill:
	if skills == null or slot < 0 or slot >= HOTBAR_SLOTS:
		return null
	var actives: Array[Skill] = skills.allocated_actives()
	if slot >= actives.size():
		return null
	return actives[slot]


## The active the player is currently swinging with, or null.
##
## Falls back to the first allocated active when the armed slot is empty, which
## is what happens to a character who armed slot 3 and then respecced. Silently
## casting nothing would read as the cast key being broken.
func selected_active() -> Skill:
	var chosen: Skill = hotbar_skill(selected_slot)
	if chosen != null:
		return chosen
	if skills == null:
		return null
	var actives: Array[Skill] = skills.allocated_actives()
	if actives.is_empty():
		return null
	return actives[0]


# --- gear handling -----------------------------------------------------------

## Equips `item`, putting whatever comes off into the bag. Returns false and
## changes nothing when the bag has no room for the displaced piece — swapping
## gear must never destroy an item.
func equip_from_inventory(item: Item) -> bool:
	if item == null:
		return false
	var positions: Array[Equipment.Position] = Equipment.positions_for(item)
	if positions.is_empty():
		return false

	var target: Equipment.Position = positions[0]
	for position: Equipment.Position in positions:
		if not equipment.is_occupied(position):
			target = position
			break

	return _equip_into(item, target)


## Equips `item` into a *named* position rather than the first one free.
##
## This is what a drag onto a particular slot needs and a click can never
## express: with two ring fingers full, `equip_from_inventory` always displaces
## the left one, so the right ring is unreplaceable by clicking. Refuses a
## position the item does not belong in — dropping a helmet on the boot slot is
## a miss, not an instruction to wear it on the feet.
func equip_from_inventory_at(item: Item, position: Equipment.Position) -> bool:
	if item == null:
		return false
	if not Equipment.positions_for(item).has(position):
		return false
	return _equip_into(item, position)


## The shared half of both equip paths: swap `item` into `target`, putting
## whatever comes off into the bag, and refuse outright rather than destroying
## the displaced piece when there is nowhere to put it.
func _equip_into(item: Item, target: Equipment.Position) -> bool:
	var displaced: Item = equipment.get_item(target)
	if displaced == item:
		return false
	var was_in_bag: bool = inventory.has(item)
	if was_in_bag:
		var _removed: bool = inventory.remove(item)

	if displaced != null and not inventory.can_add(displaced):
		# Put it back exactly as it was and refuse.
		if was_in_bag:
			var _restored: bool = inventory.add(item)
		return false

	var _swapped: Item = equipment.equip_at(item, target)
	if displaced != null:
		var _stored: bool = inventory.add(displaced)
	recompute()
	return true


## Takes a piece off into the bag. Returns false when the bag is full, leaving
## it equipped.
func unequip_to_inventory(position: Equipment.Position) -> bool:
	var item: Item = equipment.get_item(position)
	if item == null:
		return false
	if not inventory.can_add(item):
		return false
	var _removed: Item = equipment.unequip(position)
	var _stored: bool = inventory.add(item)
	recompute()
	return true


## Takes a piece off into a *named* bag cell rather than the first one it fits.
## The drag counterpart of `unequip_to_inventory`, and refused as a whole when
## the footprint is occupied or off the grid — half-unequipping would leave the
## item worn by the stat block and gone from the slot.
func unequip_to_cell(position: Equipment.Position, origin: Vector2i) -> bool:
	var item: Item = equipment.get_item(position)
	if item == null:
		return false
	if not inventory.fits(item, origin):
		return false
	var _removed: Item = equipment.unequip(position)
	var _stored: bool = inventory.place(item, origin)
	recompute()
	return true


## Sets a gem from the bag into the first equipped item with a free socket.
## ARPG_SPEC.md section 4.5.
##
## Returns false and changes nothing when the item is not a gem or nothing worn
## has room, so the caller never has to undo a half-finished socketing.
func socket_gem(gem: Item) -> bool:
	if gem == null or not gem.is_gem() or not inventory.has(gem):
		return false
	var target: Item = first_socketable()
	if target == null:
		return false
	if not target.socket(gem):
		return false
	var _removed: bool = inventory.remove(gem)
	recompute()
	return true


## The first equipped item with a socket to spare, in position order.
func first_socketable() -> Item:
	for i: int in range(Equipment.POSITION_COUNT):
		var worn: Item = equipment.get_item(i as Equipment.Position)
		if worn != null and worn.has_free_socket():
			return worn
	return null


## Pulls every gem out of `item` and puts them back in the bag. Refuses when the
## bag cannot hold them all, rather than destroying the overflow.
func unsocket_gems(item: Item) -> bool:
	if item == null or item.socketed.is_empty():
		return false
	if inventory.free_cells() < item.socketed.size():
		return false
	for gem: Item in item.unsocket_all():
		var _stored: bool = inventory.add(gem)
	recompute()
	return true


## True when a draught can be drunk right now.
func can_drink() -> bool:
	return potions > 0 and _potion_cooldown <= 0 and is_alive() and stats.life < stats.max_life


## Drinks a draught. Returns the life restored, or 0 when none was drunk --
## an empty belt, the cooldown, or already at full life (a draught is not
## wasted on a full pool).
func drink_potion() -> int:
	if not can_drink():
		return 0
	var before: int = stats.life
	stats.heal(maxi(1, roundi(float(stats.max_life) * POTION_HEAL_FRACTION)))
	potions -= 1
	_potion_cooldown = POTION_COOLDOWN_TICKS
	return stats.life - before


## Ticks left before the next draught, and the share of the cooldown left.
func potion_cooldown() -> int:
	return _potion_cooldown


func potion_cooldown_fraction() -> float:
	return float(_potion_cooldown) / float(POTION_COOLDOWN_TICKS)


## Adds up to `count` draughts and returns how many fit.
func add_potions(count: int) -> int:
	var taken: int = clampi(count, 0, POTIONS_MAX - potions)
	potions += taken
	return taken


func add_gold(amount: int) -> void:
	gold = maxi(0, gold + amount)


## Kept so Phase 4's callers and tests keep working; recompute() is the name
## that describes what it now does, since skills and attributes feed it too.
func refresh_from_equipment() -> void:
	recompute()
