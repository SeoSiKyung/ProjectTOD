class_name CollisionResolver
extends RefCounted

const MIN_SPEED_RATIO: float = 0.10
const EPSILON: float = 0.00001
const INVALID_UNIT_ID: int = -1
const YIELD_CLEARANCE: float = 0.1
const YIELD_RETRY_TICKS: int = 12
const YIELD_MAX_TICKS: int = 90
const QUEUE_RETRY_TICKS: int = 2
const QUEUE_ALIGNMENT: float = 0.875
const YIELD_DIRECTIONS: Array[Vector2] = [
	Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN,
	Vector2(-1, -1), Vector2(1, -1), Vector2(-1, 1), Vector2(1, 1),
]

enum VisitState {
	UNVISITED,
	VISITING,
	DONE,
}


class MoveCandidate:
	var direction: Vector2
	var distance: float
	var staticDistance: float = -1.0


class ResolveFrame:
	var data: CollisionGroup.AgentData
	var candidates: Array[MoveCandidate] = []
	var candidateIndex: int = 0
	var isDetouring: bool = false
	var suspendedTravel: MovementCollisionQuery.TravelQuery
	var queueWait: QueueWait


class QueueWait:
	var unitRevision: int
	var stepDistance: float
	var direction: Vector2
	var blocker: MovementAgent
	var blockerPosition: Vector2
	var blockerRevision: int
	var retryTick: int


class BlockedPair:
	var first: CollisionGroup.AgentData
	var second: CollisionGroup.AgentData
	var firstDirection: Vector2
	var secondDirection: Vector2


class BlockedPairWait:
	var key: Vector2i
	var first: QueueWait
	var second: QueueWait


class YieldPlan:
	var passingAgent: MovementAgent
	var yieldingAgent: MovementAgent
	var passingRevision: int
	var yieldingRevision: int
	var passingStart: Vector2
	var yieldingStart: Vector2
	var target: Vector2
	var expiresAt: int


var lastError: String = ""
var _query: MovementCollisionQuery
var _avoidance: MovementAvoidancePlanner
var _group: CollisionGroup
var _states: Dictionary[int, int] = { }
var _stack: Array[ResolveFrame] = []
var _occupancy: StageSnapshot
var _reservationRevision: int = 0
var _profileMetrics: MovementProfileMetrics
var _blockedPairs: Dictionary[int, BlockedPair] = {}
var _yieldPlans: Array[YieldPlan] = []
var _retryAt: Dictionary[Vector2i, int] = {}
var _tickNumber: int = 0
var _queueWaitEnabled: bool
var _dynamicRepathEnabled: bool
var _queueWaits: Dictionary[int, QueueWait] = {}
var _blockedPairWaits: Dictionary[int, BlockedPairWait] = {}
var _primaryDirections: Dictionary[int, Vector2] = {}


func _init(
	navigationService: NavigationService,
	queueWaitEnabled: bool = false,
	dynamicRepathEnabled: bool = false,
) -> void:
	_query = MovementCollisionQuery.new(navigationService)
	_avoidance = MovementAvoidancePlanner.new(navigationService)
	_queueWaitEnabled = queueWaitEnabled
	_dynamicRepathEnabled = dynamicRepathEnabled


func SetProfileMetrics(metrics: MovementProfileMetrics) -> void:
	_profileMetrics = metrics


func SetRepath(agent: MovementAgent, path: PackedVector2Array) -> void:
	_avoidance.SetRepath(agent, path)


func ForgetQueueWait(unitId: int) -> void:
	_queueWaits.erase(unitId)
	_ClearBlockedPairWait(unitId)


func Resolve(group: CollisionGroup, occupancy: StageSnapshot) -> bool:
	lastError = ""
	if not _BeginReservations(group, occupancy):
		return false
	_query.BeginStaticTravelTick()
	_avoidance.BeginTick(group)
	_ApplyYieldPlans()
	for data: CollisionGroup.AgentData in group.agents:
		if _states.get(data.unitId, VisitState.UNVISITED) == VisitState.DONE:
			continue
		_PushAgent(data)
		_ResolveStack()
	_PlanYields()
	return true


