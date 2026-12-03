import sys
# voice: (wave, f0, f1, delay, dur, attack, decay, noise, lowpass, gain, vib_hz, vib_st)
SINE, SQUARE, SAW, TRI, NOISE = range(5)
def V(wave, f0, f1=None, delay=0.0, dur=0.2, attack=0.004, decay=2.0, noise=0.0, lp=0.0, gain=0.5, vib_hz=0.0, vib_st=0.0, lp_end=0.0):
    return dict(wave=wave, freq_start=f0, freq_end=f0 if f1 is None else f1, delay=delay, duration=dur,
                attack=attack, decay_power=decay, noise_mix=noise, lowpass_hz=lp, gain=gain,
                vibrato_hz=vib_hz, vibrato_semitones=vib_st, lowpass_end_hz=lp_end)
P = []
def patch(pid, voices, db=0.0, jitter=0.0, interval=0, spatial=True, loop=False, bus="Sfx"):
    P.append(dict(id=pid, voices=voices, volume_db=db, pitch_jitter=jitter, min_interval_ticks=interval,
                  spatial=spatial, loop=loop, bus=bus))

# Every hit sits on the same impact: a deep thump, and a crunch whose filter
# falls from bright to dull. That falling filter is what makes it a hit rather
# than a snare drum. Each element then adds its own character on top.
#
# Heavier since 2026-11-26, to match the sword hit the owner asked for: a deeper,
# longer thud, a crunch that falls further, and a little grit, under each
# element's own colour. Shared by the element hits and (at -10 dB) the riders.
def impact(weight=1.0):
    return [V(SINE, 205, 58, dur=0.24, attack=0.002, decay=2.2, gain=0.6 * weight),
            V(NOISE, 3000, dur=0.17, attack=0.001, decay=1.8, lp=3000, lp_end=300, gain=0.5 * weight),
            V(SAW, 250, 225, dur=0.16, attack=0.001, noise=0.5, lp=1300, lp_end=420, gain=0.16 * weight)]
hits = {
 # The hero's blade landing (owner, 2026-11-25: "more than a tin-timber high
 # pitched sound ... dramatic and epic ... the swish and clank"). Three beats:
 # the swish of the blade through the air, the heavy body of the impact, and a
 # darker steel clank that rings on. Kept in the mid range (laptop speakers),
 # partials pitched low where the old ones sat at 1.2-4.9 kHz.
 "physical": [
     # Swish: noise whose filter opens as the blade sweeps, then closes.
     V(NOISE, 900, dur=0.14, attack=0.07, decay=1.4, lp=700, lp_end=4200, gain=0.34),
     # Impact body: a low thud and a gritty crunch under it.
     V(SINE, 210, 62, delay=0.10, dur=0.24, attack=0.002, decay=2.2, gain=0.62),
     V(NOISE, 3000, delay=0.10, dur=0.17, attack=0.001, decay=1.8, lp=3000, lp_end=320, gain=0.5),
     V(SAW, 262, 236, delay=0.10, dur=0.20, attack=0.001, noise=0.5, lp=1500, lp_end=480, gain=0.22),
     # The clank: dark steel partials, slow to die.
     V(TRI, 523, delay=0.10, dur=0.62, attack=0.002, decay=2.3, gain=0.17),
     V(SINE, 781, delay=0.10, dur=0.55, attack=0.002, decay=2.5, gain=0.13),
     V(SINE, 1109, delay=0.10, dur=0.44, attack=0.002, decay=2.8, gain=0.09),
     V(SINE, 1571, delay=0.10, dur=0.32, attack=0.002, decay=3.2, gain=0.05)],
 "fire": impact(0.7) + [
     V(NOISE, 5000, dur=0.28, attack=0.005, decay=1.2, lp=5000, lp_end=600, gain=0.35),
     V(SAW, 180, 90, dur=0.2, noise=0.6, lp=1500, lp_end=400, gain=0.2)],
 "cold": impact(0.7) + [
     V(SINE, 2100, dur=0.14, attack=0.001, decay=3, gain=0.12),
     V(SINE, 3170, dur=0.12, attack=0.001, decay=3, gain=0.1),
     V(SINE, 4230, dur=0.09, attack=0.001, decay=3, gain=0.08),
     V(NOISE, 6000, dur=0.07, attack=0.001, lp=6000, lp_end=2000, gain=0.2)],
 "lightning": impact(0.7) + [
     V(SQUARE, 1800, 200, dur=0.09, attack=0.001, noise=0.5, lp=6000, lp_end=1500, gain=0.18),
     V(NOISE, 8000, dur=0.05, attack=0.001, lp=8000, lp_end=3000, gain=0.2)],
 "poison": impact(0.7) + [
     V(SINE, 300, 150, dur=0.2, gain=0.3, vib_hz=25, vib_st=3),
     V(NOISE, 900, dur=0.16, lp=900, lp_end=200, gain=0.3)],
}
for t, v in hits.items():
    patch("hit_" + t, v, db=0, jitter=0.1, interval=3)
