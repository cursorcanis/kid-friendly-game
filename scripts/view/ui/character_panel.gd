class_name CharacterPanel
extends Control
## Character sheet and skill tree. ARPG_SPEC.md sections 4.4 and 4.8.
##
## Reads Hero and asks it to spend points; every rule about whether a point may
## be spent lives in SkillTree.can_allocate, not here. A UI that reimplements
## the allocation rules is a UI that will eventually disagree with the
## simulation about what the player is allowed to do.
##
## Drawn in _draw() rather than built from Control children, for the same reason
## the inventory panel is: the layout is a grid of uniform boxes, and forty of
## them as nodes costs more than it explains.

const PANEL_BG := Color(0.07, 0.07, 0.09, 0.96)
const PANEL_EDGE := Color(0.45, 0.42, 0.50)
const TEXT := Color(0.88, 0.88, 0.92)
const DIM_TEXT := Color(0.58, 0.58, 0.64)
const HEADING := Color(0.96, 0.86, 0.55)

const XP_BAR_BG := Color(0.14, 0.14, 0.18)
const XP_BAR_FG := Color(0.55, 0.78, 0.95)

## Skill node states.
const NODE_LOCKED := Color(0.20, 0.20, 0.24)
const NODE_AVAILABLE := Color(0.28, 0.40, 0.30)
const NODE_RANKED := Color(0.35, 0.55, 0.38)
const NODE_MAXED := Color(0.96, 0.86, 0.55)
const NODE_EDGE := Color(0.50, 0.50, 0.58)
const NODE_ACTIVE_EDGE := Color(0.95, 0.60, 0.35)

const PADDING: float = 16.0
const NODE_W: float = 132.0
const NODE_H: float = 46.0
const NODE_GAP: float = 8.0

## Attribute rows, for click hit-testing. Two lines tall: the name and value on
## one, what the attribute currently buys on the next. Side by side, the
## description ran straight under the skill tree column.
const ATTR_ROW_H: float = 36.0

## Width of the attribute column. The tree starts at _tree_origin().x, so any
## text drawn wider than this collides with it.
const ATTR_COLUMN_W: float = 268.0

var _hero: Hero
var _table: ClassTable

## Skill under the pointer, for the detail line at the bottom.
var _hovered: Skill = null


func _ready() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP


func bind(hero: Hero, table: ClassTable) -> void:
	_hero = hero
	_table = table
	queue_redraw()


func toggle() -> void:
	visible = not visible
	queue_redraw()


## Seconds between repaints while the sheet is open.
##
## Repainting every frame cost about a fifth of the frame budget — forty
## draw_string calls is not free — for values that change slowly. Hover is
## handled separately so the pointer still feels immediate.
const REFRESH_INTERVAL: float = 0.1

var _refresh_timer: float = 0.0


func _process(delta: float) -> void:
	if not visible or _hero == null:
		return

	# Hover changes repaint at once; everything else waits for the timer.
	var under: Skill = _skill_at(get_local_mouse_position())
	if under != _hovered:
		_hovered = under
		_refresh_timer = REFRESH_INTERVAL
		queue_redraw()
		return

	_refresh_timer -= delta
	if _refresh_timer <= 0.0:
		_refresh_timer = REFRESH_INTERVAL
		queue_redraw()


# --- layout ------------------------------------------------------------------

func _attributes_origin() -> Vector2:
	return Vector2(PADDING, PADDING + 108.0)


func _attribute_rect(index: int) -> Rect2:
	var origin: Vector2 = _attributes_origin()
	return Rect2(origin + Vector2(0.0, float(index) * ATTR_ROW_H),
		Vector2(ATTR_COLUMN_W, ATTR_ROW_H - 3.0))


func _tree_origin() -> Vector2:
	return Vector2(300.0, PADDING + 108.0)


func _node_rect(branch: int, row: int) -> Rect2:
	var origin: Vector2 = _tree_origin()
	return Rect2(
		origin + Vector2(float(branch) * (NODE_W + NODE_GAP),
			float(row) * (NODE_H + NODE_GAP)),
		Vector2(NODE_W, NODE_H))


func _skill_at(point: Vector2) -> Skill:
	if _hero == null or _hero.class_def == null:
		return null
	for branch: int in range(SkillTree.BRANCH_COUNT):
		for skill: Skill in _table.branch_skills(_hero.class_def.id, branch):
			if _node_rect(branch, skill.row).has_point(point):
				return skill
	return null


