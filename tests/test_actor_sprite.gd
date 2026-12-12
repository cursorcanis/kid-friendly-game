extends GutTest
## Painted figures: which ids have art, which way a figure faces, and that it
## stays planted on its feet.


func _table() -> SpriteTable:
	return ActorSprite.table()


func test_the_sprite_table_loads() -> void:
	assert_not_null(_table(), "resources/sprites/sprite_table.tres should load")
	assert_false(_table().entries.is_empty())


func test_every_monster_type_has_art() -> void:
	var monsters: MonsterTable = load(LootTables.MONSTER_PATH) as MonsterTable
	assert_false(monsters.monsters.is_empty())
	for def: MonsterDef in monsters.monsters:
		# The kid-safe copy draws every monster as its friendly stand-in.
		var id: StringName = KidSkins.sprite_id(def.id, &"squire")
		assert_not_null(ActorSprite.for_id(id), "%s (drawn as %s) should have a sprite" % [def.id, id])


func test_an_unknown_id_falls_back_to_the_capsule() -> void:
	assert_null(ActorSprite.for_id(&"no_such_thing"))


func test_every_entry_loads_and_its_feet_sit_at_the_bottom() -> void:
	for id: StringName in _table().entries:
		var sprite: ActorSprite = ActorSprite.for_id(id)
		assert_not_null(sprite, "%s should load" % id)
		if sprite == null:
			continue
		var size: Vector2 = sprite.front.get_size()
		assert_between(sprite.front_feet.x, 0.0, size.x, "%s: feet inside the texture" % id)
		assert_between(sprite.front_feet.y, size.y * 0.75, size.y, "%s: feet at the bottom" % id)


func test_walking_west_mirrors_and_walking_east_does_not() -> void:
	var sprite := ActorSprite.new()
	sprite.face(Vector2(-1.0, 0.5))
	assert_true(sprite.mirrored)
	assert_lt(sprite.draw_scale(Vector2.ONE).x, 0.0)
	sprite.face(Vector2(1.0, 0.5))
	assert_false(sprite.mirrored)
	assert_gt(sprite.draw_scale(Vector2.ONE).x, 0.0)


func test_standing_still_keeps_the_last_facing() -> void:
	var sprite := ActorSprite.new()
	sprite.face(Vector2(-1.0, -0.5))
	sprite.face(Vector2.ZERO)
	assert_true(sprite.mirrored, "stopping must not snap back to south-east")
	assert_true(sprite.away)


func test_straight_up_the_screen_keeps_the_mirror() -> void:
	var sprite := ActorSprite.new()
	sprite.face(Vector2(-1.0, 0.0))
	sprite.face(Vector2(0.0, -1.0))
	assert_true(sprite.mirrored, "pure vertical motion must not flicker the mirror")


func test_walking_away_shows_the_front_until_a_back_view_exists() -> void:
	var sprite := ActorSprite.new()
	sprite.front = PlaceholderTexture2D.new()
	sprite.front_feet = Vector2(10.0, 40.0)
	sprite.face(Vector2(1.0, -0.5))
	assert_true(sprite.away)
	assert_eq(sprite.texture(), sprite.front, "no back art yet")
	assert_eq(sprite.feet(), sprite.front_feet)
	sprite.back = PlaceholderTexture2D.new()
	sprite.back_feet = Vector2(12.0, 44.0)
	assert_eq(sprite.texture(), sprite.back)
	assert_eq(sprite.feet(), sprite.back_feet, "each view has its own anchor")
	assert_eq(sprite.offset(), -sprite.back_feet)
	sprite.face(Vector2(1.0, 0.5))
	assert_eq(sprite.texture(), sprite.front)