# A fist into meat: all low end and wet slap, no metal, over in a tenth of a
# second. Used for an unarmed hero's swings, and under the player's own hurt.
# Since 2026-11-26 the fist swings first, like the blade: a short swish, then
# a deeper, meatier thump.
def punch(weight=1.0):
    return [V(NOISE, 800, dur=0.09, attack=0.045, decay=1.4, lp=600, lp_end=2600, gain=0.24 * weight),
            V(SINE, 175, 52, delay=0.07, dur=0.17, attack=0.001, decay=2.6, gain=0.72 * weight),
            V(NOISE, 1400, delay=0.07, dur=0.10, attack=0.001, decay=2.2, lp=1400, lp_end=170, gain=0.55 * weight),
            V(SAW, 240, 120, delay=0.07, dur=0.07, attack=0.001, noise=0.8, lp=900, lp_end=250, gain=0.25 * weight)]
patch("hit_punch", punch(), db=0, jitter=0.12, interval=3)
for t, v in hits.items():
    patch("rider_" + t, v, db=-10, jitter=0.1, interval=6)
# The lighter hits the heavy ones replaced on 2026-11-25/26, kept as the
# options menu's "Hit sounds: light" (owner, 2026-12-01: "louder (or different)
# hit sounds"). AudioView plays `<id>_light` in place of `<id>` when chosen.
def light_impact(weight=1.0):
    return [V(SINE, 150, 48, dur=0.16, attack=0.001, decay=2.5, gain=0.55 * weight),
            V(NOISE, 3500, dur=0.11, attack=0.001, decay=1.8, lp=3500, lp_end=250, gain=0.5 * weight)]
light_hits = {
 "physical": [
     V(SINE, 140, 50, dur=0.12, attack=0.001, decay=2.5, gain=0.45),
     V(NOISE, 1800, dur=0.09, attack=0.001, decay=2, lp=1800, lp_end=200, gain=0.4),
     V(NOISE, 9000, dur=0.035, attack=0.001, decay=2, lp=9000, lp_end=2500, gain=0.3),
     V(TRI, 1183, dur=0.34, attack=0.001, decay=3.0, gain=0.11),
     V(SINE, 1731, dur=0.28, attack=0.001, decay=3.2, gain=0.10),
     V(SINE, 2389, dur=0.22, attack=0.001, decay=3.5, gain=0.08),
     V(SINE, 3412, dur=0.16, attack=0.001, decay=4.0, gain=0.06),
     V(SINE, 4870, dur=0.10, attack=0.001, decay=4.0, gain=0.04)],
}
for t in ("fire", "cold", "lightning", "poison"):
    light_hits[t] = light_impact(0.7) + hits[t][len(impact(0.7)):]
for t, v in light_hits.items():
    patch("hit_" + t + "_light", v, db=0, jitter=0.1, interval=3)
    patch("rider_" + t + "_light", v, db=-10, jitter=0.1, interval=6)
