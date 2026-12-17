class_name Player
extends CharacterBody3D

signal noise_emitted(origin: Vector3, radius: float)
signal eagle_vision_started(duration: float, max_range: float)
signal eagle_vision_updated(alpha: float, player_pos: Vector3, max_range: float)
signal eagle_vision_ended
signal eagle_vision_hud_changed(state_name: String, progress: float, time_left: float)
signal takedown_performed(warden: Node3D)
signal body_picked_up(warden: Node3D)
signal body_dropped(warden: Node3D)
signal interaction_prompt_changed(prompt_text: String)
signal carried_status_updated(is_carrying: bool, time_left: float)

const NOISE_EMITTER_SCENE: PackedScene = preload("res://scenes/interactables/NoiseEmitter.tscn")
const EAGLE_VISION_DURATION: float = 4.0
const EAGLE_VISION_COOLDOWN: float = 10.0
const EAGLE_VISION_RANGE: float = 24.0
const CARRY_SPEED_MULTIPLIER: float = 0.62
const BODY_DROP_OFFSET: float = 0.95

enum EagleVisionState { READY, ACTIVE, COOLDOWN }

@export var move_speed: float = 6.5
@export var acceleration: float = 35.0
@export var friction: float = 40.0
@export var rotation_speed: float = 12.0
@export var noise_radius: float = 12.0
@export var noise_cooldown: float = 4.0
@export var mouse_sensitivity: float = 0.0025

@onready var visuals: Node3D = $Visuals
@onready var interaction_area: Area3D = $InteractionArea
@onready var tactical_camera: Camera3D = $TacticalCamera
@onready var fps_head: Node3D = $FPSHead
@onready var fps_camera: Camera3D = $FPSHead/FPSCamera

var gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")
var nearby_interactables: Array[Node] = []
var game_manager: GameManager = null
var is_fps_mode: bool = false
var fps_yaw: float = 0.0
var fps_pitch: float = 0.0
var _noise_cooldown_timer: float = 0.0
var eagle_vision_state: EagleVisionState = EagleVisionState.READY
var vision_active_timer: float = 0.0
var vision_cooldown_timer: float = 0.0
var _vision_elapsed: float = 0.0
var carried_warden: Warden = null
var known_wardens: Array[Warden] = []
var _active_interaction_prompt: String = ""


func _ready() -> void:
	_ensure_eagle_vision_input_action()
	if game_manager != null:
		game_manager.game_state_changed.connect(_on_game_state_changed)
	interaction_area.area_entered.connect(_on_interaction_area_entered)
	interaction_area.area_exited.connect(_on_interaction_area_exited)
	eagle_vision_hud_changed.emit("READY", 1.0, 0.0)


func _process(delta: float) -> void:
	if eagle_vision_state == EagleVisionState.ACTIVE:
		vision_active_timer = maxf(vision_active_timer - delta, 0.0)
		_vision_elapsed += delta
		var alpha: float = minf(_vision_elapsed / 0.25, 1.0)
		if vision_active_timer <= 0.5:
			alpha = minf(alpha, vision_active_timer / 0.5)
		eagle_vision_updated.emit(alpha, global_position, EAGLE_VISION_RANGE)
		eagle_vision_hud_changed.emit("ACTIVE", vision_active_timer / EAGLE_VISION_DURATION, vision_active_timer)
		if vision_active_timer <= 0.0:
			_end_eagle_vision(true)
	elif eagle_vision_state == EagleVisionState.COOLDOWN:
		vision_cooldown_timer = maxf(vision_cooldown_timer - delta, 0.0)
		eagle_vision_hud_changed.emit(
			"COOLDOWN",
			1.0 - vision_cooldown_timer / EAGLE_VISION_COOLDOWN,
			vision_cooldown_timer
		)
		if vision_cooldown_timer <= 0.0:
			eagle_vision_state = EagleVisionState.READY
			eagle_vision_hud_changed.emit("READY", 1.0, 0.0)