func _BeginReservations(group: CollisionGroup, occupancy: StageSnapshot) -> bool:
	if occupancy == null or occupancy.GetUnitCount() != group.agents.size():
		lastError = "충돌 인덱스와 이동 틱의 유닛 수가 다릅니다."
		return false
	_group = group
	_occupancy = occupancy
	_states.clear()
	_stack.clear()
	_blockedPairs.clear()
	_primaryDirections.clear()
	_tickNumber += 1
	_reservationRevision += 1
	return true


func _ResolveStack() -> void:
	while not _stack.is_empty():
		var frame: ResolveFrame = _stack.back()
		if frame.candidateIndex >= frame.candidates.size():
			if _profileMetrics != null and frame.data.desiredPosition != frame.data.startPosition:
				_profileMetrics.stalledAgentTicks += 1
			if frame.queueWait != null:
				_queueWaits[frame.data.unitId] = frame.queueWait
			_ReservePosition(frame.data, frame.data.startPosition)
			_stack.pop_back()
			continue
		var candidate: MoveCandidate = frame.candidates[frame.candidateIndex]
		_PrepareStaticDistance(frame.data, candidate)
		if _profileMetrics != null:
			_profileMetrics.collisionCandidateQueries += 1
			if frame.candidateIndex > 0:
				_profileMetrics.alternateCandidateQueries += 1
		var travel: MovementCollisionQuery.TravelQuery = frame.suspendedTravel
		if travel == null or travel.reservationRevision != _reservationRevision:
			travel = _query.QueryTravel(
				frame.data,
				candidate.direction,
				candidate.staticDistance,
				_occupancy,
				_reservationRevision,
			)
		if (
			_profileMetrics != null and not travel.blockerIds.is_empty()
			and travel.distance + EPSILON < candidate.staticDistance
		):
			_profileMetrics.dynamicBlockedCandidates += 1
		var blockerId: int = _FindUnvisitedBlocker(travel.blockerIds)
		if blockerId != INVALID_UNIT_ID:
			_query.PreserveTravelNeighbors(travel)
			frame.suspendedTravel = travel
			_PushAgent(_group.GetAgent(blockerId))
			continue
		frame.suspendedTravel = null
		if _TryReserveCandidate(frame.data, candidate, travel):
			if not frame.isDetouring and frame.candidateIndex > 0:
				frame.data.agent.OnAxisAvoidanceReserved()
			_stack.pop_back()
		else:
			if _dynamicRepathEnabled and frame.data.blockingUnitId == INVALID_UNIT_ID:
				frame.data.blockingUnitId = _FindContactBlocker(frame.data, candidate, travel)
			_RecordBlockedPair(frame, candidate.direction, travel)
			if _TryUpdateDetour(frame, candidate, travel.blockerIds):
				continue
			if _queueWaitEnabled and frame.candidateIndex == 0:
				frame.queueWait = _FindQueueWait(frame.data, candidate, travel)
			frame.candidateIndex += 1


func _FindContactBlocker(
	data: CollisionGroup.AgentData, candidate: MoveCandidate, travel: MovementCollisionQuery.TravelQuery,
) -> int:
	if travel.distance + EPSILON >= candidate.staticDistance:
		return INVALID_UNIT_ID
	for unitId: int in travel.blockerIds:
		var blocker: CollisionGroup.AgentData = _group.GetAgent(unitId)
		if blocker == null:
			continue
		var distance: float = MovementCollisionQuery.FirstContactDistance(
			data.startPosition, candidate.direction, blocker.nextPosition, float(data.halfSize + blocker.halfSize),
		)
		if distance <= travel.distance + EPSILON:
			return unitId
	return INVALID_UNIT_ID


