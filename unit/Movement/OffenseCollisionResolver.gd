class_name OffenseCollisionResolver
extends CollisionResolver

const CELL_SIZE: float = 40.0
const SIDE_QUERIES_PER_TICK: int = 24
const CROWDED_SIDE_QUERIES_PER_TICK: int = 48
const CROWDED_MOVE_COUNT: int = 128
const SIDE_REVERSE_WAIT_TICKS: int = 20
const EMPTY_CELL: Array = []


class Intent:
	var data: CollisionGroup.AgentData
	var endpoint: Vector2
	var direction: Vector2
	var distance: float
	var neighbors: Array[CollisionGroup.AgentData] = []
	var dependencies: Array[Intent] = []
	var nextDependency: int = 0
	var state: VisitState = VisitState.UNVISITED
	var blocker: CollisionGroup.AgentData
	var hasDetour: bool = false
	var hasFixedNeighbor: bool = false


class Sidestep:
	var revision: int
	var direction: Vector2
	var blocker: MovementAgent
	var stationaryRetryTick: int = 0


var _cells: Dictionary[Vector2i, Array] = {}
var _cellPool: Array[Array] = []
var _activeCellCount: int = 0
var _intents: Dictionary[int, Intent] = {}
var _intentPool: Array[Intent] = []
var _intentCount: int = 0
var _pending: Array[Intent] = []
var _maxReach: float
var _sideCursor: int = 0
var _sidesteps: Dictionary[int, Sidestep] = {}
var _navigationService: NavigationService


func _init(navigationService: NavigationService) -> void:
	super(navigationService)
	_navigationService = navigationService


func ForgetQueueWait(unitId: int) -> void:
	super(unitId)
	_sidesteps.erase(unitId)


func IsCrowded() -> bool:
	return _intentCount >= CROWDED_MOVE_COUNT


func Resolve(group: CollisionGroup, occupancy: StageSnapshot) -> bool:
	lastError = ""
	if not _BeginReservations(group, occupancy):
		return false
	_query.BeginStaticTravelTick()
	_avoidance.BeginTick(group)
	_PrepareIntents(group)
	for index: int in _intentCount:
		var intent: Intent = _intentPool[index]
		if intent.state != VisitState.UNVISITED:
			continue
		_PushIntent(intent)
		_ResolveForwardMoves()
	_ResolveSideMoves(group)
	for data: CollisionGroup.AgentData in group.agents:
		if data.nextPosition != data.startPosition:
			occupancy.UpdatePosition(data.unitId, data.nextPosition)
		elif _profileMetrics != null and _intents.has(data.unitId):
			_profileMetrics.stalledAgentTicks += 1
	return true


func _PrepareIntents(group: CollisionGroup) -> void:
	_cells.clear()
	_intents.clear()
	_pending.clear()
	_maxReach = 0.0
	var count: int = 0
	var cellCount: int = 0
	for data: CollisionGroup.AgentData in group.agents:
		var cell: Vector2i = _GetCell(data.startPosition)
		var bucket: Array = _cells.get(cell, EMPTY_CELL)
		if bucket.is_empty():
			if cellCount == _cellPool.size():
				_cellPool.append([])
			bucket = _cellPool[cellCount]
			bucket.clear()
			cellCount += 1
			_cells[cell] = bucket
		bucket.append(data)
		var reach: float = float(data.halfSize)
		if data.canMove:
			reach += data.maxStepDistance
		_maxReach = maxf(_maxReach, reach)
		if not data.canMove:
			_sidesteps.erase(data.unitId)
			continue
		var detour: MovementAvoidancePlanner.Detour = _avoidance.GetDetour(data)
		var endpoint: Vector2 = (
			_avoidance.GetDesiredPosition(data, detour) if detour != null else data.desiredPosition
		)
		var delta: Vector2 = endpoint - data.startPosition
		var distance: float = delta.length()
		if distance <= EPSILON:
			continue
		if count == _intentPool.size():
			_intentPool.append(Intent.new())
		var intent: Intent = _intentPool[count]
		count += 1
		intent.neighbors.clear()
		intent.dependencies.clear()
		intent.data = data
		intent.endpoint = endpoint
		intent.direction = delta / distance
		intent.distance = distance
		intent.hasDetour = detour != null
		intent.hasFixedNeighbor = false
		intent.blocker = null
		intent.nextDependency = 0
		intent.state = VisitState.UNVISITED
		_intents[data.unitId] = intent
	for index: int in range(count, _intentCount):
		var unused: Intent = _intentPool[index]
		unused.data = null
		unused.blocker = null
		unused.neighbors.clear()
		unused.dependencies.clear()
	_intentCount = count
	for index: int in range(cellCount, _activeCellCount):
		_cellPool[index].clear()
	_activeCellCount = cellCount


