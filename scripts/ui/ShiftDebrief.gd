class_name ShiftDebrief
extends Control

@onready var replay_map: Control = $MarginContainer/VBoxContainer/MainContent/ReplayMap
@onready var info_label: Label = $MarginContainer/VBoxContainer/HeaderBar/InfoLabel
@onready var cards_container: VBoxContainer = $MarginContainer/VBoxContainer/MainContent/CoreIntelPanel/VBoxContainer/CardsContainer
@onready var play_pause_button: Button = $MarginContainer/VBoxContainer/TimelineControls/PlayPauseButton
@onready var timeline_slider: HSlider = $MarginContainer/VBoxContainer/TimelineControls/TimelineSlider
@onready var time_label: Label = $MarginContainer/VBoxContainer/TimelineControls/TimeLabel
@onready var speed_1_button: Button = $MarginContainer/VBoxContainer/TimelineControls/Speed1Button
@onready var speed_2_button: Button = $MarginContainer/VBoxContainer/TimelineControls/Speed2Button
@onready var speed_4_button: Button = $MarginContainer/VBoxContainer/TimelineControls/Speed4Button

var _layout: Dictionary = {}
var _playhead: float = 0.0
var _playing: bool = false
var _speed: float = 2.0
var _core_cells: Array[Vector2i] = []
var _exit_cell: Vector2i = Vector2i(-1, -1)
var _player_cell: Vector2i = Vector2i(-1, -1)
var _tile_size: float = 6.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = false
	play_pause_button.pressed.connect(_on_play_pause_pressed)
	timeline_slider.value_changed.connect(_on_timeline_slider_changed)
	speed_1_button.pressed.connect(_set_speed.bind(1.0))
	speed_2_button.pressed.connect(_set_speed.bind(2.0))
	speed_4_button.pressed.connect(_set_speed.bind(4.0))


func open(layout: Dictionary) -> void:
	_layout = layout
	_tile_size = float(layout.get("tile_size", 6.0))
	if _tile_size <= 0.0:
		_tile_size = 6.0
	_player_cell = layout["player_cell"]
	_exit_cell = _world_to_cell(layout["exit_spawn"] as Vector3)
	_core_cells.clear()
	for value in layout["core_spawns"]:
		_core_cells.append(_world_to_cell(value as Vector3))

	info_label.text = "SEED %d  |  NEXT: SHIFT %02d / PAR %d" % [int(layout["seed"]), ShiftIntel.shift_number, ShiftIntel.par_shifts]
	_populate_core_cards()

	timeline_slider.max_value = maxf(0.25, ShiftIntel.last_run_duration)
	timeline_slider.set_value_no_signal(0.0)
	_playhead = 0.0
	_playing = true
	_set_speed(2.0)
	play_pause_button.text = "PAUSE"
	visible = true
	_update_time_label()
	queue_redraw()


func _process(delta: float) -> void:
	if not visible or not _playing:
		return
	_playhead += delta * _speed
	var duration: float = timeline_slider.max_value
	if _playhead >= duration:
		_playhead = duration
		_playing = false
		play_pause_button.text = "PLAY"
	timeline_slider.set_value_no_signal(_playhead)
	_update_time_label()
	queue_redraw()


func _input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventKey:
		var key := event as InputEventKey
		if key.physical_keycode == KEY_SPACE and key.pressed and not key.is_echo():
			get_viewport().set_input_as_handled()
			_toggle_play()


func _toggle_play() -> void:
	_playing = not _playing
	if _playing and _playhead >= timeline_slider.max_value:
		_playhead = 0.0
		timeline_slider.set_value_no_signal(0.0)
	play_pause_button.text = "PAUSE" if _playing else "PLAY"
	_update_time_label()
	queue_redraw()