patch("hit_punch_light", [V(SINE, 110, 55, dur=0.10, attack=0.001, decay=3.0, gain=0.7),
                          V(NOISE, 1200, dur=0.07, attack=0.001, decay=2.2, lp=1200, lp_end=150, gain=0.6),
                          V(SAW, 240, 120, dur=0.05, attack=0.001, noise=0.8, lp=900, lp_end=250, gain=0.25)],
      db=0, jitter=0.12, interval=3)
patch("crit", [V(SINE, 120, 36, dur=0.3, attack=0.001, decay=2, gain=0.65),
               V(NOISE, 3000, dur=0.18, attack=0.001, decay=1.6, lp=3000, lp_end=180, gain=0.55),
               V(SAW, 70, 40, dur=0.16, attack=0.001, noise=0.7, lp=900, lp_end=200, gain=0.35)],
      jitter=0.05, interval=6)
# The hero hurt. History: a punch with a growl (2026-11-16), then a buzzy grunt
# (2026-11-25), which the owner said "doesn't sound very good. should be like a
# moan or a scream of pain, low muffled but visceral" (2026-11-26).
#
# So it is now a voice built the way a voice is: a stack of harmonics of one
# falling pitch, weighted by a vowel's formants, rather than a saw through a
# filter (which buzzes like a kazoo whatever the filter does). Every harmonic
# shares the sweep and the vibrato, so they stay locked into one throat. Little
# above 1.5 kHz, so it is muffled; a rasp and a breath under it, so it is raw.
import math as _m
def vowel(f0, f1, formants, dur, delay=0.0, attack=0.03, decay=1.0, gain=1.0,
          vib_hz=5.5, vib_st=0.5, harmonics=12, muffle_above=1100):
    out = []
    weights = []
    mid = (f0 * f1) ** 0.5
    for h in range(1, harmonics + 1):
        f = mid * h
        w = 0.0
        for centre, width, amp in formants:
            w += amp * _m.exp(-((_m.log2(f / centre)) / width) ** 2)
        w /= h ** 0.35          # the glottal source tilts down
        if f > muffle_above:
            w *= 0.15           # muffled
        weights.append(w)
    top = max(weights)
    for h, w in enumerate(weights, start=1):
        if w / top < 0.06:
            continue
        out.append(V(SINE, f0 * h, f1 * h, delay=delay, dur=dur, attack=attack, decay=decay,
                     gain=gain * 0.5 * w / top, vib_hz=vib_hz, vib_st=vib_st))
    return out
def rasp(f0, f1, dur, delay=0.0, gain=0.18):
    return [V(SAW, f0, f1, delay=delay, dur=dur, attack=0.03, decay=1.1, noise=0.55, lp=700, lp_end=300,
              gain=gain, vib_hz=5.5, vib_st=0.5)]
def breath(dur, delay=0.0, gain=0.16, lp=1400):
    return [V(NOISE, lp, delay=delay, dur=dur, attack=0.015, decay=1.4, lp=lp, lp_end=lp * 0.35, gain=gain)]
