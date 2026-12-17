class_name Warden
extends CharacterBody3D

signal state_changed(state_name: String)
signal player_captured

const XRAY_SHADER: Shader = preload("res://assets/shaders/xray_silhouette.gdshader")
const ENDPOINT_DWELL_SECONDS: float = 1.6
const TAKEDOWN_RANGE: float = 1.65
const TAKEDOWN_BEHIND_DOT: float = 0.25
const KNOCKOUT_DURATION: float = 28.0
const WAKEUP_WARNING_SECONDS: float = 5.0
const BODY_PICKUP_RANGE: float = 1.85
const BODY_DISCOVERY_RANGE: float = 8.0

@export var patrol_speed: float = 4.3
@export var chase_speed: float = 6.7
@export var investigate_speed: float = 4.2
@export var turn_speed: float = 10.8
@export var vision_range: float = 10.5
@export var vision_angle_deg: float = 70.0
@export var patrol_points_parent: NodePath
@export var player_path: NodePath

@onready var nav_agent: NavigationAgent3D = $NavigationAgent3D
@onready var state_machine: WardenStateMachine = $StateMachine
@onready var visuals: Node3D = $Visuals
@onready var status_light: OmniLight3D = $Visuals/StatusLight
@onready var vision_light: SpotLight3D = $Visuals/VisionLight
@onready var capture_area: Area3D = $CaptureArea
@onready var collision_shape: CollisionShape3D = $CollisionShape3D
@onready var eye_mesh: MeshInstance3D = $Visuals/EyeMesh

var gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")
var patrol_points: Array[Vector3] = []
var player: Node3D = null
var last_known_player_pos: Vector3 = Vector3.ZERO
var investigate_pos: Vector3 = Vector3.ZERO
var _has_captured: bool = false
var patrol_adjacency: Dictionary = {} # Vector2i -> Array[Vector2i]
var patrol_tile_size: float = 6.0
var forbidden_patrol_cell: Vector2i = Vector2i(-1, -1)
var patrol_route: Array[Vector2i] = []
var route_index: int = 0
var route_dir: int = 1
var dwell_timer: float = 0.0
var returning_to_route: bool = false
var return_path: Array[Vector2i] = []
var return_path_index: int = 0
var diverged: bool = false
var knockout_timer: float = 0.0
var is_unconscious: bool = false
var is_carried: bool = false
var wake_up_cell: Vector2i = Vector2i(-1, -1)
var carrier: Node = null
var other_wardens: Array[Warden] = []
var investigate_body: Warden = null
var _patrol_initialized: bool = false
var _xray_meshes: Array[MeshInstance3D] = []
var _xray_materials: Dictionary = {}
var vision_cone_mesh: MeshInstance3D
var _normal_visual_position: Vector3 = Vector3.ZERO
var _normal_visual_rotation: Vector3 = Vector3.ZERO
var _eye_material: StandardMaterial3D
var _normal_eye_albedo: Color = Color.WHITE
var _normal_eye_emission: Color = Color.WHITE
var _normal_eye_emission_enabled: bool = false
var _normal_eye_energy: float = 1.0
var _knockout_feedback_time: float = 0.0


func _ready() -> void:
	_normal_visual_position = visuals.position
	_normal_visual_rotation = visuals.rotation
	var source_eye_material := eye_mesh.get_surface_override_material(0) as StandardMaterial3D
	if source_eye_material != null:
		_eye_material = source_eye_material.duplicate() as StandardMaterial3D
		eye_mesh.set_surface_override_material(0, _eye_material)
		_normal_eye_albedo = _eye_material.albedo_color
		_normal_eye_emission = _eye_material.emission
		_normal_eye_emission_enabled = _eye_material.emission_enabled
		_normal_eye_energy = _eye_material.emission_energy_multiplier
	_load_patrol_points()
	if not player_path.is_empty():
		var target := get_node_or_null(player_path)
		if target is Node3D:
			player = target
	capture_area.body_entered.connect(_on_capture_area_body_entered)
	state_machine.state_changed.connect(_on_state_machine_state_changed)
	_create_vision_cone_mesh()
	_cache_xray_meshes()
	await get_tree().physics_frame
	state_machine.setup(self)


func _process(delta: float) -> void:
	if not is_unconscious:
		return
	knockout_timer = maxf(knockout_timer - delta, 0.0)
	_knockout_feedback_time += delta
	wake_up_cell = world_to_grid_cell(global_position)
	_update_knockout_warning()
	if knockout_timer <= 0.0:
		if is_carried and carrier != null and is_instance_valid(carrier) and carrier.has_method("force_drop_carried_body"):
			carrier.call("force_drop_carried_body", self)
		wake_up()


