class_name FrameProfiler
extends RefCounted
## Frame times for `--profile`, and the report printed on the way out.
##
## Split out of `main.gd` (2026-11-11), which had grown past the spec's rough
## 400 lines. Node-free, so the arithmetic -- the warmup cut, the 1% low, the
## percentiles -- is asserted headlessly instead of read off a printout.
##
## The HUD's FPS readout is `Engine.get_frames_per_second()`, which is an
## average and hides exactly the stutter ARPG_SPEC.md section 7 asks about -- an
## occasional 40 ms frame among 59 good ones is invisible in it. Recording every
## frame and reporting a 1% low is the only way that shows up as a number.
##
##   godot --path . --quit-after 900 -- --profile

## At most this many leading frames are dropped. They carry window creation and
## the first full repaint of the static tile layer; including them turns every
## run into a report about startup rather than about play.
const WARMUP_MAX: int = 60

var _frame_times: PackedFloat32Array = PackedFloat32Array()


## One frame, in milliseconds.
func record(ms: float) -> void:
	var _ok: bool = _frame_times.push_back(ms)


func frame_count() -> int:
	return _frame_times.size()


## Frames dropped from the front: `WARMUP_MAX`, or a quarter of a short run.
func warmup() -> int:
	return mini(WARMUP_MAX, int(float(_frame_times.size()) / 4.0))


## The summary as a dictionary: count, warmup, mean, median, p99, low1 (the
## mean of the worst 1% of frames, not one sample -- one outlier should not be
## the whole figure) and worst, all in milliseconds. Empty under two frames.
func summary() -> Dictionary:
	if _frame_times.size() < 2:
		return {}
	var cut: int = warmup()
	var sorted := PackedFloat32Array(_frame_times.slice(cut))
	sorted.sort()
	var count: int = sorted.size()
	var total: float = 0.0
	for ms: float in sorted:
		total += ms
	var low_count: int = maxi(1, int(float(count) / 100.0))
	var low_total: float = 0.0
	for i: int in range(count - low_count, count):
		low_total += sorted[i]
	return {
		"count": count,
		"warmup": cut,
		"mean": total / float(count),
		"median": sorted[int(float(count) / 2.0)],
		"p99": sorted[mini(count - 1, int(float(count) * 0.99))],
		"low1": low_total / float(low_count),
		"worst": sorted[count - 1],
	}


## The printed report. `elapsed_s` is wall clock across the run: frame count over
## elapsed time is the one figure that cannot be wrong about itself, so it is the
## tie-breaker when `delta` and the engine counter disagree -- and they did.
## `engine_fps`, `vsync_on`, `focused` and `monsters` come from the caller, which
## is the side allowed to ask the engine.
func report(elapsed_s: float, engine_fps: float, vsync_on: bool, focused: bool,
		monsters: int) -> PackedStringArray:
	var s: Dictionary = summary()
	if s.is_empty():
		return PackedStringArray()
	var mean: float = s["mean"]
	var low1: float = s["low1"]
	return PackedStringArray([
		"",
		"frame time over %d frames (first %d discarded as warmup)" % [s["count"], s["warmup"]],
		"  mean    %6.2f ms  (%.1f fps)" % [mean, 1000.0 / maxf(mean, 0.001)],
		"  median  %6.2f ms" % s["median"],
		"  99th    %6.2f ms" % s["p99"],
		"  1%% low  %6.2f ms  (%.1f fps)" % [low1, 1000.0 / maxf(low1, 0.001)],
		"  worst   %6.2f ms" % s["worst"],
		"  --",
		"  engine fps counter  %.1f" % engine_fps,
		"  wall clock          %d frames in %.2f s = %.1f fps" % [
			_frame_times.size(), elapsed_s, float(_frame_times.size()) / maxf(elapsed_s, 0.001)],
		"  vsync %s, window %s" % ["on" if vsync_on else "off", "focused" if focused else "UNFOCUSED"],
		"  monsters on the floor: %d" % monsters,
	])