func test_the_sprite_takes_only_a_share_of_the_squash() -> void:
	var sprite := ActorSprite.new()
	var drawn: Vector2 = sprite.draw_scale(Vector2(1.1, 0.9))
	assert_almost_eq(drawn.x, 1.0 + 0.1 * ActorSprite.SQUASH_SHARE, 0.0001)
	assert_almost_eq(drawn.y, 1.0 - 0.1 * ActorSprite.SQUASH_SHARE, 0.0001)
	assert_eq(sprite.draw_scale(Vector2.ONE), Vector2.ONE, "standing still is unscaled")


# --- painted walk loops --------------------------------------------------------

## A sprite with a 4-frame front loop, 10 px a frame, on a 40 px still.
func _looping() -> ActorSprite:
	var sprite := ActorSprite.new()
	sprite.front = PlaceholderTexture2D.new()
	sprite.front_feet = Vector2(5.0, 40.0)
	var strip := PlaceholderTexture2D.new()
	strip.size = Vector2(40.0, 44.0)
	sprite.front_walk = strip
	sprite.front_walk_feet = Vector2(6.0, 42.0)
	sprite.front_walk_frames = 4
	return sprite


func _gait_at(distance: float, stride: float) -> Gait:
	var gait := Gait.new()
	gait.distance = distance
	gait.stride = stride
	return gait


func _loop_tiles(sprite: ActorSprite) -> float:
	return sprite.front_feet.y * ActorSprite.LOOP_HEIGHTS / ActorSprite.PIXELS_PER_TILE


func test_standing_still_shows_the_still_even_with_a_loop() -> void:
	var sprite: ActorSprite = _looping()
	sprite.pose(_gait_at(3.0, 0.0))
	assert_false(sprite.walking())
	assert_eq(sprite.texture(), sprite.front)
	assert_eq(sprite.feet(), sprite.front_feet)


func test_walking_picks_frames_by_distance_and_wraps_each_loop() -> void:
	var sprite: ActorSprite = _looping()
	var loop: float = _loop_tiles(sprite)
	var seen: Array[int] = []
	for i: int in range(4):
		sprite.pose(_gait_at(loop * (float(i) + 0.5) / 4.0, 1.0))
		seen.append(sprite.frame)
	assert_eq(seen, [0, 1, 2, 3] as Array[int])
	sprite.pose(_gait_at(loop * 2.0 + loop * 0.6, 1.0))
	assert_eq(sprite.frame, 2, "the second loop repeats the first")
	assert_eq(sprite.texture(), sprite.front_walk)
	assert_eq(sprite.region(), Rect2(20.0, 0.0, 10.0, 44.0), "one frame of the strip")
	assert_eq(sprite.feet(), sprite.front_walk_feet, "the loop has its own anchor")
	assert_eq(sprite.height(), sprite.front_feet.y, "bars stay where the still puts them")


func test_a_loop_waits_for_the_gait_to_blend_in() -> void:
	var sprite: ActorSprite = _looping()
	sprite.pose(_gait_at(1.0, ActorSprite.WALK_SHOWS_AT - 0.01))
	assert_false(sprite.walking(), "one frame of stride must not flash on starting")
	sprite.pose(_gait_at(1.0, ActorSprite.WALK_SHOWS_AT))
	assert_true(sprite.walking())


func test_a_walking_loop_takes_no_squash() -> void:
	var sprite: ActorSprite = _looping()
	sprite.pose(_gait_at(1.0, 1.0))
	assert_eq(sprite.draw_scale(Vector2(1.1, 0.9)), Vector2.ONE)
	sprite.face(Vector2(-1.0, 0.5))
	assert_eq(sprite.draw_scale(Vector2(1.1, 0.9)), Vector2(-1.0, 1.0), "but still mirrors")


func test_a_view_without_a_loop_walks_on_its_still() -> void:
	var sprite: ActorSprite = _looping()
	sprite.back = PlaceholderTexture2D.new()
	sprite.back_feet = Vector2(7.0, 40.0)
	sprite.face(Vector2(1.0, -0.5))
	sprite.pose(_gait_at(1.0, 1.0))
	assert_false(sprite.walking(), "the front's loop is not the back's")
	assert_eq(sprite.texture(), sprite.back)
	assert_eq(sprite.region().size, sprite.back.get_size())