func _PushIntent(intent: Intent) -> void:
	intent.state = VisitState.VISITING
	var data: CollisionGroup.AgentData = intent.data
	var origin: Vector2 = data.startPosition
	var reach: float = float(data.halfSize) + data.maxStepDistance
	var extent: Vector2 = Vector2.ONE * (reach + _maxReach)
	var fromCell: Vector2i = _GetCell(origin - extent)
	var toCell: Vector2i = _GetCell(origin + extent)
	# 한 유닛의 직진·옆 회피 후보가 같은 이웃 목록을 공유한다.
	for y: int in range(fromCell.y, toCell.y + 1):
		for x: int in range(fromCell.x, toCell.x + 1):
			var bucket: Array = _cells.get(Vector2i(x, y), EMPTY_CELL)
			for other: CollisionGroup.AgentData in bucket:
				if other == data:
					continue
				var maxSeparation: float = reach + float(other.halfSize)
				if other.canMove:
					maxSeparation += other.maxStepDistance
				var otherPosition: Vector2 = other.startPosition
				if (
					absf(otherPosition.x - origin.x) <= maxSeparation
					and absf(otherPosition.y - origin.y) <= maxSeparation
				):
					intent.neighbors.append(other)
					if not other.canMove:
						intent.hasFixedNeighbor = true
						continue
					var neighbor: Intent = _intents.get(other.unitId)
					if neighbor != null and neighbor.state == VisitState.UNVISITED and _ComesBefore(neighbor, intent):
						intent.dependencies.append(neighbor)
	_pending.append(intent)


func _ResolveForwardMoves() -> void:
	while not _pending.is_empty():
		var intent: Intent = _pending.back()
		var dependency: Intent
		while intent.nextDependency < intent.dependencies.size():
			var neighbor: Intent = intent.dependencies[intent.nextDependency]
			intent.nextDependency += 1
			if neighbor.state == VisitState.UNVISITED:
				dependency = neighbor
				break
		if dependency != null:
			_PushIntent(dependency)
			continue
		var data: CollisionGroup.AgentData = intent.data
		data.nextPosition = _GetSafeStep(intent, intent.direction, intent.distance, intent.endpoint)
		var sidestep: Sidestep = _sidesteps.get(data.unitId)
		if sidestep != null and sidestep.revision != data.agent.movementRevision:
			_sidesteps.erase(data.unitId)
			sidestep = null
		var stillBeside: bool = sidestep != null and _StillBesideBlocker(intent, sidestep)
		if sidestep != null and data.nextPosition == intent.endpoint and not stillBeside:
			_sidesteps.erase(data.unitId)
		if intent.blocker != null and not intent.blocker.canMove:
			data.blockingUnitId = intent.blocker.unitId
		elif stillBeside and not _group.GetAgent(sidestep.blocker.unitId).canMove:
			data.blockingUnitId = sidestep.blocker.unitId
		intent.state = VisitState.DONE
		_pending.pop_back()


func _StillBesideBlocker(intent: Intent, sidestep: Sidestep) -> bool:
	if sidestep.blocker == null:
		return false
	var other: CollisionGroup.AgentData = _group.GetAgent(sidestep.blocker.unitId)
	if other == null or other.agent != sidestep.blocker:
		return false
	var data: CollisionGroup.AgentData = intent.data
	var relative: Vector2 = other.nextPosition - data.startPosition
	var extent: float = float(data.halfSize + other.halfSize)
	return (
		absf(relative.dot(sidestep.direction)) < extent
		and relative.dot(intent.direction) > 0.0
		and absf(relative.x) <= extent + data.maxStepDistance
		and absf(relative.y) <= extent + data.maxStepDistance
		and (not other.canMove or other.nextPosition == other.startPosition)
	)


