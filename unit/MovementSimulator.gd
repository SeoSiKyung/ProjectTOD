class_name MovementSimulator
extends RefCounted

const INVALID_INDEX: int = -1
const EPSILON: float = 0.00001
const COLLISION_CELL_SIZE: float = 32.0
const BLOCKED_REPATH_DELAY_TICKS: int = 24
const OFFENSE_BLOCKED_REPATH_DELAY_TICKS: int = 8
const OFFENSE_CROWDED_REPATH_MAX_EXPANDED: int = 48
const BLOCKED_REPATH_RETRY_TICKS: int = 30
const BLOCKED_JOIN_RECHECK_TICKS: int = 4
const REPATH_LOOK_AHEAD: float = 160.0
const REPATH_SEARCH_MARGIN: float = 96.0
const REPATH_CROWDED_BODY_COUNT: int = 32
const REPATH_JOIN_DISTANCES: Array[float] = [1.0, 0.72, 0.5]
const REPATH_JOIN_OFFSETS: Array[int] = [2, -2, 3, -3]

class BlockedMove:
	var movementRevision: int
	var blocker: MovementAgent
	var blockerRevision: int
	var blockerPosition: Vector2
	var retryTick: int
	var tryOppositeSide: bool = false
	var blockedJoinPoints: Dictionary[Vector2, MovementAgent] = {}
	var failedJoinTarget: Vector2
	var failedJoinHalfSize: int
	var failedJoinStaticRevision: int = -1
	var failedStartStaticRevision: int = -1
	var failedStartTopologyRevision: int = -1
	var failedStartRegionRevision: int = -1
	var failedStartRegions: Rect2i
	var failedStartHalfSize: int
	var failedStartPosition: Vector2

var lastError: String = ""
var enablePathRebuildRecovery: bool = true
var _navigationService: NavigationService
var _collisionResolver: CollisionResolver
var _queueWaitEnabled: bool
var _dynamicRepathEnabled: bool
var _offenseCollisionEnabled: bool
var _offenseTick: CollisionGroup
var _validatedSnapshot: StageSnapshot
var _validatedSnapshotRevision: int
var _validatedCollisionRevision: int
var _blockedMoves: Dictionary[int, BlockedMove] = {}
var _repathCrowdBuffer: PackedInt32Array
var _tickNumber: int = 0
var _collisionOccupancy: StageSnapshot
var _arrivalResolver: MovementArrivalResolver
var _profileMetrics: MovementProfileMetrics

var capturePathRebuildTiming: bool = false
var lastPathRebuildMetrics: NavigationProfileMetrics
var lastPathRebuildUsec: int = 0
var lastPathRebuildUnitId: int = -1
var lastPathRebuildCommandId: int = -1
var lastPathRebuildRevision: int = -1
var lastPathRebuildStart: Vector2
var lastPathRebuildTarget: Vector2
var lastPathRebuildHalfSize: int = 0
var lastPathRebuildSucceeded: bool = false
var lastPathRebuildWaypointCount: int = 0

# Benchmark에서만 마지막 틱을 보관한다. 유닛별 매 틱 로그를 만들지 않는다.
var captureDiagnostics: bool = false
var _lastDiagnosticTick: CollisionGroup
var _lastDiagnosticTickCommitted: bool = false
var _agents: Array[MovementAgent] = []
var _agentIndexByUnitId: Dictionary[int, int] = { }


func _init(
	navigationService: NavigationService,
	queueWaitEnabled: bool = false,
	blockedTravelCacheEnabled: bool = false,
	dynamicRepathEnabled: bool = false,
	offenseCollisionEnabled: bool = false,
) -> void:
	_queueWaitEnabled = queueWaitEnabled
	_dynamicRepathEnabled = dynamicRepathEnabled
	_offenseCollisionEnabled = offenseCollisionEnabled
	_collisionOccupancy = StageSnapshot.new(
		StageSnapshot.DEFAULT_SLOT_CAPACITY, COLLISION_CELL_SIZE, true, blockedTravelCacheEnabled,
	)
	SetNavigationService(navigationService)


