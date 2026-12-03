class_name Cover
extends RefCounted
## Whether a standing figure is hidden behind a prop -- a tree, a bush, a
## boulder -- that paints over it (2026-12-01).
##
## Node-free, so it is tested headlessly. Props paint back to front with the
## figures, so only a prop whose foot is further down the screen than the
## figure's can cover it, and only where the prop's painted pixels are opaque:
## a tree's bounding box is mostly air.

## Points on the figure, as fractions of its height above its feet (x as a
## share of the height too). Feet, waist, chest, head, and either side.
const SAMPLES: Array[Vector2] = [Vector2(0.0, -0.12), Vector2(0.0, -0.45), Vector2(0.0, -0.7),
	Vector2(0.0, -0.9), Vector2(-0.18, -0.5), Vector2(0.18, -0.5)]
## How many of the samples must be under paint: one is enough to lose track of
## a small figure in a hedge.
const NEEDED: int = 1


## One prop as `Cover` needs it: its image, where its top-left corner sits in
## the world, and the y of its foot (what the painter's sort used).
class Occluder extends RefCounted:
	var image: Image
	var origin: Vector2
	var foot_y: float

	func _init(img: Image, top_left: Vector2, foot: float) -> void:
		image = img
		origin = top_left
		foot_y = foot

	func rect() -> Rect2:
		return Rect2(origin, Vector2(image.get_size()))

	func opaque_at(world: Vector2) -> bool:
		var local: Vector2i = Vector2i((world - origin).floor())
		if local.x < 0 or local.y < 0 or local.x >= image.get_width() or local.y >= image.get_height():
			return false
		return image.get_pixelv(local).a > 0.5


## True when any of `occluders` in front of a figure standing at `ground`,
## `height` pixels tall, paints over it.
static func is_covered(ground: Vector2, height: float, occluders: Array[Occluder]) -> bool:
	var body := Rect2(ground + Vector2(-height * 0.25, -height), Vector2(height * 0.5, height))
	var hits: int = 0
	for occluder: Occluder in occluders:
		if occluder.foot_y <= ground.y or not occluder.rect().intersects(body):
			continue
		for sample: Vector2 in SAMPLES:
			if occluder.opaque_at(ground + sample * height):
				hits += 1
				if hits >= NEEDED:
					return true
	return false