func _FindQueueWait(
	data: CollisionGroup.AgentData, candidate: MoveCandidate, travel: MovementCollisionQuery.TravelQuery,
) -> QueueWait:
	if travel.distance + EPSILON >= candidate.staticDistance:
		return null
	for id: int in travel.blockerIds:
		if _states.get(id, VisitState.UNVISITED) != VisitState.DONE:
			continue
		var blocker: CollisionGroup.AgentData = _group.GetAgent(id)
		var direction: Vector2 = _primaryDirections.get(id, Vector2.ZERO)
		if (
			not blocker.canMove or blocker.startPosition != blocker.nextPosition
			or candidate.direction.dot(direction) < QUEUE_ALIGNMENT
		):
			continue
		if candidate.direction.dot(blocker.nextPosition - data.startPosition) <= 0.0:
			continue
		var contact: float = MovementCollisionQuery.FirstContactDistance(
			data.startPosition, candidate.direction, blocker.nextPosition, float(data.halfSize + blocker.halfSize),
		)
		if contact > travel.distance + EPSILON:
			continue
		return _MakeBlockedWait(data, blocker, candidate.direction, _tickNumber + QUEUE_RETRY_TICKS)
	return null


func _TryWaitInQueue(data: CollisionGroup.AgentData) -> bool:
	var wait: QueueWait = _queueWaits.get(data.unitId)
	if wait == null:
		return false
	var blocker: CollisionGroup.AgentData = _group.GetAgent(wait.blocker.unitId)
	if (
		not data.canMove or data.agent.movementRevision != wait.unitRevision
		or data.maxStepDistance != wait.stepDistance or _tickNumber >= wait.retryTick
		or blocker == null or blocker.agent != wait.blocker or not blocker.canMove
		or blocker.agent.movementRevision != wait.blockerRevision or blocker.nextPosition != wait.blockerPosition
		or _states.get(blocker.unitId, VisitState.UNVISITED) != VisitState.DONE
		or wait.direction.dot(_primaryDirections.get(blocker.unitId, Vector2.ZERO)) < QUEUE_ALIGNMENT
	):
		_queueWaits.erase(data.unitId)
		return false
	if not _stack.is_empty():
		var parent: ResolveFrame = _stack.back()
		if parent.candidates[parent.candidateIndex].direction.dot(wait.direction) < QUEUE_ALIGNMENT:
			# Let a crossing or head-on dependency reach normal collision and yield handling.
			_queueWaits.erase(data.unitId)
			return false
	_primaryDirections[data.unitId] = wait.direction
	data.blockingUnitId = blocker.unitId
	if _profileMetrics != null:
		_profileMetrics.stalledAgentTicks += 1
	_ReservePosition(data, data.startPosition)
	return true


func _RecordBlockedPair(
	frame: ResolveFrame, direction: Vector2, travel: MovementCollisionQuery.TravelQuery,
) -> void:
	if _stack.size() < 2 or travel.blockerIds.is_empty():
		return
	# The parent was waiting for this frame to resolve its candidate.
	var parent: ResolveFrame = _stack[_stack.size() - 2]
	if not travel.blockerIds.has(parent.data.unitId) or _blockedPairs.has(parent.data.unitId):
		return
	var contact: float = MovementCollisionQuery.FirstContactDistance(
		frame.data.startPosition,
		direction,
		parent.data.startPosition,
		float(frame.data.halfSize + parent.data.halfSize),
	)
	if contact > travel.distance + EPSILON:
		return
	var pair := BlockedPair.new()
	pair.first = parent.data
	pair.second = frame.data
	pair.firstDirection = parent.candidates[parent.candidateIndex].direction
	pair.secondDirection = direction
	_blockedPairs[parent.data.unitId] = pair


