class_name SetPiecePlacer
extends RefCounted
## Stamps set-piece rooms onto a generated floor. ARPG_SPEC.md section 4.6.
##
## Runs after the generator and before validation, and only ever *carves* — it
## opens floor and never closes it. That is deliberate: the generators guarantee
## connectivity by different means, and a set-piece that walled something off
## would silently invalidate that guarantee. Carving can only ever join regions.

## Interior size of a stamped room, in tiles.
const VAULT_SIZE: int = 5
const SHRINE_SIZE: int = 5
const ARENA_SIZE: int = 11

## How far from the entrance a set-piece must be, so the floor is not decided in
## its first three steps.
const MIN_DISTANCE_FROM_ENTRANCE: float = 12.0

## Chance of each optional set-piece per floor.
const VAULT_CHANCE: float = 0.45
const SHRINE_CHANCE: float = 0.55


## Adds whatever set-pieces this floor gets. Boss arenas are not optional on a
## boss floor; vaults and shrines are rolled.
static func place(level: Level, rng: Rng) -> void:
	level.set_pieces = []

	# Both rolls are always drawn, even when the floor turns out to have no room
	# for either, so the RNG stream does not depend on level geometry.
	var vault_roll: float = rng.next_float()
	var shrine_roll: float = rng.next_float()

	if BossRules.is_boss_floor(level.depth):
		_place_arena(level, rng)
	if vault_roll < VAULT_CHANCE:
		_place_room(level, rng, SetPiece.Kind.TREASURE_VAULT, VAULT_SIZE)
	if shrine_roll < SHRINE_CHANCE:
		_place_room(level, rng, SetPiece.Kind.SHRINE, SHRINE_SIZE)


## The boss arena goes next to the exit: descending past a boss without meeting
## it defeats the point of a boss floor.
static func _place_arena(level: Level, rng: Rng) -> void:
	var piece: SetPiece = _carve_near(level, rng, SetPiece.Kind.BOSS_ARENA,
		ARENA_SIZE, level.exit, 0.0)
	if piece == null:
		return
	level.set_pieces.append(piece)
	level.boss_tile = piece.focus


static func _place_room(level: Level, rng: Rng, kind: SetPiece.Kind, room_size: int) -> void:
	var piece: SetPiece = _carve_near(level, rng, kind, room_size,
		Vector2i(-1, -1), MIN_DISTANCE_FROM_ENTRANCE)
	if piece != null:
		level.set_pieces.append(piece)


## Carves a room, either around `anchor` or at a randomly chosen spot far enough
## from the entrance. Returns null when nowhere on the floor suits.
static func _carve_near(
	level: Level,
	rng: Rng,
	kind: SetPiece.Kind,
	room_size: int,
	anchor: Vector2i,
	min_from_entrance: float
) -> SetPiece:
	var grid: TileGrid = level.grid
	var half: int = int(float(room_size) * 0.5)

	for _attempt: int in range(40):
		var centre: Vector2i
		if anchor.x >= 0:
			# Nudge around the anchor so the exit is inside the arena but not
			# always dead centre, then clamp into bounds.
			#
			# Clamping rather than rejecting matters: the stairs are placed on
			# the two rooms furthest apart, which puts them near the map edges,
			# and an 11x11 arena centred there never fits. Rejecting meant boss
			# floors simply had no arena.
			centre = anchor + Vector2i(rng.next_range_i(-2, 2), rng.next_range_i(-2, 2))
			centre.x = clampi(centre.x, half + 1, grid.width - half - 2)
			centre.y = clampi(centre.y, half + 1, grid.height - half - 2)
		else:
			centre = Vector2i(
				rng.next_range_i(half + 2, grid.width - half - 3),
				rng.next_range_i(half + 2, grid.height - half - 3))

		if Vector2(centre).distance_to(Vector2(level.entrance)) < min_from_entrance:
			continue

		var room := Rect2i(centre.x - half, centre.y - half, room_size, room_size)
		if room.position.x < 1 or room.position.y < 1:
			continue
		# `position + size` is one past the last cell, so the last cell is
		# `position + size - 1` and must stay inside the border at width - 1.
		# Comparing the past-the-end value against the border rejected rooms
		# that ended legally on width - 2 — which is exactly where the clamp
		# above puts a boss arena, so boss floors got no arena at all.
		if room.position.x + room.size.x > grid.width - 1:
			continue
		if room.position.y + room.size.y > grid.height - 1:
			continue
		if _overlaps_existing(level, room):
			continue

		# A set-piece has to join the rest of the floor, not sit sealed inside
		# rock. Requiring it to already touch open floor means the carve always
		# widens something reachable rather than creating an island the
		# validator would then reject.
		if not _touches_floor(grid, room):
			continue

		grid.fill_rect(room, TileGrid.Cell.FLOOR)
		return SetPiece.new(kind, room, centre)

	return null


static func _overlaps_existing(level: Level, room: Rect2i) -> bool:
	for piece: SetPiece in level.set_pieces:
		if piece.room.intersects(room.grow(1)):
			return true
	return false


## True when open floor lies orthogonally against one of the room's edges.
##
## The four corners of the surrounding ring are deliberately excluded. A room
## whose only contact with the floor is at a ring corner touches it *diagonally*
## — and PathFinder refuses a diagonal that squeezes between two wall corners,
## so the room comes out sealed and the validator rejects the floor. That is
## exactly the failure 1-wide tunnels caused in CavernGen; one level in 500 hit
## it here before the corners were excluded.
static func _touches_floor(grid: TileGrid, room: Rect2i) -> bool:
	# A room that already contains open floor is connected by definition —
	# carving around it can only widen whatever that floor was joined to. This
	# is the normal case for a boss arena, which is stamped around the exit.
	for y: int in range(room.position.y, room.position.y + room.size.y):
		for x: int in range(room.position.x, room.position.x + room.size.x):
			if grid.is_walkable(Vector2i(x, y)):
				return true

	var left: int = room.position.x
	var right: int = room.position.x + room.size.x - 1
	var top: int = room.position.y
	var bottom: int = room.position.y + room.size.y - 1

	for x: int in range(left, right + 1):
		if grid.is_walkable(Vector2i(x, top - 1)):
			return true
		if grid.is_walkable(Vector2i(x, bottom + 1)):
			return true
	for y: int in range(top, bottom + 1):
		if grid.is_walkable(Vector2i(left - 1, y)):
			return true
		if grid.is_walkable(Vector2i(right + 1, y)):
			return true
	return false