func _set_speed(value: float) -> void:
	_speed = value
	var pairs: Array = [[speed_1_button, 1.0], [speed_2_button, 2.0], [speed_4_button, 4.0]]
	for pair_v in pairs:
		var pair: Array = pair_v
		var btn: Button = pair[0]
		var active: bool = is_equal_approx(float(pair[1]), value)
		var col: Color = Color(1.0, 0.8, 0.3, 1.0) if active else Color(0.8, 0.85, 0.9, 1.0)
		btn.add_theme_color_override("font_color", col)
		btn.add_theme_color_override("font_hover_color", col)
		btn.add_theme_color_override("font_pressed_color", col)


func _on_play_pause_pressed() -> void:
	_toggle_play()


func _on_timeline_slider_changed(value: float) -> void:
	_playhead = value
	_update_time_label()
	queue_redraw()


func _update_time_label() -> void:
	time_label.text = "%s / %s" % [_format_time(_playhead), _format_time(timeline_slider.max_value)]


func _format_time(t: float) -> String:
	var total: int = int(round(t))
	return "%02d:%02d" % [total / 60, total % 60]


func _world_to_cell(world_pos: Vector3) -> Vector2i:
	return Vector2i(roundi(world_pos.x / _tile_size), roundi(world_pos.z / _tile_size))


func _populate_core_cards() -> void:
	for child in cards_container.get_children():
		cards_container.remove_child(child)
		child.free()
	var adjacency: Dictionary = _layout["adjacency"]
	for i in _core_cells.size():
		var core_cell: Vector2i = _core_cells[i]
		var label_name: String = "CORE %s" % char(65 + i)
		if not ShiftIntel.is_core_scouted(core_cell, adjacency):
			var unlocated := Label.new()
			unlocated.text = "%s — UNLOCATED" % label_name
			unlocated.add_theme_font_size_override("font_size", 14)
			unlocated.add_theme_color_override("font_color", Color(0.45, 0.5, 0.55, 1.0))
			cards_container.add_child(unlocated)
			continue
		var title := Label.new()
		title.text = "%s — Sector (%d, %d)" % [label_name, core_cell.x, core_cell.y]
		title.add_theme_font_size_override("font_size", 16)
		title.add_theme_color_override("font_color", Color(1.0, 0.85, 0.35, 1.0))
		cards_container.add_child(title)
		var windows: Array[Dictionary] = ShiftIntel.get_core_clear_windows(core_cell, adjacency)
		if windows.is_empty():
			var no_data := Label.new()
			no_data.text = "  No patrol data recorded"
			no_data.add_theme_font_size_override("font_size", 13)
			no_data.add_theme_color_override("font_color", Color(0.6, 0.65, 0.7, 1.0))
			cards_container.add_child(no_data)
		for w in windows:
			var win_label := Label.new()
			win_label.text = "  %s - %s  %s" % [_format_time(float(w["start"])), _format_time(float(w["end"])), str(w["status"])]
			win_label.add_theme_font_size_override("font_size", 13)
			var col: Color
			if str(w["status"]) == "CLEAR":
				col = Color(0.35, 0.95, 0.55, 1.0)
			elif str(w["status"]) == "NO SIGNAL":
				col = Color(0.55, 0.62, 0.70, 1.0)
			else:
				col = Color(1.0, 0.45, 0.30, 1.0)
			win_label.add_theme_color_override("font_color", col)
			cards_container.add_child(win_label)


