class_name SwingClock
extends RefCounted
## When the player is mid-swing, for the attack strip (`ActorSprite.pose`).
##
## Node-free, and read entirely off state the simulation already keeps: a basic
## attack restarts `Combatant.cooldown_remaining()` at the weapon's swing
## interval, so a rise in it between two looks is a swing that just landed. A
## skill cast does not touch that cooldown and is reported with `begin()`.
## Either way the strike is stretched over one swing interval, so a dirk's 17
## ticks and a cleaver's 32 both play the whole strike and the next swing picks
## it up from the start (the owner's choice, 2026-11-08).

## The tick the current swing started on, or -1 when there has not been one.
var started: int = -1
## How many ticks the current swing lasts.
var length: int = 0
## Screen-space direction from the player to what the swing is aimed at, or zero
## when it has no target; the figure turns to it for the length of the swing.
var toward: Vector2 = Vector2.ZERO

var _last_cooldown: int = 0


## Call once a draw with the player's cooldown. `interval` is its full swing
## interval (`AttackSpec.cooldown_ticks`), `now` the world's tick.
func watch(cooldown: int, interval: int, now: int, aim: Vector2) -> void:
	if cooldown > _last_cooldown and interval > 0:
		# The cooldown is set on the tick of the swing and has counted down
		# since, so the swing began `interval - cooldown` ticks ago.
		begin(now - maxi(0, interval - cooldown), interval, aim)
	_last_cooldown = cooldown


## Starts a swing explicitly: a skill cast, which has a cooldown of its own.
func begin(now: int, ticks: int, aim: Vector2) -> void:
	started = now
	length = maxi(1, ticks)
	toward = aim


## How far through the swing the player is at tick `now` plus `alpha` of the
## next, 0 to 1, or -1 when no swing is in progress.
func progress(now: int, alpha: float) -> float:
	if started < 0:
		return -1.0
	var t: float = (float(now - started) + alpha) / float(length)
	return t if t >= 0.0 and t < 1.0 else -1.0
