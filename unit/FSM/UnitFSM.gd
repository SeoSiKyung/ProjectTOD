class_name UnitFSM
extends Node

signal state_changed(previousState: BaseState, newState: BaseState)
signal skill_effect_committed(skillId: StringName, target: SkillTarget)

@export_range(0.0, 5.0) var attackWindupSeconds: float = 0.0
@export_range(0.0, 5.0) var attackRecoverySeconds: float = 0.0
@export var kitingEnabled: bool = false

const REPATH_DISTANCE: float = 8.0
const KITING_TOLERANCE: float = 2.0

enum OrderKind {
	STOP,
	MOVE,
	FOLLOW,
	ATTACK,
	ATTACK_MOVE,
	HOLD,
	SKILL,
}

class Order:
	var kind: OrderKind
	var target: Unit
	var destination: Vector2
	var skillId: StringName
	var skillTarget: SkillTarget
	var canExecute: Callable
	var skillRange: float
	var skillWindupSeconds: float
	var skillRecoverySeconds: float
	var skillCooldownSeconds: float

	func _init(pKind: OrderKind, pTarget: Unit = null, pDestination: Vector2 = Vector2.INF) -> void:
		kind = pKind
		target = pTarget
		destination = pDestination


class SkillConfig:
	var id: StringName
	var targetType: SkillTarget.TargetType
	var castRange: float
	var windupSeconds: float
	var recoverySeconds: float
	var cooldownSeconds: float
	var canExecute: Callable


var activeOrder: Order
var pendingOrder: Order

var currentState: BaseState
var nextState: BaseState

var _states: Dictionary[State, BaseState] = {}
var _currentStateId: State = State.IDLE
var _nextStateId: State = State.IDLE
var _unit: Unit
var _combatTarget: Unit
var _lastChaseDestination: Vector2 = Vector2.INF
var _stunTimeLeft: float = 0.0
var _attackCooldown: float = 0.0
var _skillCooldowns: Dictionary[StringName, float] = {}
var _skillSlots: Dictionary[int, SkillConfig] = {}
var _runtime: WeakRef
var _drivesCombat: bool = false
var _visibilityQuery: Callable
var _targetSelector: Callable
var _nextRepathFrame: int
var _moveOrderNeedsStart: bool = false


func Tick(snapshot: StageSnapshot, delta: float) -> void:
	_attackCooldown = maxf(0.0, _attackCooldown - delta)
	for skillId: StringName in _skillCooldowns.keys():
		var remaining: float = _skillCooldowns[skillId] - delta
		if remaining <= 0.0:
			_skillCooldowns.erase(skillId)
		else:
			_skillCooldowns[skillId] = remaining
	var appliedAtStart := nextState != null
	_ApplyPendingState()
	if currentState != null and nextState == null:
		currentState.Action(snapshot, delta)
	if not appliedAtStart:
		_ApplyPendingState()


func AdvanceStun(delta: float) -> void:
	_stunTimeLeft = maxf(_stunTimeLeft - delta, 0.0)
	if _stunTimeLeft == 0.0:
		_FinishStun.call_deferred()


func _SubmitOrder(order: Order) -> bool:
	var state := _GetStateIdForRequests()
	if state == State.DIE or not _IsValidOrder(order):
		return false
	if state == State.STUN or (state == State.SKILL_CAST and _currentStateId == State.SKILL_CAST):
		pendingOrder = order
		return true
	_BeginOrder(order)
	return true


func _BeginOrder(order: Order) -> void:
	_nextRepathFrame = 0
	_moveOrderNeedsStart = false
	activeOrder = order
	match order.kind:
		OrderKind.STOP:
			_EnterIdle()
		OrderKind.MOVE, OrderKind.ATTACK_MOVE:
			_SetCombatTarget(null)
			_moveOrderNeedsStart = true
			_ChangeState(State.MOVE, true)
		OrderKind.FOLLOW:
			_SetCombatTarget(null)
			_ChangeState(State.FOLLOW, true)
		OrderKind.ATTACK:
			if _currentStateId == State.ATTACK and _combatTarget == order.target:
				# 같은 표적을 직접 지정하면 진행 중인 공격 동작을 유지한다.
				attackReturnState = State.CHASE
				return
			_SetCombatTarget(order.target)
			_ChangeState(State.CHASE)
		OrderKind.HOLD:
			_SetCombatTarget(null)
			_ChangeState(State.HOLD)
		OrderKind.SKILL:
			_SetCombatTarget(null)
			_ChangeState(State.SKILL_APPROACH, true)