func test_every_walk_loop_divides_into_frames_with_the_feet_inside() -> void:
	for id: StringName in _table().entries:
		var sprite: ActorSprite = ActorSprite.for_id(id)
		for view: Array in [[sprite.front_walk, sprite.front_walk_frames, sprite.front_walk_feet],
				[sprite.back_walk, sprite.back_walk_frames, sprite.back_walk_feet]]:
			var strip: Texture2D = view[0]
			if strip == null:
				continue
			var frames: int = view[1]
			var feet: Vector2 = view[2]
			var size: Vector2 = strip.get_size()
			assert_eq(int(size.x) % frames, 0, "%s: the strip splits into equal frames" % id)
			assert_between(feet.x, 0.0, size.x / float(frames), "%s: feet inside a frame" % id)
			assert_between(feet.y, size.y * 0.75, size.y, "%s: feet at the bottom" % id)


func _striking() -> ActorSprite:
	var sprite: ActorSprite = _looping()
	var strip := PlaceholderTexture2D.new()
	strip.size = Vector2(50.0, 48.0)
	sprite.front_attack = strip
	sprite.front_attack_feet = Vector2(4.0, 45.0)
	sprite.front_attack_frames = 5
	return sprite


func test_a_swing_plays_the_strike_once_across_its_length() -> void:
	var sprite: ActorSprite = _striking()
	var seen: Array[int] = []
	for i: int in range(5):
		sprite.pose(_gait_at(0.0, 0.0), (float(i) + 0.5) / 5.0)
		seen.append(sprite.frame)
	assert_eq(seen, [0, 1, 2, 3, 4] as Array[int])
	assert_eq(sprite.texture(), sprite.front_attack)
	assert_eq(sprite.region(), Rect2(40.0, 0.0, 10.0, 48.0), "one frame of the strike")
	assert_eq(sprite.feet(), sprite.front_attack_feet, "the strike has its own anchor")
	assert_eq(sprite.draw_scale(Vector2(1.1, 0.9)), Vector2.ONE, "and takes no squash")


func test_a_swing_wins_over_walking_and_ends_back_on_the_loop() -> void:
	var sprite: ActorSprite = _striking()
	sprite.pose(_gait_at(1.0, 1.0), 0.3)
	assert_true(sprite.striking, "the strike plays while the legs walk")
	sprite.pose(_gait_at(1.0, 1.0), -1.0)
	assert_false(sprite.striking)
	assert_eq(sprite.texture(), sprite.front_walk, "no swing, back to the walk")
	sprite.pose(_gait_at(1.0, 1.0), 1.0)
	assert_false(sprite.striking, "a finished swing is over")


func test_a_view_without_a_strike_swings_on_what_it_would_show() -> void:
	var sprite: ActorSprite = _looping()
	sprite.pose(_gait_at(0.0, 0.0), 0.5)
	assert_false(sprite.striking)
	assert_eq(sprite.texture(), sprite.front)


func test_every_outdoor_prop_has_art() -> void:
	for kind: Level.Kind in [Level.Kind.FOREST, Level.Kind.DESERT]:
		assert_true(PropField.has_art(kind), "%d is missing prop art" % kind)


func test_trees_stand_only_on_obstacles_at_the_edge_of_open_ground() -> void:
	var level: Level = Dungeon.generate(4242, 1)
	var props: Array[PropField.Prop] = PropField.for_level(level)
	assert_gt(props.size(), 50, "a forest floor should have a treeline")
	for prop: PropField.Prop in props:
		if String(prop.id).ends_with("_sapling"):
			continue  # undergrowth, on open ground by design: see the sapling test below
		assert_false(level.grid.is_walkable(prop.tile), "a prop on walkable ground at %s" % str(prop.tile))
		assert_true(PropField.borders_floor(level.grid, prop.tile), "a prop hidden inside a grove")
	assert_eq(PropField.for_level(Dungeon.generate(4242, 5)).size(), 0, "the dungeon has no props")


