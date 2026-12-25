@abstract
class_name BaseState
extends RefCounted

var _unit: Unit
var _fsm: WeakRef

func _init(unit: Unit, fsm: UnitFSM) -> void:
	_unit = unit
	_fsm = weakref(fsm)

func GetFSM() -> UnitFSM:
	return _fsm.get_ref() as UnitFSM


func Enter() -> void:
	pass


func Exit() -> void:
	pass


func IsMoving() -> bool:
	return false


@abstract
func Action(snapshot: StageSnapshot, delta: float) -> void