func _ResumeOrder() -> void:
	if activeOrder != null and _IsValidOrder(activeOrder):
		_BeginOrder(activeOrder)
	else:
		_EnterIdle()


func _RunPendingOrResumeOrder() -> void:
	var order := pendingOrder
	pendingOrder = null
	if order == null:
		_ResumeOrder()
	elif _IsValidOrder(order):
		_BeginOrder(order)
	else:
		_EnterIdle()


func _ResolveCombat(
	target: Unit, inAttackRange: bool, attackReady: bool, shouldKite: bool,
	finishedAttack: bool = false,
) -> void:
	if activeOrder != null and activeOrder.kind == OrderKind.ATTACK and target != activeOrder.target:
		if finishedAttack:
			if target == null:
				_EnterIdle()
			else:
				_ResumeOrder()
		return
	if not _IsValidTarget(target):
		_ResumeOrder()
		return

	var isHolding := activeOrder != null and activeOrder.kind == OrderKind.HOLD
	if isHolding and not inAttackRange:
		_SetCombatTarget(null)
		_ChangeState(State.HOLD)
		return

	var startsNewAttack := finishedAttack or _combatTarget != target
	_SetCombatTarget(target)
	if inAttackRange and attackReady:
		attackReturnState = _GetCombatReturnState()
		_ChangeState(State.ATTACK, startsNewAttack)
	elif not attackReady and shouldKite and not isHolding:
		_ChangeState(State.KITING)
	elif inAttackRange:
		_ChangeState(State.ATTACK_WAIT)
	else:
		_ChangeState(State.CHASE)


func _CanEvaluateCombat() -> bool:
	if _currentStateId in [State.DIE, State.STUN, State.SKILL_APPROACH, State.SKILL_CAST]:
		return false
	return activeOrder == null or activeOrder.kind in [OrderKind.HOLD, OrderKind.ATTACK, OrderKind.ATTACK_MOVE]


func _GetCombatReturnState() -> State:
	if activeOrder == null:
		return State.IDLE
	match activeOrder.kind:
		OrderKind.ATTACK:
			return State.CHASE
		OrderKind.ATTACK_MOVE:
			return State.ATTACK_MOVE
		OrderKind.HOLD:
			return State.HOLD
	return State.IDLE


func _FinishStun() -> void:
	if _currentStateId != State.STUN or _stunTimeLeft > 0.0:
		return
	if is_instance_valid(_unit):
		if pendingOrder != null:
			_unit.StopMovement()
		_unit.ResumeMovement()
	_RunPendingOrResumeOrder()


func _EnterIdle() -> void:
	activeOrder = null
	_moveOrderNeedsStart = false
	_SetCombatTarget(null)
	attackReturnState = State.IDLE
	_ChangeState(State.IDLE)


func _SetCombatTarget(target: Unit) -> void:
	if _combatTarget != target:
		_lastChaseDestination = Vector2.INF
		_nextRepathFrame = 0
	_combatTarget = target


func _ChangeState(state: State, reenter: bool = false) -> void:
	var instance: BaseState = _states.get(state)
	if instance == null:
		return
	if nextState != null:
		if _nextStateId == State.DIE and state != State.DIE:
			return
		if _nextStateId == State.STUN and state not in [State.STUN, State.DIE]:
			return
	if currentState == instance and not reenter:
		nextState = null
		return
	nextState = instance
	_nextStateId = state


func _ApplyPendingState() -> void:
	if nextState == null:
		return
	if _nextStateId == State.SKILL_CAST and not CanStartActiveSkill():
		nextState = null
		_EnterIdle()
		if nextState == null:
			return
	var previousState := currentState
	var instance := nextState
	var state := _nextStateId
	nextState = null
	if previousState != null:
		previousState.Exit()
	currentState = instance
	_currentStateId = state
	currentState.Enter()
	state_changed.emit(previousState, currentState)


func _GetStateIdForRequests() -> State:
	return _nextStateId if nextState != null else _currentStateId