func test_a_tile_always_grows_the_same_prop() -> void:
	for x: int in range(10):
		var tile := Vector2i(x * 7, x * 3)
		assert_eq(PropField.pick(tile, PropField.FOREST), PropField.pick(tile, PropField.FOREST))
	var seen: Dictionary = {}
	for x: int in range(60):
		for y: int in range(60):
			seen[PropField.pick(Vector2i(x, y), PropField.FOREST)] = true
	assert_eq(seen.size(), PropField.FOREST.size(), "every forest prop should appear")


## Growth stages (2026-11-18): young trees stand in the treeline like the grown
## ones; saplings are undergrowth on open ground the player walks over, never on
## a blocked cell, never on the trail.
func test_saplings_grow_only_on_open_ground_off_the_trail() -> void:
	var level: Level = Dungeon.generate(1337, 2)
	assert_eq(level.kind, Level.Kind.FOREST)
	var saplings: int = 0
	var sapling_ids: Dictionary = {}
	for row: Array in PropField.UNDERGROWTH:
		sapling_ids[row[0]] = true
	for prop: PropField.Prop in PropField.for_level(level):
		if sapling_ids.has(prop.id):
			saplings += 1
			assert_true(level.grid.is_walkable(prop.tile), "a sapling on a blocked cell")
			assert_false(level.on_trail(prop.tile), "a sapling on the trail")
		else:
			assert_false(level.grid.is_walkable(prop.tile), "a tree on open ground")
	assert_gt(saplings, 10, "the forest has no undergrowth")
	assert_eq(PropField.for_level(Dungeon.generate(1337, 10)).filter(
		func(p: PropField.Prop) -> bool: return sapling_ids.has(p.id)).size(), 0, "saplings in the desert")


## The desert's low props (2026-11-21) lie on open sand off the trail, and its
## new rocks, cacti, spires and palms stand on the outcrop edges.
func test_bones_and_scrub_lie_on_open_sand_and_rocks_stand_on_obstacles() -> void:
	var level: Level = Dungeon.generate(1337, 10)
	assert_eq(level.kind, Level.Kind.DESERT)
	var low_ids: Dictionary = {}
	for row: Array in PropField.DESERT_UNDERGROWTH:
		low_ids[row[0]] = true
	var low: int = 0
	var kinds: Dictionary = {}
	for prop: PropField.Prop in PropField.for_level(level):
		kinds[prop.id] = true
		if low_ids.has(prop.id):
			low += 1
			assert_true(level.grid.is_walkable(prop.tile), "bones or scrub on a blocked cell")
			assert_false(level.on_trail(prop.tile), "bones or scrub on the trail")
		else:
			assert_false(level.grid.is_walkable(prop.tile), "a rock on open sand")
	assert_gt(low, 5, "the desert has nothing lying on the sand")
	assert_gt(kinds.size(), 5, "most desert kinds should appear on one floor")


func test_every_growth_stage_has_art() -> void:
	for table: Array in [PropField.FOREST, PropField.UNDERGROWTH, PropField.DESERT, PropField.DESERT_UNDERGROWTH,
			PropField.MOUNTAIN, PropField.CASTLE_DECOR]:
		for row: Array in table:
			var id: StringName = row[0]
			assert_not_null(ActorSprite.for_id(id), "%s has no sprite" % id)


## Clicking a figure (2026-11-16): the body above the tile is what the player
## aims at, and it must pick the monster rather than the tile behind it.
func test_a_click_on_a_monsters_body_picks_that_monster() -> void:
	var world: World = World.create_dungeon(1337, 1, &"squire")
	var view := EntityView.new()
	add_child_autofree(view)
	view.bind(world)
	view.set_interpolation(1.0)
	var monster: Monster = world.living_monsters()[0]
	var ground: Vector2 = Iso.tile_to_world_f(monster.pos)
	var chest: Vector2 = ground + Vector2(0.0, -30.0)
	assert_ne(Iso.world_to_tile(chest), monster.tile(), "setup: the chest is over another tile")
	assert_eq(view.monster_at_point(chest), monster, "the body did not pick its monster")
	assert_null(view.monster_at_point(ground + Vector2(0.0, 400.0)), "empty floor picked something")


