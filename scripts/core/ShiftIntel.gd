class_name ShiftIntel
extends RefCounted
## Same-seed persistent shift memory. Static state survives
## get_tree().reload_current_scene() without autoloads.

static var active_seed: int = -1
static var shift_number: int = 1
static var par_shifts: int = 3
static var has_left_spawn: bool = false
static var scouted_cells: Dictionary = {} # Vector2i -> true (permanent wall memory)

const SIGNAL_DECAY_SECONDS: float = 5.0
static var observed_windows: Dictionary = {} # Vector2i -> Array[Vector2(start_t, end_t)]
static var baseline_timelines: Array = [] # per-Warden Array[Dictionary] {"time","cell","pos"}
static var last_run_samples: Array = [] # Array[Dictionary] every 0.25s
static var last_run_duration: float = 0.0
static var last_death_pos: Vector3 = Vector3.ZERO
static var last_death_cell: Vector2i = Vector2i(-1, -1)
static var last_death_time: float = 0.0


static func begin_shift(seed_val: int, player_cell: Vector2i, adjacency: Dictionary, warden_count: int) -> void:
	if seed_val != active_seed:
		active_seed = seed_val
		shift_number = 1
		scouted_cells.clear()
		observed_windows.clear()
		baseline_timelines.clear()
		baseline_timelines.resize(warden_count)
		for i in baseline_timelines.size():
			baseline_timelines[i] = []
	elif baseline_timelines.size() < warden_count:
		var old_size: int = baseline_timelines.size()
		baseline_timelines.resize(warden_count)
		for i in range(old_size, warden_count):
			baseline_timelines[i] = []
	has_left_spawn = false
	last_run_samples.clear()
	last_run_duration = 0.0
	record_observation(player_cell, adjacency, 0.0)


static func mark_cell_scouted(cell: Vector2i, adjacency: Dictionary) -> void:
	scouted_cells[cell] = true
	if adjacency.has(cell):
		for n in adjacency[cell]:
			scouted_cells[n] = true


static func record_observation(cell: Vector2i, adjacency: Dictionary, current_time: float) -> void:
	var active_cells: Array[Vector2i] = [cell]
	if adjacency.has(cell):
		for n in adjacency[cell]:
			active_cells.append(n)
	for c in active_cells:
		scouted_cells[c] = true
		var intervals: Array = observed_windows.get(c, [])
		var window_start: float = current_time
		var window_end: float = current_time + SIGNAL_DECAY_SECONDS
		if not intervals.is_empty() and window_start <= (intervals[intervals.size() - 1] as Vector2).y + 0.30:
			var last_window: Vector2 = intervals[intervals.size() - 1]
			last_window.y = maxf(last_window.y, window_end)
			intervals[intervals.size() - 1] = last_window
		else:
			intervals.append(Vector2(window_start, window_end))
		observed_windows[c] = intervals


static func record_signal_window(cell: Vector2i, current_time: float) -> void:
	var intervals: Array = observed_windows.get(cell, [])
	var window_start: float = current_time
	var window_end: float = current_time + SIGNAL_DECAY_SECONDS
	if not intervals.is_empty() and window_start <= (intervals[intervals.size() - 1] as Vector2).y + 0.30:
		var last_window: Vector2 = intervals[intervals.size() - 1]
		last_window.y = maxf(last_window.y, window_end)
		intervals[intervals.size() - 1] = last_window
	else:
		intervals.append(Vector2(window_start, window_end))
	observed_windows[cell] = intervals


static func is_cell_observed_at(cell: Vector2i, query_time: float) -> bool:
	if not observed_windows.has(cell):
		return false
	for win_value in observed_windows[cell]:
		var win: Vector2 = win_value
		if query_time >= win.x and query_time <= win.y:
			return true
	return false


static func get_cell_signal_alpha(cell: Vector2i, query_time: float) -> float:
	if not observed_windows.has(cell):
		return 0.0
	var best: float = 0.0
	for win_value in observed_windows[cell]:
		var win: Vector2 = win_value
		if query_time < win.x or query_time > win.y:
			continue
		var alpha: float = 1.0
		if query_time > win.y - 1.5:
			alpha = clampf((win.y - query_time) / 1.5, 0.0, 1.0)
		best = maxf(best, alpha)
	return best


