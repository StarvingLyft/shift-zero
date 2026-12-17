class_name InvestigateState
extends WardenState

@export var investigate_wait_time: float = 2.5
@export var sweep_speed: float = 1.8
@export var sweep_angle_deg: float = 45.0

var _reached_target: bool = false
var _wait_timer: float = 0.0
var _base_yaw: float = 0.0
var _sweep_time: float = 0.0


func enter(msg: Dictionary = {}) -> void:
	warden.set_status_color(Color(1.0, 0.85, 0.2, 1.0))
	_reached_target = false
	_wait_timer = investigate_wait_time
	_sweep_time = 0.0
	var target_pos: Vector3 = msg.get("target", warden.investigate_pos)
	warden.investigate_pos = target_pos
	warden.set_movement_target(target_pos)


func physics_update(delta: float) -> void:
	if warden.can_see_player():
		state_machine.transition_to("Chase")
		return
	if warden.investigate_body != null:
		var body := warden.investigate_body
		if not is_instance_valid(body) or not body.is_unconscious or body.is_carried:
			warden.investigate_body = null
		else:
			var body_distance: float = warden.global_position.distance_to(body.global_position)
			if body_distance <= 1.8:
				body.wake_up()
				warden.investigate_body = null
				warden.last_known_player_pos = body.global_position
				state_machine.transition_to("Search")
				return
			warden.investigate_pos = body.global_position
			warden.set_movement_target(body.global_position)
			warden.move_along_nav(delta, warden.investigate_speed)
			return
	if warden.check_for_body_to_investigate():
		return

	if not _reached_target:
		warden.move_along_nav(delta, warden.investigate_speed)
		if warden.is_navigation_finished():
			_reached_target = true
			_base_yaw = warden.visuals.rotation.y
			_sweep_time = 0.0
		return

	warden.stop_moving(delta)
	_sweep_time += delta
	var sweep_offset := sin(_sweep_time * sweep_speed) * deg_to_rad(sweep_angle_deg)
	warden.visuals.rotation.y = _base_yaw + sweep_offset

	_wait_timer -= delta
	if _wait_timer <= 0.0:
		state_machine.transition_to("Patrol")