func _load_patrol_points() -> void:
	if patrol_points_parent.is_empty():
		return
	patrol_points.clear()
	var parent_node := get_node_or_null(patrol_points_parent)
	if parent_node == null:
		return
	for child in parent_node.get_children():
		if child is Node3D:
			patrol_points.append(child.global_position)


func set_patrol_route(route: Array[Vector2i], adjacency: Dictionary, tile_size: float, seed_val: int = 0, forbidden_cell: Vector2i = Vector2i(-1, -1)) -> void:
	patrol_route = route.duplicate()
	patrol_adjacency = adjacency
	patrol_tile_size = tile_size
	forbidden_patrol_cell = forbidden_cell
	if seed_val <= 0:
		push_warning("[Warden] Expected a positive deterministic patrol seed")


func set_other_wardens(wardens: Array[Warden]) -> void:
	other_wardens = wardens


func can_be_knocked_out(player_pos: Vector3) -> bool:
	if is_unconscious or is_carried or state_machine.current_state == null:
		return false
	if state_machine.current_state.name.to_lower() == "chase":
		return false
	var to_player: Vector3 = player_pos - global_position
	to_player.y = 0.0
	if to_player.length() > TAKEDOWN_RANGE or to_player.length_squared() <= 0.001:
		return false
	var warden_forward: Vector3 = -visuals.global_transform.basis.z
	warden_forward.y = 0.0
	warden_forward = warden_forward.normalized()
	return warden_forward.dot(to_player.normalized()) < -TAKEDOWN_BEHIND_DOT


func knock_out(player_pos: Vector3) -> void:
	if not can_be_knocked_out(player_pos):
		return
	diverged = true
	is_unconscious = true
	is_carried = false
	knockout_timer = KNOCKOUT_DURATION
	_knockout_feedback_time = 0.0
	wake_up_cell = world_to_grid_cell(global_position)
	carrier = null
	investigate_body = null
	_disable_body_collisions()
	_set_vision_detection_enabled(false)
	_apply_unconscious_pose()
	_update_knockout_warning()
	state_machine.transition_to("Unconscious")


func pick_up_body(carrier_ref: Node) -> void:
	if not is_unconscious or is_carried:
		return
	carrier = carrier_ref
	is_carried = true
	_disable_body_collisions()
	visuals.visible = true
	state_machine.transition_to("Carried")


func drop_body(drop_pos: Vector3, drop_yaw: float) -> void:
	global_position = drop_pos
	rotation.y = drop_yaw
	wake_up_cell = world_to_grid_cell(global_position)
	carrier = null
	is_carried = false
	is_unconscious = true
	_disable_body_collisions()
	_set_vision_detection_enabled(false)
	_apply_unconscious_pose()
	visuals.visible = true
	state_machine.transition_to("Unconscious")


func wake_up() -> void:
	if not is_unconscious:
		return
	if is_carried and carrier != null and is_instance_valid(carrier) and carrier.has_method("force_drop_carried_body"):
		carrier.call("force_drop_carried_body", self)
	is_carried = false
	is_unconscious = false
	knockout_timer = 0.0
	carrier = null
	visuals.visible = true
	visuals.position = _normal_visual_position
	visuals.rotation = _normal_visual_rotation
	collision_shape.disabled = false
	capture_area.monitoring = true
	_set_vision_detection_enabled(true)
	_restore_eye_material()
	state_machine.transition_to("Patrol")


func is_chasing() -> bool:
	return state_machine.current_state != null and state_machine.current_state.name.to_lower() == "chase"


func get_current_state_name() -> String:
	if state_machine.current_state == null:
		return "Unknown"
	return state_machine.current_state.name


func check_for_body_to_investigate() -> bool:
	if is_unconscious or is_carried or investigate_body != null:
		return false
	for body in other_wardens:
		if body == self or not is_instance_valid(body) or not body.is_unconscious or body.is_carried:
			continue
		var to_body: Vector3 = body.global_position - global_position
		to_body.y = 0.0
		var distance: float = to_body.length()
		if distance <= 0.001 or distance > BODY_DISCOVERY_RANGE:
			continue
		var forward: Vector3 = -visuals.global_transform.basis.z
		forward.y = 0.0
		if forward.normalized().dot(to_body / distance) < cos(deg_to_rad(vision_angle_deg * 0.5)):
			continue
		var from_pos: Vector3 = global_position + Vector3.UP * 1.1
		var to_pos: Vector3 = body.global_position + Vector3.UP * 0.25
		var query := PhysicsRayQueryParameters3D.create(from_pos, to_pos, 1)
		query.exclude = [get_rid()]
		if not get_world_3d().direct_space_state.intersect_ray(query).is_empty():
			continue
		investigate_body = body
		investigate_pos = body.global_position
		last_known_player_pos = body.global_position
		if state_machine.current_state != null and state_machine.current_state.name.to_lower() == "investigate":
			state_machine.current_state.enter({"target": body.global_position, "body": body})
		else:
			state_machine.transition_to("Investigate", {"target": body.global_position, "body": body})
		return true
	return false


