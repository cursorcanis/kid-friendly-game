class_name Hotbar
extends HBoxContainer
## The skill bar. ARPG_SPEC.md section 4.8's "hotbar with skill cooldowns".
##
## An `HBoxContainer` of `HotbarSlot` children, per section 4.8's "using
## containers rather than absolute positions" — the bar does no layout
## arithmetic of its own, and adding a fifth slot means raising
## `Hero.HOTBAR_SLOTS` and nothing else.
##
## The slots are built in code rather than authored into main.tscn because how
## many there are is a simulation fact (`Hero.HOTBAR_SLOTS`), and a scene file
## that hardcoded four would be a second source of truth for it — the same trap
## the options panel's key labels fell into.

## Wide enough for a two-word skill name at the size the slot draws it. At 52
## even "Emberbolt" fell back to its initials, which reads as a missing icon
## rather than as a name that did not fit.
const SLOT_SIZE: float = 68.0
const SLOT_GAP: int = 6

var _hero: Hero = null
var _slots: Array[HotbarSlot] = []


func _ready() -> void:
	add_theme_constant_override("separation", SLOT_GAP)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_slots()


func _build_slots() -> void:
	for index: int in range(Hero.HOTBAR_SLOTS):
		var slot := HotbarSlot.new()
		slot.name = "Slot%d" % (index + 1)
		slot.index = index
		slot.custom_minimum_size = Vector2(SLOT_SIZE, SLOT_SIZE)
		add_child(slot)
		_slots.append(slot)


func bind(hero: Hero) -> void:
	_hero = hero
	refresh()


## Pushes the current state into every slot. Called from the HUD's sampling
## timer rather than per frame — a cooldown sweep four times a second is legible
## and a cooldown sweep sixty times a second is sixty Control redraws.
##
## `target_distance` is how far away what the player is fighting is, in tiles,
## or negative when there is nothing targeted. It exists because reach became a
## real difference between skills when the Warden got a kit rather than a single
## button: `World.use_skill` refuses out of range and says nothing, so without
## this the bar shows a lit, affordable, ready skill that does nothing when
## pressed.
func refresh(target_distance: float = -1.0) -> void:
	if _hero == null:
		return
	for slot: HotbarSlot in _slots:
		slot.show_state(_hero, target_distance)
