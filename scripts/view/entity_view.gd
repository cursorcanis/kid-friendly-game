class_name EntityView
extends Node2D
## Draws whatever moves: the player, monsters, corpses and floating damage
## numbers. Redrawn every frame against an interpolated position.
##
## ARPG_SPEC.md section 3 requires interpolated rendering over a fixed 60 Hz
## tick. Godot's own physics interpolation moves Node2D transforms, but this
## node paints in _draw() from simulation state, so it interpolates explicitly
## between each actor's previous and current tick positions.

const PLAYER_COLOR := Color(0.55, 0.78, 0.95)
const PLAYER_EDGE_COLOR := Color(0.85, 0.94, 1.0)
const MONSTER_COLOR := Color(0.82, 0.42, 0.38)
const MONSTER_EDGE_COLOR := Color(1.0, 0.72, 0.62)
const MONSTER_AGGRO_COLOR := Color(1.0, 0.55, 0.35)
const CORPSE_COLOR := Color(0.28, 0.20, 0.20, 0.65)
const SHADOW_COLOR := Color(0.0, 0.0, 0.0, 0.30)
const PATH_COLOR := Color(0.55, 0.78, 0.95, 0.30)
const TARGET_COLOR := Color(0.95, 0.80, 0.45, 0.75)
const TARGET_RING_COLOR := Color(1.0, 0.45, 0.35, 0.9)

const LIFE_BAR_BG := Color(0.08, 0.06, 0.08, 0.85)
const LIFE_BAR_FG := Color(0.75, 0.25, 0.25)
const LIFE_BAR_PLAYER := Color(0.35, 0.80, 0.45)

const CRIT_COLOR := Color(1.0, 0.85, 0.35)
const HIT_COLOR := Color(1.0, 0.93, 0.88)
const PLAYER_HURT_COLOR := Color(1.0, 0.45, 0.45)

## Rarity colours, indexed by Item.Rarity. The whole readability of a loot game
## rests on telling a common from a rare across a room, so these are picked to
## separate at a glance rather than to be pretty.
const RARITY_COLORS: Array[Color] = [
	Color(0.82, 0.82, 0.86),   # common — plain grey-white
	Color(0.45, 0.75, 1.00),   # enchanted — blue
	Color(1.00, 0.85, 0.30),   # rare — gold
	Color(1.00, 0.50, 0.15),   # legendary — orange
]
const GOLD_COLOR := Color(1.0, 0.88, 0.45)
const HEAL_COLOR := Color(0.45, 0.95, 0.45)

## A blow landing (2026-11-16): the struck figure flashes for a moment -- red
## for the hero, white-hot for a monster -- so a hit reads on the figure
## itself, not only on the number above it.
const FLASH_SECONDS: float = 0.14
const HURT_FLASH := Color(1.9, 0.45, 0.45)
const HIT_FLASH := Color(2.2, 2.0, 1.8)
var _flash: Dictionary[Combatant, float] = {}
## The monster under the cursor, ringed so the player sees what a click will
## attack. Set by main.gd each frame.
var hovered: Monster = null
const HOVER_RING := Color(1.0, 0.35, 0.25, 0.95)
const DROP_LABEL_BG := Color(0.05, 0.05, 0.07, 0.72)

const BODY_RADIUS: float = 9.0
const BODY_HEIGHT: float = 24.0
const MONSTER_RADIUS: float = 8.0
const MONSTER_HEIGHT: float = 20.0

## Bosses are drawn larger so they read as a different kind of thing at a
## glance, before any health bar is visible.
const BOSS_RADIUS: float = 15.0
const BOSS_HEIGHT: float = 34.0
const BOSS_COLOR := Color(0.62, 0.24, 0.30)
const BOSS_EDGE_COLOR := Color(1.0, 0.62, 0.42)
const RARE_EDGE_COLOR := Color(0.98, 0.80, 0.35)

## The boss telegraph. ARPG_SPEC.md section 4.6 asks for a *telegraphed*
## multi-phase pattern — the point is that the player sees the special coming
## and walks out, so the danger area is drawn on the floor and fills up as the
## wind-up completes.
const TELEGRAPH_EDGE := Color(1.0, 0.42, 0.28, 0.95)
const TELEGRAPH_FILL := Color(1.0, 0.30, 0.20, 0.20)
const TELEGRAPH_SWEEP := Color(1.0, 0.68, 0.35, 0.55)

## Status effect tints, indexed by StatusEffect.Kind. A combatant carrying an
## effect is washed towards its colour, so "why am I taking damage" is legible
## without reading a number.
const STATUS_COLORS: Array[Color] = [
	Color(1.0, 0.45, 0.15),   # BURN
	Color(0.55, 0.85, 1.0),   # CHILL
	Color(1.0, 0.92, 0.35),   # SHOCK
	Color(0.55, 0.90, 0.35),  # POISON
	Color(0.85, 0.20, 0.25),  # BLEED
]

## How far a status pulls the body colour, and the size of the pips above it.
const STATUS_TINT_STRENGTH: float = 0.45
const STATUS_PIP_RADIUS: float = 2.6
const STATUS_PIP_GAP: float = 7.0

## Seconds a floating damage number stays up, and how far it drifts.
const NUMBER_LIFETIME: float = 0.85
const NUMBER_RISE: float = 34.0

