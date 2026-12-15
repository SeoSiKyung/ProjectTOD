class_name FollowState
extends BaseState

const FOLLOW_GAP: float = 8.0

var _lastDestination := Vector2.INF


func IsMoving() -> bool:
	return true


func Enter() -> void:
	_lastDestination = Vector2.INF


func Action(snapshot: StageSnapshot, _delta: float) -> void:
	var fsm := GetFSM()
	var target := fsm.GetOrderTarget()
	if not fsm.IsVisibleTarget(target):
		fsm.NotifyCurrentOrderTargetLost()
		return
	if fsm.IsInRange(snapshot, target, FOLLOW_GAP):
		_unit.StopMovement()
		_lastDestination = Vector2.INF
		return
	_lastDestination = fsm.TrackDestination(target.global_position, _lastDestination)