func _PlanYields() -> void:
	for key: Vector2i in _retryAt.keys():
		if _retryAt[key] <= _tickNumber:
			_retryAt.erase(key)
	if _blockedPairs.is_empty():
		return
	var assigned: Dictionary[int, bool] = {}
	for plan: YieldPlan in _yieldPlans:
		assigned[plan.passingAgent.unitId] = true
		assigned[plan.yieldingAgent.unitId] = true
	for pair: BlockedPair in _blockedPairs.values():
		var first: CollisionGroup.AgentData = pair.first
		var second: CollisionGroup.AgentData = pair.second
		if (
			first.startPosition != first.nextPosition or second.startPosition != second.nextPosition
			or assigned.has(first.unitId) or assigned.has(second.unitId)
		):
			continue
		_queueWaits.erase(first.unitId)
		_queueWaits.erase(second.unitId)
		var key := Vector2i(mini(first.unitId, second.unitId), maxi(first.unitId, second.unitId))
		if _retryAt.has(key):
			continue
		var plan := _FindYieldPlan(first, pair.firstDirection, second)
		if plan == null:
			plan = _FindYieldPlan(second, pair.secondDirection, first)
		if plan == null:
			_retryAt[key] = _tickNumber + YIELD_RETRY_TICKS
			if _queueWaitEnabled and first.canMove and second.canMove:
				_WaitForBlockedPair(key, pair)
			continue
		_ClearBlockedPairWait(first.unitId)
		_ClearBlockedPairWait(second.unitId)
		assigned[first.unitId] = true
		assigned[second.unitId] = true
		first.hasYieldPlan = true
		second.hasYieldPlan = true
		_yieldPlans.append(plan)


func _WaitForBlockedPair(key: Vector2i, pair: BlockedPair) -> void:
	if _blockedPairWaits.has(pair.first.unitId) or _blockedPairWaits.has(pair.second.unitId):
		return
	var wait := BlockedPairWait.new()
	wait.key = key
	wait.first = _MakeBlockedWait(pair.first, pair.second, pair.firstDirection, _retryAt[key])
	wait.second = _MakeBlockedWait(pair.second, pair.first, pair.secondDirection, _retryAt[key])
	_blockedPairWaits[pair.first.unitId] = wait
	_blockedPairWaits[pair.second.unitId] = wait


func _MakeBlockedWait(
	data: CollisionGroup.AgentData, blocker: CollisionGroup.AgentData, direction: Vector2, retryTick: int,
) -> QueueWait:
	var wait := QueueWait.new()
	wait.unitRevision = data.agent.movementRevision
	wait.stepDistance = data.maxStepDistance
	wait.direction = direction
	wait.blocker = blocker.agent
	wait.blockerPosition = blocker.nextPosition
	wait.blockerRevision = blocker.agent.movementRevision
	wait.retryTick = retryTick
	return wait


func _ClearBlockedPairWait(unitId: int) -> void:
	var wait: BlockedPairWait = _blockedPairWaits.get(unitId)
	if wait == null:
		return
	_blockedPairWaits.erase(wait.key.x)
	_blockedPairWaits.erase(wait.key.y)
	_retryAt.erase(wait.key)


func _TryWaitForBlockedPair(data: CollisionGroup.AgentData) -> bool:
	var wait: BlockedPairWait = _blockedPairWaits.get(data.unitId)
	if wait == null:
		return false
	var first: CollisionGroup.AgentData = _group.GetAgent(wait.second.blocker.unitId)
	var second: CollisionGroup.AgentData = _group.GetAgent(wait.first.blocker.unitId)
	if (
		_tickNumber >= wait.first.retryTick
		or not _MatchesBlockedWait(first, wait.first, wait.second)
		or not _MatchesBlockedWait(second, wait.second, wait.first)
	):
		_ClearBlockedPairWait(data.unitId)
		return false
	var ownWait: QueueWait = wait.first if data == first else wait.second
	# An unrelated dependency must be able to report a new crossing or head-on pair.
	if not _stack.is_empty() and _stack.back().data.unitId != ownWait.blocker.unitId:
		return false
	_primaryDirections[data.unitId] = ownWait.direction
	data.blockingUnitId = ownWait.blocker.unitId
	if _profileMetrics != null:
		_profileMetrics.stalledAgentTicks += 1
	_ReservePosition(data, data.startPosition)
	return true


func _MatchesBlockedWait(data: CollisionGroup.AgentData, own: QueueWait, other: QueueWait) -> bool:
	return (
		data != null and data.agent == other.blocker and data.canMove
		and data.agent.movementRevision == own.unitRevision and data.maxStepDistance == own.stepDistance
		and data.startPosition == other.blockerPosition and data.nextPosition == other.blockerPosition
	)