## One floating combat number. A typed class rather than a Dictionary: every
## Dictionary read comes back as Variant, which the project's unsafe_* = error
## settings reject at the point of use.
class FloatingNumber extends RefCounted:
	var at: Vector2
	var text: String
	var colour: Color
	var age: float = 0.0

	func _init(position: Vector2, label: String, tint: Color) -> void:
		at = position
		text = label
		colour = tint


var _world: World
var _alpha: float = 0.0

## Trees, bushes, rocks and cacti on an outdoor floor (`PropField`), and the art
## for each id. Rebuilt when the floor changes. Drawn here rather than in the
## tile layer so they sort with the actors by depth: a tree in front of the hero
## covers him, one behind him does not.
var _props: Array[PropField.Prop] = []
var _props_level: Level = null
var _prop_art: Dictionary[StringName, ActorSprite] = {}

## How far past the screen edge a prop is still drawn, in pixels: a tall tree
## rooted just below the screen still reaches up into it.
const PROP_MARGIN: float = 220.0
var _numbers: Array[FloatingNumber] = []


## One walk cycle per actor, keyed by the actor itself. Typed rather than a bare
## Dictionary for the same reason `FloatingNumber` is a class: an untyped read
## comes back as Variant, which the project's unsafe_* = error settings reject.
var _gaits: Dictionary[Actor, Gait] = {}

## The player's painted sprite, or null for a class with no art yet -- in which
## case the capsule is drawn exactly as before.
var _hero_sprite: ActorSprite = null
## When the player is mid-swing, which plays the hero's attack strip.
var _swing: SwingClock = SwingClock.new()

## One sprite per monster, because facing is per actor; null for a type with no
## art. Cleared with the gaits, on the same lifetime.
var _monster_sprites: Dictionary[Monster, ActorSprite] = {}
## One swing clock per monster with art, on the same lifetime as its sprite. A
## monster's swing restarts its cooldown just as the player's does, a dodged
## one included -- it swung and missed, which is what the strike shows.
var _monster_swings: Dictionary[Monster, SwingClock] = {}

## Stones, bolts and lightning in flight. Pictures of hits that already landed.
var _shots: ShotField = ShotField.new()
## Where covered figures are outlined (2026-12-01); main.gd sets it. Each frame
## records what it painted, and the ones a prop hides are handed over.
var silhouettes: SilhouetteView = null
var _painted: Array[SilhouetteView.Painted] = []
var _prop_images: Dictionary[StringName, Image] = {}
## Painted shot art by sprite id; null where there is none.
var _shot_art: Dictionary = {}
## Roughly where a figure is hit or throws from, above its feet, in pixels.
const CHEST_HEIGHT: float = 22.0

## Seconds since each dead monster fell, for the topple. A corpse with a sprite
## is the creature itself lying where it died, not a brown disc.
var _fallen: Dictionary[Monster, float] = {}
const FALL_SECONDS: float = 0.35
## A puff of dust where the body lands (2026-11-27), for this long after.
const DUST_SECONDS: float = 0.9
const SETTLED_SECONDS: float = FALL_SECONDS + DUST_SECONDS
const DUST_COLOUR := Color(0.74, 0.68, 0.58)
const CORPSE_TINT := Color(0.34, 0.30, 0.30, 0.85)
## A body on the ground is seen from above: its length is foreshortened.
const CORPSE_FLATTEN: float = 0.6


func bind(world: World) -> void:
	_world = world
	_numbers.clear()
	_gaits.clear()
	_monster_sprites.clear()
	_monster_swings.clear()
	_shots.clear()
	_fallen.clear()
	if world != null:
		# Whatever is already dead when the floor is first shown is lying down,
		# not falling.
		for monster: Monster in world.monsters:
			if not monster.is_alive():
				_fallen[monster] = SETTLED_SECONDS
	_hero_sprite = ActorSprite.for_id(world.class_id) if world != null else null
	_swing = SwingClock.new()
	queue_redraw()


## `alpha` is the fraction through the current physics tick, from
## Engine.get_physics_interpolation_fraction().
func set_interpolation(alpha: float) -> void:
	_alpha = alpha
	queue_redraw()


## Converts this tick's combat into floating numbers. Called once per physics
## tick from Main, because World.events is cleared at the start of every step.
## A green "+N" over the hero for a draught drunk.
func show_heal(amount: int) -> void:
	if _world != null and amount > 0:
		_numbers.append(FloatingNumber.new(Iso.tile_to_world_f(_world.player.pos), "+%d" % amount, HEAL_COLOR))


func absorb_events(events: Array[CombatEvent]) -> void:
	for event: CombatEvent in events:
		if event.kind == CombatEvent.Kind.SWING and event.result.amount > 0 and _world != null:
			var struck: Combatant = _world.player if event.target_was_player else _monster_near(event.at)
			if struck != null:
				_flash[struck] = FLASH_SECONDS
		var colour: Color = PLAYER_HURT_COLOR if event.target_was_player \
			else (CRIT_COLOR if event.result.was_critical else HIT_COLOR)
		var text: String = str(event.result.amount)
		if event.result.was_critical:
			text += "!"
		_numbers.append(FloatingNumber.new(Iso.tile_to_world_f(event.at), text, colour))


