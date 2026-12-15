class_name HoldState
extends BaseState


func Enter() -> void:
	_unit.StopMovement()


func Action(snapshot: StageSnapshot, _delta: float) -> void:
	GetFSM().EvaluateCombat(snapshot)