func _attribute_at(point: Vector2) -> int:
	var keys: Array[StatKey.Key] = Attributes.keys()
	for i: int in range(keys.size()):
		if _attribute_rect(i).has_point(point):
			return i
	return -1


# --- input -------------------------------------------------------------------

func _gui_input(event: InputEvent) -> void:
	if _hero == null or not (event is InputEventMouseButton):
		return
	var button := event as InputEventMouseButton
	if not button.is_action_pressed("primary_action"):
		return

	var skill: Skill = _skill_at(button.position)
	if skill != null:
		var _spent: bool = _hero.spend_skill_point(skill)
		accept_event()
		queue_redraw()
		return

	var attribute: int = _attribute_at(button.position)
	if attribute >= 0:
		var _spent_attr: bool = _hero.spend_attribute_point(Attributes.keys()[attribute])
		accept_event()
		queue_redraw()


func _draw() -> void:
	if _hero == null:
		return
	var font: Font = ThemeDB.fallback_font
	if font == null:
		return

	draw_rect(Rect2(Vector2.ZERO, size), PANEL_BG)
	draw_rect(Rect2(Vector2.ZERO, size), PANEL_EDGE, false, 2.0)

	_draw_header(font)
	_draw_attributes(font)
	_draw_tree(font)
	_draw_detail(font)


func _draw_header(font: Font) -> void:
	var class_name_text: String = _hero.class_def.display_name if _hero.class_def != null else "?"
	draw_string(font, Vector2(PADDING, PADDING + 20.0),
		"%s   Level %d" % [class_name_text, _hero.level],
		HORIZONTAL_ALIGNMENT_LEFT, -1, 22, HEADING)

	if _hero.class_def != null:
		draw_string(font, Vector2(PADDING, PADDING + 42.0), _hero.class_def.tagline,
			HORIZONTAL_ALIGNMENT_LEFT, -1, 13, DIM_TEXT)

	# Experience bar.
	var bar := Rect2(Vector2(PADDING, PADDING + 54.0), Vector2(size.x - PADDING * 2.0, 12.0))
	draw_rect(bar, XP_BAR_BG)
	var filled: float = _hero.experience_into_level()
	if filled > 0.0:
		draw_rect(Rect2(bar.position, Vector2(bar.size.x * filled, bar.size.y)), XP_BAR_FG)

	var to_next: int = LevelCurve.xp_to_next(_hero.level)
	var into: int = _hero.experience - LevelCurve.total_xp_for(_hero.level)
	var xp_text: String = "MAX" if to_next <= 0 else "%d / %d xp to level %d" % [
		into, to_next, _hero.level + 1]
	draw_string(font, Vector2(PADDING, PADDING + 84.0), xp_text,
		HORIZONTAL_ALIGNMENT_LEFT, -1, 13, DIM_TEXT)

	draw_string(font, Vector2(PADDING + 220.0, PADDING + 84.0),
		"%d attribute pts   %d skill pts" % [_hero.attribute_points, _hero.skill_points],
		HORIZONTAL_ALIGNMENT_LEFT, -1, 13,
		HEADING if (_hero.attribute_points > 0 or _hero.skill_points > 0) else DIM_TEXT)

	draw_string(font, Vector2(size.x - 230.0, PADDING + 20.0),
		"[C] close   click to spend",
		HORIZONTAL_ALIGNMENT_LEFT, -1, 13, DIM_TEXT)


func _draw_attributes(font: Font) -> void:
	var attributes: Attributes = _hero.effective_attributes()
	var keys: Array[StatKey.Key] = Attributes.keys()
	var spendable: bool = _hero.attribute_points > 0

	for i: int in range(keys.size()):
		var key: StatKey.Key = keys[i]
		var rect: Rect2 = _attribute_rect(i)
		if spendable:
			draw_rect(rect, Color(0.16, 0.20, 0.16))
		draw_string(font, rect.position + Vector2(6.0, 15.0),
			"%s  %d" % [StatKey.display_name(key), attributes.get_value(key)],
			HORIZONTAL_ALIGNMENT_LEFT, rect.size.x - 26.0, 15, TEXT)
		if spendable:
			draw_string(font, rect.position + Vector2(rect.size.x - 16.0, 15.0), "+",
				HORIZONTAL_ALIGNMENT_LEFT, -1, 17, HEADING)
		# What the attribute is currently buying, so a point is an informed
		# choice. Clipped to the column: unclipped, these ran under the tree.
		draw_string(font, rect.position + Vector2(6.0, 30.0), attributes.describe(key),
			HORIZONTAL_ALIGNMENT_LEFT, rect.size.x - 12.0, 11, DIM_TEXT)

	var summary: Vector2 = _attributes_origin() + Vector2(0.0, float(keys.size()) * ATTR_ROW_H + 14.0)
	var lines: Array[String] = [
		"Life      %d / %d" % [_hero.stats.life, _hero.stats.max_life],
		"Mana      %d / %d" % [_hero.mana, _hero.max_mana],
		"Armour    %d" % _hero.stats.armor,
		"Damage    %d-%d" % [_hero.attack.min_damage, _hero.attack.max_damage],
		"Attack    %.2fs" % (float(_hero.attack.cooldown_ticks) / float(World.TICK_RATE)),
		"Crit      %.1f%% x%.2f" % [_hero.stats.crit_chance * 100.0, _hero.stats.crit_multiplier],
		"Dodge     %.1f%%" % (_hero.dodge_chance() * 100.0),
	]
	for i: int in range(lines.size()):
		draw_string(font, summary + Vector2(4.0, float(i) * 18.0 + 12.0), lines[i],
			HORIZONTAL_ALIGNMENT_LEFT, -1, 13, TEXT)