func _process(delta: float) -> void:
	_advance_gaits(delta)
	_shots.advance(delta)
	_advance_fallen(delta)
	for who: Combatant in _flash.keys():
		var left: float = _flash[who] - delta
		if left <= 0.0:
			_flash.erase(who)
		else:
			_flash[who] = left
	if _numbers.is_empty():
		return
	# Age and retire floating numbers. Done here rather than on the physics tick
	# because they are pure presentation — they must not affect the simulation.
	var kept: Array[FloatingNumber] = []
	for entry: FloatingNumber in _numbers:
		entry.age += delta
		if entry.age < NUMBER_LIFETIME:
			kept.append(entry)
	_numbers = kept


## Steps every visible actor's walk cycle. Driven from _process rather than the
## physics tick because it is pure presentation and is fed the *interpolated*
## position — the same one that gets drawn, so feet land where they are painted.
func _advance_gaits(delta: float) -> void:
	if _world == null:
		return
	_gait_for(_world.player).observe(_interpolated(_world.player), delta)
	for monster: Monster in _world.monsters:
		if monster.is_alive():
			_gait_for(monster).observe(_interpolated(monster), delta)


func _monster_near(at: Vector2) -> Monster:
	var best: Monster = null
	for m: Monster in _world.monsters:
		if best == null or m.pos.distance_squared_to(at) < best.pos.distance_squared_to(at):
			best = m
	return best if best != null and best.pos.distance_to(at) < 0.75 else null


func _flash_tint(base: Color, who: Combatant, hurt: Color) -> Color:
	var left: float = _flash.get(who, 0.0)
	if left <= 0.0:
		return base
	return base.lerp(hurt, left / FLASH_SECONDS)


## The living monster whose painted figure is under `point` (world pixels),
## or null. A figure stands *above* its tile, so picking by the tile under the
## cursor -- what a click did until 2026-11-16 -- missed every click on a
## body and landed on the tile behind it. Each figure is hit-tested as the box
## it is drawn in, from its feet up to its height; where boxes overlap, the
## one in front (the larger ground y) wins, which is the one drawn on top.
func monster_at_point(point: Vector2) -> Monster:
	if _world == null:
		return null
	var best: Monster = null
	var best_y: float = -INF
	for m: Monster in _world.monsters:
		if not m.is_alive():
			continue
		var ground: Vector2 = Iso.tile_to_world_f(_interpolated(m))
		var height: float = BOSS_HEIGHT if m.is_boss() else MONSTER_HEIGHT
		var sprite: ActorSprite = _sprite_for(m)
		if sprite != null:
			height = sprite.height()
		var half: float = maxf(14.0, height * 0.32)
		var box := Rect2(ground.x - half, ground.y - height, half * 2.0, height + 10.0)
		if box.has_point(point) and ground.y > best_y:
			best = m
			best_y = ground.y
	return best


func _advance_fallen(delta: float) -> void:
	if _world == null:
		return
	for monster: Monster in _world.monsters:
		if not monster.is_alive():
			var age: float = _fallen.get(monster, 0.0)
			_fallen[monster] = minf(SETTLED_SECONDS, age + delta)


func _gait_for(actor: Actor) -> Gait:
	if not _gaits.has(actor):
		_gaits[actor] = Gait.new()
	return _gaits[actor]


## Screen-space direction of travel, taken from the tick's own motion so that a
## stationary actor reports nothing to lean into.
func _facing(actor: Actor) -> Vector2:
	return Iso.tile_to_world_f(actor.pos) - Iso.tile_to_world_f(actor.previous_pos)


## Draws a body with the gait's squash applied. The transform wraps both the
## fill and the outline or the two come apart, and is reset immediately after:
## everything else on an actor — bars, pips, target rings — is measured from the
## ground and must not be squashed along with it.
func _draw_body(centre: Vector2, radius: float, gait: Gait, fill: Color,
		edge: Color, segments: int, width: float) -> void:
	draw_set_transform(centre, 0.0, gait.squash())
	draw_circle(Vector2.ZERO, radius, fill)
	draw_arc(Vector2.ZERO, radius, 0.0, TAU, segments, edge, width)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _interpolated(actor: Actor) -> Vector2:
	return actor.previous_pos.lerp(actor.pos, _alpha)


func _draw() -> void:
	if _world == null:
		return
	_draw_remaining_path()
	# Drops sit on the floor, so they paint under everything that walks on it.
	_draw_ground()

	# Corpses first so living things always paint over them.
	for monster: Monster in _world.monsters:
		if not monster.is_alive():
			_draw_corpse(monster)

	# Everything that stands up -- monsters, the hero, props -- paints back to
	# front by where it meets the ground, so each covers what is behind it.
	_refresh_props()
	_painted.clear()
	var order: Array[Array] = []
	for monster: Monster in _world.monsters:
		if monster.is_alive():
			order.append([Iso.tile_to_world_f(_interpolated(monster)).y, monster])
	if _world.player.is_alive():
		order.append([Iso.tile_to_world_f(_interpolated(_world.player)).y, _world.player])
	var view: Rect2 = _visible_world_rect().grow(PROP_MARGIN)
	for prop: PropField.Prop in _props:
		var ground: Vector2 = Iso.tile_to_world(prop.tile)
		if view.has_point(ground):
			order.append([ground.y, prop])
	order.sort_custom(func(a: Array, b: Array) -> bool:
		var ay: float = a[0]
		var by: float = b[0]
		return ay < by)
	for entry: Array in order:
		var thing: Object = entry[1]
		if thing is PropField.Prop:
			_draw_prop(thing as PropField.Prop)
		elif thing is Monster:
			_draw_monster(thing as Monster)
		else:
			_draw_player()
	_outline_covered(view)

	_draw_shots()
	_draw_numbers()


