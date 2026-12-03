extends Node2D
## The life and mana orbs at several levels, animating, for reviewing how the
## glass and liquid look (2026-11-25). Never touches a save.
##
##   godot --path . res://tools/orb_show.tscn --write-movie out/o.png --fixed-fps 30 --quit-after 150

func _ready() -> void:
	var bg := ColorRect.new()
	bg.color = Color(0.12, 0.11, 0.13)
	bg.size = Vector2(1280, 720)
	add_child(bg)
	var levels: Array[float] = [1.0, 0.7, 0.45, 0.2]
	for row: int in range(2):
		for i: int in range(levels.size()):
			var orb := ResourceOrb.new()
			orb.kind = ResourceOrb.Kind.LIFE if row == 0 else ResourceOrb.Kind.MANA
			orb.size = Vector2(150, 150)
			orb.position = Vector2(120 + i * 270, 120 + row * 300)
			add_child(orb)
			orb.show_values(roundi(levels[i] * 100.0), 100)
			if row == 0 and i == 0:
				orb.show_potions(3, 0.0)
