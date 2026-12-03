class_name Dungeon
extends RefCounted
## Builds a floor for a given (seed, depth). The one entry point the rest of the
## game uses; which generator runs is an implementation detail behind it.
##
## ARPG_SPEC.md section 3: the same seed must reproduce the same dungeon. Each
## floor therefore derives its own RNG stream from the world seed and the depth,
## rather than drawing from a long-lived generator. Floor 7 of a seed is
## identical whether the player walked down to it or the test asked for it
## directly, and combat rolls on floor 6 cannot shift floor 7's layout.

## The descent passes through settings in bands of depth, each ending on its
## boss floor (`BossRules.FLOORS_PER_BOSS`): forest, dungeon, desert, dungeon,
## and round again. The owner's choice, 2026-11-14 -- the game was to leave the
## dungeon for forests and deserts. Inside a dungeon band the two dungeon
## generators alternate as before, so a player still meets both within two
## floors (section 4.6).
##
## Castle and mountain bands follow the desert since 2026-11-23 (the owner's
## choice): forest 1-4, dungeon 5-8, desert 9-12, castle 13-16, mountain 17-20,
## dungeon 21-24, then round again from 25.
const BANDS: Array[Level.Kind] = [Level.Kind.FOREST, Level.Kind.ROOMS, Level.Kind.DESERT,
	Level.Kind.CASTLE, Level.Kind.MOUNTAIN, Level.Kind.ROOMS]


static func generator_for(depth: int) -> Level.Kind:
	var floor_number: int = maxi(depth, 1)
	@warning_ignore("integer_division")
	var band: int = ((floor_number - 1) / BossRules.FLOORS_PER_BOSS) % BANDS.size()
	var setting: Level.Kind = BANDS[band]
	if setting != Level.Kind.ROOMS:
		return setting
	return Level.Kind.ROOMS if floor_number % 2 == 1 else Level.Kind.CAVERN


## Deterministic per-floor seed. The depth is mixed rather than added so that
## seed+1/depth and seed/depth+1 do not collide onto the same stream.
static func level_seed(world_seed: int, depth: int) -> int:
	return (world_seed ^ (depth * 0x9E3779B1)) & 0xFFFFFFFF


## Separate stream for rolling a floor's monsters. Kept apart from the layout
## stream so that populating a floor cannot shift its geometry, and so a floor
## re-entered later rolls the same pack it did the first time.
static func monster_seed(world_seed: int, depth: int) -> int:
	return (level_seed(world_seed, depth) ^ 0x85EBCA6B) & 0xFFFFFFFF


static func generate(world_seed: int, depth: int) -> Level:
	var floor_number: int = maxi(depth, 1)
	var rng := Rng.new(level_seed(world_seed, floor_number))

	var level: Level
	var kind: Level.Kind = generator_for(floor_number)
	match kind:
		Level.Kind.ROOMS:
			level = RoomCorridorGen.generate(rng, floor_number)
		Level.Kind.CAVERN:
			level = CavernGen.generate(rng, floor_number)
		Level.Kind.CASTLE:
			# Halls and courtyards: the dungeon's room-and-corridor layout,
			# drawn and lit as a castle.
			level = RoomCorridorGen.generate(rng, floor_number)
			level.kind = Level.Kind.CASTLE
		_:
			level = OutdoorGen.generate(rng, floor_number, kind)
	# Painted ground is presentation and draws nothing from the RNG; the view
	# falls back to flat colour when the sheet is not baked.
	if level.ground == &"":
		level.ground = Level.ground_for(level.kind)

	# Set-pieces are stamped before spawns are chosen, so packs can be placed
	# inside a vault and the boss arena exists to put the boss in. They only
	# carve, never wall, so neither generator's connectivity guarantee is at
	# risk — LevelValidator still checks.
	SetPiecePlacer.place(level, rng)
	MonsterSpawner.choose_spawns(level, rng)
	return level