## Painted town fixtures (2026-11-22): the chest and the trader one tile behind
## the tiles the player uses, the arch on the portal.
func test_the_town_draws_its_fixtures_as_painted_props() -> void:
	var town: Level = TownGen.build()
	assert_true(PropField.town_has_art())
	var at: Dictionary = {}
	for prop: PropField.Prop in PropField.for_level(town):
		at[prop.id] = prop.tile
	var stash: Vector2i = at.get(&"town_stash", Vector2i(-99, -99))
	var trader: Vector2i = at.get(&"town_trader", Vector2i(-99, -99))
	var portal: Vector2i = at.get(&"town_portal", Vector2i(-99, -99))
	assert_eq(stash, PropField.fixture_tile(town, town.stash_tile))
	assert_eq(trader, PropField.fixture_tile(town, town.vendor_tile))
	assert_true(town.grid.is_walkable(stash), "the chest is drawn on a wall")
	assert_true(town.grid.is_walkable(trader), "the trader is drawn on a wall")
	assert_eq(portal, town.exit)



## Castles and mountains (2026-11-23): a mountain's crags, pines and boulders
## stand on its edge cells; a castle's pillars, banners and statues stand on
## open floor against a wall, and nothing stands on a castle's walls.
func test_castle_decor_lines_the_walls_and_mountains_have_crags() -> void:
	var castle: Level = Dungeon.generate(1337, 13)
	assert_eq(castle.kind, Level.Kind.CASTLE)
	var decor: int = 0
	for prop: PropField.Prop in PropField.for_level(castle):
		decor += 1
		assert_true(castle.grid.is_walkable(prop.tile), "castle decoration on a wall")
		assert_true(PropField.against_wall(castle.grid, prop.tile), "castle decoration in mid-hall")
	assert_gt(decor, 5, "the castle has no decoration")
	var mountain: Level = Dungeon.generate(1337, 17)
	assert_eq(mountain.kind, Level.Kind.MOUNTAIN)
	assert_true(PropField.has_art(Level.Kind.MOUNTAIN))
	var crags: int = 0
	for prop: PropField.Prop in PropField.for_level(mountain):
		assert_false(mountain.grid.is_walkable(prop.tile), "a crag on open ground")
		crags += 1
	assert_gt(crags, 50, "the mountain has no crags")
	for kind: Level.Kind in [Level.Kind.CASTLE, Level.Kind.MOUNTAIN]:
		assert_not_null(TileAtlas.load_ground(Level.ground_for(kind)), "%d has no ground" % kind)
	assert_not_null(TileAtlas.load_ground(Level.wall_for(Level.Kind.CASTLE)), "the castle has no wall sheet")


# --- 2026-12-05: the Squire's accuracy pass ----------------------------------

## A loop measured at less ground than the default steps faster for the same
## distance, so its feet keep pace with the floor instead of sliding.
func test_a_measured_loop_length_sets_the_pace() -> void:
	var sprite: ActorSprite = _looping()
	sprite.front_walk_loop = 0.5
	var loop: float = sprite.front_feet.y * 0.5 / ActorSprite.PIXELS_PER_TILE
	sprite.pose(_gait_at(loop * 0.6, 1.0))
	assert_eq(sprite.frame, 2, "the measured loop, not LOOP_HEIGHTS, sets the frame")


