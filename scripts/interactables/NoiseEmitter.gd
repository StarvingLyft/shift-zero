class_name NoiseEmitter
extends Node3D

@export var max_radius: float = 12.0
@export var duration: float = 0.8

@onready var ring_mesh: MeshInstance3D = $RingMesh

var _elapsed: float = 0.0
var _material: StandardMaterial3D


func _ready() -> void:
	_material = StandardMaterial3D.new()
	_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_material.albedo_color = Color(0.3, 0.9, 1.0, 0.85)
	_material.emission_enabled = true
	_material.emission = Color(0.3, 0.9, 1.0, 1.0)
	_material.emission_energy_multiplier = 2.0
	_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	ring_mesh.material_override = _material
	ring_mesh.scale = Vector3(0.2, 1.0, 0.2)


func _process(delta: float) -> void:
	_elapsed += delta
	var t := clampf(_elapsed / duration, 0.0, 1.0)
	var current_scale := lerpf(0.2, max_radius, t)
	ring_mesh.scale = Vector3(current_scale, 1.0, current_scale)
	if _material != null:
		_material.albedo_color.a = lerpf(0.85, 0.0, t)
	if t >= 1.0:
		queue_free()
