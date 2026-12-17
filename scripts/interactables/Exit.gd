class_name Exit
extends Node3D

signal player_exited
signal locked_interaction_attempted

@export var locked_color: Color = Color(0.95, 0.25, 0.2, 1.0)
@export var unlocked_color: Color = Color(0.15, 0.95, 0.45, 1.0)

@onready var portal_mesh: MeshInstance3D = $PortalMesh
@onready var status_light: OmniLight3D = $StatusLight

var is_unlocked: bool = false
var _has_exited: bool = false
var _portal_material: StandardMaterial3D


func _ready() -> void:
	_portal_material = StandardMaterial3D.new()
	_portal_material.emission_enabled = true
	_portal_material.emission_energy_multiplier = 1.8
	_portal_material.roughness = 0.25
	portal_mesh.material_override = _portal_material
	_apply_visual_state()


func unlock() -> void:
	if is_unlocked:
		return
	is_unlocked = true
	_apply_visual_state()


func interact(_actor: Node) -> void:
	if _has_exited:
		return
	if not is_unlocked:
		locked_interaction_attempted.emit()
		print("[Exit] Locked! Collect all energy cores first.")
		return
	_has_exited = true
	player_exited.emit()


func get_interaction_prompt() -> String:
	return "[E] ESCAPE" if is_unlocked else "[E] EXIT LOCKED"


func _apply_visual_state() -> void:
	var active_color := unlocked_color if is_unlocked else locked_color
	if _portal_material != null:
		_portal_material.albedo_color = active_color
		_portal_material.emission = active_color
	if status_light != null:
		status_light.light_color = active_color
