class_name SkillTree
extends RefCounted
## One character's allocated skill ranks. ARPG_SPEC.md section 4.4.
##
## The Skill resources are shared templates; this holds the ranks, the same way
## AffixRoll holds a rolled value against a shared Affix.
##
## Allocation is validated rather than trusted: `can_allocate` is the single
## authority on whether a point may be spent, and both the UI and the tests ask
## it rather than reimplementing the rules.

## Points that must already be spent in a branch before its row N unlocks.
## Row 0 is free, row 1 needs 2 in-branch, row 2 needs 4, row 3 needs 6.
const POINTS_PER_ROW: int = 2

const BRANCH_COUNT: int = 3

var class_id: StringName = &""

## Skill id -> allocated rank. Only allocated skills appear.
var _ranks: Dictionary = {}

var _table: ClassTable


func _init(table: ClassTable, from_class: StringName) -> void:
	_table = table
	class_id = from_class


func rank_of(skill_id: StringName) -> int:
	if not _ranks.has(skill_id):
		return 0
	var stored: int = _ranks[skill_id]
	return stored


func total_spent() -> int:
	var total: int = 0
	for skill_id: StringName in _ranks.keys():
		total += rank_of(skill_id)
	return total


func points_in_branch(branch: int) -> int:
	var total: int = 0
	for skill: Skill in _table.skills_for(class_id):
		if skill.branch == branch:
			total += rank_of(skill.id)
	return total


## Points needed in a skill's own branch before it can be touched at all.
static func required_branch_points(skill: Skill) -> int:
	return skill.row * POINTS_PER_ROW


## Why a point cannot go here, or "" when it can. A string rather than a bool so
## the UI can say what is wrong instead of just refusing.
func blocked_reason(skill: Skill, available_points: int) -> String:
	if skill == null:
		return "no such skill"
	if skill.class_id != class_id:
		return "belongs to another class"
	if available_points <= 0:
		return "no skill points"
	if rank_of(skill.id) >= skill.max_rank:
		return "already at maximum rank"
	var needed: int = required_branch_points(skill)
	var have: int = points_in_branch(skill.branch)
	if have < needed:
		return "needs %d points in this branch (have %d)" % [needed, have]
	return ""


func can_allocate(skill: Skill, available_points: int) -> bool:
	return blocked_reason(skill, available_points) == ""


## Spends one point. Returns false and changes nothing when it is not allowed.
func allocate(skill: Skill, available_points: int) -> bool:
	if not can_allocate(skill, available_points):
		return false
	_ranks[skill.id] = rank_of(skill.id) + 1
	return true


## Grants a rank without spending a point, for a class's free starting skill.
func grant(skill: Skill) -> void:
	if skill == null:
		return
	_ranks[skill.id] = mini(rank_of(skill.id) + 1, skill.max_rank)


## Wipes every allocation. Section 4.4 does not ask for respeccing, but death
## and levelling both rebuild the character's stats from scratch and a reset
## keeps that path honest — and a test needs it.
func reset() -> void:
	_ranks.clear()


## Every allocated skill, in table order.
func allocated() -> Array[Skill]:
	var out: Array[Skill] = []
	for skill: Skill in _table.skills_for(class_id):
		if rank_of(skill.id) > 0:
			out.append(skill)
	return out


func allocated_actives() -> Array[Skill]:
	var out: Array[Skill] = []
	for skill: Skill in allocated():
		if skill.is_active():
			out.append(skill)
	return out


## Everything the allocated passives contribute, in the same StatMods bag
## equipment uses — so a skill point and an affix reach the character's stats
## through identical machinery, and neither can be applied twice.
func total_mods() -> StatMods:
	var out := StatMods.new()
	for skill: Skill in allocated():
		if skill.is_active():
			continue
		out.add(skill.stat, skill.value_at(rank_of(skill.id)))
	return out
