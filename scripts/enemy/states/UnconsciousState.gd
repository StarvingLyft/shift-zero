class_name UnconsciousState
extends WardenState


func enter(_msg: Dictionary = {}) -> void:
	warden.velocity = Vector3.ZERO


func physics_update(_delta: float) -> void:
	warden.velocity = Vector3.ZERO