## Shots paint over every figure: one in flight is above the ground, and it is
## on screen for a fifth of a second.
func _draw_shots() -> void:
	for shot: ShotField.Shot in _shots.shots:
		var colour: Color = shot.colour()
		if shot.is_bolt():
			_draw_bolt(shot, colour)
			continue
		var head: Vector2 = shot.head()
		var art: Texture2D = _shot_texture(shot.art_id())
		if art == null:
			draw_line(shot.tail(), head, Color(colour, 0.45), 2.5)
			draw_circle(head, 5.5, Color(colour, 0.30))
			draw_circle(head, 3.0, colour)
			continue
		# Painted: a faint streak and glow under the art, the art turned along
		# its flight (2026-11-27).
		draw_line(shot.tail(), head, Color(colour, 0.25), 2.0)
		# A grey stone vanishes on a dark dungeon floor without more light
		# under it than the glowing shots need (seen in play, 2026-11-28).
		var glow: float = 0.38 if shot.type == Damage.Type.PHYSICAL else 0.18
		draw_circle(head, art.get_size().y * 0.6, Color(colour, glow))
		draw_set_transform(head, shot.angle())
		draw_texture(art, -art.get_size() * 0.5)
		draw_set_transform(Vector2.ZERO)


## The painted art for a shot, or null for one with none (lightning) or whose
## sprite is missing. Looked up once per id.
func _shot_texture(id: StringName) -> Texture2D:
	if id == &"":
		return null
	if not _shot_art.has(id):
		var sprite: ActorSprite = ActorSprite.for_id(id)
		_shot_art[id] = sprite.front if sprite != null else null
	var tex: Texture2D = _shot_art[id]
	return tex


## A jagged line from caster to target, re-jagged as it fades. The kinks come
## from the shot's age rather than an RNG, so the view stays deterministic.
func _draw_bolt(shot: ShotField.Shot, colour: Color) -> void:
	var along: Vector2 = shot.to - shot.from
	var across: Vector2 = along.orthogonal().normalized()
	var points := PackedVector2Array()
	var kinks: int = 7
	var flicker: int = int(shot.age * 60.0)
	for i: int in range(kinks + 1):
		var t: float = float(i) / float(kinks)
		var jag: float = 0.0
		if i > 0 and i < kinks:
			jag = float(((i * 7919 + flicker * 104729) % 17) - 8)
		points.append(shot.from + along * t + across * jag)
	var fade: float = 1.0 - shot.progress()
	draw_polyline(points, Color(colour, 0.35 * fade), 5.0)
	draw_polyline(points, Color(colour, fade), 1.6)


func _record(sprite: ActorSprite, ground: Vector2, gait: Gait, facing: Vector2, swing: float,
		colour: Color) -> void:
	var p := SilhouetteView.Painted.new()
	p.sprite = sprite
	p.ground = ground
	p.gait = gait
	p.facing = facing
	p.swing = swing
	p.colour = colour
	_painted.append(p)


## Hands the figures a prop is painting over to the outline layer.
func _outline_covered(view: Rect2) -> void:
	if silhouettes == null:
		return
	var occluders: Array[Cover.Occluder] = []
	for prop: PropField.Prop in _props:
		var foot: Vector2 = Iso.tile_to_world(prop.tile)
		if not view.has_point(foot) or not _prop_art.has(prop.id):
			continue
		var art: ActorSprite = _prop_art[prop.id]
		if art == null or art.front == null:
			continue
		occluders.append(Cover.Occluder.new(_prop_image(prop.id, art.front), foot - art.front_feet, foot.y))
	var covered: Array[SilhouetteView.Painted] = []
	for p: SilhouetteView.Painted in _painted:
		if Cover.is_covered(p.ground, p.sprite.height(), occluders):
			covered.append(p)
	silhouettes.show_covered(covered)


## A prop's pixels, read once per kind, for the cover test.
func _prop_image(id: StringName, texture: Texture2D) -> Image:
	if not _prop_images.has(id):
		var image: Image = texture.get_image()
		if image.is_compressed():
			var _err: Error = image.decompress()
		_prop_images[id] = image
	return _prop_images[id]


func _refresh_props() -> void:
	if _world.level == _props_level:
		return
	_props_level = _world.level
	_props = PropField.for_level(_props_level)
	_prop_art.clear()
	for prop: PropField.Prop in _props:
		if not _prop_art.has(prop.id):
			_prop_art[prop.id] = ActorSprite.for_id(prop.id)


func _draw_prop(prop: PropField.Prop) -> void:
	if not _prop_art.has(prop.id) or KidSkins.hides_prop(prop.id, _world.class_id):
		return
	var art: ActorSprite = _prop_art[prop.id]
	if art == null or art.front == null:
		return
	draw_texture(art.front, Iso.tile_to_world(prop.tile) - art.front_feet)


