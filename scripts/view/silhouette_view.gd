class_name SilhouetteView
extends Node2D
## Outlines of the figures a tree or bush is hiding, painted over everything
## else in the world (2026-12-01). EntityView decides who is covered (`Cover`)
## and hands over exactly what it painted, so the outline sits on the figure's
## own pose; this node repaints those sprites through `silhouette.gdshader`.

const SHADER: Shader = preload("res://resources/shaders/silhouette.gdshader")
## The hero in gold, enemies in red, so it is clear who is where.
const HERO_OUTLINE := Color(1.0, 0.84, 0.36)
const ENEMY_OUTLINE := Color(0.98, 0.32, 0.26)


## One covered figure, as EntityView painted it.
class Painted extends RefCounted:
	var sprite: ActorSprite
	var ground: Vector2
	var gait: Gait
	var facing: Vector2
	var swing: float
	var colour: Color


var _painted: Array[Painted] = []


func _ready() -> void:
	var mat := ShaderMaterial.new()
	mat.shader = SHADER
	material = mat


func show_covered(painted: Array[Painted]) -> void:
	_painted = painted
	queue_redraw()


func covered_count() -> int:
	return _painted.size()


func _draw() -> void:
	for p: Painted in _painted:
		EntityView.paint_sprite(self, p.sprite, p.ground, p.gait, p.facing, p.colour, p.swing)