CHEST = (190, 0.9, 1.1)   # the chest: what makes it low and bodily
UH = [CHEST, (520, 0.45, 0.8), (1150, 0.3, 0.2)]
AH = [CHEST, (700, 0.45, 0.85), (1150, 0.3, 0.25)]
OH = [CHEST, (450, 0.4, 0.8), (850, 0.35, 0.3)]
# Three candidates went to the owner on 2026-11-26; the owner picked C. Change
# HURT_VARIANT to try another.
HURT_VARIANT = "c"
_HURT = {
 # A: a low, falling groan, "uhhh".
 "a": vowel(150, 88, UH, 0.62, attack=0.04, decay=0.9) + rasp(150, 88, 0.55) + breath(0.4)
      + [V(SINE, 140, 60, dur=0.12, attack=0.001, decay=2.6, gain=0.35)],
 # B: a choked cry, "aagh": sharp onset, higher, breaking down into a moan.
 "b": vowel(235, 118, AH, 0.55, attack=0.018, decay=1.0, vib_st=0.7) + rasp(235, 118, 0.45, gain=0.22)
      + breath(0.3, gain=0.2, lp=1800) + [V(SINE, 140, 60, dur=0.12, attack=0.001, decay=2.6, gain=0.35)],
 # C: a gasp, then a muffled "ohh" through the teeth.
 "c": breath(0.09, gain=0.3, lp=2200) + vowel(185, 100, OH, 0.5, delay=0.05, attack=0.03, decay=1.0)
      + rasp(185, 100, 0.42, delay=0.05, gain=0.2) + [V(SINE, 140, 60, dur=0.12, attack=0.001, decay=2.6, gain=0.35)],
}
patch("hurt", _HURT[HURT_VARIANT], db=3, jitter=0.08, interval=14, spatial=False)
# An enemy hurt (2026-11-16): a creature's yelp laid over the weapon's own hit,
# high and nasal where the hero's grunt is low, so the two never sound alike.
patch("monster_hurt", [V(SAW, 620, 380, dur=0.13, attack=0.004, decay=1.8, lp=3200, lp_end=1100, gain=0.26,
                         vib_hz=21, vib_st=1.4),
                       V(SQUARE, 930, 560, dur=0.09, attack=0.004, decay=2.0, lp=2600, lp_end=900, gain=0.08),
                       V(NOISE, 2400, dur=0.06, attack=0.001, decay=2.0, lp=2400, lp_end=700, gain=0.18)],
      db=-3, jitter=0.14, interval=4)
# Deaths as voices (2026-11-27), built like the hero's hurt cry the owner chose
# (C): harmonics of one falling pitch shaped by a vowel, muffled, with a rasp.
# A creature's is a growl -- a fast flutter in the throat -- where the hero's
# is a trembling moan, so the two never sound alike.
AW = [CHEST, (620, 0.4, 0.9), (1000, 0.3, 0.35)]
patch("monster_death", vowel(135, 66, AW, 0.42, attack=0.012, decay=1.1, vib_hz=26, vib_st=1.3)
      + rasp(135, 66, 0.36, gain=0.3)
      + [V(SINE, 95, 38, dur=0.26, attack=0.001, decay=2, gain=0.45),
         V(NOISE, 2000, dur=0.18, attack=0.001, decay=1.6, lp=2000, lp_end=220, gain=0.3)],
      db=-1, jitter=0.12, interval=4)
# A boss falls with a long bellow that sinks into a rumble.
patch("boss_death", vowel(118, 44, AW, 1.5, attack=0.03, decay=0.9, vib_hz=17, vib_st=0.9)
      + rasp(118, 44, 1.3, gain=0.34)
      + [V(SINE, 60, 30, dur=1.6, attack=0.01, decay=1.2, gain=0.5),
         V(NOISE, 600, delay=0.1, dur=1.3, attack=0.05, decay=1.4, lp=600, lp_end=150, gain=0.35)],
      interval=30, spatial=False)
# The hero dies: a gasp, a long trembling "ohh" that fades out on a breath,
# and the body meeting the ground.
patch("player_death", breath(0.1, gain=0.3, lp=2200)
      + vowel(178, 82, OH, 1.15, delay=0.06, attack=0.04, decay=1.0, vib_hz=5, vib_st=0.8)
      + rasp(178, 82, 0.9, delay=0.06, gain=0.16)
      + breath(0.6, delay=0.7, gain=0.12, lp=900)
      + [V(SINE, 110, 40, delay=0.45, dur=0.3, attack=0.002, decay=2.2, gain=0.4),
         V(NOISE, 700, delay=0.45, dur=0.2, attack=0.002, decay=1.8, lp=700, lp_end=150, gain=0.3)],
      interval=30, spatial=False)
patch("aggro", [V(SAW, 110, 150, dur=0.3, decay=1.2, lp=600, gain=0.3, vib_hz=7, vib_st=0.5),
                V(NOISE, 400, dur=0.25, lp=400, gain=0.2)], db=-4, jitter=0.15, interval=20)
patch("telegraph", [V(SAW, 80, 320, dur=0.9, attack=0.7, decay=3, lp=1400, gain=0.45),
                    V(SINE, 160, 640, dur=0.9, attack=0.7, decay=3, gain=0.3)], interval=30)
