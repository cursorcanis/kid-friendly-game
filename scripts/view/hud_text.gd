class_name HudText
extends RefCounted
## The text block in the HUD's top-left corner, built from world state.
##
## Split out of `main.gd` (2026-11-11). Node-free and static, so what the corner
## says in each situation -- dead, in town beside the stash, after a death --
## is asserted headlessly rather than screenshotted. Life, mana and the armed
## skill's readiness are the orbs' and the hotbar's job; this says only what
## they cannot.


## The lines, top to bottom. `fps` is `Engine.get_frames_per_second()`; zero or
## less means it is still warming up, and is reported as unknown rather than
## divided into a frame time that was never measured.
## The kid-safe copy says it in plain words for a child (2026-12-04): no frame
## rate, tick or tile, no "dmg" or "armour" -- who he is, where he is, his gold,
## how many baddies are left, and the keys. `fps` is kept for the call sites.
const PLACE_NAMES: Dictionary = {
	"forest": "Forest", "desert": "Desert", "rooms": "Dungeon", "cavern": "Caves",
	"castle": "Castle", "mountain": "Mountain", "town": "Town",
}


static func lines(world: World, _fps: int) -> PackedStringArray:
	var hero: Hero = world.player
	var who: String = hero.class_def.display_name if hero.class_def != null else "The Squire"
	var level_text: String = "%s  ·  level %d  ·  %d%% to the next level" % [
		who, hero.level, roundi(hero.experience_into_level() * 100.0)]
	var place: String = "Town"
	if world.level != null:
		place = str(PLACE_NAMES.get(world.level.kind_name(), world.level.kind_name().capitalize()))
	var where: String = place if world.in_town() else "%s  ·  floor %d" % [place, world.depth]
	var out := PackedStringArray([
		level_text,
		where,
		"%d gold  ·  %d baddies left" % [hero.gold, world.living_monsters().size()],
	])
	if hero.attribute_points > 0 or hero.skill_points > 0:
		out.append("You have points to spend!  Press [C]")
	out.append("[I] bag   [C] me   [M] map")
	out.append(prompt(world))
	if not hero.is_alive():
		var _ok: int = out.insert(0, "Oops!  Back up in %.1fs" % (
			float(world.respawn_countdown) / float(World.TICK_RATE)))
	return out


## What [F] would do from where the hero is standing. The town's two fixtures
## are the only things in the game with a proximity requirement, so without
## this the player has to guess how close "close enough" is.
static func prompt(world: World) -> String:
	if not world.in_town() or world.level == null:
		return "[Esc] menu"
	var here: Vector2i = world.player.tile()
	if TownGen.in_reach(here, world.level.stash_tile):
		return "[F] open the stash"
	if TownGen.in_reach(here, world.level.vendor_tile):
		return "[F] talk to the trader"
	# Where the portal leads, not just that it leads somewhere. After a death it
	# goes back to the floor the player fell on, and a player who is not told
	# that will assume the descent is gone and act on it.
	return "walk to the portal — %s    [Esc] menu" % (
		"back to depth %d" % world.return_depth if world.return_depth > 0
		else "descend to depth 1")