## The part of the world the camera shows, in world coordinates.
func _visible_world_rect() -> Rect2:
	var to_world: Transform2D = get_viewport().get_canvas_transform().affine_inverse()
	var size: Vector2 = get_viewport_rect().size
	return Rect2(to_world * Vector2.ZERO, Vector2.ZERO).expand(to_world * size)


## Drops on the floor: a coloured lozenge on the tile, plus a name label above
## it. ARPG_SPEC.md section 4.5 makes rarity the thing a player reads first, so
## the colour carries it and the label is always legible against the floor.
func _draw_ground() -> void:
	var font: Font = ThemeDB.fallback_font
	for drop: GroundItem in _world.ground:
		var ground: Vector2 = Iso.tile_to_world(drop.tile)
		var colour: Color = GOLD_COLOR if drop.is_gold() else RARITY_COLORS[drop.rarity()]
		draw_circle(ground, 6.0, Color(0.0, 0.0, 0.0, 0.35))
		if drop.is_potion():
			colour = PotionView.RED_BRIGHT
			PotionView.draw_flask(self, ground + Vector2(0.0, -6.0), 5.0, 1.0)
		else:
			# A flat lozenge reads as lying on the tile rather than standing on it.
			draw_circle(ground + Vector2(0.0, -3.0), 4.5, colour)

		if font == null:
			continue
		var text: String = drop.label()
		var width: float = font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
		var anchor: Vector2 = ground + Vector2(0.0, -16.0)
		draw_rect(Rect2(anchor + Vector2(-width * 0.5 - 4.0, -12.0),
			Vector2(width + 8.0, 16.0)), DROP_LABEL_BG)
		# Centring needs a real width to align inside; passing 0 leaves the text
		# starting at the anchor instead of straddling it.
		draw_string(font, anchor - Vector2(width * 0.5, 0.5), text,
			HORIZONTAL_ALIGNMENT_CENTER, width, 13, colour)


func _draw_player() -> void:
	var ground: Vector2 = Iso.tile_to_world_f(_interpolated(_world.player))
	var gait: Gait = _gait_for(_world.player)
	# Squashed shadow sits on the tile plane; the body floats above it, which is
	# what sells the isometric read without any art. The shadow tightens as the
	# body lifts, which is what stops a walk reading as a slide.
	draw_circle(ground, BODY_RADIUS * gait.shadow_scale(), SHADOW_COLOR)
	var facing: Vector2 = _facing(_world.player)
	if _hero_sprite != null:
		var player: Hero = _world.player
		_swing.watch(player.cooldown_remaining(), player.attack.cooldown_ticks, _world.tick,
			_aim_at(_world.current_target()))
		var swing: float = _swing.progress(_world.tick, _alpha)
		if swing >= 0.0 and _swing.toward != Vector2.ZERO:
			facing = _swing.toward
		elif facing.length_squared() < 0.000001 and _world.current_target() != null:
			# Standing at a target between swings: turn to it, so the next swing
			# does not start facing the way he last walked (2026-12-05).
			facing = _aim_at(_world.current_target())
		EntityView.paint_sprite(self, _hero_sprite, ground, gait, facing,
			_flash_tint(_tinted(Color.WHITE, _world.player), _world.player, HURT_FLASH), swing)
		_record(_hero_sprite, ground, gait, facing, swing, SilhouetteView.HERO_OUTLINE)
		var height: float = _hero_sprite.height()
		_draw_life_bar(ground, _world.player.stats.life_fraction(), LIFE_BAR_PLAYER, 30.0, height)
		_draw_status_pips(ground, _world.player, 30.0, height)
		return
	var centre: Vector2 = ground \
		+ Vector2(0.0, -BODY_HEIGHT * 0.5 + gait.bob()) \
		+ gait.lean(facing)
	_draw_body(centre, BODY_RADIUS, gait, _tinted(PLAYER_COLOR, _world.player),
		PLAYER_EDGE_COLOR, 20, 1.5)
	_draw_life_bar(ground, _world.player.stats.life_fraction(), LIFE_BAR_PLAYER, 30.0)
	_draw_status_pips(ground, _world.player, 30.0)


## A painted figure. Drawn about its feet, so the mirror and the squash pivot on
## the ground point and the figure never slides off its shadow. Status tints wash
## the art towards the effect's colour the same way they wash the capsule.
func _draw_sprite(sprite: ActorSprite, ground: Vector2, gait: Gait, facing: Vector2,
		tint: Color) -> void:
	EntityView.paint_sprite(self, sprite, ground, gait, facing, tint)


## Plays the hero's strike for a skill cast at `target`. Casts do not touch the
## swing cooldown `SwingClock` watches, so Main reports them, from the same place
## it forwards their events.
## A cast from a distance also throws something at the target, in the colour of
## the damage it did.
func begin_cast(target: Monster, type: Damage.Type = Damage.Type.PHYSICAL) -> void:
	if _world == null:
		return
	_swing.begin(_world.tick, _world.player.attack.cooldown_ticks, _aim_at(target))
	if target != null and _world.player.pos.distance_to(target.pos) >= ShotField.RANGED_AT:
		_shots.launch(Iso.tile_to_world_f(_world.player.pos) + Vector2(0.0, -CHEST_HEIGHT),
			Iso.tile_to_world_f(target.pos) + Vector2(0.0, -CHEST_HEIGHT * 0.7), type)