func SetNavigationService(navigationService: NavigationService) -> void:
	_navigationService = navigationService
	_collisionResolver = _CreateCollisionResolver()
	_blockedMoves.clear()
	_arrivalResolver = MovementArrivalResolver.new(navigationService)
	_collisionResolver.SetProfileMetrics(_profileMetrics)
	_arrivalResolver.SetProfileMetrics(_profileMetrics)
	PathFollower.SetNavigationService(navigationService)


func SetProfileMetrics(metrics: MovementProfileMetrics) -> void:
	_profileMetrics = metrics
	_collisionResolver.SetProfileMetrics(metrics)
	_arrivalResolver.SetProfileMetrics(metrics)


func ClearProfileMetrics() -> void:
	SetProfileMetrics(null)


func RegisterAgent(agent: MovementAgent) -> bool:
	if not is_instance_valid(agent):
		return false
	if agent.unitId < 0 or _agentIndexByUnitId.has(agent.unitId):
		return false
	if _agents.has(agent):
		return false
	if agent.halfSize < 0 or not agent.position.is_finite():
		return false
	if agent.moveSpeed < 0:
		return false
	if not _CanPlaceAgent(agent, agent.position):
		return false
	_collisionOccupancy.RegisterUnit(agent.unitId, agent.position, agent.halfSize)
	if not _collisionOccupancy.HasUnit(agent.unitId):
		return false
	_agentIndexByUnitId[agent.unitId] = _agents.size()
	_agents.append(agent)
	return true


func UnregisterAgent(unitId: int) -> MovementAgent:
	var index: int = _agentIndexByUnitId.get(unitId, INVALID_INDEX)
	if index == INVALID_INDEX:
		return null
	var removedAgent: MovementAgent = _agents[index]
	var lastIndex: int = _agents.size() - 1
	if index != lastIndex:
		var lastAgent: MovementAgent = _agents[lastIndex]
		_agents[index] = lastAgent
		_agentIndexByUnitId[lastAgent.unitId] = index
	_agents.pop_back()
	_agentIndexByUnitId.erase(unitId)
	_collisionOccupancy.UnregisterUnit(unitId)
	_collisionResolver.ForgetQueueWait(unitId)
	_blockedMoves.erase(unitId)
	return removedAgent


func SetPath(unitId: int, path: PackedVector2Array) -> bool:
	var agent: MovementAgent = _GetAgent(unitId)
	if agent == null:
		return false
	agent.SetPath(path)
	return true


func SetMoveSpeed(unitId: int, moveSpeed: int) -> bool:
	if moveSpeed < 0:
		return false

	var agent: MovementAgent = _GetAgent(unitId)
	if agent == null:
		return false

	agent.moveSpeed = moveSpeed
	return true


func SetMoveCommand(
	unitId: int,
	path: PackedVector2Array,
	commandId: int,
	target: Vector2,
	arrivalRadius: float,
) -> bool:
	var agent: MovementAgent = _GetAgent(unitId)
	if agent == null:
		return false
	agent.BeginMove(path, commandId, target, arrivalRadius)
	return true


func StopUnit(unitId: int) -> bool:
	var agent: MovementAgent = _GetAgent(unitId)
	if agent == null:
		return false
	agent.Stop()
	return true


func PauseUnit(unitId: int) -> bool:
	var agent: MovementAgent = _GetAgent(unitId)
	if agent == null:
		return false
	agent.Pause()
	return true


func ResumeUnit(unitId: int) -> bool:
	var agent: MovementAgent = _GetAgent(unitId)
	if agent == null:
		return false
	agent.Resume()
	return true


func IsUnitMoving(unitId: int) -> bool:
	var agent: MovementAgent = _GetAgent(unitId)
	return agent != null and agent.HasPath()


