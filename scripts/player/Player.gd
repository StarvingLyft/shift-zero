class_name Player
extends CharacterBody3D

signal noise_emitted(origin: Vector3, radius: float)
signal interaction_prompt_changed(prompt_text: String)

const NOISE_EMITTER_SCENE: PackedScene = preload("res://scenes/interactables/NoiseEmitter.tscn")

@export var move_speed: float = 6.5
@export var acceleration: float = 35.0
@export var friction: float = 40.0
@export var rotation_speed: float = 12.0
@export var noise_radius: float = 12.0
@export var noise_cooldown: float = 4.0

@onready var visuals: Node3D = $Visuals
@onready var interaction_area: Area3D = $InteractionArea

var gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")
var nearby_interactables: Array[Node] = []
var game_manager: GameManager = null
var _noise_cooldown_timer: float = 0.0
var _active_interaction_prompt: String = ""


func _ready() -> void:
	interaction_area.area_entered.connect(_on_interaction_area_entered)
	interaction_area.area_exited.connect(_on_interaction_area_exited)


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
	var move_dir: Vector3 = Vector3(input_dir.x, 0.0, input_dir.y).normalized()

	if move_dir != Vector3.ZERO:
		velocity.x = move_toward(velocity.x, move_dir.x * move_speed, acceleration * delta)
		velocity.z = move_toward(velocity.z, move_dir.z * move_speed, acceleration * delta)
		var target_angle := atan2(-move_dir.x, -move_dir.z)
		visuals.rotation.y = lerp_angle(visuals.rotation.y, target_angle, rotation_speed * delta)
	else:
		velocity.x = move_toward(velocity.x, 0.0, friction * delta)
		velocity.z = move_toward(velocity.z, 0.0, friction * delta)

	move_and_slide()
	_refresh_interaction_prompt()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("interact"):
		_try_interact()
	elif event.is_action_pressed("use_gadget"):
		_try_emit_noise()


func _try_interact() -> void:
	if game_manager == null or game_manager.current_state != GameManager.GameState.PLAYING:
		return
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


func _refresh_interaction_prompt() -> void:
	var prompt: String = ""
	if game_manager != null and game_manager.current_state == GameManager.GameState.PLAYING:
		var interactable := _get_closest_interactable()
		if interactable != null:
			prompt = str(interactable.call("get_interaction_prompt")) if interactable.has_method("get_interaction_prompt") else "[E] INTERACT"
	if prompt != _active_interaction_prompt:
		_active_interaction_prompt = prompt
		interaction_prompt_changed.emit(prompt)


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
