class_name EnergyCore
extends Node3D

signal collected

@export var bob_height: float = 0.15
@export var bob_speed: float = 2.5
@export var spin_speed: float = 1.8

@onready var mesh_instance: MeshInstance3D = $MeshInstance3D

var _is_collected: bool = false
var _time: float = 0.0
var _base_y: float = 0.9


func _ready() -> void:
	_base_y = mesh_instance.position.y


func _process(delta: float) -> void:
	_time += delta
	mesh_instance.rotation.y += spin_speed * delta
	mesh_instance.position.y = _base_y + sin(_time * bob_speed) * bob_height


func interact(_actor: Node) -> void:
	if _is_collected:
		return
	_is_collected = true
	collected.emit()
	queue_free()


func get_interaction_prompt() -> String:
	return "[E] COLLECT CORE"