# A boss's sword going up (2026-11-18): a short rising scrape of steel, the
# cue to step back; and the whoosh of it falling on empty air when you did.
patch("windup", [V(NOISE, 1200, dur=0.32, attack=0.25, decay=1.5, lp=1200, lp_end=4200, gain=0.35),
                 V(SAW, 300, 620, dur=0.3, attack=0.22, decay=2, lp=1800, gain=0.18)], interval=10)
patch("whiff", [V(NOISE, 3200, dur=0.22, attack=0.02, decay=1.4, lp=3200, lp_end=600, gain=0.45)],
      jitter=0.1, interval=10, spatial=False)
patch("special", [V(NOISE, 500, dur=0.6, decay=1.8, lp=500, gain=0.7), V(SINE, 90, 30, dur=0.6, decay=1.5, gain=0.7)], interval=20)
patch("drop_gold", [V(TRI, 2200, dur=0.06, gain=0.3), V(TRI, 2900, delay=0.05, dur=0.08, gain=0.25),
                    V(TRI, 2500, delay=0.1, dur=0.07, gain=0.2)], db=-3, jitter=0.06, interval=4)
patch("drop_item", [V(NOISE, 900, dur=0.08, lp=900, gain=0.4), V(TRI, 600, 500, dur=0.1, gain=0.25)], db=-3, jitter=0.08, interval=4)
patch("drop_rare", [V(NOISE, 900, dur=0.08, lp=900, gain=0.35), V(SINE, 880, delay=0.05, dur=0.5, decay=1.5, gain=0.25),
                    V(SINE, 1320, delay=0.12, dur=0.5, decay=1.5, gain=0.18)], interval=10)
patch("drop_legendary", [V(SINE, 523, dur=1.0, decay=1.3, gain=0.2), V(SINE, 659, delay=0.12, dur=0.9, decay=1.3, gain=0.2),
                         V(SINE, 784, delay=0.24, dur=0.8, decay=1.3, gain=0.2), V(SINE, 1046, delay=0.36, dur=0.8, decay=1.3, gain=0.18),
                         V(NOISE, 3000, dur=0.05, lp=3000, gain=0.2)], interval=30, spatial=False)
patch("pickup_gold", [V(TRI, 1800, 2400, dur=0.07, gain=0.3), V(TRI, 2400, delay=0.06, dur=0.1, gain=0.3)],
      db=-4, jitter=0.04, interval=3, spatial=False)
patch("pickup_item", [V(NOISE, 1500, dur=0.07, lp=1500, gain=0.3), V(SINE, 500, 700, dur=0.08, gain=0.25)],
      db=-4, jitter=0.05, interval=3, spatial=False)
patch("level_up", [V(TRI, 392, dur=0.5, decay=1.5, gain=0.22), V(TRI, 523, delay=0.1, dur=0.5, decay=1.5, gain=0.22),
                   V(TRI, 659, delay=0.2, dur=0.6, decay=1.5, gain=0.22), V(TRI, 784, delay=0.3, dur=0.9, decay=1.5, gain=0.22)],
      interval=30, spatial=False)
patch("shrine", [V(SINE, 660, dur=1.2, attack=0.2, decay=1.2, gain=0.25, vib_hz=5, vib_st=0.3),
                 V(SINE, 990, dur=1.2, attack=0.3, decay=1.2, gain=0.18), V(NOISE, 3000, dur=1.0, attack=0.3, lp=3000, gain=0.06)],
      interval=30, spatial=False)
patch("descend", [V(NOISE, 300, dur=1.0, attack=0.1, decay=1.5, lp=300, gain=0.5), V(SINE, 110, 55, dur=1.0, decay=1.5, gain=0.4)],
      interval=30, spatial=False)
patch("town", [V(TRI, 330, dur=1.5, attack=0.3, decay=1.2, gain=0.2), V(TRI, 495, delay=0.2, dur=1.3, attack=0.3, decay=1.2, gain=0.15)],
      interval=30, spatial=False)
