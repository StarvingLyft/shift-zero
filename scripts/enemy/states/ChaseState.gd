class_name ChaseState
extends WardenState

@export var los_grace_time: float = 0.9
@export var min_chase_time: float = 1.2

var _los_lost_timer: float = 0.0
var _chase_elapsed: float = 0.0


func enter(_msg: Dictionary = {}) -> void:
	warden.set_status_color(Color(1.0, 0.2, 0.15, 1.0))
	_los_lost_timer = 0.0
	_chase_elapsed = 0.0
	warden.set_movement_target(warden.last_known_player_pos)


func physics_update(delta: float) -> void:
	_chase_elapsed += delta
	if warden.can_see_player():
		_los_lost_timer = 0.0
		warden.set_movement_target(warden.last_known_player_pos)
	else:
		_los_lost_timer += delta
		if _los_lost_timer >= los_grace_time and _chase_elapsed >= min_chase_time:
			state_machine.transition_to("Search")
			return

	warden.move_along_nav(delta, warden.chase_speed)