func _FindYieldPlan(
	passing: CollisionGroup.AgentData, direction: Vector2, yielding: CollisionGroup.AgentData,
) -> YieldPlan:
	var extent: float = float(passing.halfSize + yielding.halfSize) + YIELD_CLEARANCE
	var lookAhead: float = _query.GetStaticTravelDistance(passing, direction, extent, true)
	if lookAhead < passing.maxStepDistance * MIN_SPEED_RATIO:
		return null
	# The yielding unit must clear the passing unit's swept footprint.
	var end: Vector2 = passing.startPosition + direction * lookAhead
	var lower: Vector2 = passing.startPosition.min(end) - Vector2.ONE * extent
	var upper: Vector2 = passing.startPosition.max(end) + Vector2.ONE * extent
	var shortest: float = extent * 2.0
	var target := Vector2.INF
	for offset: Vector2 in YIELD_DIRECTIONS:
		var away: Vector2 = offset.normalized()
		var x: float = (upper.x - yielding.startPosition.x) / away.x if away.x > 0.0 else INF
		if away.x < 0.0:
			x = (lower.x - yielding.startPosition.x) / away.x
		var y: float = (upper.y - yielding.startPosition.y) / away.y if away.y > 0.0 else INF
		if away.y < 0.0:
			y = (lower.y - yielding.startPosition.y) / away.y
		var exitDistance: float = maxf(0.0, minf(x, y))
		# Prefer one body-width of extra room for the passing unit's next turn.
		var distance: float = exitDistance + extent
		if not _IsYieldStepClear(yielding, away, distance):
			distance = exitDistance + YIELD_CLEARANCE
			if distance >= shortest or not _IsYieldStepClear(yielding, away, distance):
				continue
		if distance <= EPSILON or distance >= shortest:
			continue
		shortest = distance
		target = yielding.startPosition + away * distance
	if not target.is_finite():
		return null
	var plan := YieldPlan.new()
	plan.passingAgent = passing.agent
	plan.yieldingAgent = yielding.agent
	plan.passingRevision = passing.agent.movementRevision
	plan.yieldingRevision = yielding.agent.movementRevision
	plan.passingStart = passing.startPosition
	plan.yieldingStart = yielding.startPosition
	plan.target = target
	plan.expiresAt = _tickNumber + YIELD_MAX_TICKS
	return plan


func _ApplyYieldPlans() -> void:
	for index: int in range(_yieldPlans.size() - 1, -1, -1):
		var plan: YieldPlan = _yieldPlans[index]
		var passing: CollisionGroup.AgentData = _group.GetAgent(plan.passingAgent.unitId)
		var yielding: CollisionGroup.AgentData = _group.GetAgent(plan.yieldingAgent.unitId)
		if (
			_tickNumber >= plan.expiresAt
			or not _CanContinueYield(passing, plan.passingAgent, plan.passingRevision)
			or not _CanContinueYield(yielding, plan.yieldingAgent, plan.yieldingRevision)
		):
			_yieldPlans.remove_at(index)
			continue
		_queueWaits.erase(passing.unitId)
		_queueWaits.erase(yielding.unitId)
		_ClearBlockedPairWait(passing.unitId)
		_ClearBlockedPairWait(yielding.unitId)
		var delta: Vector2 = plan.target - yielding.startPosition
		if delta.length() <= EPSILON:
			if (
				passing.startPosition != plan.passingStart
				and not MovementCollisionQuery.Overlaps(
					passing.startPosition, passing.halfSize, plan.yieldingStart, yielding.halfSize,
				)
			):
				_yieldPlans.remove_at(index)
			else:
				passing.hasYieldPlan = true
				yielding.hasYieldPlan = true
				_ReservePosition(yielding, yielding.startPosition)
			continue
		var distance: float = minf(delta.length(), yielding.maxStepDistance)
		var direction: Vector2 = delta.normalized()
		if not _IsYieldStepClear(yielding, direction, distance):
			_yieldPlans.remove_at(index)
			continue
		passing.hasYieldPlan = true
		yielding.hasYieldPlan = true
		_ReservePosition(passing, passing.startPosition)
		_ReservePosition(yielding, yielding.startPosition.move_toward(plan.target, distance))
		# 양보로 위치가 바뀐 뒤 원래 경로에서 다시 따라갈 지점을 고른다.
		_avoidance.OnYieldStepReserved(yielding.agent)


