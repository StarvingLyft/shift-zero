class_name SearchState
extends WardenState

@export var search_duration: float = 4.0
@export var sweep_speed: float = 2.2
@export var sweep_angle_deg: float = 55.0

var _search_timer: float = 0.0
var _reached_last_known: bool = false
var _base_yaw: float = 0.0
var _sweep_time: float = 0.0


func enter(_msg: Dictionary = {}) -> void:
	warden.set_status_color(Color(1.0, 0.65, 0.15, 1.0))
	_search_timer = search_duration
	_reached_last_known = false
	_sweep_time = 0.0
	warden.set_movement_target(warden.last_known_player_pos)


func physics_update(delta: float) -> void:
	if warden.can_see_player():
		state_machine.transition_to("Chase")
		return

	if not _reached_last_known:
		warden.move_along_nav(delta, warden.investigate_speed)
		if warden.is_navigation_finished():
			_reached_last_known = true
			_base_yaw = warden.visuals.rotation.y
			_sweep_time = 0.0
		return

	warden.stop_moving(delta)
	_sweep_time += delta
	var sweep_offset := sin(_sweep_time * sweep_speed) * deg_to_rad(sweep_angle_deg)
	warden.visuals.rotation.y = _base_yaw + sweep_offset

	_search_timer -= delta
	if _search_timer <= 0.0:
		state_machine.transition_to("Patrol")
