class_name ClassTable
extends Resource
## The three playable classes and every skill in their trees, as one data file.
##
## Same reasoning as AffixTable: one ordered array so nothing depends on
## filesystem enumeration order.

@export var classes: Array[ClassDef] = []
@export var skills: Array[Skill] = []


func find_class(class_id: StringName) -> ClassDef:
	for entry: ClassDef in classes:
		if entry != null and entry.id == class_id:
			return entry
	return null


func find_skill(skill_id: StringName) -> Skill:
	for entry: Skill in skills:
		if entry != null and entry.id == skill_id:
			return entry
	return null


## Every skill belonging to one class, in table order.
func skills_for(class_id: StringName) -> Array[Skill]:
	var out: Array[Skill] = []
	for entry: Skill in skills:
		if entry != null and entry.class_id == class_id:
			out.append(entry)
	return out


## One branch of one class's tree, ordered by row.
func branch_skills(class_id: StringName, branch: int) -> Array[Skill]:
	var out: Array[Skill] = []
	for entry: Skill in skills_for(class_id):
		if entry.branch == branch:
			out.append(entry)
	out.sort_custom(func(a: Skill, b: Skill) -> bool: return a.row < b.row)
	return out