patch("cast", [V(NOISE, 2000, dur=0.2, attack=0.03, decay=1.5, lp=2000, gain=0.35), V(SINE, 300, 900, dur=0.15, gain=0.2)],
      db=-2, jitter=0.05, interval=6, spatial=False)
# A healing draught: a cork pulled, then a rising, liquid swallow (2026-11-16).
patch("drink", [V(NOISE, 1800, dur=0.04, lp=1800, gain=0.25), V(SINE, 420, 760, delay=0.06, dur=0.22, attack=0.02, decay=1.2, gain=0.3, vib_hz=9, vib_st=0.6),
                V(SINE, 630, 1140, delay=0.08, dur=0.18, decay=1.4, gain=0.12)],
      db=-3, interval=12, spatial=False)
patch("refuse", [V(SQUARE, 180, dur=0.07, lp=1200, gain=0.2), V(SQUARE, 140, delay=0.08, dur=0.08, lp=1200, gain=0.2)],
      db=-4, interval=12, spatial=False, bus="Ui")
patch("ui_open", [V(TRI, 700, 1000, dur=0.06, gain=0.25), V(NOISE, 2500, dur=0.03, lp=2500, gain=0.1)], db=-6, spatial=False, bus="Ui")
patch("ui_close", [V(TRI, 1000, 650, dur=0.06, gain=0.25)], db=-6, spatial=False, bus="Ui")
# The interface after the panels open: a menu button, coins changing hands at
# the trader, an item set down in a grid, a piece of gear put on or taken off.
patch("ui_click", [V(TRI, 900, 1100, dur=0.035, gain=0.22), V(NOISE, 3000, dur=0.015, lp=3000, gain=0.08)],
      db=-8, spatial=False, bus="Ui")
patch("coins", [V(TRI, 2100, dur=0.05, gain=0.22), V(TRI, 2650, delay=0.05, dur=0.06, gain=0.2),
                V(TRI, 2350, delay=0.11, dur=0.09, gain=0.18), V(NOISE, 5000, dur=0.03, lp=5000, gain=0.06)],
      db=-5, jitter=0.03, interval=3, spatial=False, bus="Ui")
patch("item_place", [V(NOISE, 1400, dur=0.06, lp=1400, lp_end=400, gain=0.3), V(SINE, 420, 300, dur=0.06, gain=0.2)],
      db=-6, jitter=0.05, interval=2, spatial=False, bus="Ui")
patch("equip", [V(NOISE, 2600, dur=0.09, lp=2600, lp_end=700, gain=0.25), V(TRI, 520, 780, dur=0.07, gain=0.18),
                V(TRI, 1560, delay=0.05, dur=0.12, decay=2.5, gain=0.1)],
      db=-5, jitter=0.04, interval=3, spatial=False, bus="Ui")
# A footfall: a scuff of filtered noise falling from ~900 Hz, and a soft knock
# above the laptop-speaker floor. Quiet on purpose -- it plays several times a
# second for as long as the player walks.
patch("footstep", [V(NOISE, 900, dur=0.07, attack=0.002, lp=900, lp_end=250, gain=0.3),
                   V(SINE, 230, 150, dur=0.05, gain=0.12)],
      db=-16, jitter=0.1, interval=3, spatial=False)
CHORD = 4.0      # seconds per chord
def music(chords, bells, wind=0.0):
    voices = []
    for k, chord in enumerate(chords):
        for f in chord:
            # A pad note: slow swell in, overlapping the next chord by a second.
            voices.append(V(TRI, f, delay=k * CHORD, dur=CHORD + 1.0, attack=1.2, decay=1.5,
                            lp=1200, gain=0.12, vib_hz=4.5, vib_st=0.06))
    for delay, f in bells:
        voices.append(V(SINE, f, delay=delay, dur=1.8, decay=3.0, gain=0.07))
    if wind > 0.0:
        voices.append(V(NOISE, 350, dur=len(chords) * CHORD, attack=0.001, decay=0, lp=350, gain=wind))
    return voices
