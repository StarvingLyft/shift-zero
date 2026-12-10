class_name LaserGate
extends Node3D

signal laser_tripped(trip_position: Vector3, alert_radius: float)

@export var active_duration: float = 2.6
@export var inactive_duration: float = 2.2
@export var warning_duration: float = 0.5
@export var start_offset: float = 0.0
@export var trip_cooldown: float = 3.0
@export var alert_radius: float = 16.0

@onready var beam_low: MeshInstance3D = $Beams/BeamLow
@onready var beam_high: MeshInstance3D = $Beams/BeamHigh
@onready var warning_light: OmniLight3D = $WarningLight
@onready var trip_area: Area3D = $TripArea

var cooldown_timer: float = 0.0

var _cycle_timer: float = 0.0
var _beam_materials: Array[StandardMaterial3D] = []


func _ready() -> void:
	for beam in [beam_low, beam_high]:
		var mat := (beam.get_surface_override_material(0) as StandardMaterial3D).duplicate() as StandardMaterial3D
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		beam.set_surface_override_material(0, mat)
		_beam_materials.append(mat)
	trip_area.body_entered.connect(_on_trip_area_body_entered)
	_apply_phase(0.0)


func _process(delta: float) -> void:
	cooldown_timer = maxf(0.0, cooldown_timer - delta)
	_cycle_timer += delta
	var total: float = inactive_duration + warning_duration + active_duration
	if total <= 0.0:
		_apply_phase(0.0)
		return
	_apply_phase(fmod(_cycle_timer + start_offset, total))


func _apply_phase(t: float) -> void:
	if t < inactive_duration:
		beam_low.visible = false
		beam_high.visible = false
		trip_area.monitoring = false
		warning_light.light_color = Color(0.25, 0.9, 0.45, 1.0)
		warning_light.light_energy = 0.35
		_set_beam_alpha(0.0)
	elif t < inactive_duration + warning_duration:
		beam_low.visible = true
		beam_high.visible = true
		trip_area.monitoring = false
		warning_light.light_color = Color(1.0, 0.7, 0.15, 1.0)
		warning_light.light_energy = 0.9
		var flicker: float = 0.3 + 0.25 * (0.5 + 0.5 * sin(_cycle_timer * 45.0))
		_set_beam_alpha(flicker)
	else:
		beam_low.visible = true
		beam_high.visible = true
		trip_area.monitoring = true
		warning_light.light_color = Color(1.0, 0.15, 0.15, 1.0)
		warning_light.light_energy = 1.6
		_set_beam_alpha(0.95)


func _set_beam_alpha(alpha: float) -> void:
	for mat in _beam_materials:
		mat.albedo_color.a = alpha


func _on_trip_area_body_entered(_body: Node3D) -> void:
	if cooldown_timer > 0.0:
		return
	cooldown_timer = trip_cooldown
	laser_tripped.emit(global_position, alert_radius)
