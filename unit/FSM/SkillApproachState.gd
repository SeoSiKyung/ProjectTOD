class_name SkillApproachState
extends BaseState

var _lastDestination := Vector2.INF


func IsMoving() -> bool:
	return true


func Enter() -> void:
	_lastDestination = Vector2.INF


func Action(snapshot: StageSnapshot, _delta: float) -> void:
	var fsm := GetFSM()
	if not fsm.CanStartActiveSkill():
		fsm.NotifyCurrentOrderTargetLost()
		return
	if fsm.IsActiveSkillInRange(snapshot):
		fsm.NotifySkillInRange()
		return
	_lastDestination = fsm.TrackDestination(fsm.GetActiveSkillDestination(), _lastDestination)