func _draw() -> void:
	if not visible or _layout.is_empty() or replay_map.size.x < 16.0 or replay_map.size.y < 16.0:
		return
	var grid_w: int = int(_layout["grid_width"])
	var grid_h: int = int(_layout["grid_height"])
	var map_origin: Vector2 = replay_map.global_position - global_position
	var avail: Vector2 = replay_map.size - Vector2(48.0, 48.0)
	if avail.x <= 0.0 or avail.y <= 0.0:
		return
	var cell_px: float = minf(avail.x / float(grid_w), avail.y / float(grid_h))
	var grid_size := Vector2(cell_px * float(grid_w), cell_px * float(grid_h))
	var origin: Vector2 = map_origin + (replay_map.size - grid_size) * 0.5

	draw_rect(Rect2(origin, grid_size), Color(0.03, 0.04, 0.06, 1.0))

	var adjacency: Dictionary = _layout["adjacency"]
	var offsets: Array[Vector2i] = [Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0)]
	var wall_color := Color(0.82, 0.92, 1.0, 1.0)
	for cell_value in ShiftIntel.scouted_cells.keys():
		var cell: Vector2i = cell_value
		if cell.x < 0 or cell.y < 0 or cell.x >= grid_w or cell.y >= grid_h:
			continue
		var rect := Rect2(origin + Vector2(float(cell.x) * cell_px, float(cell.y) * cell_px), Vector2(cell_px, cell_px))
		var sig_alpha: float = ShiftIntel.get_cell_signal_alpha(cell, _playhead)
		var floor_col: Color = Color(0.24, 0.30, 0.38, 1.0).lerp(Color(0.30, 0.44, 0.54, 1.0), sig_alpha)
		draw_rect(rect, floor_col)
		var neighbors: Array = adjacency.get(cell, [])
		for i in offsets.size():
			if neighbors.has(cell + offsets[i]):
				continue
			var a: Vector2
			var b: Vector2
			match i:
				0:
					a = rect.position
					b = rect.position + Vector2(cell_px, 0)
				1:
					a = rect.position + Vector2(cell_px, 0)
					b = rect.position + Vector2(cell_px, cell_px)
				2:
					a = rect.position + Vector2(0, cell_px)
					b = rect.position + Vector2(cell_px, cell_px)
				_:
					a = rect.position
					b = rect.position + Vector2(0, cell_px)
			draw_line(a, b, wall_color, 3.0)

	_draw_static_markers(origin, cell_px)
	_draw_entities(origin, cell_px)


func _cell_center(cell: Vector2i, origin: Vector2, cell_px: float) -> Vector2:
	return origin + Vector2(float(cell.x) + 0.5, float(cell.y) + 0.5) * cell_px


func _world_to_map(world_pos: Vector3, origin: Vector2, cell_px: float) -> Vector2:
	return origin + Vector2(world_pos.x / _tile_size + 0.5, world_pos.z / _tile_size + 0.5) * cell_px


func _draw_centered_text(text: String, center: Vector2, color: Color, font_size: int) -> void:
	var font: Font = get_theme_default_font()
	if font == null:
		return
	var text_w: float = font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	draw_string(font, center + Vector2(-text_w * 0.5, float(font_size) * 0.35), text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, color)


func _draw_static_markers(origin: Vector2, cell_px: float) -> void:
	# Player spawn
	if _player_cell.x >= 0:
		var pc: Vector2 = _cell_center(_player_cell, origin, cell_px)
		var half: float = cell_px * 0.21
		draw_rect(Rect2(pc - Vector2(half, half), Vector2(half * 2.0, half * 2.0)), Color(0.30, 0.95, 0.50, 1.0))
		_draw_centered_text("S", pc, Color(0.05, 0.1, 0.05, 1.0), int(cell_px * 0.3))
	# Cores (scouted only)
	for i in _core_cells.size():
		var core_cell: Vector2i = _core_cells[i]
		if not ShiftIntel.scouted_cells.has(core_cell):
			continue
		var cc: Vector2 = _cell_center(core_cell, origin, cell_px)
		var r: float = cell_px * 0.38
		var diamond := PackedVector2Array([
			cc + Vector2(0, -r), cc + Vector2(r, 0), cc + Vector2(0, r), cc + Vector2(-r, 0),
		])
		draw_colored_polygon(diamond, Color(1.0, 0.85, 0.20, 1.0))
		_draw_centered_text(char(65 + i), cc, Color(0.1, 0.08, 0.0, 1.0), int(cell_px * 0.3))
	# Exit (scouted only)
	if _exit_cell.x >= 0 and ShiftIntel.scouted_cells.has(_exit_cell):
		var ec: Vector2 = _cell_center(_exit_cell, origin, cell_px)
		var ehalf: float = cell_px * 0.26
		draw_rect(Rect2(ec - Vector2(ehalf, ehalf), Vector2(ehalf * 2.0, ehalf * 2.0)), Color(0.25, 1.0, 0.55, 1.0))
		_draw_centered_text("EXIT", ec, Color(0.03, 0.12, 0.05, 1.0), maxi(9, int(cell_px * 0.24)))
	# Death marker
	var dp: Vector2 = _world_to_map(ShiftIntel.last_death_pos, origin, cell_px)
	var xh: float = cell_px * 0.16
	draw_line(dp + Vector2(-xh, -xh), dp + Vector2(xh, xh), Color(1.0, 0.25, 0.25, 1.0), 3.0)
	draw_line(dp + Vector2(-xh, xh), dp + Vector2(xh, -xh), Color(1.0, 0.25, 0.25, 1.0), 3.0)


