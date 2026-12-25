class_name ChaseState
extends BaseState


func IsMoving() -> bool:
	return true


func Action(snapshot: StageSnapshot, _delta: float) -> void:
	GetFSM().UpdateChase(snapshot)