func _disable_body_collisions() -> void:
	collision_shape.disabled = true
	capture_area.monitoring = false
	velocity = Vector3.ZERO


func _set_vision_detection_enabled(enabled: bool) -> void:
	vision_light.visible = enabled
	if vision_cone_mesh != null:
		vision_cone_mesh.visible = enabled


func _apply_unconscious_pose() -> void:
	visuals.position = _normal_visual_position + Vector3(0.0, 0.45, 0.0)
	visuals.rotation = _normal_visual_rotation + Vector3(PI * 0.5, 0.0, 0.0)
	status_light.light_energy = 0.15
	status_light.light_color = Color(0.25, 0.3, 0.36, 1.0)


func _restore_eye_material() -> void:
	if _eye_material == null:
		return
	_eye_material.albedo_color = _normal_eye_albedo
	_eye_material.emission = _normal_eye_emission
	_eye_material.emission_enabled = _normal_eye_emission_enabled
	_eye_material.emission_energy_multiplier = _normal_eye_energy


func _update_knockout_warning() -> void:
	if _eye_material == null:
		return
	if knockout_timer <= WAKEUP_WARNING_SECONDS and knockout_timer > 0.0:
		var pulse: float = 0.5 + 0.5 * sin(_knockout_feedback_time * 8.0)
		_eye_material.albedo_color = Color(0.35, 0.20, 0.08, 1.0).lerp(Color(0.9, 0.5, 0.12, 1.0), pulse)
		_eye_material.emission_enabled = true
		_eye_material.emission = Color(1.0, 0.48, 0.08, 1.0)
		_eye_material.emission_energy_multiplier = 0.25 + pulse * 0.8
		status_light.light_color = Color(1.0, 0.48, 0.12, 1.0)
		status_light.light_energy = 0.2 + pulse * 0.6
	else:
		_eye_material.albedo_color = Color(0.06, 0.07, 0.09, 1.0)
		_eye_material.emission_enabled = false
		_eye_material.emission_energy_multiplier = 0.0
		status_light.light_energy = 0.15


func has_patrol_grid() -> bool:
	return not patrol_adjacency.is_empty()


func world_to_grid_cell(world_pos: Vector3) -> Vector2i:
	return Vector2i(roundi(world_pos.x / patrol_tile_size), roundi(world_pos.z / patrol_tile_size))


func grid_cell_to_world(cell: Vector2i) -> Vector3:
	return Vector3(float(cell.x) * patrol_tile_size, 0.0, float(cell.y) * patrol_tile_size)


func initialize_patrol_route() -> void:
	if patrol_route.is_empty():
		return
	if not _patrol_initialized:
		_patrol_initialized = true
		route_index = 0
		route_dir = 1
		dwell_timer = 0.0
		global_position = grid_cell_to_world(patrol_route[0])
		if patrol_route.size() > 1:
			face_toward(grid_cell_to_world(patrol_route[1]), 1.0, true)
			set_movement_target(grid_cell_to_world(patrol_route[1]))
		return
	begin_return_to_route()


func begin_return_to_route() -> void:
	returning_to_route = false
	return_path.clear()
	return_path_index = 0
	dwell_timer = 0.0
	if patrol_route.is_empty():
		return
	var start: Vector2i = world_to_grid_cell(global_position)
	var distances: Dictionary = {start: 0}
	var previous: Dictionary = {start: Vector2i(-1, -1)}
	var queue: Array[Vector2i] = [start]
	var head: int = 0
	var nearest_route_cell := Vector2i(-1, -1)
	while head < queue.size():
		var current: Vector2i = queue[head]
		head += 1
		if patrol_route.has(current):
			nearest_route_cell = current
			break
		for neighbor_value in patrol_adjacency.get(current, []):
			var neighbor: Vector2i = neighbor_value
			if distances.has(neighbor):
				continue
			if neighbor == forbidden_patrol_cell and start != forbidden_patrol_cell:
				continue
			distances[neighbor] = int(distances[current]) + 1
			previous[neighbor] = current
			queue.append(neighbor)
	if nearest_route_cell == Vector2i(-1, -1):
		return
	var reversed_path: Array[Vector2i] = [nearest_route_cell]
	var cursor: Vector2i = nearest_route_cell
	while cursor != start:
		cursor = previous[cursor]
		reversed_path.append(cursor)
	reversed_path.reverse()
	return_path = reversed_path
	return_path_index = 1
	if return_path.size() <= 1:
		finish_return_to_route(nearest_route_cell)
	else:
		returning_to_route = true
		set_movement_target(grid_cell_to_world(return_path[return_path_index]))


