class_name PatrolState
extends WardenState

var _current_index: int = 0


func enter(_msg: Dictionary = {}) -> void:
	warden.set_status_color(Color(0.25, 0.7, 1.0, 1.0))
	warden.previous_patrol_cell = Vector2i(-1, -1)
	if warden.has_patrol_grid():
		warden.set_movement_target(warden.pick_next_patrol_target())
	elif not warden.patrol_points.is_empty():
		warden.set_movement_target(warden.patrol_points[_current_index])


func physics_update(delta: float) -> void:
	if warden.can_see_player():
		state_machine.transition_to("Chase")
		return

	if warden.has_patrol_grid():
		warden.move_along_nav(delta, warden.patrol_speed)
		var to_target: Vector3 = warden.global_position - warden.nav_agent.target_position
		to_target.y = 0.0
		if warden.is_navigation_finished() or to_target.length() <= 0.9:
			warden.set_movement_target(warden.pick_next_patrol_target())
		return

	if warden.patrol_points.is_empty():
		warden.stop_moving(delta)
		warden.rotate_scan(delta)
		return

	warden.move_along_nav(delta, warden.patrol_speed)
	if warden.is_navigation_finished():
		_current_index = (_current_index + 1) % warden.patrol_points.size()
		warden.set_movement_target(warden.patrol_points[_current_index])
