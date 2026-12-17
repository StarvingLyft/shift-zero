class_name SecurityCamera
extends Node3D

signal alarm_triggered(alert_position: Vector3, alert_radius: float)

const XRAY_SHADER: Shader = preload("res://assets/shaders/xray_silhouette.gdshader")

@export var sweep_angle_deg: float = 45.0
@export var sweep_speed_deg: float = 35.0
@export var end_pause_time: float = 0.6
@export var vision_range: float = 8.5
@export var vision_half_angle_deg: float = 28.0
@export var detection_time: float = 0.45
@export var alarm_cooldown: float = 4.0
@export var alert_radius: float = 18.0

@onready var pivot: Node3D = $Pivot
@onready var lens_light: OmniLight3D = $Pivot/LensLight
@onready var vision_cone: SpotLight3D = $Pivot/VisionCone
@onready var lens_mesh: MeshInstance3D = $Pivot/LensMesh

var player: Node3D = null
var detection_progress: float = 0.0
var cooldown_timer: float = 0.0

var _sweep_angle: float = 0.0
var _sweep_direction: float = 1.0
var _pause_timer: float = 0.0
var _lens_material: StandardMaterial3D
var _xray_meshes: Array[MeshInstance3D] = []
var _xray_materials: Dictionary = {}


func _ready() -> void:
	_create_vision_cone_mesh()
	_lens_material = lens_mesh.get_surface_override_material(0) as StandardMaterial3D
	_cache_xray_meshes()
	_update_visual_feedback()


func set_target_player(p: Node3D) -> void:
	player = p


func set_xray_highlight(alpha: float, tint: Color = Color(1.0, 0.42, 0.18, 1.0)) -> void:
	var pulse: float = clampf(alpha, 0.0, 1.0)
	for mesh in _xray_meshes:
		if pulse <= 0.001:
			mesh.material_overlay = null
			continue
		var material: ShaderMaterial = _xray_materials[mesh]
		material.set_shader_parameter("pulse_alpha", pulse)
		material.set_shader_parameter("tint_color", tint)
		material.set_shader_parameter("fill_opacity", 0.14 if mesh.name == "VisionConeMesh" else 0.18)
		mesh.material_overlay = material


func _cache_xray_meshes() -> void:
	_xray_meshes.clear()
	_xray_materials.clear()
	for node in find_children("*", "MeshInstance3D", true, false):
		var mesh := node as MeshInstance3D
		if mesh == null:
			continue
		_xray_meshes.append(mesh)
		var material := ShaderMaterial.new()
		material.shader = XRAY_SHADER
		material.set_shader_parameter("pulse_alpha", 0.0)
		material.set_shader_parameter("tint_color", Color(1.0, 0.42, 0.18, 1.0))
		material.set_shader_parameter("fill_opacity", 0.18)
		_xray_materials[mesh] = material


func _create_vision_cone_mesh() -> void:
	var cone := MeshInstance3D.new()
	cone.name = "VisionConeMesh"
	var cone_geometry := CylinderMesh.new()
	cone_geometry.top_radius = 0.0
	cone_geometry.bottom_radius = vision_range * tan(deg_to_rad(vision_half_angle_deg))
	cone_geometry.height = vision_range
	cone.mesh = cone_geometry
	var transparent_material := StandardMaterial3D.new()
	transparent_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	transparent_material.albedo_color = Color(0.0, 0.0, 0.0, 0.0)
	cone.material_override = transparent_material
	cone.position.z = -vision_range * 0.5
	cone.rotation.x = PI * 0.5
	pivot.add_child(cone)


func _physics_process(delta: float) -> void:
	# Alarm trigger logic.
	if _can_see_player():
		detection_progress += delta
		if detection_progress >= detection_time and cooldown_timer <= 0.0:
			alarm_triggered.emit(player.global_position, alert_radius)
			cooldown_timer = alarm_cooldown
			detection_progress = 0.0
	else:
		detection_progress = maxf(0.0, detection_progress - delta * 1.5)
	cooldown_timer = maxf(0.0, cooldown_timer - delta)

	# Sweep only while idle: paused while a detection is building or on cooldown.
	if detection_progress <= 0.0 and cooldown_timer <= 0.0:
		_update_sweep(delta)

	_update_visual_feedback()


func _can_see_player() -> bool:
	if player == null or not is_instance_valid(player):
		return false

	var from_pos: Vector3 = vision_cone.global_position
	var to_pos: Vector3 = player.global_position + Vector3(0.0, 1.0, 0.0)
	if from_pos.distance_to(to_pos) > vision_range:
		return false

	var to_player: Vector3 = to_pos - from_pos
	var horizontal := Vector3(to_player.x, 0.0, to_player.z)
	if horizontal.length() > 0.001:
		var forward: Vector3 = -pivot.global_transform.basis.z
		forward.y = 0.0
		if forward.length() <= 0.001:
			return false
		forward = forward.normalized()
		if forward.angle_to(horizontal.normalized()) > deg_to_rad(vision_half_angle_deg):
			return false

	var query := PhysicsRayQueryParameters3D.create(from_pos, to_pos, 3)
	var result := get_world_3d().direct_space_state.intersect_ray(query)
	return not result.is_empty() and result.collider == player


func _update_sweep(delta: float) -> void:
	if _pause_timer > 0.0:
		_pause_timer -= delta
		return
	_sweep_angle += _sweep_direction * deg_to_rad(sweep_speed_deg) * delta
	var limit: float = deg_to_rad(sweep_angle_deg)
	if _sweep_angle >= limit:
		_sweep_angle = limit
		_sweep_direction = -1.0
		_pause_timer = end_pause_time
	elif _sweep_angle <= -limit:
		_sweep_angle = -limit
		_sweep_direction = 1.0
		_pause_timer = end_pause_time
	pivot.rotation.y = _sweep_angle


func _update_visual_feedback() -> void:
	var color: Color = Color(0.2, 0.9, 0.7, 1.0)
	if cooldown_timer > 0.0:
		color = Color(1.0, 0.15, 0.15, 1.0)
	elif detection_progress > 0.0:
		color = Color(1.0, 0.8, 0.1, 1.0)
	if vision_cone != null:
		vision_cone.light_color = color
	if lens_light != null:
		lens_light.light_color = color
	if _lens_material != null:
		_lens_material.albedo_color = color
		_lens_material.emission = color