func _IsValidOrder(order: Order) -> bool:
	if order.kind in [OrderKind.FOLLOW, OrderKind.ATTACK]:
		if not _IsValidTarget(order.target) or (_drivesCombat and not _IsVisible(order.target)):
			return false
	if order.kind == OrderKind.SKILL:
		if order.skillTarget.targetType == SkillTarget.TargetType.UNIT:
			if not _IsValidTarget(order.target, true) or not _IsVisible(order.target):
				return false
		if _skillCooldowns.has(order.skillId):
			return false
		if not order.canExecute.is_valid() or not order.canExecute.call():
			return false
	return true


func _IsValidTarget(target: Unit, allowSelf: bool = false) -> bool:
	return (
		is_instance_valid(target) and target.is_inside_tree() and not target.is_queued_for_deletion()
		and (allowSelf or target != _unit) and not target.IsDead()
		and (target.fsm == null or target.fsm.GetStateId() != State.DIE)
	)


# ======================================================================
enum State {
	IDLE,
	MOVE,
	FOLLOW,
	CHASE,
	ATTACK_MOVE, # 기존 API의 복귀 인자. 공격 이동 중 실제 이동 상태는 MOVE를 사용한다.
	ATTACK,
	STUN,
	DIE,
	HOLD,
	ATTACK_WAIT,
	SKILL_APPROACH,
	SKILL_CAST,
	KITING,
}

var attackReturnState: State = State.IDLE


func BindUnit(pUnit: Unit) -> void:
	_unit = pUnit
	if not _states.has(State.IDLE):
		RegisterState(State.IDLE, IdleState.new(pUnit, self))
		RegisterState(State.MOVE, MoveState.new(pUnit, self))
		RegisterState(State.FOLLOW, FollowState.new(pUnit, self))
		RegisterState(State.HOLD, HoldState.new(pUnit, self))
		RegisterState(State.CHASE, ChaseState.new(pUnit, self))
		RegisterState(State.ATTACK_WAIT, AttackWaitState.new(pUnit, self))
		RegisterState(State.ATTACK, AttackState.new(pUnit, self))
		RegisterState(State.SKILL_APPROACH, SkillApproachState.new(pUnit, self))
		RegisterState(State.SKILL_CAST, SkillCastState.new(pUnit, self))
		RegisterState(State.STUN, StunState.new(pUnit, self))
		RegisterState(State.DIE, DieState.new(pUnit, self))
		if pUnit is Enemy:
			RegisterState(State.KITING, KitingState.new(pUnit, self))
	if currentState == null:
		_ChangeState(State.IDLE)
		_ApplyPendingState()


func RegisterState(state: State, instance: BaseState) -> bool:
	if instance == null or _states.has(state) or _states.values().has(instance):
		return false
	_states[state] = instance
	return true


func GetStateId() -> State:
	return _currentStateId


func CanReceiveCommands() -> bool:
	return _GetStateIdForRequests() != State.DIE


func GetAttackTarget() -> Unit:
	return _combatTarget if _currentStateId == State.ATTACK else null


func RequestIdle() -> bool:
	return _SubmitOrder(Order.new(OrderKind.STOP))


func RequestMove(destination: Vector2 = Vector2.INF) -> bool:
	if destination != Vector2.INF and not destination.is_finite():
		return false
	return _SubmitOrder(Order.new(OrderKind.MOVE, null, destination))


func RequestFollow(target: Unit) -> bool:
	return _SubmitOrder(Order.new(OrderKind.FOLLOW, target))


func RequestChase(target: Unit) -> bool:
	return _SubmitOrder(Order.new(OrderKind.ATTACK, target))


func NeedsChaseRepath(destination: Vector2, repathDistance: float) -> bool:
	if _currentStateId != State.CHASE or not destination.is_finite() or repathDistance < 0.0:
		return false
	return (
		not _lastChaseDestination.is_finite()
		or _lastChaseDestination.distance_squared_to(destination) >= repathDistance * repathDistance
	)


func MarkChasePathIssued(destination: Vector2) -> void:
	if _GetStateIdForRequests() == State.CHASE and destination.is_finite():
		_lastChaseDestination = destination


func RequestAttackMove(destination: Vector2 = Vector2.INF) -> bool:
	if destination != Vector2.INF and not destination.is_finite():
		return false
	return _SubmitOrder(Order.new(OrderKind.ATTACK_MOVE, null, destination))


func RequestHold() -> bool:
	return _SubmitOrder(Order.new(OrderKind.HOLD))


