class_name Warden
extends CharacterBody3D

signal state_changed(state_name: String)
signal player_captured

@export var patrol_speed: float = 3.2
@export var chase_speed: float = 5.6
@export var turn_speed: float = 8.0
@export var vision_range: float = 10.5
@export var vision_angle_deg: float = 70.0
@export var proximity_detect_radius: float = 2.0
@export var patrol_points_parent: NodePath
@export var player_path: NodePath

@onready var nav_agent: NavigationAgent3D = $NavigationAgent3D
@onready var state_machine: WardenStateMachine = $StateMachine
@onready var visuals: Node3D = $Visuals
@onready var status_light: OmniLight3D = $Visuals/StatusLight
@onready var vision_light: SpotLight3D = $Visuals/VisionLight
@onready var capture_area: Area3D = $CaptureArea

var gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")
var patrol_points: Array[Vector3] = []
var player: Node3D = null
var last_known_player_pos: Vector3 = Vector3.ZERO
var investigate_pos: Vector3 = Vector3.ZERO
var _has_captured: bool = false


func _ready() -> void:
	_load_patrol_points()
	if not player_path.is_empty():
		var target := get_node_or_null(player_path)
		if target is Node3D:
			player = target
	capture_area.body_entered.connect(_on_capture_area_body_entered)
	state_machine.state_changed.connect(_on_state_machine_state_changed)
	await get_tree().physics_frame
	state_machine.setup(self)


func _load_patrol_points() -> void:
	patrol_points.clear()
	if patrol_points_parent.is_empty():
		return
	var parent_node := get_node_or_null(patrol_points_parent)
	if parent_node == null:
		return
	for child in parent_node.get_children():
		if child is Node3D:
			patrol_points.append(child.global_position)


func on_noise_heard(origin: Vector3, radius: float) -> void:
	if state_machine.current_state == null:
		return
	var current_name := state_machine.current_state.name.to_lower()
	if current_name == "chase":
		return
	if global_position.distance_to(origin) <= radius:
		investigate_pos = origin
		if current_name == "investigate":
			state_machine.current_state.enter({"target": origin})
		else:
			state_machine.transition_to("Investigate", {"target": origin})


func can_see_player() -> bool:
	if player == null or not is_instance_valid(player):
		return false

	var to_player := player.global_position - global_position
	to_player.y = 0.0
	var dist := to_player.length()
	if dist > vision_range:
		return false

	if dist > proximity_detect_radius and dist > 0.001:
		var forward := -visuals.global_transform.basis.z
		forward.y = 0.0
		forward = forward.normalized()
		var dir_to_player := to_player / dist
		var half_angle_rad := deg_to_rad(vision_angle_deg * 0.5)
		if forward.angle_to(dir_to_player) > half_angle_rad:
			return false

	var from_pos := global_position + Vector3.UP * 1.0
	var to_pos := player.global_position + Vector3.UP * 1.0
	var query := PhysicsRayQueryParameters3D.create(from_pos, to_pos, 3)
	query.exclude = [get_rid()]
	var result := get_world_3d().direct_space_state.intersect_ray(query)

	if not result.is_empty() and result.collider == player:
		last_known_player_pos = player.global_position
		return true

	return false


func set_movement_target(target_pos: Vector3) -> void:
	nav_agent.target_position = target_pos


func is_navigation_finished() -> bool:
	return nav_agent.is_navigation_finished()


func move_along_nav(delta: float, speed: float) -> void:
	if not is_on_floor():
		velocity.y -= gravity * delta

	if nav_agent.is_navigation_finished():
		velocity.x = 0.0
		velocity.z = 0.0
		move_and_slide()
		return

	var next_pos: Vector3 = nav_agent.get_next_path_position()
	var direction := next_pos - global_position
	direction.y = 0.0
	if direction.length_squared() > 0.001:
		direction = direction.normalized()
		velocity.x = direction.x * speed
		velocity.z = direction.z * speed
		var target_angle := atan2(-direction.x, -direction.z)
		visuals.rotation.y = lerp_angle(visuals.rotation.y, target_angle, turn_speed * delta)
	else:
		velocity.x = 0.0
		velocity.z = 0.0

	move_and_slide()


func stop_moving(delta: float) -> void:
	if not is_on_floor():
		velocity.y -= gravity * delta
	velocity.x = 0.0
	velocity.z = 0.0
	move_and_slide()


func set_status_color(color: Color) -> void:
	if status_light != null:
		status_light.light_color = color
	if vision_light != null:
		vision_light.light_color = color


func _on_capture_area_body_entered(body: Node3D) -> void:
	if _has_captured:
		return
	if body == player:
		_has_captured = true
		player_captured.emit()


func _on_state_machine_state_changed(state_name: String) -> void:
	state_changed.emit(state_name)
	print("[Warden] State -> %s" % state_name.to_upper())