func _draw_tree(font: Font) -> void:
	if _hero.class_def == null or _table == null:
		return
	for branch: int in range(SkillTree.BRANCH_COUNT):
		var skills: Array[Skill] = _table.branch_skills(_hero.class_def.id, branch)
		var header := _node_rect(branch, 0).position - Vector2(0.0, 16.0)
		var spent: int = _hero.skills.points_in_branch(branch)
		draw_string(font, header,
			"%d point%s" % [spent, "" if spent == 1 else "s"],
			HORIZONTAL_ALIGNMENT_LEFT, -1, 12, DIM_TEXT)
		for skill: Skill in skills:
			_draw_node(font, skill)


func _draw_node(font: Font, skill: Skill) -> void:
	var rect: Rect2 = _node_rect(skill.branch, skill.row)
	var rank: int = _hero.skills.rank_of(skill.id)
	var unlocked: bool = _hero.skills.blocked_reason(skill, 1) == ""

	var fill: Color = NODE_LOCKED
	if rank >= skill.max_rank:
		fill = NODE_MAXED
	elif rank > 0:
		fill = NODE_RANKED
	elif unlocked:
		fill = NODE_AVAILABLE
	draw_rect(rect, fill)

	var edge: Color = NODE_ACTIVE_EDGE if skill.is_active() else NODE_EDGE
	draw_rect(rect, edge, false, 2.0 if _hovered == skill else 1.0)

	var label_colour: Color = Color(0.10, 0.10, 0.12) if rank >= skill.max_rank else TEXT
	draw_string(font, rect.position + Vector2(6.0, 18.0), skill.display_name,
		HORIZONTAL_ALIGNMENT_LEFT, rect.size.x - 12.0, 14, label_colour)
	draw_string(font, rect.position + Vector2(6.0, 36.0),
		"%d / %d%s" % [rank, skill.max_rank, "   active" if skill.is_active() else ""],
		HORIZONTAL_ALIGNMENT_LEFT, rect.size.x - 12.0, 12,
		Color(0.10, 0.10, 0.12) if rank >= skill.max_rank else DIM_TEXT)


func _draw_detail(font: Font) -> void:
	var y: float = size.y - 44.0
	if _hovered == null:
		draw_string(font, Vector2(PADDING, y + 16.0),
			"Hover a skill for detail. Deeper rows need %d points per row in their own branch."
				% SkillTree.POINTS_PER_ROW,
			HORIZONTAL_ALIGNMENT_LEFT, -1, 13, DIM_TEXT)
		return

	var rank: int = _hero.skills.rank_of(_hovered.id)
	draw_string(font, Vector2(PADDING, y),
		"%s   %s" % [_hovered.display_name, _hovered.description],
		HORIZONTAL_ALIGNMENT_LEFT, -1, 14, HEADING)

	# Show what the next point buys, not just what is already owned.
	var shown_rank: int = mini(rank + 1, _hovered.max_rank)
	var line: String = "Rank %d: %s" % [shown_rank, _hovered.describe_rank(shown_rank)]
	var reason: String = _hero.skills.blocked_reason(_hovered, _hero.skill_points)
	if reason != "":
		line += "     (%s)" % reason
	draw_string(font, Vector2(PADDING, y + 20.0), line,
		HORIZONTAL_ALIGNMENT_LEFT, -1, 13, TEXT if reason == "" else DIM_TEXT)