# Dungeon: A minor, Am - F - Dm - E.
patch("ambience_rooms", music(
    [[110.0, 164.8, 261.6], [87.3, 130.8, 220.0], [146.8, 174.6, 220.0], [82.4, 123.5, 207.7]],
    [(1.5, 659.3), (5.5, 523.3), (9.5, 440.0), (13.5, 493.9)]),
    db=-4, spatial=False, loop=True, bus="Ambience")
# Cavern: D minor, Dm - Bb - Gm - A.
patch("ambience_cavern", music(
    [[146.8, 174.6, 220.0], [116.5, 174.6, 233.1], [98.0, 146.8, 233.1], [110.0, 164.8, 277.2]],
    [(2.0, 440.0), (6.0, 349.2), (10.0, 392.0), (14.0, 329.6)]),
    db=-4, spatial=False, loop=True, bus="Ambience")
# Town: C major, C - Am - F - G, with a breath of wind.
patch("ambience_town", music(
    [[130.8, 196.0, 329.6], [110.0, 220.0, 261.6], [87.3, 220.0, 261.6], [98.0, 196.0, 246.9]],
    [(1.0, 659.3), (5.0, 523.3), (9.0, 440.0), (13.0, 587.3)], wind=0.03),
    db=-4, spatial=False, loop=True, bus="Ambience")

def num(x):
    return repr(float(x)) if isinstance(x, float) else str(x)
# The Squire's game (owner, 2026-12-04: "make the sounds more child-like or
# silly cartoon defeat noise"). AudioView plays `<id>_kid` in place of `<id>`
# while he is played. A child's "ow!" instead of a man's groan; cartoon
# defeats -- a sad trombone for him, a slide whistle and a pop for a monster --
# instead of death cries; a rubber squeak when a monster is hit.
KID_OW = [(330, 0.5, 0.9), (800, 0.4, 1.0), (1250, 0.35, 0.5)]
patch("hurt_kid", vowel(380, 290, KID_OW, 0.32, attack=0.015, decay=1.2, vib_hz=7, vib_st=0.6,
                        harmonics=10, muffle_above=2600),
      db=2, jitter=0.08, interval=14, spatial=False)
def wah(f, delay, dur, gain=0.42, vib=0.0):
    """One sad-trombone note: a buzzy horn whose mute opens and closes ("wah")."""
    return [V(SAW, f, f * 0.985, delay=delay, dur=dur, attack=0.03, decay=1.1, lp=420, lp_end=1500,
              gain=gain, vib_hz=6.0 if vib else 0.0, vib_st=vib),
            V(SQUARE, f, f * 0.985, delay=delay, dur=dur, attack=0.03, decay=1.1, lp=300, lp_end=900,
              gain=gain * 0.35, vib_hz=6.0 if vib else 0.0, vib_st=vib)]
patch("player_death_kid", wah(392, 0.0, 0.34) + wah(370, 0.38, 0.34) + wah(349, 0.76, 0.34)
      + wah(330, 1.14, 1.1, vib=0.5), interval=30, spatial=False)
patch("monster_hurt_kid", [V(SINE, 760, 1180, dur=0.11, attack=0.005, decay=1.6, gain=0.32, vib_hz=28, vib_st=1.2),
                           V(TRI, 1520, 2360, dur=0.08, attack=0.005, decay=2.0, gain=0.08)],
      db=-3, jitter=0.16, interval=4)
def pop(delay, gain=0.4):
    return [V(NOISE, 2400, delay=delay, dur=0.05, attack=0.001, decay=2.5, lp=2400, lp_end=600, gain=gain),
            V(SINE, 520, 260, delay=delay, dur=0.07, attack=0.001, decay=2.5, gain=gain * 0.8)]
patch("monster_death_kid", [V(SINE, 1500, 330, dur=0.42, attack=0.01, decay=0.8, gain=0.34, vib_hz=9, vib_st=0.4),
                            V(TRI, 1500, 330, dur=0.42, attack=0.01, decay=0.8, gain=0.08)] + pop(0.42),
      db=-1, jitter=0.1, interval=4)
