class_name CommandController
extends Node

enum CommandMode {
	SMART,
	MOVE,
	ATTACK,
	SKILL,
}

signal commandModeChanged(mode: CommandMode)
signal followCommandIssued(units, target)
signal chaseCommandIssued(units, target)
signal attackMoveCommandIssued(units, targetWorld)
signal skillCommandIssued(units, targetWorld, targetUnit, skillSlot)

@export var offenseSceneManager: OffenseSceneManager
@export var selectController: SelectController
@export var moveClickEffectScene: PackedScene

var commandMode: CommandMode = CommandMode.SMART
var activeSkillSlot: int = 0



func _ready() -> void:
	var parent: Node = get_parent()

	if parent != null:
		if offenseSceneManager == null:
			if parent is OffenseSceneManager:
				offenseSceneManager = parent as OffenseSceneManager
			else:
				var sceneManagerNode: Node = parent.get_node_or_null("OffenseSceneManager")

				if sceneManagerNode is OffenseSceneManager:
					offenseSceneManager = sceneManagerNode as OffenseSceneManager

		if selectController == null:
			var selectNode: Node = parent.get_node_or_null("SelectController")

			if selectNode is SelectController:
				selectController = selectNode as SelectController

	if selectController != null:
		if not selectController.selection_changed.is_connected(_OnSelectionChanged):
			selectController.selection_changed.connect(_OnSelectionChanged)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey:
		_HandleKeyInput(event as InputEventKey)
		return

	if event is InputEventMouseButton:
		_HandleMouseInput(event as InputEventMouseButton)


func GetCommandMode() -> CommandMode:
	return commandMode


func IsTargetingCommand() -> bool:
	return commandMode != CommandMode.SMART


func BeginMoveCommand() -> bool:
	return _BeginTargetingMode(CommandMode.MOVE)


func BeginAttackCommand() -> bool:
	return _BeginTargetingMode(CommandMode.ATTACK)


func BeginSkillCommand(skillSlot: int = 0) -> bool:
	if not _HasCommandableSelection():
		return false

	activeSkillSlot = maxi(skillSlot, 0)
	_SetCommandMode(CommandMode.SKILL)
	return true


func CancelTargetingCommand() -> void:
	activeSkillSlot = 0
	_SetCommandMode(CommandMode.SMART)


func IssueSmartCommandAt(targetWorld: Vector2) -> bool:
	if selectController == null:
		return false

	var clickedUnit: Unit = selectController.GetUnitAtWorldPosition(targetWorld)

	if clickedUnit != null:
		if _IsFriendlyTarget(clickedUnit):
			return IssueFollowCommand(clickedUnit)

		if _IsHostileTarget(clickedUnit):
			return IssueChaseCommand(clickedUnit)

		return false

	return IssueMoveCommand(targetWorld) >= 0


func IssueMoveCommand(targetWorld: Vector2) -> int:
	var accepted: int = 0
	for unit: Unit in _GetCommandableSelectedUnits():
		if unit.fsm.RequestMove(targetWorld):
			accepted += 1
	if accepted == 0:
		return -1
	_ShowMoveClickEffect(targetWorld)
	return accepted


func IssueStopCommand() -> int:
	CancelTargetingCommand()
	var accepted: int = 0
	for unit: Unit in _GetCommandableSelectedUnits():
		if unit.fsm.RequestIdle():
			accepted += 1
	return accepted if accepted > 0 else -1


func IssueHoldCommand() -> bool:
	CancelTargetingCommand()
	var accepted: bool = false
	for unit: Unit in _GetCommandableSelectedUnits():
		if unit.fsm.RequestHold():
			accepted = true
	return accepted


func IssueFollowCommand(target: Unit) -> bool:
	if not _IsValidUnitTarget(target):
		return false
	var acceptedUnits: Array[Unit] = []
	for unit: Unit in _GetCommandableSelectedUnits():
		if unit.fsm.RequestFollow(target):
			acceptedUnits.append(unit)
	if acceptedUnits.is_empty():
		return false
	followCommandIssued.emit(acceptedUnits, target)
	return true


func IssueChaseCommand(target: Unit) -> bool:
	if not _IsHostileTarget(target):
		return false
	var acceptedUnits: Array[Unit] = []
	for unit: Unit in _GetCommandableSelectedUnits():
		if unit.fsm.RequestChase(target):
			acceptedUnits.append(unit)
	if acceptedUnits.is_empty():
		return false
	chaseCommandIssued.emit(acceptedUnits, target)
	return true


func IssueAttackCommand(target: Unit) -> bool:
	return IssueChaseCommand(target)


func IssueAttackMoveCommand(targetWorld: Vector2) -> bool:
	var acceptedUnits: Array[Unit] = []
	for unit: Unit in _GetCommandableSelectedUnits():
		if unit.fsm.RequestAttackMove(targetWorld):
			acceptedUnits.append(unit)
	if acceptedUnits.is_empty():
		return false
	_ShowMoveClickEffect(targetWorld)
	attackMoveCommandIssued.emit(acceptedUnits, targetWorld)
	return true


func IssueSkillCommand(targetWorld: Vector2, targetUnit: Unit = null) -> bool:
	var acceptedUnits: Array[Unit] = []
	for unit: Unit in _GetCommandableSelectedUnits():
		if unit.fsm.RequestSkillSlot(activeSkillSlot, targetWorld, targetUnit):
			acceptedUnits.append(unit)
	if acceptedUnits.is_empty():
		return false
	skillCommandIssued.emit(acceptedUnits, targetWorld, targetUnit, activeSkillSlot)
	return true