func TeleportUnit(unitId: int, position: Vector2, snapshot: StageSnapshot) -> bool:
	if snapshot == null or not snapshot.HasUnit(unitId) or not position.is_finite():
		return false
	var agent: MovementAgent = _GetAgent(unitId)
	if agent == null or not _CanPlaceAgent(agent, position):
		return false
	if agent.position != position:
		_collisionOccupancy.UpdatePosition(unitId, position)
	agent.Teleport(position)
	snapshot.UpdatePosition(unitId, position)
	return true


func SimulateTick(
	snapshot: StageSnapshot,
	fixedDelta: float,
	blockedUnitIds: Dictionary[int, bool] = {},
	finishedUnitIds: Array[int] = [],
) -> bool:
	if capturePathRebuildTiming:
		lastPathRebuildMetrics = null
	if captureDiagnostics:
		_lastDiagnosticTick = null
		_lastDiagnosticTickCommitted = false
	lastError = ""
	finishedUnitIds.clear()
	if snapshot == null or not is_finite(fixedDelta) or fixedDelta <= EPSILON:
		lastError = "유효한 snapshot과 양수 fixedDelta가 필요합니다."
		return false
	if not _ValidateSnapshot(snapshot):
		return false

	if _profileMetrics != null:
		_profileMetrics.simulationTickCount += 1

	_tickNumber += 1
	if enablePathRebuildRecovery or _dynamicRepathEnabled:
		var rebuildStart: int = Time.get_ticks_usec() if _profileMetrics != null else 0
		var rebuilt: bool = enablePathRebuildRecovery and _RecoverInvalidPath(blockedUnitIds, finishedUnitIds)
		if _dynamicRepathEnabled and not rebuilt:
			_RecoverBlockedMove(blockedUnitIds)
		if _profileMetrics != null:
			_profileMetrics.pathRebuildUsec += Time.get_ticks_usec() - rebuildStart

	var phaseStart: int = Time.get_ticks_usec() if _profileMetrics != null else 0
	var tick: CollisionGroup = _CaptureTick(blockedUnitIds)
	if captureDiagnostics:
		_lastDiagnosticTick = tick
		_lastDiagnosticTickCommitted = false
	if _profileMetrics != null:
		_profileMetrics.captureTickUsec += Time.get_ticks_usec() - phaseStart

	phaseStart = Time.get_ticks_usec() if _profileMetrics != null else 0
	if not _collisionResolver.Resolve(tick, _collisionOccupancy):
		if _profileMetrics != null:
			_profileMetrics.collisionResolveUsec += Time.get_ticks_usec() - phaseStart
		lastError = _collisionResolver.lastError
		_RebuildCollisionOccupancy()
		return false
	if _profileMetrics != null:
		_profileMetrics.collisionResolveUsec += Time.get_ticks_usec() - phaseStart

	phaseStart = Time.get_ticks_usec() if _profileMetrics != null else 0
	_CommitTick(tick, snapshot, fixedDelta)
	if captureDiagnostics:
		_lastDiagnosticTickCommitted = true
	if _profileMetrics != null:
		_profileMetrics.commitTickUsec += Time.get_ticks_usec() - phaseStart

	phaseStart = Time.get_ticks_usec() if _profileMetrics != null else 0
	_arrivalResolver.Resolve(tick, snapshot)
	if _profileMetrics != null:
		_profileMetrics.arrivalResolveUsec += Time.get_ticks_usec() - phaseStart
	if _dynamicRepathEnabled:
		_TrackBlockedMoves(tick)

	for data: CollisionGroup.AgentData in tick.agents:
		if data.canMove and not data.agent.HasPath():
			finishedUnitIds.append(data.unitId)

	return true


func Clear() -> void:
	_offenseTick = null
	_validatedSnapshot = null
	_lastDiagnosticTick = null
	_lastDiagnosticTickCommitted = false
	_agents.clear()
	_agentIndexByUnitId.clear()
	_blockedMoves.clear()
	_tickNumber = 0
	_collisionOccupancy.Clear()
	_collisionResolver = _CreateCollisionResolver()
	_arrivalResolver = MovementArrivalResolver.new(_navigationService)
	_collisionResolver.SetProfileMetrics(_profileMetrics)
	_arrivalResolver.SetProfileMetrics(_profileMetrics)
	lastError = ""


