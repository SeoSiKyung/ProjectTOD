class_name IdleState
extends BaseState


func Enter() -> void:
	# 도착한 유닛의 정착 정보는 같은 명령으로 이동 중인 유닛이 사용한다.
	if _unit.IsMoving():
		_unit.StopMovement()


func Action(snapshot: StageSnapshot, _delta: float) -> void:
	GetFSM().EvaluateCombat(snapshot)