func SetSkillSlot(slot: int, skill: SkillConfig) -> void:
	if slot < 0:
		return
	if skill == null:
		_skillSlots.erase(slot)
	else:
		_skillSlots[slot] = skill


func RequestSkillSlot(slot: int, targetWorld: Vector2, targetUnit: Unit = null) -> bool:
	var skill: SkillConfig = _skillSlots.get(slot)
	if skill == null:
		return false
	var target: SkillTarget
	match skill.targetType:
		SkillTarget.TargetType.SELF:
			target = SkillTarget.CreateSelf()
		SkillTarget.TargetType.UNIT:
			if not is_instance_valid(targetUnit):
				return false
			target = SkillTarget.CreateForUnit(targetUnit.unitId)
		SkillTarget.TargetType.POSITION:
			target = SkillTarget.CreateAtPosition(targetWorld)
		_:
			return false
	return RequestSkill(
		skill.id, target, skill.canExecute, targetUnit, skill.castRange,
		skill.windupSeconds, skill.recoverySeconds, skill.cooldownSeconds
	)


func RequestSkill(
	skillId: StringName,
	target: SkillTarget,
	canExecute: Callable,
	targetUnit: Unit = null,
	castRange: float = 0.0,
	windupSeconds: float = 0.0,
	recoverySeconds: float = 0.0,
	cooldownSeconds: float = 0.0,
) -> bool:
	if skillId == &"" or not is_instance_valid(target):
		return false
	if target.targetType == SkillTarget.TargetType.POSITION and not target.targetWorld.is_finite():
		return false
	if target.targetType == SkillTarget.TargetType.UNIT:
		if not is_instance_valid(targetUnit) or target.targetUnitId != targetUnit.unitId:
			return false

	var order := Order.new(OrderKind.SKILL, targetUnit)
	order.skillId = skillId
	order.skillTarget = target.Duplicate()
	order.canExecute = canExecute
	order.skillRange = maxf(0.0, castRange)
	order.skillWindupSeconds = maxf(0.0, windupSeconds)
	order.skillRecoverySeconds = maxf(0.0, recoverySeconds)
	order.skillCooldownSeconds = maxf(0.0, cooldownSeconds)
	return _SubmitOrder(order)


func RequestAttack(target: Unit, returnState: State = State.IDLE) -> bool:
	# 디펜스에서 기존 시스템이 사거리와 공격 진입 시점을 결정한다.
	if _GetStateIdForRequests() in [State.DIE, State.STUN, State.SKILL_CAST] or not _IsValidTarget(target):
		return false
	_SetCombatTarget(target)
	attackReturnState = returnState if returnState in [State.IDLE, State.CHASE, State.ATTACK_MOVE, State.HOLD] else State.IDLE
	_ChangeState(State.ATTACK)
	return true


func ReturnFromAttackOutOfRange() -> void:
	if _currentStateId != State.ATTACK:
		return
	match attackReturnState:
		State.CHASE:
			if _IsValidTarget(_combatTarget):
				_lastChaseDestination = Vector2.INF
				_ChangeState(State.CHASE)
				return
		State.HOLD:
			_SetCombatTarget(null)
			_ChangeState(State.HOLD)
			return
		State.ATTACK_MOVE:
			_ResumeOrder()
			return
	_EnterIdle()


func UpdateCombatDecision(
	target: Unit, inAttackRange: bool, attackReady: bool,
	shouldKite: bool = false, canInterruptAttack: bool = false,
) -> void:
	if not _CanEvaluateCombat():
		return
	if _currentStateId == State.ATTACK:
		if not canInterruptAttack or target == _combatTarget or not _IsValidTarget(target):
			return
	_ResolveCombat(target, inAttackRange, attackReady, shouldKite)


func NotifyAttackFinished(target: Unit, inAttackRange: bool, attackReady: bool, shouldKite: bool = false) -> void:
	if _currentStateId == State.ATTACK:
		_ResolveCombat(target, inAttackRange, attackReady, shouldKite, true)


func PrepareMoveOrder(snapshot: StageSnapshot) -> Order:
	if _currentStateId != State.MOVE or nextState != null or activeOrder == null:
		return null
	if activeOrder.kind == OrderKind.ATTACK_MOVE and EvaluateCombat(snapshot):
		return null
	if not _moveOrderNeedsStart:
		return null
	_moveOrderNeedsStart = false
	return activeOrder


