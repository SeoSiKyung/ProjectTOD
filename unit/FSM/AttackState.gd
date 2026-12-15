class_name AttackState
extends BaseState

var _target: Unit
var _elapsed := 0.0
var _hitCommitted := false
var _started := false


func Enter() -> void:
	var fsm := GetFSM()
	_unit.StopMovement()
	_target = fsm.GetAttackTarget()
	_started = fsm.IsVisibleTarget(_target)
	_elapsed = 0.0
	_hitCommitted = false


func Action(snapshot: StageSnapshot, delta: float) -> void:
	var fsm := GetFSM()
	if not fsm.DrivesCombat():
		return
	if not _started:
		fsm.CompleteAttack(snapshot)
		return
	_elapsed += delta
	if not _hitCommitted and _elapsed >= fsm.attackWindupSeconds:
		_hitCommitted = true
		fsm.CommitAttack(_target)
	if _unit is Enemy:
		fsm.EvaluateCombat(snapshot)
		if fsm.HasPendingTransition():
			return
	if _elapsed >= fsm.attackWindupSeconds + fsm.attackRecoverySeconds:
		fsm.CompleteAttack(snapshot)
