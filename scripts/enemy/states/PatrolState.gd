class_name PatrolState
extends WardenState

@export var waypoint_wait_time: float = 0.6

var _current_index: int = 0
var _wait_timer: float = 0.0
var _is_waiting: bool = false


func enter(_msg: Dictionary = {}) -> void:
	warden.set_status_color(Color(0.25, 0.7, 1.0, 1.0))
	_is_waiting = false
	_wait_timer = 0.0
	if warden.patrol_points.size() > 0:
		warden.set_movement_target(warden.patrol_points[_current_index])


func physics_update(delta: float) -> void:
	if warden.can_see_player():
		state_machine.transition_to("Chase")
		return

	if warden.patrol_points.is_empty():
		warden.stop_moving(delta)
		return

	if _is_waiting:
		warden.stop_moving(delta)
		_wait_timer -= delta
		if _wait_timer <= 0.0:
			_is_waiting = false
			_current_index = (_current_index + 1) % warden.patrol_points.size()
			warden.set_movement_target(warden.patrol_points[_current_index])
		return

	warden.move_along_nav(delta, warden.patrol_speed)

	if warden.is_navigation_finished():
		_is_waiting = true
		_wait_timer = waypoint_wait_time
