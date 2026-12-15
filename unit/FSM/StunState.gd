class_name StunState
extends BaseState


func Enter() -> void:
	_unit.PauseMovement()


func Action(_snapshot: StageSnapshot, delta: float) -> void:
	GetFSM().AdvanceStun(delta)
