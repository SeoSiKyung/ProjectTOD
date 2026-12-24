class_name MoveState
extends BaseState

func IsMoving() -> bool:
	return true


func Action(_snapshot: StageSnapshot, _delta: float) -> void:
	pass


func OnMovementFinished() -> void:
	GetFSM().RequestIdle()