## Screen-space direction from the player to `target`, or zero without one.
func _aim_at(target: Monster) -> Vector2:
	if target == null or _world == null:
		return Vector2.ZERO
	return Iso.tile_to_world_f(target.pos) - Iso.tile_to_world_f(_world.player.pos)


## The painting itself, static so `tools/walk_gallery.gd` draws figures exactly
## as the game does without a world behind them.
static func paint_sprite(canvas: CanvasItem, sprite: ActorSprite, ground: Vector2, gait: Gait,
		facing: Vector2, tint: Color, swing: float = -1.0) -> void:
	sprite.face(facing)
	sprite.pose(gait, swing)
	# A painted walk loop already steps and bobs; adding the gait's on top
	# makes it bounce twice.
	var anchor: Vector2 = ground
	if not sprite.walking():
		anchor += Vector2(0.0, gait.bob()) + gait.lean(facing)
	canvas.draw_set_transform(anchor, 0.0, sprite.draw_scale(gait.squash()))
	var region: Rect2 = sprite.region()
	canvas.draw_texture_rect_region(sprite.texture(), Rect2(sprite.offset(), region.size), region, tint)
	canvas.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _swing_for(monster: Monster) -> SwingClock:
	if not _monster_swings.has(monster):
		var clock := SwingClock.new()
		# Start from the cooldown it has now, so a monster first drawn mid-cooldown
		# does not read as one that has just swung.
		clock.watch(monster.cooldown_remaining(), 0, _world.tick, Vector2.ZERO)
		_monster_swings[monster] = clock
	return _monster_swings[monster]


func _sprite_for(monster: Monster) -> ActorSprite:
	if not _monster_sprites.has(monster):
		var sprite: ActorSprite = null
		if monster.def != null:
			var class_id: StringName = _world.class_id
			var id: StringName = KidSkins.sprite_id(monster.def.id, class_id)
			# For the Squire, never fall back to the grotesque original: a
			# stand-in without art yet draws as the capsule.
			if id != monster.def.id or KidSkins.is_safe_as_is(monster.def.id, class_id):
				sprite = ActorSprite.for_id(id)
		_monster_sprites[monster] = sprite
	return _monster_sprites[monster]


## The capsule's edge colour said "rare", "boss" or "awake". A painted figure has
## no edge, so the same colour goes on a flattened ring on the floor under it.
func _draw_state_ring(ground: Vector2, radius: float, colour: Color, width: float) -> void:
	var points := PackedVector2Array()
	for i: int in range(25):
		var angle: float = TAU * float(i) / 24.0
		points.append(ground + Vector2(cos(angle) * radius, sin(angle) * radius * 0.5))
	draw_polyline(points, colour, width)


func _draw_monster(monster: Monster) -> void:
	var ground: Vector2 = Iso.tile_to_world_f(_interpolated(monster))
	var boss: bool = monster.is_boss()
	var radius: float = BOSS_RADIUS if boss else MONSTER_RADIUS
	var height: float = BOSS_HEIGHT if boss else MONSTER_HEIGHT

	# The telegraph is painted on the floor first, under everything, so the
	# danger area reads as ground the player is standing in rather than as a
	# decoration on the boss.
	if boss and monster.is_telegraphing():
		_draw_telegraph(monster, ground)
	elif boss and monster.is_winding_up():
		_draw_raised_swing(monster, ground)

	var gait: Gait = _gait_for(monster)
	var facing: Vector2 = _facing(monster)
	var edge: Color = MONSTER_EDGE_COLOR
	if boss:
		edge = BOSS_EDGE_COLOR
	elif monster.is_rare():
		edge = RARE_EDGE_COLOR
	elif monster.state != Monster.State.IDLE:
		edge = MONSTER_AGGRO_COLOR

	var sprite: ActorSprite = _sprite_for(monster)
	if sprite != null:
		# The painted figure is wider than the capsule, so its shadow is too.
		var footprint: float = radius * 1.4
		draw_circle(ground, footprint * gait.shadow_scale(), SHADOW_COLOR)
		if edge != MONSTER_EDGE_COLOR:
			_draw_state_ring(ground, footprint, edge, 2.0 if boss else 1.5)
		var clock: SwingClock = _swing_for(monster)
		var swung_at: int = clock.started
		clock.watch(monster.cooldown_remaining(), monster.attack.cooldown_ticks, _world.tick,
			Iso.tile_to_world_f(_world.player.pos) - Iso.tile_to_world_f(monster.pos))
		if clock.started != swung_at and ShotField.is_ranged(monster.attack):
			_shots.launch(ground + Vector2(0.0, -sprite.height() * 0.6),
				Iso.tile_to_world_f(_world.player.pos) + Vector2(0.0, -CHEST_HEIGHT), monster.attack.type)
		var swing: float = clock.progress(_world.tick, _alpha)
		if swing >= 0.0 and clock.toward != Vector2.ZERO:
			facing = clock.toward
		if monster == hovered:
			_draw_state_ring(ground, footprint + 4.0, HOVER_RING, 2.5)
		EntityView.paint_sprite(self, sprite, ground, gait, facing,
			_flash_tint(_tinted(Color.WHITE, monster), monster, HIT_FLASH), swing)
		_record(sprite, ground, gait, facing, swing, SilhouetteView.ENEMY_OUTLINE)
		height = sprite.height()
	else:
		draw_circle(ground, radius * gait.shadow_scale(), SHADOW_COLOR)
		var centre: Vector2 = ground \
			+ Vector2(0.0, -height * 0.5 + gait.bob()) \
			+ gait.lean(facing)
		var body: Color = BOSS_COLOR if boss else MONSTER_COLOR
		_draw_body(centre, radius, gait, _tinted(body, monster), edge,
			24 if boss else 18, 2.5 if boss else 1.5)

	# A boss always shows its bar — its life is the fight's clock. Ordinary
	# monsters only show one once hit, because a screen full of full bars is
	# noise.
	if boss:
		_draw_life_bar(ground, monster.stats.life_fraction(), LIFE_BAR_FG, 46.0, height)
	elif monster.stats.life < monster.stats.max_life:
		_draw_life_bar(ground, monster.stats.life_fraction(), LIFE_BAR_FG, 24.0, height)

	_draw_status_pips(ground, monster, radius * 2.0, height)

	if _world.current_target() == monster:
		draw_arc(ground, radius + 5.0, 0.0, TAU, 24, TARGET_RING_COLOR, 1.5)