func _CreateCollisionResolver() -> CollisionResolver:
	if _offenseCollisionEnabled:
		return OffenseCollisionResolver.new(_navigationService)
	return CollisionResolver.new(_navigationService, _queueWaitEnabled, _dynamicRepathEnabled)


func _RebuildCollisionOccupancy() -> void:
	_collisionOccupancy.Clear()
	for agent: MovementAgent in _agents:
		_collisionOccupancy.RegisterUnit(agent.unitId, agent.position, agent.halfSize)


func _CaptureTick(blockedUnitIds: Dictionary[int, bool]) -> CollisionGroup:
	var tick: CollisionGroup
	if _offenseCollisionEnabled and not captureDiagnostics:
		if _offenseTick == null:
			_offenseTick = CollisionGroup.new()
		else:
			_offenseTick.Reuse()
		tick = _offenseTick
	else:
		tick = CollisionGroup.new()
	for agent: MovementAgent in _agents:
		var desiredPosition: Vector2 = agent.position
		var canMove: bool = (
			not blockedUnitIds.has(agent.unitId)
			and not agent.isPaused and agent.moveSpeed > 0 and agent.HasPath()
		)
		if canMove:
			desiredPosition = agent.GetDesiredPosition()
		tick.AddAgent(agent, desiredPosition, agent.moveSpeed, canMove)
	return tick


func _CommitTick(tick: CollisionGroup, snapshot: StageSnapshot, fixedDelta: float) -> void:
	for data: CollisionGroup.AgentData in tick.agents:
		data.agent.CommitMovement(data.nextPosition, fixedDelta)
		if not _offenseCollisionEnabled or data.nextPosition != data.startPosition:
			snapshot.UpdatePosition(data.unitId, data.nextPosition)


func _ValidateSnapshot(snapshot: StageSnapshot) -> bool:
	if snapshot.GetUnitCount() != _agents.size():
		lastError = "snapshot과 simulator의 유닛 수가 다릅니다."
		return false
	var snapshotRevision: int
	var collisionRevision: int
	if _offenseCollisionEnabled:
		snapshotRevision = snapshot.GetMembershipRevision()
		collisionRevision = _collisionOccupancy.GetMembershipRevision()
		if (
			snapshot == _validatedSnapshot and snapshotRevision == _validatedSnapshotRevision
			and collisionRevision == _validatedCollisionRevision
		):
			return true
	for agent: MovementAgent in _agents:
		if not snapshot.HasUnit(agent.unitId):
			lastError = "snapshot에 unitId %d가 없습니다." % agent.unitId
			return false
	if _offenseCollisionEnabled:
		_validatedSnapshot = snapshot
		_validatedSnapshotRevision = snapshotRevision
		_validatedCollisionRevision = collisionRevision
	return true


func _CanPlaceAgent(agent: MovementAgent, position: Vector2) -> bool:
	if (
		_navigationService != null
		and not _navigationService.CanPlaceStatic(position, agent.halfSize)
	):
		return false
	for other: MovementAgent in _agents:
		if other.unitId == agent.unitId:
			continue
		if MovementCollisionQuery.Overlaps(position, agent.halfSize, other.position, other.halfSize):
			return false
	return true


func _GetAgent(unitId: int) -> MovementAgent:
	var index: int = _agentIndexByUnitId.get(unitId, INVALID_INDEX)
	if index == INVALID_INDEX:
		return null
	return _agents[index]