func _physics_process(delta: float) -> void:
	if game_manager != null and game_manager.current_state != GameManager.GameState.PLAYING:
		return
	if _noise_cooldown_timer > 0.0:
		_noise_cooldown_timer = maxf(_noise_cooldown_timer - delta, 0.0)

	if not is_on_floor():
		velocity.y -= gravity * delta

	var input_dir: Vector2 = Input.get_vector(
		"move_left",
		"move_right",
		"move_forward",
		"move_backward"
	)
	var move_dir: Vector3
	if is_fps_mode:
		var forward: Vector3 = -fps_head.global_transform.basis.z
		forward.y = 0.0
		forward = forward.normalized()
		var right: Vector3 = fps_head.global_transform.basis.x
		right.y = 0.0
		right = right.normalized()
		move_dir = (right * input_dir.x - forward * input_dir.y).normalized()
		visuals.rotation.y = fps_yaw
	else:
		move_dir = Vector3(input_dir.x, 0.0, input_dir.y).normalized()

	if move_dir != Vector3.ZERO:
		var current_move_speed: float = move_speed * CARRY_SPEED_MULTIPLIER if carried_warden != null else move_speed
		velocity.x = move_toward(velocity.x, move_dir.x * current_move_speed, acceleration * delta)
		velocity.z = move_toward(velocity.z, move_dir.z * current_move_speed, acceleration * delta)
		if not is_fps_mode:
			var target_angle := atan2(-move_dir.x, -move_dir.z)
			visuals.rotation.y = lerp_angle(visuals.rotation.y, target_angle, rotation_speed * delta)
	else:
		velocity.x = move_toward(velocity.x, 0.0, friction * delta)
		velocity.z = move_toward(velocity.z, 0.0, friction * delta)

	move_and_slide()
	_update_carried_warden(delta)
	_refresh_interaction_prompt()
	if carried_warden != null and is_instance_valid(carried_warden):
		carried_status_updated.emit(true, carried_warden.knockout_timer)
	else:
		carried_status_updated.emit(false, 0.0)


func _unhandled_input(event: InputEvent) -> void:
	if _is_toggle_camera_event(event):
		_toggle_camera_mode()
		return
	if is_fps_mode and event is InputEventMouseMotion and Input.get_mouse_mode() == Input.MOUSE_MODE_CAPTURED:
		var motion := event as InputEventMouseMotion
		fps_yaw -= motion.relative.x * mouse_sensitivity
		fps_pitch = clampf(fps_pitch - motion.relative.y * mouse_sensitivity, deg_to_rad(-80.0), deg_to_rad(80.0))
		fps_head.rotation.y = fps_yaw
		fps_camera.rotation.x = fps_pitch
		visuals.rotation.y = fps_yaw
		return
	if event.is_action_pressed("eagle_vision") and not event.is_echo():
		if game_manager != null and game_manager.current_state == GameManager.GameState.PLAYING:
			get_viewport().set_input_as_handled()
			_start_eagle_vision()
	elif event.is_action_pressed("interact"):
		_try_interact()
	elif event.is_action_pressed("use_gadget"):
		_try_emit_noise()


func _exit_tree() -> void:
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)


func _is_toggle_camera_event(event: InputEvent) -> bool:
	if event.is_echo():
		return false
	if event.is_action_pressed("toggle_camera"):
		return true
	return event is InputEventKey and (event as InputEventKey).physical_keycode == KEY_V and (event as InputEventKey).pressed


func _toggle_camera_mode() -> void:
	is_fps_mode = not is_fps_mode
	if is_fps_mode:
		fps_yaw = visuals.rotation.y
		fps_pitch = 0.0
		fps_head.rotation.y = fps_yaw
		fps_camera.rotation.x = 0.0
		visuals.rotation.y = fps_yaw
		tactical_camera.current = false
		fps_camera.current = true
		visuals.visible = false
		Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)
	else:
		tactical_camera.current = true
		fps_camera.current = false
		visuals.visible = true
		Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	_update_carried_visual_visibility()


func _on_game_state_changed(new_state: int) -> void:
	if new_state != GameManager.GameState.PLAYING:
		Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
		if (new_state == GameManager.GameState.WON or new_state == GameManager.GameState.LOST) and eagle_vision_state == EagleVisionState.ACTIVE:
			_end_eagle_vision(false)
	elif is_fps_mode:
		Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)