func _ComesBefore(other: Intent, own: Intent) -> bool:
	var extent: float = float(own.data.halfSize + other.data.halfSize)
	var difference: Vector2 = other.data.startPosition - own.endpoint
	if (
		absf(difference.x) < extent and absf(difference.y) < extent
		and own.direction.dot(other.direction) >= QUEUE_ALIGNMENT
		and own.direction.dot(other.data.startPosition - own.data.startPosition) > 0.0
	):
		return true
	if absf(own.endpoint.x - other.endpoint.x) >= extent or absf(own.endpoint.y - other.endpoint.y) >= extent:
		return false

	# 겹치는 두 후보의 공통 공간에 더 가까운 유닛이 먼저 예약한다.
	var ownExtent: Vector2 = Vector2.ONE * float(own.data.halfSize)
	var otherExtent: Vector2 = Vector2.ONE * float(other.data.halfSize)
	var lower: Vector2 = (own.endpoint - ownExtent).max(other.endpoint - otherExtent)
	var upper: Vector2 = (own.endpoint + ownExtent).min(other.endpoint + otherExtent)
	var contested: Vector2 = (lower + upper) * 0.5
	var ownDistance: float = own.data.startPosition.distance_squared_to(contested)
	var otherDistance: float = other.data.startPosition.distance_squared_to(contested)
	if is_equal_approx(ownDistance, otherDistance):
		return other.data.unitId < own.data.unitId
	return otherDistance < ownDistance


func _ResolveSideMoves(group: CollisionGroup) -> void:
	var count: int = group.agents.size()
	if count == 0:
		_sideCursor = 0
		return
	var crowded: bool = IsCrowded()
	var remaining: int = CROWDED_SIDE_QUERIES_PER_TICK if crowded else SIDE_QUERIES_PER_TICK
	var start: int = _sideCursor % count
	for offset: int in count:
		var index: int = (start + offset) % count
		var data: CollisionGroup.AgentData = group.agents[index]
		var intent: Intent = _intents.get(data.unitId)
		if intent == null or data.nextPosition == intent.endpoint:
			continue
		if data.nextPosition != data.startPosition and data.blockingUnitId == INVALID_UNIT_ID:
			continue
		if remaining < 2:
			_sideCursor = index
			return
		var sidestep: Sidestep = _sidesteps.get(data.unitId)
		var blocker: MovementAgent = intent.blocker.agent if intent.blocker != null else null
		if sidestep == null or absf(sidestep.direction.dot(intent.direction)) > 0.9:
			var across: Vector2 = (
				intent.blocker.nextPosition - data.startPosition if intent.blocker != null else intent.direction
			)
			var tangent: Vector2 = Vector2.UP if absf(across.x) >= absf(across.y) else Vector2.RIGHT
			if tangent.dot(intent.direction.orthogonal()) < 0.0:
				tangent = -tangent
			if intent.blocker != null and tangent.dot(intent.blocker.nextPosition - data.startPosition) > EPSILON:
				tangent = -tangent
			# 대열에서 비킬 때는 원래 진행 방향 성분이 있는 후보를 먼저 확인한다.
			if crowded and (intent.blocker == null or intent.blocker.canMove) and tangent.dot(intent.direction) < -0.15:
				tangent = -tangent
			sidestep = Sidestep.new()
			sidestep.revision = data.agent.movementRevision
			sidestep.direction = tangent
			sidestep.blocker = blocker
		var attempts: int = 1 if _tickNumber < sidestep.stationaryRetryTick else 2
		for attempt: int in attempts:
			var direction: Vector2 = sidestep.direction if attempt == 0 else -sidestep.direction
			remaining -= 1
			var destination: Vector2 = data.startPosition + direction * data.maxStepDistance
			var endpoint: Vector2 = _GetSafeStep(intent, direction, data.maxStepDistance, destination, true)
			if endpoint == data.startPosition:
				continue
			if crowded and not intent.hasDetour and _navigationService != null:
				endpoint = _KeepWaypointVisible(intent, endpoint)
			data.nextPosition = endpoint
			sidestep.direction = direction
			sidestep.stationaryRetryTick = _tickNumber + SIDE_REVERSE_WAIT_TICKS
			_sidesteps[data.unitId] = sidestep
			if not intent.hasDetour:
				var agent: MovementAgent = data.agent
				# 옆걸음 뒤에도 최종 목표가 보이면 기존 경로로 이어 갈 수 있다.
				if (
					not crowded or agent.moveCommandId < 0 or agent.GetSteeringTarget() != agent.moveTarget
					or _navigationService == null
					or not _navigationService.IsSweepBoundsEmpty(endpoint, agent.moveTarget, data.halfSize)
				):
					agent.OnAxisAvoidanceReserved()
			break
	_sideCursor = (start + 1) % count