func NotifyMoveFinished(snapshot: StageSnapshot) -> void:
	var moveState := currentState as MoveState
	if moveState == null or nextState != null or _moveOrderNeedsStart:
		return
	if activeOrder != null and activeOrder.kind == OrderKind.ATTACK_MOVE and EvaluateCombat(snapshot):
		return
	moveState.OnMovementFinished()


func NotifyTargetLost(target: Unit) -> void:
	if target == null or _currentStateId in [State.ATTACK, State.SKILL_CAST, State.STUN, State.DIE]:
		return
	if activeOrder != null and activeOrder.target == target:
		_EnterIdle()
	elif _combatTarget == target:
		_SetCombatTarget(null)
		_ResumeOrder()


func NotifySkillInRange() -> void:
	if _currentStateId != State.SKILL_APPROACH:
		return
	if activeOrder != null and _IsValidOrder(activeOrder):
		_ChangeState(State.SKILL_CAST)
	else:
		_EnterIdle()


func NotifySkillFinished() -> void:
	if _currentStateId == State.SKILL_CAST:
		activeOrder = null
		_RunPendingOrResumeOrder()


func ApplyStun(duration: float) -> void:
	var state := _GetStateIdForRequests()
	if state == State.DIE or not _states.has(State.STUN) or not is_finite(duration) or duration <= 0.0:
		return
	_stunTimeLeft = maxf(_stunTimeLeft, duration)
	if state == State.STUN:
		return
	if state == State.SKILL_CAST and _currentStateId == State.SKILL_CAST:
		activeOrder = null
	_SetCombatTarget(null)
	_ChangeState(State.STUN)


func Die() -> void:
	if _GetStateIdForRequests() == State.DIE or not _states.has(State.DIE):
		return
	activeOrder = null
	pendingOrder = null
	_stunTimeLeft = 0.0
	_SetCombatTarget(null)
	attackReturnState = State.IDLE
	if is_instance_valid(_unit):
		_unit.StopMovement()
	_ChangeState(State.DIE)


func ResetForReuse() -> void:
	nextState = null
	pendingOrder = null
	_stunTimeLeft = 0.0
	_lastChaseDestination = Vector2.INF
	_attackCooldown = 0.0
	_skillCooldowns.clear()
	_EnterIdle()


func BindRuntime(runtime: UnitRuntime, drivesCombat: bool = false) -> void:
	_runtime = weakref(runtime) if runtime != null else null
	_drivesCombat = drivesCombat


func SetCombatQueries(visibilityQuery: Callable, targetSelector: Callable = Callable()) -> void:
	_visibilityQuery = visibilityQuery
	_targetSelector = targetSelector


func DrivesCombat() -> bool:
	return _drivesCombat


func HasPendingTransition() -> bool:
	return nextState != null


func GetOrderTarget() -> Unit:
	return activeOrder.target if activeOrder != null and is_instance_valid(activeOrder.target) else null


func _GetRuntime() -> UnitRuntime:
	return _runtime.get_ref() as UnitRuntime if _runtime != null else null


func MoveTo(destination: Vector2) -> bool:
	var runtime := _GetRuntime()
	return runtime != null and runtime.QueueMove(_unit, destination)


func CanMove() -> bool:
	if currentState == null or not currentState.IsMoving():
		return false
	if nextState == null:
		return true
	# 이동 명령이 바뀌는 틱에는 새 경로가 준비되기 전까지 이전 경로를 쓰지 않는다.
	return nextState.IsMoving() and _currentStateId != State.MOVE and _nextStateId != State.MOVE


func TrackDestination(destination: Vector2, lastDestination: Vector2) -> Vector2:
	if not destination.is_finite():
		return lastDestination
	if lastDestination.is_finite() and lastDestination.distance_squared_to(destination) < REPATH_DISTANCE * REPATH_DISTANCE and _unit.IsMoving():
		return lastDestination
	var frame := Engine.get_physics_frames()
	if frame < _nextRepathFrame:
		return lastDestination
	_nextRepathFrame = frame + maxi(1, ceili(Engine.physics_ticks_per_second * 0.1))
	return destination if MoveTo(destination) else lastDestination


