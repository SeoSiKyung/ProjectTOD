class_name MoveState
extends BaseState

var _order: UnitFSM.Order
var _started: bool


func IsMoving() -> bool:
	return true


func Enter() -> void:
	_order = GetFSM().activeOrder
	_started = false
	if _order != null and _order.destination.is_finite():
		_unit.StopMovement()


func Action(snapshot: StageSnapshot, _delta: float) -> void:
	var fsm := GetFSM()
	if _order == null:
		fsm.NotifyMoveFinished()
		return
	if _order.kind == UnitFSM.OrderKind.ATTACK_MOVE:
		if fsm.EvaluateCombat(snapshot):
			return
	if not _started:
		_started = true
		if _order.destination.is_finite() and fsm.MoveTo(_order.destination):
			return
	if not _unit.IsMoving() and not fsm.HasMoveRequest():
		fsm.NotifyMoveFinished()