func _HandleKeyInput(keyEvent: InputEventKey) -> void:
	if not keyEvent.pressed:
		return

	if keyEvent.echo:
		return

	if _IsCancelKey(keyEvent):
		if not IsTargetingCommand():
			return

		CancelTargetingCommand()
		get_viewport().set_input_as_handled()
		return

	if _IsStopKey(keyEvent):
		if IssueStopCommand() < 0:
			return

		get_viewport().set_input_as_handled()
		return

	if _MatchesKey(keyEvent, KEY_H) and IssueHoldCommand():
		get_viewport().set_input_as_handled()
		return

	if _IsMoveKey(keyEvent):
		if not BeginMoveCommand():
			return

		get_viewport().set_input_as_handled()
		return

	if _IsAttackKey(keyEvent):
		if not BeginAttackCommand():
			return

		get_viewport().set_input_as_handled()
		return

	if _IsSkillKey(keyEvent):
		if not BeginSkillCommand():
			return

		get_viewport().set_input_as_handled()


func _HandleMouseInput(mouseEvent: InputEventMouseButton) -> void:
	if not mouseEvent.pressed:
		return

	if mouseEvent.button_index == MOUSE_BUTTON_RIGHT:
		if IsTargetingCommand():
			CancelTargetingCommand()
			get_viewport().set_input_as_handled()
			return

		var smartTargetWorld: Vector2 = _ScreenToWorld(mouseEvent.position)

		if not IssueSmartCommandAt(smartTargetWorld):
			return

		get_viewport().set_input_as_handled()
		return

	if mouseEvent.button_index != MOUSE_BUTTON_LEFT:
		return

	if not IsTargetingCommand():
		return

	var targetWorld: Vector2 = _ScreenToWorld(mouseEvent.position)
	var targetUnit: Unit = null

	if selectController != null:
		targetUnit = selectController.GetUnitAtWorldPosition(targetWorld)

	var commandSucceeded: bool = false

	match commandMode:
		CommandMode.MOVE:
			if targetUnit != null:
				commandSucceeded = IssueFollowCommand(targetUnit)
			else:
				commandSucceeded = IssueMoveCommand(targetWorld) >= 0

		CommandMode.ATTACK:
			if _IsHostileTarget(targetUnit):
				commandSucceeded = IssueChaseCommand(targetUnit)
			else:
				commandSucceeded = IssueAttackMoveCommand(targetWorld)

		CommandMode.SKILL:
			commandSucceeded = IssueSkillCommand(targetWorld, targetUnit)

	if not commandSucceeded:
		return

	CancelTargetingCommand()
	get_viewport().set_input_as_handled()


func _BeginTargetingMode(mode: CommandMode) -> bool:
	if not _HasCommandableSelection():
		return false

	activeSkillSlot = 0
	_SetCommandMode(mode)
	return true


func _SetCommandMode(mode: CommandMode) -> void:
	if commandMode == mode:
		return

	commandMode = mode
	commandModeChanged.emit(commandMode)


func _HasCommandableSelection() -> bool:
	return not _GetCommandableSelectedUnits().is_empty()


func _GetCommandableSelectedUnits() -> Array[Unit]:
	var result: Array[Unit] = []

	if selectController == null:
		return result

	for unit: Unit in selectController.GetSelectedControllableUnits():
		if unit == null:
			continue

		if not is_instance_valid(unit):
			continue

		if not unit.CanReceiveCommands():
			continue

		result.append(unit)

	return result


func _IsValidUnitTarget(target: Unit) -> bool:
	if target == null:
		return false

	if not is_instance_valid(target):
		return false

	if not target.is_inside_tree():
		return false

	if target.fsm != null:
		if target.fsm.GetStateId() == UnitFSM.State.DIE:
			return false

	return true


func _IsFriendlyTarget(target: Unit) -> bool:
	return _IsValidUnitTarget(target) and (
		target.faction == Faction.Type.ALLY
		or (target.faction == Faction.Type.NONE and not target.HasCharacterStats() and target.playerControllable)
	)


func _IsHostileTarget(target: Unit) -> bool:
	return _IsValidUnitTarget(target) and (
		target.faction == Faction.Type.ENEMY
		or (target.faction == Faction.Type.NONE and not target.HasCharacterStats() and not target.playerControllable)
	)


func _OnSelectionChanged(_selectedUnits: Variant) -> void:
	if _HasCommandableSelection():
		return

	CancelTargetingCommand()


func _IsMoveKey(event: InputEventKey) -> bool:
	return _MatchesKey(event, KEY_M)


func _IsStopKey(event: InputEventKey) -> bool:
	return _MatchesKey(event, KEY_S)


func _IsAttackKey(event: InputEventKey) -> bool:
	return _MatchesKey(event, KEY_A)


func _IsSkillKey(event: InputEventKey) -> bool:
	return _MatchesKey(event, KEY_Q)


func _IsCancelKey(event: InputEventKey) -> bool:
	return _MatchesKey(event, KEY_ESCAPE)


func _MatchesKey(event: InputEventKey, key: int) -> bool:
	return event.keycode == key or event.physical_keycode == key


func _ShowMoveClickEffect(targetWorld: Vector2) -> void:
	if moveClickEffectScene == null:
		return

	var node: Node = moveClickEffectScene.instantiate()

	if not node is Node2D:
		node.queue_free()
		return

	var effect: Node2D = node as Node2D
	var scene: Node = get_tree().current_scene

	if scene == null:
		effect.queue_free()
		return

	scene.add_child(effect)
	effect.global_position = targetWorld


func _ScreenToWorld(screenPosition: Vector2) -> Vector2:
	return get_viewport().get_canvas_transform().affine_inverse() * screenPosition