func _IsVisible(target: Unit) -> bool:
	if target == _unit:
		return true
	if _visibilityQuery.is_valid():
		return bool(_visibilityQuery.call(_unit, target))
	return target.is_visible_in_tree()


func IsVisibleTarget(target: Unit) -> bool:
	return _IsValidTarget(target) and _IsVisible(target)


func NotifyCurrentOrderTargetLost() -> void:
	_EnterIdle()


func _GetAttackRange() -> float:
	return float(_unit.GetStat(CharacterStats.Type.ATK_RANGE))


func _DistanceSquared(snapshot: StageSnapshot, target: Unit) -> float:
	var extent := float(snapshot.GetHalfSize(target.unitId) + snapshot.GetHalfSize(_unit.unitId))
	return _GetFootprintDistanceSquared(snapshot.GetPosition(_unit.unitId), snapshot.GetPosition(target.unitId), extent)


func _GetFootprintDistanceSquared(first: Vector2, second: Vector2, extent: float) -> float:
	var delta := (second - first).abs()
	return Vector2(maxf(delta.x - extent, 0.0), maxf(delta.y - extent, 0.0)).length_squared()


func IsInRange(snapshot: StageSnapshot, target: Unit, distance: float) -> bool:
	return (
		snapshot.HasUnit(_unit.unitId) and is_instance_valid(target) and snapshot.HasUnit(target.unitId)
		and _DistanceSquared(snapshot, target) <= distance * distance
	)


func _CanTarget(snapshot: StageSnapshot, target: Unit, distance: float) -> bool:
	if not IsVisibleTarget(target) or not snapshot.HasUnit(target.unitId):
		return false
	if _unit.faction == Faction.Type.NONE or target.faction == Faction.Type.NONE or _unit.faction == target.faction:
		return false
	return distance < 0.0 or IsInRange(snapshot, target, distance)


func _SelectTarget(snapshot: StageSnapshot) -> Unit:
	var runtime := _GetRuntime()
	if runtime == null or not snapshot.HasUnit(_unit.unitId) or not _unit.HasCharacterStats():
		return null
	if activeOrder != null and activeOrder.kind == OrderKind.ATTACK:
		return activeOrder.target if _CanTarget(snapshot, activeOrder.target, -1.0) else null

	var isHolding := activeOrder != null and activeOrder.kind == OrderKind.HOLD
	var radius := _GetAttackRange() if isHolding else float(_unit.GetStat(CharacterStats.Type.ACQUISITION_RANGE))
	if _targetSelector.is_valid():
		var chosen := _targetSelector.call(_unit, snapshot, radius) as Unit
		return chosen if _CanTarget(snapshot, chosen, radius) else null

	var best: Unit
	var bestDistance := INF
	# 아군의 Idle 자동 교전은 이미 고른 표적이 보이면 인식 거리 밖에서도 유지한다.
	if activeOrder == null and not (_unit is Enemy) and _CanTarget(snapshot, _combatTarget, -1.0):
		best = _combatTarget
		bestDistance = _DistanceSquared(snapshot, best)
	for unitId: int in snapshot.GetUnitIds():
		var candidate := runtime.GetUnit(unitId)
		if not _CanTarget(snapshot, candidate, radius):
			continue
		var distance := _DistanceSquared(snapshot, candidate)
		if distance < bestDistance or (distance == bestDistance and best != null and unitId < best.unitId):
			best = candidate
			bestDistance = distance
	return best


func _ShouldKite() -> bool:
	return kitingEnabled and _states.has(State.KITING)


func EvaluateCombat(snapshot: StageSnapshot) -> bool:
	if not _drivesCombat or not _CanEvaluateCombat():
		return false
	var target := _SelectTarget(snapshot)
	if target == null:
		if _currentStateId in [State.CHASE, State.ATTACK_WAIT, State.KITING]:
			_SetCombatTarget(null)
			if activeOrder != null and activeOrder.kind == OrderKind.ATTACK:
				_EnterIdle()
			else:
				_ResumeOrder()
		return false
	UpdateCombatDecision(target, IsInRange(snapshot, target, _GetAttackRange()), _attackCooldown <= 0.0, _ShouldKite(), _unit is Enemy)
	return true


func UpdateChase(snapshot: StageSnapshot) -> void:
	if not _drivesCombat or not EvaluateCombat(snapshot) or HasPendingTransition():
		return
	if IsVisibleTarget(_combatTarget):
		_lastChaseDestination = TrackDestination(_combatTarget.global_position, _lastChaseDestination)