func is_eagle_vision_active() -> bool:
	return eagle_vision_state == EagleVisionState.ACTIVE


func _start_eagle_vision() -> void:
	if eagle_vision_state != EagleVisionState.READY:
		return
	eagle_vision_state = EagleVisionState.ACTIVE
	vision_active_timer = EAGLE_VISION_DURATION
	_vision_elapsed = 0.0
	eagle_vision_started.emit(EAGLE_VISION_DURATION, EAGLE_VISION_RANGE)
	eagle_vision_hud_changed.emit("ACTIVE", 1.0, EAGLE_VISION_DURATION)


func _end_eagle_vision(start_cooldown: bool) -> void:
	if eagle_vision_state != EagleVisionState.ACTIVE:
		return
	eagle_vision_state = EagleVisionState.COOLDOWN if start_cooldown else EagleVisionState.READY
	vision_active_timer = 0.0
	eagle_vision_ended.emit()
	if start_cooldown:
		vision_cooldown_timer = EAGLE_VISION_COOLDOWN
		eagle_vision_hud_changed.emit("COOLDOWN", 0.0, vision_cooldown_timer)
	else:
		vision_cooldown_timer = 0.0
		eagle_vision_hud_changed.emit("READY", 1.0, 0.0)


func _ensure_eagle_vision_input_action() -> void:
	if not InputMap.has_action("eagle_vision"):
		InputMap.add_action("eagle_vision")
	for event in InputMap.action_get_events("eagle_vision"):
		if event is InputEventKey and (event as InputEventKey).physical_keycode == KEY_F:
			return
	var key_event := InputEventKey.new()
	key_event.physical_keycode = KEY_F
	InputMap.action_add_event("eagle_vision", key_event)


func _try_interact() -> void:
	if game_manager == null or game_manager.current_state != GameManager.GameState.PLAYING:
		return
	if carried_warden != null and is_instance_valid(carried_warden):
		_drop_carried_warden()
		return
	var closest := _get_closest_interactable()
	if closest != null and closest.has_method("interact"):
		closest.interact(self)
		return
	var takedown_target := _get_takedown_target()
	if takedown_target != null:
		takedown_target.knock_out(global_position)
		if takedown_target.is_unconscious:
			takedown_performed.emit(takedown_target)
		return
	var body_target := _get_pickup_target()
	if body_target != null:
		body_target.pick_up_body(self)
		if body_target.is_carried:
			carried_warden = body_target
			_update_carried_visual_visibility()
			body_picked_up.emit(body_target)
			carried_status_updated.emit(true, body_target.knockout_timer)


func _try_emit_noise() -> void:
	if carried_warden != null:
		return
	if _noise_cooldown_timer > 0.0:
		return
	_noise_cooldown_timer = noise_cooldown
	var origin := global_position
	var pulse := NOISE_EMITTER_SCENE.instantiate() as NoiseEmitter
	if pulse != null:
		pulse.max_radius = noise_radius
		get_tree().current_scene.add_child(pulse)
		pulse.global_position = origin
	noise_emitted.emit(origin, noise_radius)
	print("[Player] Noise emitted at %s (radius %.1f)" % [origin, noise_radius])


func _get_closest_interactable() -> Node:
	var closest: Node = null
	var closest_dist_sq := INF
	for item in nearby_interactables:
		if not is_instance_valid(item):
			continue
		if item is Node3D:
			var dist_sq := global_position.distance_squared_to(item.global_position)
			if dist_sq < closest_dist_sq:
				closest_dist_sq = dist_sq
				closest = item
	return closest


func _get_takedown_target() -> Warden:
	var best: Warden = null
	var best_distance: float = INF
	for warden in known_wardens:
		if not is_instance_valid(warden) or not warden.can_be_knocked_out(global_position):
			continue
		var offset: Vector3 = warden.global_position - global_position
		offset.y = 0.0
		var distance: float = offset.length()
		if distance < best_distance:
			best_distance = distance
			best = warden
	return best


