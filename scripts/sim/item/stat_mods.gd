class_name StatMods
extends RefCounted
## A bag of stat totals, summed from every equipped item.
##
## Backed by a PackedFloat32Array indexed by StatKey.Key rather than a
## Dictionary, for the same reason Stats holds resistances that way: a
## Dictionary read comes back as Variant, which the project's unsafe_* = error
## settings reject at every call site.
##
## Everything is additive. ARPG_SPEC.md section 4.3 reserves multiplicative
## stacking for step 3 of the damage pipeline, where DAMAGE_PERCENT is applied
## once as a single combined figure — two +20% rings are +40%, not +44%.
## Multiplicative-per-item stacking is a legendary-modifier behaviour, and
## legendaries carry it as a special modifier rather than as an affix.

var _values: PackedFloat32Array


func _init() -> void:
	_values = PackedFloat32Array()
	_values.resize(StatKey.COUNT)


func get_value(key: StatKey.Key) -> float:
	return _values[key]


func add(key: StatKey.Key, amount: float) -> void:
	_values[key] += amount


func set_value(key: StatKey.Key, amount: float) -> void:
	_values[key] = amount


func has_any(key: StatKey.Key) -> bool:
	return not is_zero_approx(_values[key])


## Sums `other` into this bag.
func merge(other: StatMods) -> void:
	for i: int in range(StatKey.COUNT):
		_values[i] += other._values[i]


func duplicate_mods() -> StatMods:
	var copy := StatMods.new()
	copy._values = _values.duplicate()
	return copy


## Every non-zero entry, in enum order. Tooltips and the character sheet read
## this rather than probing all 21 keys.
func non_zero_keys() -> Array[StatKey.Key]:
	var out: Array[StatKey.Key] = []
	for i: int in range(StatKey.COUNT):
		if not is_zero_approx(_values[i]):
			out.append(i as StatKey.Key)
	return out


func is_empty() -> bool:
	for i: int in range(StatKey.COUNT):
		if not is_zero_approx(_values[i]):
			return false
	return true


func describe() -> String:
	var lines := PackedStringArray()
	for key: StatKey.Key in non_zero_keys():
		lines.append("%s %s" % [
			StatKey.format_value(key, _values[key]),
			StatKey.display_name(key),
		])
	return ", ".join(lines)