static func record_sample(elapsed: float, player_pos: Vector3, player_cell: Vector2i, wardens_data: Array) -> void:
	last_run_samples.append({
		"time": elapsed,
		"player_pos": player_pos,
		"player_cell": player_cell,
		"wardens": wardens_data,
	})
	last_run_duration = elapsed
	for i in wardens_data.size():
		if i >= baseline_timelines.size():
			continue
		var warden_data: Dictionary = wardens_data[i]
		if bool(warden_data.get("diverged", false)):
			continue
		var track: Array = baseline_timelines[i]
		if track.is_empty() or elapsed > float((track[track.size() - 1] as Dictionary)["time"]) + 0.01:
			track.append({
				"time": elapsed,
				"cell": warden_data["cell"],
				"pos": warden_data["pos"],
			})


static func finish_shift_loss(elapsed: float, death_pos: Vector3, death_cell: Vector2i) -> void:
	last_death_pos = death_pos
	last_death_cell = death_cell
	last_death_time = elapsed
	last_run_duration = maxf(last_run_duration, elapsed)
	shift_number += 1


static func commit_manual_restart() -> void:
	if has_left_spawn:
		shift_number += 1


static func is_core_scouted(core_cell: Vector2i, adjacency: Dictionary) -> bool:
	if scouted_cells.has(core_cell):
		return true
	if adjacency.has(core_cell):
		for n in adjacency[core_cell]:
			if scouted_cells.has(n):
				return true
	return false


static func get_core_clear_windows(core_cell: Vector2i, adjacency: Dictionary) -> Array[Dictionary]:
	var danger_zone: Dictionary = {core_cell: true}
	if adjacency.has(core_cell):
		for n in adjacency[core_cell]:
			danger_zone[n] = true

	var max_time: float = 0.0
	for track_value in baseline_timelines:
		var track: Array = track_value
		if not track.is_empty():
			max_time = maxf(max_time, float((track[track.size() - 1] as Dictionary)["time"]))
	if max_time <= 0.0:
		return []

	var windows: Array[Dictionary] = []
	var slice_start: float = 0.0
	var current_status: String = ""
	var slice_count: int = int(floor(max_time / 0.25)) + 1
	for s in slice_count:
		var t: float = float(s) * 0.25
		var observed_any := false
		for dz_value in danger_zone.keys():
			if is_cell_observed_at(dz_value, t):
				observed_any = true
				break
		var status: String
		if not observed_any:
			status = "NO SIGNAL"
		else:
			var nearby: Array[int] = []
			for wi in baseline_timelines.size():
				var track2: Array = baseline_timelines[wi]
				if _track_cell_near(track2, t, danger_zone):
					nearby.append(wi)
			if nearby.is_empty():
				status = "CLEAR"
			elif nearby.size() > 1:
				status = "WARDENS NEARBY"
			else:
				status = "W%d NEARBY" % (nearby[0] + 1)
		if s == 0:
			current_status = status
			slice_start = t
		elif status != current_status:
			windows.append({
				"start": slice_start,
				"end": t,
				"status": current_status,
				"is_clear": current_status == "CLEAR",
			})
			current_status = status
			slice_start = t
	windows.append({
		"start": slice_start,
		"end": float(slice_count) * 0.25,
		"status": current_status,
		"is_clear": current_status == "CLEAR",
	})
	return windows


static func _track_cell_near(track: Array, t: float, danger_zone: Dictionary) -> bool:
	var best_delta: float = 999.0
	var best_cell: Variant = null
	for sample_value in track:
		var sample: Dictionary = sample_value
		var d: float = absf(float(sample["time"]) - t)
		if d < best_delta:
			best_delta = d
			best_cell = sample["cell"]
	return best_cell != null and best_delta <= 0.25 and danger_zone.has(best_cell)


static func get_par_rating() -> String:
	if shift_number == 1:
		return "BLIND CLEAR"
	if shift_number <= par_shifts:
		return "ON PAR"
	return "OVER PAR"