func finish_return_to_route(cell: Vector2i) -> void:
	returning_to_route = false
	return_path.clear()
	return_path_index = 0
	route_index = patrol_route.find(cell)
	if route_index < 0:
		route_index = 0
	route_dir = -1 if route_index == patrol_route.size() - 1 else 1
	if patrol_route.size() > 1:
		set_movement_target(grid_cell_to_world(patrol_route[route_index + route_dir]))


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


func on_security_alarm(alert_origin: Vector3) -> void:
	if state_machine == null or state_machine.current_state == null:
		return
	var current_name: String = state_machine.current_state.name.to_lower()
	if current_name.contains("chase"):
		return
	# Same target/transition as on_noise_heard, but facility-wide (no radius check).
	last_known_player_pos = alert_origin
	investigate_pos = alert_origin
	if current_name == "investigate":
		state_machine.current_state.enter({"target": alert_origin})
	else:
		state_machine.transition_to("Investigate", {"target": alert_origin})


func can_see_player() -> bool:
	if is_unconscious or is_carried:
		return false
	if player == null or not is_instance_valid(player):
		return false

	var to_player := player.global_position - global_position
	to_player.y = 0.0
	var dist := to_player.length()
	if dist > vision_range:
		return false

	if dist > 0.001:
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


func face_toward(target_pos: Vector3, delta: float, snap: bool = false) -> void:
	var direction: Vector3 = target_pos - global_position
	direction.y = 0.0
	if direction.length_squared() <= 0.001:
		return
	var target_angle: float = atan2(-direction.x, -direction.z)
	if snap:
		visuals.rotation.y = target_angle
	else:
		visuals.rotation.y = lerp_angle(visuals.rotation.y, target_angle, turn_speed * delta)


func rotate_scan(delta: float) -> void:
	visuals.rotation.y += delta * 0.45


func set_xray_highlight(alpha: float, tint: Color = Color.CYAN) -> void:
	var pulse: float = clampf(alpha, 0.0, 1.0)
	for mesh in _xray_meshes:
		if pulse <= 0.001:
			mesh.material_overlay = null
			continue
		var material: ShaderMaterial = _xray_materials[mesh]
		material.set_shader_parameter("pulse_alpha", pulse)
		material.set_shader_parameter("tint_color", tint)
		material.set_shader_parameter("fill_opacity", 0.14 if mesh.name == "VisionConeMesh" else 0.22)
		mesh.material_overlay = material


func get_xray_state_color() -> Color:
	if is_unconscious or is_carried:
		if knockout_timer <= WAKEUP_WARNING_SECONDS and knockout_timer > 0.0:
			var pulse: float = 0.5 + 0.5 * sin(_knockout_feedback_time * 8.0)
			return Color(0.45, 0.22, 0.08, 1.0).lerp(Color(1.0, 0.62, 0.18, 1.0), pulse)
		return Color(0.45, 0.55, 0.65, 1.0)
	if state_machine.current_state == null:
		return Color(0.18, 0.85, 1.0, 1.0)
	match state_machine.current_state.name.to_lower():
		"chase":
			return Color(1.0, 0.18, 0.22, 1.0)
		"investigate", "search":
			return Color(1.0, 0.68, 0.15, 1.0)
		_:
			return Color(0.18, 0.85, 1.0, 1.0)


func _cache_xray_meshes() -> void:
	_xray_meshes.clear()
	_xray_materials.clear()
	for node in visuals.find_children("*", "MeshInstance3D", true, false):
		var mesh := node as MeshInstance3D
		if mesh == null:
			continue
		_xray_meshes.append(mesh)
		var material := ShaderMaterial.new()
		material.shader = XRAY_SHADER
		material.set_shader_parameter("pulse_alpha", 0.0)
		material.set_shader_parameter("tint_color", Color.CYAN)
		material.set_shader_parameter("fill_opacity", 0.22)
		_xray_materials[mesh] = material


func _create_vision_cone_mesh() -> void:
	var cone := MeshInstance3D.new()
	cone.name = "VisionConeMesh"
	vision_cone_mesh = cone
	var cone_geometry := CylinderMesh.new()
	cone_geometry.top_radius = 0.0
	cone_geometry.bottom_radius = vision_range * tan(deg_to_rad(vision_angle_deg * 0.5))
	cone_geometry.height = vision_range
	cone.mesh = cone_geometry
	var transparent_material := StandardMaterial3D.new()
	transparent_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	transparent_material.albedo_color = Color(0.0, 0.0, 0.0, 0.0)
	cone.material_override = transparent_material
	cone.position = Vector3(0.0, 1.35, -vision_range * 0.5)
	cone.rotation.x = PI * 0.5
	visuals.add_child(cone)


func set_status_color(color: Color) -> void:
	if status_light != null:
		status_light.light_color = color
		status_light.light_energy = 0.15 if is_unconscious else 1.5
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