## The danger area of a boss's wind-up, drawn as a ring on the floor that fills
## as the telegraph completes.
##
## Drawn as a flattened ellipse rather than a circle: the world is isometric, so
## a circle on screen is not a circle on the ground, and a player judging "am I
## outside it" from a screen-round shape would be judging the wrong area.
## A boss's ordinary swing being raised (2026-11-18): a wedge of floor toward the
## player out to the swing's reach, filling as the blow comes. Step outside it.
## Flattened like the telegraph, because it lies on the ground.
func _draw_raised_swing(monster: Monster, ground: Vector2) -> void:
	var reach: float = (monster.attack.range_tiles + BossRules.SWING_GRACE) * float(Iso.TILE_W) * 0.5
	var toward: Vector2 = Iso.tile_to_world_f(_world.player.pos) - Iso.tile_to_world_f(monster.pos)
	var angle: float = Vector2(toward.x, toward.y * 2.0).angle()
	var filled: float = 1.0 - float(monster.windup_ticks) / float(BossRules.SWING_WINDUP_TICKS)
	draw_set_transform(ground, 0.0, Vector2(1.0, 0.5))
	var points := PackedVector2Array([Vector2.ZERO])
	for i: int in range(13):
		points.append(Vector2.from_angle(angle - 0.9 + 1.8 * float(i) / 12.0) * reach)
	draw_colored_polygon(points, Color(TELEGRAPH_FILL, 0.16 + 0.3 * filled))
	var inner := PackedVector2Array([Vector2.ZERO])
	for i: int in range(13):
		inner.append(Vector2.from_angle(angle - 0.9 + 1.8 * float(i) / 12.0) * reach * filled)
	if filled > 0.05:
		draw_colored_polygon(inner, Color(TELEGRAPH_SWEEP, 0.45))
	points.append(Vector2.ZERO)
	draw_polyline(points, TELEGRAPH_EDGE, 2.0, true)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_telegraph(monster: Monster, ground: Vector2) -> void:
	var radius_px: float = BossRules.SPECIAL_RADIUS * float(Iso.TILE_W) * 0.5
	var total: float = float(BossRules.telegraph_ticks(monster.phase))
	var progress: float = 1.0
	if total > 0.0:
		progress = clampf(1.0 - float(monster.telegraph_ticks) / total, 0.0, 1.0)

	var points := PackedVector2Array()
	var filled := PackedVector2Array()
	var segments: int = 40
	for i: int in range(segments + 1):
		var angle: float = TAU * float(i) / float(segments)
		# Halving the vertical axis matches the 2:1 tile, so this outlines the
		# same ground area the simulation measures in tiles.
		var offset := Vector2(cos(angle) * radius_px, sin(angle) * radius_px * 0.5)
		points.append(ground + offset)
		filled.append(ground + offset * progress)

	draw_colored_polygon(filled, TELEGRAPH_FILL)
	draw_polyline(points, TELEGRAPH_EDGE, 2.0)
	# A sweep line closing towards the edge gives the wind-up a direction, so a
	# glance says how long is left rather than just "something is happening".
	draw_polyline(filled, TELEGRAPH_SWEEP, 1.5)


## Washes `base` towards the colours of whatever statuses the combatant carries.
func _tinted(base: Color, combatant: Combatant) -> Color:
	if combatant.statuses.is_empty():
		return base
	var out: Color = base
	for effect: StatusEffect in combatant.statuses.all():
		out = out.lerp(STATUS_COLORS[effect.kind], STATUS_TINT_STRENGTH)
	return out