patch("boss_death_kid", [V(SINE, 1600, 220, dur=0.9, attack=0.01, decay=0.7, gain=0.32, vib_hz=8, vib_st=0.5)]
      + pop(0.9, gain=0.5) + wah(262, 1.1, 0.3) + wah(247, 1.42, 0.3) + wah(233, 1.74, 0.9, vib=0.5),
      interval=30, spatial=False)

# The fighting, on its own bus so the options menu can turn it down apart from
# the music and the rest (owner, 2026-12-01: "the hit sounds are way too loud
# compared to the ambient music"). COMBAT_DB lowers all of it together; the
# Combat bus volume in the options menu goes on top.
COMBAT_DB = -7.0
COMBAT_PREFIXES = ("hit_", "rider_")
COMBAT_IDS = {"crit", "hurt", "monster_hurt", "monster_death", "boss_death", "player_death",
              "windup", "whiff", "special", "telegraph"}
for pt in P:
    base = pt["id"].removesuffix("_kid")
    if pt["id"].startswith(COMBAT_PREFIXES) or base in COMBAT_IDS:
        pt["bus"] = "Combat"
        pt["volume_db"] += COMBAT_DB

out = []
out.append("; Every sound in the game. ARPG_SPEC.md section 1 forbids downloaded assets,")
out.append("; so each one is a few oscillators that Synth renders at startup.")
out.append(";")
out.append("; Enum mapping for hand editing:")
out.append(";   wave: 0 SINE  1 SQUARE  2 SAW  3 TRIANGLE  4 NOISE")
out.append(";")
out.append("; ids are what SoundDirector emits; tests/test_audio.gd checks that every id it")
out.append("; can emit is defined here. Frequencies in Hz, times in seconds.")
nv = sum(len(p["voices"]) for p in P)
out.append('[gd_resource type="Resource" script_class="SoundBank" load_steps=%d format=3]' % (nv + len(P) + 4))
out.append("")
out.append('[ext_resource type="Script" path="res://scripts/audio/sound_voice.gd" id="1_voice"]')
out.append('[ext_resource type="Script" path="res://scripts/audio/sound_patch.gd" id="2_patch"]')
out.append('[ext_resource type="Script" path="res://scripts/audio/sound_bank.gd" id="3_bank"]')
for p in P:
    refs = []
    for i, v in enumerate(p["voices"]):
        vid = "%s_v%d" % (p["id"], i)
        refs.append('SubResource("%s")' % vid)
        out.append("")
        out.append('[sub_resource type="Resource" id="%s"]' % vid)
        out.append('script = ExtResource("1_voice")')
        for k in ["wave", "freq_start", "freq_end", "delay", "duration", "attack", "decay_power", "noise_mix", "lowpass_hz", "lowpass_end_hz", "gain", "vibrato_hz", "vibrato_semitones"]:
            val = v[k]
            out.append("%s = %s" % (k, str(val) if k == "wave" else repr(float(val))))
    p["refs"] = refs
for p in P:
    out.append("")
    out.append('[sub_resource type="Resource" id="%s"]' % p["id"])
    out.append('script = ExtResource("2_patch")')
    out.append('id = &"%s"' % p["id"])
    out.append("voices = Array[SoundVoice]([%s])" % ", ".join(p["refs"]))
    out.append("volume_db = %s" % repr(float(p["volume_db"])))
    out.append("pitch_jitter = %s" % repr(float(p["pitch_jitter"])))
    out.append("min_interval_ticks = %d" % p["min_interval_ticks"])
    out.append("spatial = %s" % ("true" if p["spatial"] else "false"))
    out.append("loop = %s" % ("true" if p["loop"] else "false"))
    out.append('bus = &"%s"' % p["bus"])
out.append("")
out.append("[resource]")
out.append('script = ExtResource("3_bank")')
out.append("patches = Array[SoundPatch]([%s])" % ", ".join('SubResource("%s")' % p["id"] for p in P))
open(sys.argv[1], "w", newline="\n").write("\n".join(out) + "\n")
print(len(P), "patches", nv, "voices")
