class_name AffixRoll
extends RefCounted
## One affix as it landed on one item: the template plus the value that came out
## of its range.
##
## Separate from Affix because Affix is a shared Resource — two items rolling
## "Sturdy" point at the same object, so the rolled number cannot live on it.
## ARPG_SPEC.md section 4.5 requires tooltips to show rolled values, which only
## means anything if the roll is per item.

var affix: Affix
var value: float = 0.0


func _init(from: Affix, rolled: float) -> void:
	affix = from
	value = rolled


## Where in its range this roll landed, 0.0 at the floor and 1.0 at the ceiling.
## A tooltip can show it, and it is how a test asserts a roll is in range without
## caring what the range is.
func quality() -> float:
	var span: float = affix.roll_max - affix.roll_min
	if is_zero_approx(span):
		return 1.0
	return clampf((value - affix.roll_min) / span, 0.0, 1.0)


## "+12 Armour", "+8% Fire Resistance".
func describe() -> String:
	return "%s %s" % [
		StatKey.format_value(affix.stat, value),
		StatKey.display_name(affix.stat),
	]
