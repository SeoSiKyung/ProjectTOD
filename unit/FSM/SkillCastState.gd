class_name SkillCastState
extends BaseState

var _order: UnitFSM.Order
var _elapsed := 0.0
var _effectCommitted := false


func Enter() -> void:
	var fsm := GetFSM()
	_order = fsm.activeOrder
	_elapsed = 0.0
	_effectCommitted = false
	_unit.StopMovement()
	if _order != null:
		fsm.StartSkillCooldown(_order)


func Action(_snapshot: StageSnapshot, delta: float) -> void:
	var fsm := GetFSM()
	if _order == null:
		fsm.NotifySkillFinished()
		return
	_elapsed += delta
	if not _effectCommitted and _elapsed >= _order.skillWindupSeconds:
		_effectCommitted = true
		fsm.CommitSkill(_order)
	if _elapsed >= _order.skillWindupSeconds + _order.skillRecoverySeconds:
		fsm.NotifySkillFinished()


func Exit() -> void:
	_order = null