func _get_pickup_target() -> Warden:
	var best: Warden = null
	var best_distance: float = Warden.BODY_PICKUP_RANGE
	for warden in known_wardens:
		if not is_instance_valid(warden) or not warden.is_unconscious or warden.is_carried:
			continue
		var offset: Vector3 = warden.global_position - global_position
		offset.y = 0.0
		var distance: float = offset.length()
		if distance <= best_distance:
			best_distance = distance
			best = warden
	return best


func _refresh_interaction_prompt() -> void:
	var prompt: String = ""
	if game_manager != null and game_manager.current_state == GameManager.GameState.PLAYING:
		if carried_warden != null and is_instance_valid(carried_warden):
			prompt = "[E] DROP BODY"
		else:
			var interactable := _get_closest_interactable()
			if interactable != null:
				prompt = str(interactable.call("get_interaction_prompt")) if interactable.has_method("get_interaction_prompt") else "[E] INTERACT"
			else:
				var takedown_target := _get_takedown_target()
				if takedown_target != null:
					prompt = "[E] KNOCK OUT"
				else:
					var body_target := _get_pickup_target()
					if body_target != null:
						prompt = "[E] PICK UP BODY"
	if prompt != _active_interaction_prompt:
		_active_interaction_prompt = prompt
		interaction_prompt_changed.emit(prompt)


func _update_carried_warden(delta: float) -> void:
	if carried_warden == null or not is_instance_valid(carried_warden):
		carried_warden = null
		return
	_update_carried_visual_visibility()
	var forward: Vector3 = _player_forward()
	var target_pos: Vector3 = global_position - forward * 0.8
	target_pos.y = 0.0
	carried_warden.global_position = carried_warden.global_position.lerp(target_pos, clampf(delta * 8.0, 0.0, 1.0))
	carried_warden.global_rotation.y = atan2(-forward.x, -forward.z)


func _update_carried_visual_visibility() -> void:
	if carried_warden != null and is_instance_valid(carried_warden):
		carried_warden.visuals.visible = not is_fps_mode


func force_drop_carried_body(warden: Warden) -> void:
	if carried_warden != warden:
		return
	_drop_carried_warden()


func _drop_carried_warden() -> void:
	if carried_warden == null or not is_instance_valid(carried_warden):
		carried_warden = null
		return
	var dropped_body: Warden = carried_warden
	var forward: Vector3 = _player_forward()
	var ray_start: Vector3 = global_position + Vector3.UP * 0.75
	var ray_end: Vector3 = ray_start + forward * BODY_DROP_OFFSET
	var query := PhysicsRayQueryParameters3D.create(ray_start, ray_end, 1)
	query.exclude = [get_rid()]
	var result: Dictionary = get_world_3d().direct_space_state.intersect_ray(query)
	var drop_pos: Vector3
	if result.is_empty():
		drop_pos = global_position + forward * BODY_DROP_OFFSET
	else:
		var hit_position: Vector3 = result["position"]
		var safe_distance: float = maxf(global_position.distance_to(hit_position) - 0.55, 0.0)
		drop_pos = global_position + forward * safe_distance
	drop_pos.y = 0.0
	var drop_yaw: float = atan2(-forward.x, -forward.z)
	dropped_body.drop_body(drop_pos, drop_yaw)
	carried_warden = null
	body_dropped.emit(dropped_body)
	carried_status_updated.emit(false, 0.0)


func _player_forward() -> Vector3:
	var forward: Vector3 = -fps_head.global_transform.basis.z if is_fps_mode else -visuals.global_transform.basis.z
	forward.y = 0.0
	if forward.length_squared() <= 0.001:
		return Vector3.FORWARD
	return forward.normalized()


func _on_interaction_area_entered(area: Area3D) -> void:
	var target: Node = area.get_parent()
	if target != null and target.has_method("interact") and not nearby_interactables.has(target):
		nearby_interactables.append(target)


func _on_interaction_area_exited(area: Area3D) -> void:
	var target: Node = area.get_parent()
	nearby_interactables.erase(target)