func _draw_entities(origin: Vector2, cell_px: float) -> void:
	var samples: Array = ShiftIntel.last_run_samples
	if samples.is_empty():
		return
	var s0: Dictionary = samples[0]
	var s1: Dictionary = samples[samples.size() - 1]
	if _playhead <= float(s0["time"]):
		s1 = s0
	elif _playhead < float(s1["time"]):
		for i in range(samples.size() - 1):
			var a: Dictionary = samples[i]
			var b: Dictionary = samples[i + 1]
			if float(a["time"]) <= _playhead and _playhead <= float(b["time"]):
				s0 = a
				s1 = b
				break
	var denom: float = float(s1["time"]) - float(s0["time"])
	var t: float = 0.0 if denom <= 0.0 else inverse_lerp(float(s0["time"]), float(s1["time"]), _playhead)

	var player_pos: Vector3 = (s0["player_pos"] as Vector3).lerp(s1["player_pos"] as Vector3, t)
	var pp: Vector2 = _world_to_map(player_pos, origin, cell_px)
	draw_circle(pp, maxf(4.0, cell_px * 0.14), Color(1.0, 1.0, 1.0, 1.0))
	draw_arc(pp, maxf(4.0, cell_px * 0.14), 0.0, TAU, 24, Color(0.1, 0.12, 0.16, 1.0), 1.5)

	var wardens0: Array = s0["wardens"]
	var wardens1: Array = s1["wardens"]
	var colors: Array[Color] = [Color(0.2, 0.9, 1.0, 1.0), Color(1.0, 0.65, 0.15, 1.0)]
	for i in mini(wardens0.size(), wardens1.size()):
		var wd0: Dictionary = wardens0[i]
		var w_cell: Vector2i = wd0["cell"]
		var alpha: float = ShiftIntel.get_cell_signal_alpha(w_cell, _playhead)
		if alpha <= 0.0:
			continue
		var wpos: Vector3 = (wd0["pos"] as Vector3).lerp((wardens1[i] as Dictionary)["pos"] as Vector3, t)
		var wp: Vector2 = _world_to_map(wpos, origin, cell_px)
		var base_col: Color = colors[i] if i < colors.size() else Color(1.0, 0.3, 1.0, 1.0)
		var status: String = str(wd0.get("status", ""))
		var is_down: bool = status == "UNCONSCIOUS" or status == "CARRIED"
		var col := Color(base_col.r, base_col.g, base_col.b, alpha)
		if is_down:
			col = Color(0.45, 0.55, 0.65, alpha)
			var half_size: float = 5.0
			draw_rect(Rect2(wp - Vector2(half_size, half_size), Vector2(half_size * 2.0, half_size * 2.0)), col, false, 2.5)
		elif bool(wd0.get("diverged", false)):
			draw_arc(wp, 8.0, 0.0, TAU, 32, col, 2.5)
		else:
			draw_circle(wp, 7.0, col)
		var label_suffix: String = " DOWN" if is_down else ""
		_draw_centered_text("W%d%s" % [i + 1, label_suffix], wp + Vector2(11.0, -9.0), Color(1.0, 1.0, 1.0, alpha), 11)
