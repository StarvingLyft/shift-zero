class_name PatrolState
extends WardenState

func enter(_msg: Dictionary = {}) -> void:
	warden.set_status_color(Color(0.25, 0.7, 1.0, 1.0))
	if not warden._patrol_initialized:
		warden.initialize_patrol_route()
	else:
		warden.begin_return_to_route()


func physics_update(delta: float) -> void:
	if warden.can_see_player():
		state_machine.transition_to("Chase")
		return
	if warden.check_for_body_to_investigate():
		return

	if warden.patrol_route.size() < 2:
		warden.stop_moving(delta)
		warden.rotate_scan(delta)
		return

	if warden.returning_to_route:
		_update_return_path(delta)
		return

	if warden.dwell_timer > 0.0:
		warden.stop_moving(delta)
		var next_cell: Vector2i = warden.patrol_route[warden.route_index + warden.route_dir]
		warden.face_toward(warden.grid_cell_to_world(next_cell), delta)
		warden.dwell_timer = maxf(0.0, warden.dwell_timer - delta)
		if warden.dwell_timer <= 0.0:
			warden.set_movement_target(warden.grid_cell_to_world(next_cell))
		return

	var next_index: int = warden.route_index + warden.route_dir
	var target_cell: Vector2i = warden.patrol_route[next_index]
	warden.move_along_nav(delta, warden.patrol_speed)
	if not _has_arrived(target_cell):
		return
	warden.route_index = next_index
	if warden.route_index == warden.patrol_route.size() - 1 or warden.route_index == 0:
		warden.route_dir *= -1
		warden.dwell_timer = Warden.ENDPOINT_DWELL_SECONDS
		warden.stop_moving(delta)
		return
	var following_cell: Vector2i = warden.patrol_route[warden.route_index + warden.route_dir]
	warden.set_movement_target(warden.grid_cell_to_world(following_cell))


func _update_return_path(delta: float) -> void:
	if warden.return_path.is_empty():
		warden.returning_to_route = false
		return
	if warden.return_path_index >= warden.return_path.size():
		warden.finish_return_to_route(warden.return_path[warden.return_path.size() - 1])
		return
	var target_cell: Vector2i = warden.return_path[warden.return_path_index]
	warden.move_along_nav(delta, warden.patrol_speed)
	if not _has_arrived(target_cell):
		return
	if warden.return_path_index == warden.return_path.size() - 1:
		warden.finish_return_to_route(target_cell)
		return
	warden.return_path_index += 1
	warden.set_movement_target(warden.grid_cell_to_world(warden.return_path[warden.return_path_index]))


func _has_arrived(target_cell: Vector2i) -> bool:
	var target_pos: Vector3 = warden.grid_cell_to_world(target_cell)
	var distance: float = warden.global_position.distance_to(target_pos)
	return distance <= 0.85