func GetDiagnosticState(unitId: int) -> Dictionary:
	var agent: MovementAgent = _GetAgent(unitId)
	if agent == null:
		return { }
	var state: Dictionary = agent.GetDiagnosticState()
	state["tick_available"] = false
	if _lastDiagnosticTick == null:
		return state
	var data: CollisionGroup.AgentData = _lastDiagnosticTick.GetAgent(unitId)
	if data == null:
		return state
	var desiredDelta: Vector2 = data.desiredPosition - data.startPosition
	var committedDelta: Vector2 = data.nextPosition - data.startPosition if _lastDiagnosticTickCommitted else Vector2.ZERO
	state.merge(
		{
			"tick_available": true,
			"tick_committed": _lastDiagnosticTickCommitted,
			"tick_start_position": [data.startPosition.x, data.startPosition.y],
			"desired_delta": [desiredDelta.x, desiredDelta.y],
			"actual_delta": [committedDelta.x, committedDelta.y],
			"can_move_this_tick": data.canMove,
		},
		true,
	)
	return state


func _TrackBlockedMoves(tick: CollisionGroup) -> void:
	for data: CollisionGroup.AgentData in tick.agents:
		if data.blockingUnitId == INVALID_INDEX:
			_blockedMoves.erase(data.unitId)
			continue
		var blocker: CollisionGroup.AgentData = tick.GetAgent(data.blockingUnitId)
		if (
			blocker == null or not data.canMove or not data.agent.HasPath() or data.hasYieldPlan
			or (not _offenseCollisionEnabled and data.startPosition != data.nextPosition)
			or blocker.startPosition != blocker.nextPosition
		):
			_blockedMoves.erase(data.unitId)
			continue
		var blocked: BlockedMove = _blockedMoves.get(data.unitId)
		if blocked != null and blocked.blocker == blocker.agent and _MatchesBlockedMove(data.agent, blocked):
			continue
		blocked = BlockedMove.new()
		blocked.movementRevision = data.agent.movementRevision
		blocked.blocker = blocker.agent
		blocked.blockerRevision = blocker.agent.movementRevision
		blocked.blockerPosition = blocker.nextPosition
		blocked.retryTick = _tickNumber + (
			OFFENSE_BLOCKED_REPATH_DELAY_TICKS if _offenseCollisionEnabled else BLOCKED_REPATH_DELAY_TICKS
		)
		_blockedMoves[data.unitId] = blocked


func _MatchesBlockedMove(agent: MovementAgent, blocked: BlockedMove) -> bool:
	return (
		agent.movementRevision == blocked.movementRevision
		and blocked.blocker.movementRevision == blocked.blockerRevision
		and blocked.blocker.position == blocked.blockerPosition
	)


