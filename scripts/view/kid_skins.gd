class_name KidSkins
extends RefCounted
## Friendly stand-ins for the grotesque monsters while the Squire is played
## (owner, 2026-12-02: "When this character is selected, do not start the game
## with gross or grotesque enemies"). Presentation only: each stand-in is drawn
## in place of its monster, which keeps its stats and behaviour, so nothing in
## `scripts/sim/` changes and the balance holds.
##
## A stand-in with no art yet draws as the plain capsule, never as the original.

const CLASS_ID: StringName = &"squire"

## Monster id -> [stand-in sprite id, stand-in name].
const SKINS: Dictionary = {
	&"husk_shambler": [&"kid_husk_shambler", "Club Goblin"],
	&"bilewretch": [&"kid_bilewretch", "Grumpy Toad"],
	&"barbed_slinger": [&"kid_barbed_slinger", "Slingshot Monkey"],
	&"mireling": [&"kid_husk_shambler", "Club Goblin"],
	&"fen_warlock": [&"kid_fen_warlock", "Frost Imp"],
	&"gravehound": [&"kid_gravehound", "Wild Boar"],
	&"pale_chanter": [&"kid_pale_chanter", "Storm Sprite"],
	&"ashmaw": [&"kid_ashmaw", "Grumpy Bear"],
}
## Scenery not drawn while the Squire is played: the desert's beast bones and
## skulls (seen in play, 2026-12-04).
const HIDDEN_PROPS: Array[StringName] = [&"desert_bones"]


static func hides_prop(prop_id: StringName, class_id: StringName) -> bool:
	return applies(class_id) and HIDDEN_PROPS.has(prop_id)


## Monsters that are fine for a child as they are.
const KEEP: Array[StringName] = [&"hollow_sovereign"]


## Always: this is the kid-safe copy of the game (2026-12-04), where the Squire is
## the only hero and every monster is drawn as its friendly stand-in. The
## argument is kept so the call sites match the original project.
static func applies(_class_id: StringName) -> bool:
	return true


## The sprite to draw for a monster while `class_id` is played.
static func sprite_id(monster_id: StringName, class_id: StringName) -> StringName:
	if not applies(class_id) or not SKINS.has(monster_id):
		return monster_id
	var skin: Array = SKINS[monster_id]
	var id: StringName = skin[0]
	return id


static func display_name(monster_id: StringName, fallback: String, class_id: StringName) -> String:
	if not applies(class_id) or not SKINS.has(monster_id):
		return fallback
	var skin: Array = SKINS[monster_id]
	var name: String = skin[1]
	return name


## True when a monster may be drawn as itself for `class_id`.
static func is_safe_as_is(monster_id: StringName, class_id: StringName) -> bool:
	return not applies(class_id) or KEEP.has(monster_id)