func _GetSafeStep(
	intent: Intent, direction: Vector2, distance: float, endpoint: Vector2, isSide: bool = false,
) -> Vector2:
	if _profileMetrics != null:
		_profileMetrics.collisionCandidateQueries += 1
		if isSide:
			_profileMetrics.alternateCandidateQueries += 1
	var data: CollisionGroup.AgentData = intent.data
	var origin: Vector2 = data.startPosition
	var sweepMin: Vector2 = origin.min(endpoint)
	var sweepMax: Vector2 = origin.max(endpoint)
	var allowed: float = distance
	var endpointOverlaps: bool = false
	intent.blocker = null
	for other: CollisionGroup.AgentData in intent.neighbors:
		var center: Vector2 = other.nextPosition
		var reach: float = float(data.halfSize + other.halfSize)
		if (
			center.x <= sweepMin.x - reach or center.x >= sweepMax.x + reach
			or center.y <= sweepMin.y - reach or center.y >= sweepMax.y + reach
		):
			continue
		var contact: float = MovementCollisionQuery.FirstContactDistance(origin, direction, center, reach)
		if contact < allowed:
			intent.blocker = other
			allowed = contact
			if (allowed <= EPSILON and not other.canMove) or (allowed == 0.0 and not intent.hasFixedNeighbor):
				break
		elif contact == allowed and intent.blocker != null and not other.canMove:
			intent.blocker = other
		if absf(center.x - endpoint.x) < reach and absf(center.y - endpoint.y) < reach:
			endpointOverlaps = true
	if _profileMetrics != null and intent.blocker != null:
		_profileMetrics.dynamicBlockedCandidates += 1
	if allowed <= EPSILON:
		return origin
	if isSide and allowed < distance * MIN_SPEED_RATIO:
		return origin
	var clear: float = allowed
	var travelEnd: Vector2 = endpoint if allowed == distance else origin + direction * allowed
	if _navigationService != null and not _navigationService.IsSweepBoundsEmpty(origin, travelEnd, data.halfSize):
		if isSide:
			if not _navigationService.SegmentClear(origin, travelEnd, data.halfSize):
				return origin
		else:
			clear = _query.GetStaticTravelDistance(data, direction, allowed)
	if clear <= EPSILON:
		return origin
	var result: Vector2 = endpoint if clear == distance else origin + direction * clear
	# 부동소수점으로 접촉점이 안쪽으로 반올림되면 같은 이웃 목록에서 안전 거리를 다시 구한다.
	if clear == distance and not endpointOverlaps:
		return result
	if not _OverlapsNeighbor(intent, result):
		return result
	var low: float = 0.0
	var high: float = clear
	# 같은 좌표로 반올림되는 구간을 한 번에 넘긴다.
	var roundingDistance: float = maxf(absf(result.x), absf(result.y)) * 0.00000025 + EPSILON
	var backedOff: Vector2 = origin + direction * maxf(0.0, clear - roundingDistance)
	if not _OverlapsNeighbor(intent, backedOff):
		return backedOff
	for iteration: int in range(MovementCollisionQuery.SEARCH_ITERATIONS):
		var middleDistance: float = (low + high) * 0.5
		if _OverlapsNeighbor(intent, origin + direction * middleDistance):
			high = middleDistance
		else:
			low = middleDistance
	return origin + direction * low


func _OverlapsNeighbor(intent: Intent, point: Vector2) -> bool:
	var halfSize: int = intent.data.halfSize
	for other: CollisionGroup.AgentData in intent.neighbors:
		var extent: float = float(halfSize + other.halfSize)
		var center: Vector2 = other.nextPosition
		if absf(point.x - center.x) < extent and absf(point.y - center.y) < extent:
			return true
	return false


func _GetCell(point: Vector2) -> Vector2i:
	return Vector2i((point / CELL_SIZE).floor())


func _KeepWaypointVisible(intent: Intent, endpoint: Vector2) -> Vector2:
	var data: CollisionGroup.AgentData = intent.data
	var waypoint: Vector2 = data.agent.GetSteeringTarget()
	if waypoint == data.agent.moveTarget or waypoint == data.startPosition:
		return endpoint
	if (
		_navigationService.IsSweepBoundsEmpty(endpoint, waypoint, data.halfSize)
		or _navigationService.SegmentClear(endpoint, waypoint, data.halfSize)
		or not _navigationService.SegmentClear(data.startPosition, waypoint, data.halfSize)
	):
		return endpoint

	# 경유점 쪽 시야를 유지하는 더 짧은 옆걸음이 안전하면 우선 사용한다.
	var shorter: Vector2 = data.startPosition.lerp(endpoint, 0.5)
	if (
		not _OverlapsNeighbor(intent, shorter)
		and _navigationService.SegmentClear(data.startPosition, shorter, data.halfSize)
		and _navigationService.SegmentClear(shorter, waypoint, data.halfSize)
	):
		return shorter
	return endpoint