func _RecoverBlockedMove(blockedUnitIds: Dictionary[int, bool]) -> void:
	if _blockedMoves.is_empty() or _navigationService == null or not _navigationService.IsReady():
		return
	var staticRevision: int = _navigationService.GetStaticCollisionRevision()
	for unitId: int in _blockedMoves:
		var blocked: BlockedMove = _blockedMoves[unitId]
		if _tickNumber < blocked.retryTick or blockedUnitIds.has(unitId):
			continue
		var agent: MovementAgent = _GetAgent(unitId)
		if (
			agent == null or agent.isPaused or agent.moveSpeed <= 0 or not agent.HasPath()
			or _GetAgent(blocked.blocker.unitId) != blocked.blocker or not _MatchesBlockedMove(agent, blocked)
		):
			continue
		var lookAhead: float = maxf(REPATH_LOOK_AHEAD, float(agent.halfSize + blocked.blocker.halfSize) * 2.0)
		var steeringTarget: Vector2 = agent.GetSteeringTarget()
		if _offenseCollisionEnabled and MovementCollisionQuery.Overlaps(
			steeringTarget, agent.halfSize, blocked.blockerPosition, blocked.blocker.halfSize,
		):
			steeringTarget = agent.moveTarget
		var target: Vector2 = agent.position.move_toward(steeringTarget, lookAhead)
		if (
			_IsRepathStartStillBlocked(agent, blocked, staticRevision)
			or _AreJoinPointsStillBlocked(agent, target, blocked, staticRevision)
		):
			blocked.retryTick = _tickNumber + BLOCKED_JOIN_RECHECK_TICKS
			continue
		blocked.retryTick = _tickNumber + BLOCKED_REPATH_RETRY_TICKS
		if _profileMetrics != null:
			_profileMetrics.dynamicRepathRequests += 1
		var joinPoint: Vector2 = _GetRepathJoinPoint(agent, target, blocked)
		var usesWiderJoin: bool = not joinPoint.is_finite()
		if usesWiderJoin:
			joinPoint = _FindNearbyRepathJoin(agent, target, blocked)
			if not joinPoint.is_finite():
				blocked.failedJoinStaticRevision = staticRevision
				blocked.failedJoinTarget = target
				blocked.failedJoinHalfSize = agent.halfSize
				return
			blocked.blockedJoinPoints.clear()
		blocked.failedStartStaticRevision = -1
		var searchMargin: float = maxf(REPATH_SEARCH_MARGIN, lookAhead * 0.5)
		var bounds: Rect2 = Rect2(agent.position, Vector2.ZERO).expand(joinPoint)
		# 시작·도착 셀 보정과 탐색 여유 반올림도 점유 조회에 반영한다.
		bounds = bounds.grow(
			searchMargin + float(_navigationService.navigationData.cellSize) * 5.0,
		)
		var bodies: StageSnapshot.CollisionBodies = StageSnapshot.CollisionBodies.new()
		var count: int = _collisionOccupancy.FindCollisionBodiesInRect(
			bounds.get_center(), bounds.size * 0.5, bodies,
		)
		if _offenseCollisionEnabled:
			count = _KeepFixedRepathBodies(bodies, count, blockedUnitIds)
		var obstacles: MovementCollisionQuery.RepathObstacles = MovementCollisionQuery.RepathObstacles.new(
			bodies, count, agent.unitId, agent.halfSize,
		)
		var crowdedOffense: bool = (
			_offenseCollisionEnabled and (_collisionResolver as OffenseCollisionResolver).IsCrowded()
		)
		var expansionLimit: int = OFFENSE_CROWDED_REPATH_MAX_EXPANDED if crowdedOffense else 0
		var path: PackedVector2Array = _navigationService.FindPathAroundUnits(
			agent.position, joinPoint, agent.halfSize, searchMargin, obstacles.IsSegmentClear,
			count >= REPATH_CROWDED_BODY_COUNT, usesWiderJoin or crowdedOffense,
			expansionLimit, expansionLimit,
		)
		if not path.is_empty():
			_collisionResolver.SetRepath(agent, path)
			if _profileMetrics != null:
				_profileMetrics.dynamicRepathSuccesses += 1
		elif _navigationService.DidDynamicPathStartFail():
			_RememberBlockedRepathStart(agent, blocked, staticRevision)
		return


func _KeepFixedRepathBodies(
	bodies: StageSnapshot.CollisionBodies, count: int, blockedUnitIds: Dictionary[int, bool],
) -> int:
	# 오펜스에서는 고정된 방해물만 경로에 반영한다. 이동 중인 유닛은 매 틱 충돌 검사에 반영된다.
	var fixedCount: int = 0
	for i: int in count:
		var unitId: int = bodies.unitIds[i]
		var agent: MovementAgent = _GetAgent(unitId)
		if agent == null:
			continue
		if not blockedUnitIds.has(unitId) and not agent.isPaused and agent.moveSpeed > 0 and agent.HasPath():
			continue
		bodies.unitIds[fixedCount] = unitId
		bodies.positions[fixedCount] = bodies.positions[i]
		bodies.halfSizes[fixedCount] = bodies.halfSizes[i]
		fixedCount += 1
	return fixedCount