func GetKitingDestination(snapshot: StageSnapshot) -> Vector2:
	if not IsVisibleTarget(_combatTarget):
		return Vector2.INF
	var origin := snapshot.GetPosition(_unit.unitId)
	var targetPosition := snapshot.GetPosition(_combatTarget.unitId)
	var away := targetPosition.direction_to(origin)
	if away.is_zero_approx():
		away = Vector2.RIGHT
	var attackRange := _GetAttackRange()
	var extent := float(snapshot.GetHalfSize(_unit.unitId) + snapshot.GetHalfSize(_combatTarget.unitId))
	var currentDistance := sqrt(_GetFootprintDistanceSquared(origin, targetPosition, extent))
	if absf(currentDistance - attackRange) <= KITING_TOLERANCE:
		return Vector2.INF

	var runtime := _GetRuntime()
	if runtime == null:
		return Vector2.INF
	# 최대 사거리 지점에 직접 갈 수 없으면 양옆의 후보를 확인한다.
	var best := Vector2.INF
	var bestError := absf(currentDistance - attackRange)
	for angle: float in [0.0, PI / 4.0, -PI / 4.0, PI / 2.0, -PI / 2.0]:
		var direction := away.rotated(angle)
		var low := attackRange
		var high := attackRange + extent * sqrt(2.0)
		for step: int in range(8):
			var middle := (low + high) * 0.5
			var distanceSquared := _GetFootprintDistanceSquared(direction * middle, Vector2.ZERO, extent)
			if distanceSquared <= attackRange * attackRange:
				low = middle
			else:
				high = middle
		var candidate := targetPosition + direction * low
		var reachable := runtime.GetReachableDestination(_unit, candidate)
		if not reachable.is_finite():
			continue
		var error := absf(sqrt(_GetFootprintDistanceSquared(reachable, targetPosition, extent)) - attackRange)
		if error < bestError:
			best = reachable
			bestError = error
	return best


func CommitAttack(target: Unit) -> void:
	var interval := _unit.GetStat(CharacterStats.Type.ATTACK_INTERVAL_FRAMES)
	_attackCooldown = maxf(0.0, float(interval) / float(Engine.physics_ticks_per_second))
	var runtime := _GetRuntime()
	if runtime != null and _IsValidTarget(target):
		runtime.QueueHealthChange(target, -_unit.CalculateDamage(target))


func CompleteAttack(snapshot: StageSnapshot) -> void:
	var target := _SelectTarget(snapshot)
	NotifyAttackFinished(target, IsInRange(snapshot, target, _GetAttackRange()), _attackCooldown <= 0.0, _ShouldKite())


func CanStartActiveSkill() -> bool:
	return activeOrder != null and activeOrder.kind == OrderKind.SKILL and _IsValidOrder(activeOrder)


func GetActiveSkillDestination() -> Vector2:
	match activeOrder.skillTarget.targetType:
		SkillTarget.TargetType.UNIT:
			return activeOrder.target.global_position
		SkillTarget.TargetType.POSITION:
			return activeOrder.skillTarget.targetWorld
	return _unit.global_position


func IsActiveSkillInRange(snapshot: StageSnapshot) -> bool:
	match activeOrder.skillTarget.targetType:
		SkillTarget.TargetType.UNIT:
			return IsInRange(snapshot, activeOrder.target, activeOrder.skillRange)
		SkillTarget.TargetType.POSITION:
			return _unit.global_position.distance_squared_to(activeOrder.skillTarget.targetWorld) <= activeOrder.skillRange * activeOrder.skillRange
	return true


func StartSkillCooldown(order: Order) -> void:
	if order.skillCooldownSeconds > 0.0:
		_skillCooldowns[order.skillId] = order.skillCooldownSeconds


func CommitSkill(order: Order) -> void:
	if order.skillTarget.targetType == SkillTarget.TargetType.UNIT and not _IsValidTarget(order.target, true):
		return
	var runtime := _GetRuntime()
	if runtime != null:
		runtime.QueueSkillEffect(_EmitSkillEffect.bind(order.skillId, order.skillTarget.Duplicate()))


func _EmitSkillEffect(skillId: StringName, target: SkillTarget) -> void:
	skill_effect_committed.emit(skillId, target)