## Separate west art is shown as painted, never mirrored, so a sword stays in the
## hand it was painted in; walking east still shows the east view.
func test_west_art_is_shown_unmirrored() -> void:
	var sprite := ActorSprite.new()
	sprite.front = PlaceholderTexture2D.new()
	sprite.front_feet = Vector2(10.0, 40.0)
	var west := ActorSprite.new()
	west.front = PlaceholderTexture2D.new()
	west.front_feet = Vector2(14.0, 40.0)
	sprite.west = west
	sprite.face(Vector2(-1.0, 0.5))
	assert_eq(sprite.texture(), west.front)
	assert_eq(sprite.feet(), west.front_feet)
	assert_gt(sprite.draw_scale(Vector2.ONE).x, 0.0, "west art is not mirrored")
	sprite.face(Vector2(1.0, 0.5))
	assert_eq(sprite.texture(), sprite.front)
	assert_gt(sprite.draw_scale(Vector2.ONE).x, 0.0)


## Without west art a figure keeps mirroring, as every figure always has.
func test_no_west_art_still_mirrors() -> void:
	var sprite := ActorSprite.new()
	sprite.front = PlaceholderTexture2D.new()
	sprite.face(Vector2(-1.0, 0.5))
	assert_lt(sprite.draw_scale(Vector2.ONE).x, 0.0)


## Walking nearly straight down the screen with a little sideways wobble must
## not flip the figure back and forth.
func test_nearly_vertical_motion_does_not_flicker() -> void:
	var sprite := ActorSprite.new()
	sprite.face(Vector2(1.0, 0.5))
	sprite.face(Vector2(-0.1, 1.0))
	assert_false(sprite.mirrored, "a slight lean left while walking down keeps the facing")
	sprite.face(Vector2(-1.0, 0.5))
	assert_true(sprite.mirrored, "a real turn still turns")


## Walking straight down the screen shows the camera-facing art, unmirrored,
## whichever diagonal the figure faced before; a diagonal goes back to the
## diagonal views (2026-12-07, the owner: the Squire walked down at an angle).
func test_straight_down_faces_the_camera() -> void:
	var sprite := ActorSprite.new()
	sprite.front = PlaceholderTexture2D.new()
	var south := ActorSprite.new()
	south.front = PlaceholderTexture2D.new()
	south.front_feet = Vector2(12.0, 40.0)
	sprite.south = south
	sprite.face(Vector2(-1.0, 0.5))
	sprite.face(Vector2(0.0, 1.0))
	assert_eq(sprite.texture(), south.front)
	assert_eq(sprite.feet(), south.front_feet)
	assert_gt(sprite.draw_scale(Vector2.ONE).x, 0.0, "the camera-facing art is not mirrored")
	sprite.face(Vector2.ZERO)
	assert_eq(sprite.texture(), south.front, "standing still keeps facing the camera")
	sprite.face(Vector2(1.0, 0.5))
	assert_eq(sprite.texture(), sprite.front, "an iso diagonal is not straight down")
	sprite.face(Vector2(0.0, -1.0))
	assert_ne(sprite.texture(), south.front, "straight up is not straight down")


## Without camera-facing art, straight down keeps the diagonal view as before.
func test_no_south_art_keeps_the_diagonal() -> void:
	var sprite := ActorSprite.new()
	sprite.front = PlaceholderTexture2D.new()
	sprite.face(Vector2(0.0, 1.0))
	assert_eq(sprite.texture(), sprite.front)


## Walking straight up the screen shows the art facing straight away, unmirrored;
## a diagonal goes back to the diagonal back views.
func test_straight_up_faces_away() -> void:
	var sprite := ActorSprite.new()
	sprite.front = PlaceholderTexture2D.new()
	sprite.back = PlaceholderTexture2D.new()
	var north := ActorSprite.new()
	north.front = PlaceholderTexture2D.new()
	sprite.north = north
	sprite.face(Vector2(-1.0, -0.5))
	sprite.face(Vector2(0.0, -1.0))
	assert_eq(sprite.texture(), north.front)
	assert_gt(sprite.draw_scale(Vector2.ONE).x, 0.0, "the straight-away art is not mirrored")
	sprite.face(Vector2(1.0, -0.5))
	assert_eq(sprite.texture(), sprite.back, "an iso diagonal is not straight up")
