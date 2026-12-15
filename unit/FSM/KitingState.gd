class_name KitingState
extends BaseState

var _lastDestination := Vector2.INF


func IsMoving() -> bool:
	return true


func Enter() -> void:
	_lastDestination = Vector2.INF


func Action(snapshot: StageSnapshot, _delta: float) -> void:
	var fsm := GetFSM()
	if not fsm.EvaluateCombat(snapshot) or fsm.HasPendingTransition():
		return
	var destination := fsm.GetKitingDestination(snapshot)
	if not destination.is_finite():
		_unit.StopMovement()
		_lastDestination = Vector2.INF
		return
	_lastDestination = fsm.TrackDestination(destination, _lastDestination)