func _CanContinueYield(data: CollisionGroup.AgentData, agent: MovementAgent, revision: int) -> bool:
	return (
		data != null and data.agent == agent and data.canMove and data.maxStepDistance > EPSILON
		and agent.movementRevision == revision and agent.HasPath()
	)


func _IsYieldStepClear(data: CollisionGroup.AgentData, direction: Vector2, distance: float) -> bool:
	return (
		_query.GetStaticTravelDistance(data, direction, distance, true) >= distance
		and _query.QueryTravel(data, direction, distance, _occupancy, _reservationRevision).distance >= distance
		and _query.IsPositionClear(
			data.startPosition + direction * distance, data.halfSize, data.unitId, _occupancy,
		)
	)


func _PushAgent(data: CollisionGroup.AgentData) -> void:
	if not data.canMove:
		if _queueWaitEnabled:
			ForgetQueueWait(data.unitId)
		if _profileMetrics != null and data.desiredPosition != data.startPosition:
			_profileMetrics.stalledAgentTicks += 1
		_ReservePosition(data, data.startPosition)
		return
	if _queueWaitEnabled and (_TryWaitForBlockedPair(data) or _TryWaitInQueue(data)):
		return
	_states[data.unitId] = VisitState.VISITING
	var frame: ResolveFrame = ResolveFrame.new()
	frame.data = data
	var detour: MovementAvoidancePlanner.Detour = _avoidance.GetDetour(data)
	if detour == null:
		data.desiredPosition = data.agent.GetDesiredPosition()
		frame.candidates = _BuildCandidates(data)
		if _queueWaitEnabled and not frame.candidates.is_empty():
			_primaryDirections[data.unitId] = frame.candidates[0].direction
	else:
		_ApplyDetour(frame, detour)
	_stack.append(frame)


func _TryUpdateDetour(
	frame: ResolveFrame,
	candidate: MoveCandidate,
	blockerIds: Array[int],
) -> bool:
	if frame.candidateIndex != 0:
		return false
	var blocker: CollisionGroup.AgentData = _FindStationaryBlocker(
		frame.data,
		candidate.direction,
		blockerIds,
	)
	if blocker == null:
		return false
	var detour: MovementAvoidancePlanner.Detour
	if frame.isDetouring:
		detour = _avoidance.ExtendDetour(frame.data, blocker)
	else:
		detour = _avoidance.BeginDetour(frame.data, blocker)
	if detour == null:
		return false
	_ApplyDetour(frame, detour)
	return true


func _FindStationaryBlocker(
	data: CollisionGroup.AgentData,
	direction: Vector2,
	blockerIds: Array[int],
) -> CollisionGroup.AgentData:
	var nearest: CollisionGroup.AgentData
	var shortest: float = INF
	for unitId: int in blockerIds:
		if _states.get(unitId, VisitState.UNVISITED) != VisitState.DONE:
			continue
		var blocker: CollisionGroup.AgentData = _group.GetAgent(unitId)
		if (
			blocker.desiredPosition != blocker.startPosition
			or blocker.nextPosition != blocker.startPosition
		):
			continue
		var distance: float = MovementCollisionQuery.FirstContactDistance(
			data.startPosition,
			direction,
			blocker.nextPosition,
			float(data.halfSize + blocker.halfSize),
		)
		if distance < shortest:
			shortest = distance
			nearest = blocker
	return nearest