func _IsRepathStartStillBlocked(agent: MovementAgent, blocked: BlockedMove, staticRevision: int) -> bool:
	return (
		blocked.failedStartStaticRevision == staticRevision and blocked.failedStartHalfSize == agent.halfSize
		and blocked.failedStartPosition == agent.position
		and blocked.failedStartTopologyRevision == _collisionOccupancy.GetCollisionTopologyRevision()
		and _collisionOccupancy.AreCollisionRegionsUnchanged(
			blocked.failedStartRegions, blocked.failedStartRegionRevision,
		)
	)


func _RememberBlockedRepathStart(agent: MovementAgent, blocked: BlockedMove, staticRevision: int) -> void:
	var topologyRevision: int = _collisionOccupancy.GetCollisionTopologyRevision()
	if topologyRevision < 0:
		return
	var extent: float = _navigationService.GetDynamicPathStartSearchExtent() + float(agent.halfSize)
	blocked.failedStartRegions = _collisionOccupancy.GetCollisionQueryRegions(agent.position, Vector2.ONE * extent)
	blocked.failedStartRegionRevision = _collisionOccupancy.GetCollisionRegionRevision()
	blocked.failedStartTopologyRevision = topologyRevision
	blocked.failedStartStaticRevision = staticRevision
	blocked.failedStartHalfSize = agent.halfSize
	blocked.failedStartPosition = agent.position


func _AreJoinPointsStillBlocked(
	agent: MovementAgent, target: Vector2, blocked: BlockedMove, staticRevision: int,
) -> bool:
	if (
		blocked.failedJoinStaticRevision != staticRevision or blocked.failedJoinTarget != target
		or blocked.failedJoinHalfSize != agent.halfSize
	):
		return false
	# 후보마다 이전에 겹쳤던 유닛 하나만 확인해도 아직 막혔는지 알 수 있다.
	for point: Vector2 in blocked.blockedJoinPoints:
		var occupant: MovementAgent = blocked.blockedJoinPoints[point]
		if (
			_GetAgent(occupant.unitId) != occupant
			or not MovementCollisionQuery.Overlaps(point, agent.halfSize, occupant.position, occupant.halfSize)
		):
			return false
	return true


func _GetRepathJoinPoint(agent: MovementAgent, target: Vector2, blocked: BlockedMove) -> Vector2:
	blocked.failedJoinStaticRevision = -1
	blocked.blockedJoinPoints.clear()
	var occupant: MovementAgent = _GetAgent(_collisionOccupancy.FindOverlappingUnitId(
		target, agent.halfSize, agent.unitId,
	))
	if occupant == null and _navigationService.CanPlaceStatic(target, agent.halfSize):
		return target
	if occupant != null:
		blocked.blockedJoinPoints[target] = occupant
		# 목표 부근에 정착한 유닛도 점유를 유지하므로 원래 경로 옆에서 합류할 수 있다.
		var sideStep: Vector2 = agent.position.direction_to(target).orthogonal() * float(agent.halfSize * 2)
		if blocked.tryOppositeSide:
			sideStep = -sideStep
		blocked.tryOppositeSide = not blocked.tryOppositeSide
		for offset: Vector2 in [sideStep, -sideStep]:
			var point: Vector2 = target + offset
			if _IsRepathJoinClear(agent, point, target, blocked):
				blocked.blockedJoinPoints.clear()
				return point
	return Vector2.INF


func _FindNearbyRepathJoin(agent: MovementAgent, target: Vector2, blocked: BlockedMove) -> Vector2:
	if _agents.size() < REPATH_CROWDED_BODY_COUNT:
		return Vector2.INF
	var bounds: Rect2 = Rect2(agent.position, Vector2.ZERO).expand(target).grow(REPATH_SEARCH_MARGIN)
	var count: int = _collisionOccupancy.FindUnitIdsInRect(
		bounds.get_center(), bounds.size * 0.5, _repathCrowdBuffer,
	)
	if count < REPATH_CROWDED_BODY_COUNT:
		return Vector2.INF
	var direction: Vector2 = agent.position.direction_to(target)
	var clearance: float = float(agent.halfSize + blocked.blocker.halfSize)
	var side: Vector2 = direction.orthogonal() * clearance
	var distance: float = agent.position.distance_to(target)
	# 짧은 합류점도 진행 방향으로 방해 유닛의 충돌 박스를 지난 곳에서만 고른다.
	var blockerEnd: float = (blocked.blockerPosition - agent.position).dot(direction)
	blockerEnd += clearance * (absf(direction.x) + absf(direction.y))
	for fraction: float in REPATH_JOIN_DISTANCES:
		var forward: float = distance * fraction
		if forward < blockerEnd:
			continue
		var line: Vector2 = target if fraction == 1.0 else agent.position + direction * forward
		for offset: int in REPATH_JOIN_OFFSETS:
			var point: Vector2 = line + side * float(offset)
			if _IsRepathJoinClear(agent, point, line, blocked):
				return point
	return Vector2.INF


