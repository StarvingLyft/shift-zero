class_name Player
extends CharacterBody3D

signal noise_emitted(origin: Vector3, radius: float)

const NOISE_EMITTER_SCENE: PackedScene = preload("res://scenes/interactables/NoiseEmitter.tscn")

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


func _ready() -> void:
	if game_manager != null:
		game_manager.game_state_changed.connect(_on_game_state_changed)
	interaction_area.area_entered.connect(_on_interaction_area_entered)
	interaction_area.area_exited.connect(_on_interaction_area_exited)


func _physics_process(delta: float) -> void:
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
		velocity.x = move_toward(velocity.x, move_dir.x * move_speed, acceleration * delta)
		velocity.z = move_toward(velocity.z, move_dir.z * move_speed, acceleration * delta)
		if not is_fps_mode:
			var target_angle := atan2(-move_dir.x, -move_dir.z)
			visuals.rotation.y = lerp_angle(visuals.rotation.y, target_angle, rotation_speed * delta)
	else:
		velocity.x = move_toward(velocity.x, 0.0, friction * delta)
		velocity.z = move_toward(velocity.z, 0.0, friction * delta)

	move_and_slide()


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
	if event.is_action_pressed("interact"):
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


func _on_game_state_changed(new_state: int) -> void:
	if new_state != GameManager.GameState.PLAYING:
		Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	elif is_fps_mode:
		Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)


func _try_interact() -> void:
	var closest := _get_closest_interactable()
	if closest != null and closest.has_method("interact"):
		closest.interact(self)


func _try_emit_noise() -> void:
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


func _on_interaction_area_entered(area: Area3D) -> void:
	var target: Node = area.get_parent()
	if target != null and target.has_method("interact") and not nearby_interactables.has(target):
		nearby_interactables.append(target)


func _on_interaction_area_exited(area: Area3D) -> void:
	var target: Node = area.get_parent()
	nearby_interactables.erase(target)
