class_name CombatEvent
extends RefCounted
## One thing that happened in combat on a given tick.
##
## The simulation records these; the view drains them to draw floating numbers
## (ARPG_SPEC.md section 4.8). Keeping them as data rather than calling into the
## view is what lets combat run headlessly in tests.

## What produced the event. Three very different things all arrive here as
## "damage landed on somebody", and anything counting events rather than drawing
## them has to tell them apart: one swing can emit a SWING and several RIDERs on
## the same tick, and a STATUS is one report standing for half a second of
## damage over time. Counting all three as hits inflates the rate and deflates
## the size of a hit, which is exactly backwards for the question they are
## usually being counted to answer.
enum Kind {
	SWING,   ## A declared attack landing: a weapon swing, a skill, a boss special.
	RIDER,   ## An elemental rider riding along on a swing (`World._apply_elemental_riders`).
	STATUS,  ## Accumulated damage over time, reported every half second.
}

var at: Vector2
var result: DamageResult
var target_died: bool = false
var target_was_player: bool = false
var tick: int = 0
var kind: Kind = Kind.SWING


func _init(position: Vector2, damage: DamageResult, died: bool, on_player: bool,
		at_tick: int, event_kind: Kind = Kind.SWING) -> void:
	at = position
	result = damage
	target_died = died
	target_was_player = on_player
	tick = at_tick
	kind = event_kind
