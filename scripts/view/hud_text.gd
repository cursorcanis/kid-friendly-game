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
static func lines(world: World, fps: int) -> PackedStringArray:
	var rate: String = "-- fps    -- ms" if fps <= 0 else "%d fps   %.2f ms" % [fps, 1000.0 / float(fps)]
	var hero: Hero = world.player
	var floor_text: String = "depth %d (%s)   area lvl %d" % [
		world.depth,
		world.level.kind_name() if world.level != null else "hand-authored",
		world.level.area_level if world.level != null else 1,
	]
	var weapon: Item = hero.equipment.main_hand_weapon()
	var damage: String = "unarmed" if weapon == null \
		else "%d-%d" % [hero.attack.min_damage, hero.attack.max_damage]

	var class_name_text: String = hero.class_def.display_name if hero.class_def != null else "?"
	var points: String = ""
	if hero.attribute_points > 0 or hero.skill_points > 0:
		points = "   %d attr / %d skill unspent" % [hero.attribute_points, hero.skill_points]
	var level_text: String = "%s  lvl %d   xp %d%%%s" % [
		class_name_text, hero.level,
		roundi(hero.experience_into_level() * 100.0), points]

	var out := PackedStringArray([
		rate,
		"tick %d   tile %s" % [world.tick, str(hero.tile())],
		level_text,
		floor_text,
		"baddies %d   tumbles %d" % [world.living_monsters().size(), world.player_deaths],
		"%d gold   dmg %s   armour %d" % [hero.gold, damage, hero.stats.armor],
		"[I] bag   [C] sheet   [M] map",
		prompt(world),
	])
	if not hero.is_alive():
		var _ok: int = out.insert(2, "DEAD  respawn in %.1fs" % (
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