## A row of coloured pips under the life bar, one per active status. The tint
## says "something is on me"; the pips say how many and which.
func _draw_status_pips(ground: Vector2, combatant: Combatant, width: float,
		height: float = BODY_HEIGHT) -> void:
	var effects: Array[StatusEffect] = combatant.statuses.all()
	if effects.is_empty():
		return
	var span: float = STATUS_PIP_GAP * float(effects.size() - 1)
	var origin: Vector2 = ground + Vector2(-span * 0.5, -height - 22.0)
	for i: int in range(effects.size()):
		var at: Vector2 = origin + Vector2(STATUS_PIP_GAP * float(i), 0.0)
		draw_circle(at, STATUS_PIP_RADIUS + 1.0, Color(0.05, 0.05, 0.07, 0.85))
		draw_circle(at, STATUS_PIP_RADIUS, STATUS_COLORS[effects[i].kind])


func _draw_corpse(monster: Monster) -> void:
	var ground: Vector2 = Iso.tile_to_world_f(monster.pos)
	var sprite: ActorSprite = _sprite_for(monster)
	if sprite == null or sprite.front == null:
		draw_circle(ground, MONSTER_RADIUS * 0.9, CORPSE_COLOR)
		return
	# The figure topples about its feet and darkens as it goes down. Which way
	# it falls comes from where it died, so a heap of corpses is not combed.
	var fallen: float = _fallen.get(monster, 0.0)
	var t: float = clampf(fallen / FALL_SECONDS, 0.0, 1.0)
	var eased: float = t * t
	var side: float = 1.0 if (int(monster.pos.x * 7.0) + int(monster.pos.y * 13.0)) % 2 == 0 else -1.0
	var lying := Transform2D(Vector2(1.0, 0.0), Vector2(0.0, lerpf(1.0, CORPSE_FLATTEN, eased)), ground) \
		* Transform2D(side * eased * PI * 0.5, Vector2.ZERO)
	draw_set_transform_matrix(lying)
	draw_texture(sprite.front, -sprite.front_feet, Color.WHITE.lerp(CORPSE_TINT, eased))
	draw_set_transform_matrix(Transform2D.IDENTITY)
	if fallen > FALL_SECONDS and fallen < SETTLED_SECONDS:
		_draw_dust(ground, side, sprite.height(), (fallen - FALL_SECONDS) / DUST_SECONDS, monster)


## Dust thrown up along the body where it hit the ground: a few soft puffs that
## swell, drift up and fade. Spread and sizes come from where the creature died,
## not an RNG, so the view stays deterministic.
func _draw_dust(ground: Vector2, side: float, height: float, t: float, monster: Monster) -> void:
	var seed_value: int = absi(int(monster.pos.x * 31.0) * 7 + int(monster.pos.y * 17.0) * 13)
	var fade: float = (1.0 - t) * (1.0 - t)
	var puffs: int = 7
	for i: int in range(puffs):
		var along: float = (float(i) + 0.5) / float(puffs)
		# The body lies sideways from its feet, foreshortened like the corpse.
		var base: Vector2 = ground + Vector2(side * height * along * 0.9, -2.0)
		var wobble: float = float((seed_value + i * 37) % 11) - 5.0
		var spread: Vector2 = Vector2(wobble * (0.6 + t * 1.4), -t * (6.0 + float(i % 3) * 3.0))
		var radius: float = (6.0 + float((seed_value + i * 53) % 4)) * (0.7 + t * 1.5)
		# Soft-edged: rings that thicken toward the middle, so a puff reads as
		# dust rather than a pebble (seen in play, 2026-11-28).
		for ring: int in range(3):
			var shrink: float = 1.0 - float(ring) * 0.3
			draw_circle(base + spread, radius * shrink, Color(DUST_COLOUR, 0.16 * fade))


## `body_height` is how tall the thing the bar belongs to is, so a boss's bar
## clears its larger body instead of sitting inside it.
func _draw_life_bar(ground: Vector2, fraction: float, fill: Color, width: float,
		body_height: float = BODY_HEIGHT) -> void:
	var height: float = 4.0
	var origin: Vector2 = ground + Vector2(-width * 0.5, -body_height - 16.0)
	draw_rect(Rect2(origin, Vector2(width, height)), LIFE_BAR_BG)
	var clamped: float = clampf(fraction, 0.0, 1.0)
	if clamped > 0.0:
		draw_rect(Rect2(origin, Vector2(width * clamped, height)), fill)


func _draw_numbers() -> void:
	var font: Font = ThemeDB.fallback_font
	if font == null:
		return
	for entry: FloatingNumber in _numbers:
		var t: float = entry.age / NUMBER_LIFETIME
		var position: Vector2 = entry.at + Vector2(0.0, -BODY_HEIGHT - 20.0 - NUMBER_RISE * t)
		var colour: Color = entry.colour
		# Fade out quadratically so numbers linger readable then vanish quickly.
		colour.a = 1.0 - t * t
		draw_string(font, position, entry.text,
			HORIZONTAL_ALIGNMENT_CENTER, 0.0, 16, colour)


func _draw_remaining_path() -> void:
	if not _world.player.is_alive():
		return
	var remaining: Array[Vector2i] = _world.player.remaining_path()
	if remaining.is_empty():
		return
	var points := PackedVector2Array()
	points.append(Iso.tile_to_world_f(_interpolated(_world.player)))
	for tile: Vector2i in remaining:
		points.append(Iso.tile_to_world(tile))
	draw_polyline(points, PATH_COLOR, 2.0)
	draw_circle(points[points.size() - 1], 5.0, TARGET_COLOR)