func _IsRepathJoinClear(agent: MovementAgent, point: Vector2, line: Vector2, blocked: BlockedMove) -> bool:
	if not _navigationService.SegmentClear(point, line, agent.halfSize):
		return false
	var occupant: MovementAgent = _GetAgent(_collisionOccupancy.FindOverlappingUnitId(
		point, agent.halfSize, agent.unitId,
	))
	if occupant == null:
		return true
	blocked.blockedJoinPoints[point] = occupant
	return false


func _RecoverInvalidPath(blockedUnitIds: Dictionary[int, bool], finishedUnitIds: Array[int]) -> bool:
	if _navigationService == null or not _navigationService.IsReady():
		return false
	for agent: MovementAgent in _agents:
		if blockedUnitIds.has(agent.unitId) or not agent.NeedsPathRebuild():
			continue
		if agent.pathRebuildAttempted:
			agent.ApplyRebuiltPath(PackedVector2Array())
			finishedUnitIds.append(agent.unitId)
			if _profileMetrics != null:
				_profileMetrics.pathRebuildFailures += 1
			continue
		if _profileMetrics != null:
			_profileMetrics.pathRebuildRequests += 1
		var previousMetrics: NavigationProfileMetrics
		if capturePathRebuildTiming:
			previousMetrics = _navigationService.GetProfileMetrics()
			lastPathRebuildMetrics = NavigationProfileMetrics.new()
			lastPathRebuildMetrics.capturePortalBatchDetails = true
			lastPathRebuildMetrics.portalBatchTick = Engine.get_physics_frames()
			lastPathRebuildUnitId = agent.unitId
			lastPathRebuildCommandId = agent.moveCommandId
			lastPathRebuildRevision = agent.movementRevision
			lastPathRebuildStart = agent.position
			lastPathRebuildTarget = agent.moveTarget
			lastPathRebuildHalfSize = agent.halfSize
			_navigationService.SetProfileMetrics(lastPathRebuildMetrics)
		var rebuildStart: int = Time.get_ticks_usec() if capturePathRebuildTiming else 0
		var path: PackedVector2Array = _navigationService.RebuildPath(
			agent.position,
			agent.moveTarget,
			agent.halfSize,
			_offenseCollisionEnabled,
		)
		if capturePathRebuildTiming:
			lastPathRebuildUsec = Time.get_ticks_usec() - rebuildStart
			_navigationService.SetProfileMetrics(previousMetrics)
		if not path.is_empty() and not Math.IsSamePoint(path[path.size() - 1], agent.moveTarget):
			path = PackedVector2Array()
		agent.ApplyRebuiltPath(path)
		if capturePathRebuildTiming:
			lastPathRebuildWaypointCount = path.size()
			lastPathRebuildSucceeded = true
		if path.is_empty() or agent.NeedsPathRebuild():
			if capturePathRebuildTiming:
				lastPathRebuildSucceeded = false
			if not path.is_empty():
				agent.ApplyRebuiltPath(PackedVector2Array())
			if _profileMetrics != null:
				_profileMetrics.pathRebuildFailures += 1

		if not agent.HasPath():
			finishedUnitIds.append(agent.unitId)
		return true
	return false