func _ApplyDetour(frame: ResolveFrame, detour: MovementAvoidancePlanner.Detour) -> void:
	frame.isDetouring = true
	frame.candidateIndex = 0
	frame.candidates.clear()
	frame.queueWait = null
	var delta: Vector2 = _avoidance.GetDesiredPosition(frame.data, detour) - frame \
			.data \
			.startPosition
	if delta.length() > EPSILON:
		_AddCandidate(
			frame.candidates,
			delta.normalized(),
			minf(delta.length(), frame.data.maxStepDistance),
		)
	if _queueWaitEnabled:
		_primaryDirections[frame.data.unitId] = (
			frame.candidates[0].direction if not frame.candidates.is_empty() else Vector2.ZERO
		)


func _BuildCandidates(data: CollisionGroup.AgentData) -> Array[MoveCandidate]:
	var result: Array[MoveCandidate] = []
	var desiredDelta: Vector2 = data.desiredPosition - data.startPosition
	var distance: float = desiredDelta.length()
	if distance <= EPSILON or data.maxStepDistance <= EPSILON:
		return result
	_AddCandidate(result, desiredDelta.normalized(), minf(distance, data.maxStepDistance))
	var xDirection: Vector2 = Vector2(signf(desiredDelta.x), 0.0)
	var yDirection: Vector2 = Vector2(0.0, signf(desiredDelta.y))
	if absf(desiredDelta.x) >= absf(desiredDelta.y):
		_AddCandidate(result, xDirection, data.maxStepDistance)
		_AddCandidate(result, yDirection, data.maxStepDistance)
	else:
		_AddCandidate(result, yDirection, data.maxStepDistance)
		_AddCandidate(result, xDirection, data.maxStepDistance)
	return result


func _AddCandidate(result: Array[MoveCandidate], direction: Vector2, distance: float) -> void:
	if direction == Vector2.ZERO:
		return
	for existing: MoveCandidate in result:
		if existing.direction == direction:
			return
	var candidate: MoveCandidate = MoveCandidate.new()
	candidate.direction = direction
	candidate.distance = distance
	result.append(candidate)


func _PrepareStaticDistance(data: CollisionGroup.AgentData, candidate: MoveCandidate) -> void:
	if candidate.staticDistance < 0.0:
		candidate.staticDistance = _query.GetStaticTravelDistance(
			data,
			candidate.direction,
			candidate.distance,
		)


func _FindUnvisitedBlocker(blockerIds: Array[int]) -> int:
	for blockerId: int in blockerIds:
		if _states.get(blockerId, VisitState.UNVISITED) == VisitState.UNVISITED:
			return blockerId
	return INVALID_UNIT_ID


func _TryReserveCandidate(
	data: CollisionGroup.AgentData,
	candidate: MoveCandidate,
	travel: MovementCollisionQuery.TravelQuery,
) -> bool:
	var endpoint: Vector2 = _query.GetSafeEndpoint(
		data, candidate.direction, travel, _occupancy, _reservationRevision,
	)
	var actualDistance: float = data.startPosition.distance_to(endpoint)
	if actualDistance <= EPSILON:
		return false
	var shortened: bool = actualDistance + EPSILON < candidate.distance
	if shortened and actualDistance + EPSILON < data.maxStepDistance * MIN_SPEED_RATIO:
		# 안전한 짧은 이동으로 목표가 몸체 안에 들어오면 기존 도착 판정까지 진행한다.
		if not _EntersGoalFootprint(data, endpoint):
			return false
	_ReservePosition(data, endpoint)
	return true


func _EntersGoalFootprint(data: CollisionGroup.AgentData, endpoint: Vector2) -> bool:
	if data.agent.moveCommandId < 0:
		return false

	var target: Vector2 = data.agent.moveTarget
	var extent: float = float(data.halfSize)
	var before: Vector2 = (data.startPosition - target).abs()
	var after: Vector2 = (endpoint - target).abs()

	return ((before.x > extent or before.y > extent) and after.x <= extent and after.y <= extent)


func _ReservePosition(data: CollisionGroup.AgentData, position: Vector2) -> void:
	if data.nextPosition != position:
		_reservationRevision += 1
		data.nextPosition = position
		_occupancy.UpdatePosition(data.unitId, position)
	_states[data.unitId] = VisitState.DONE
