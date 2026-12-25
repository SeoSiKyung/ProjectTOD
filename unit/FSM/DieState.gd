class_name DieState
extends BaseState


func Enter() -> void:
	_unit.StopMovement()


func Action(_snapshot: StageSnapshot, _delta: float) -> void:
	pass
