class_name MovementCollisionQuery
extends RefCounted

const SEARCH_ITERATIONS: int = 24
const SWEEP_ROUNDING_RATIO: float = 1.00000012
const YIELD_STATIC_CACHE_TICKS: int = 13
const YIELD_STATIC_CACHE_BUCKET_COUNT: int = YIELD_STATIC_CACHE_TICKS + 1
const BLOCKED_TRAVEL_CACHE_PER_UNIT: int = 6

class TravelQuery:
	var distance: float
	var blockerIds: Array[int] = []
	var requestedDistance: float
	var reservationRevision: int
	var nearbyUnitCount: int
	var savedNearbyBodies: StageSnapshot.CollisionBodies

class YieldStaticDistance:
	var distance: float
	var lastUsedTick: int = -1

class BlockedTravel:
	var direction: Vector2
	var requestedDistance: float
	var regions: Rect2i
	var regionRevision: int
	var blockerIds: Array[int]
	var nearbyUnitCount: int

class BlockedTravelForUnit:
	var position: Vector2
	var halfSize: int
	var entries: Array[BlockedTravel] = []

class RepathObstacles:
	const CELL_SIZE: float = 32.0

	var _bodies: StageSnapshot.CollisionBodies
	var _cells: Dictionary[Vector2i, Array] = {}
	var _halfSize: int
	var _visited: PackedInt32Array
	var _queryId: int = 0

	func _init(bodies: StageSnapshot.CollisionBodies, count: int, unitId: int, halfSize: int) -> void:
		_bodies = bodies
		_halfSize = halfSize
		_visited.resize(count)
		for index: int in count:
			if bodies.unitIds[index] == unitId:
				continue
			# 이동 유닛의 반폭만큼 펼쳐 중심 좌표의 이동 구간으로 후보를 고른다.
			var extent: Vector2 = Vector2.ONE * float(halfSize + bodies.halfSizes[index])
			var center: Vector2 = bodies.positions[index]
			var first: Vector2i = _GetCell(center - extent)
			var last: Vector2i = _GetCell(center + extent)
			for y: int in range(first.y, last.y + 1):
				for x: int in range(first.x, last.x + 1):
					var cell: Vector2i = Vector2i(x, y)
					if not _cells.has(cell):
						_cells[cell] = []
					_cells[cell].append(index)

	func IsSegmentClear(start: Vector2, end: Vector2) -> bool:
		var sweepMin: Vector2 = start.min(end)
		var sweepMax: Vector2 = start.max(end)
		var first: Vector2i = _GetCell(sweepMin)
		var last: Vector2i = _GetCell(sweepMax)
		if first == last and not _cells.has(first):
			return true
		var isAxisAligned: bool = start.x == end.x or start.y == end.y
		var distance: float = -1.0
		var direction: Vector2
		_queryId += 1
		for y: int in range(first.y, last.y + 1):
			for x: int in range(first.x, last.x + 1):
				var cell: Vector2i = Vector2i(x, y)
				if not _cells.has(cell):
					continue
				for index: int in _cells[cell]:
					if _visited[index] == _queryId:
						continue
					_visited[index] = _queryId
					var center: Vector2 = _bodies.positions[index]
					var halfSize: int = _bodies.halfSizes[index]
					var reach: float = float(_halfSize + halfSize)
					if isAxisAligned:
						if (
							center.x > sweepMin.x - reach and center.x < sweepMax.x + reach
							and center.y > sweepMin.y - reach and center.y < sweepMax.y + reach
						):
							return false
						continue
					if absf(end.x - center.x) < reach and absf(end.y - center.y) < reach:
						return false
					if distance < 0.0:
						distance = start.distance_to(end)
						direction = start.direction_to(end)
					if MovementCollisionQuery.FirstContactDistance(start, direction, center, reach) < distance:
						return false
		return true

	func _GetCell(position: Vector2) -> Vector2i:
		return Vector2i((position / CELL_SIZE).floor())

var _navigationService: NavigationService
var _nearbyBodies := StageSnapshot.CollisionBodies.new()
var _travelBodies := StageSnapshot.CollisionBodies.new()
var _latestTravel: TravelQuery
var _staticCollisionRevision: int = -1
var _twoTicksBackStaticDistances: Dictionary[Array, float] = {}
var _previousStaticDistances: Dictionary[Array, float] = {}
var _staticDistances: Dictionary[Array, float] = {}
var _staticTravelTick: int = 0
var _yieldStaticDistances: Dictionary[Array, YieldStaticDistance] = {}
var _yieldStaticKeysByTick: Array[Array] = []
var _blockedTravelOccupancy: StageSnapshot
var _blockedTravelTopologyRevision: int = -1
var _blockedTravelByUnit: Dictionary[int, BlockedTravelForUnit] = {}


func _init(navigationService: NavigationService) -> void:
	_navigationService = navigationService


func BeginStaticTravelTick() -> void:
	if _navigationService == null:
		return
	var revision: int = _navigationService.GetStaticCollisionRevision()
	if revision != _staticCollisionRevision:
		_staticCollisionRevision = revision
		_staticDistances.clear()
		_previousStaticDistances.clear()
		_yieldStaticDistances.clear()
		_yieldStaticKeysByTick.clear()
	var expired: Dictionary[Array, float] = _twoTicksBackStaticDistances
	_twoTicksBackStaticDistances = _previousStaticDistances
	_previousStaticDistances = _staticDistances
	_staticDistances = expired
	_staticDistances.clear()
	_staticTravelTick += 1
	if not _yieldStaticKeysByTick.is_empty():
		_ExpireYieldStaticDistances()


func QueryTravel(
	data: CollisionGroup.AgentData,
	direction: Vector2,
	distance: float,
	occupancy: StageSnapshot,
	reservationRevision: int,
) -> TravelQuery:
	var topologyRevision: int = occupancy.GetCollisionTopologyRevision()
	var unitCache: BlockedTravelForUnit
	var entry: BlockedTravel
	if topologyRevision >= 0:
		# 등록·제거로 최대 반폭이나 조회 대상이 바뀔 수 있다.
		if occupancy != _blockedTravelOccupancy or topologyRevision != _blockedTravelTopologyRevision:
			_blockedTravelByUnit.clear()
			_blockedTravelOccupancy = occupancy
			_blockedTravelTopologyRevision = topologyRevision
		unitCache = _blockedTravelByUnit.get(data.unitId)
		if unitCache != null and (unitCache.position != data.startPosition or unitCache.halfSize != data.halfSize):
			unitCache = null
		if unitCache != null:
			for candidate: BlockedTravel in unitCache.entries:
				if candidate.direction == direction and candidate.requestedDistance == distance:
					entry = candidate
					break
		if entry != null and occupancy.AreCollisionRegionsUnchanged(entry.regions, entry.regionRevision):
			var cached: TravelQuery = TravelQuery.new()
			cached.distance = 0.0
			cached.requestedDistance = distance
			cached.reservationRevision = reservationRevision
			cached.blockerIds = entry.blockerIds
			cached.nearbyUnitCount = entry.nearbyUnitCount
			_latestTravel = cached
			return cached

	var result: TravelQuery = TravelQuery.new()
	result.distance = distance
	result.requestedDistance = distance
	result.reservationRevision = reservationRevision
	var movement: Vector2 = direction * distance
	var center: Vector2 = data.startPosition + movement * 0.5
	var extent: Vector2 = movement.abs() * 0.5 + Vector2.ONE * float(data.halfSize)
	# 반올림된 끝점도 주변 몸체의 조회 범위에 포함한다.
	var endpoint: Vector2 = data.startPosition + movement
	var extentX: float = maxf(absf(data.startPosition.x - center.x), absf(endpoint.x - center.x)) + data.halfSize
	var extentY: float = maxf(absf(data.startPosition.y - center.y), absf(endpoint.y - center.y)) + data.halfSize
	if extentX > extent.x:
		extent.x = extentX * SWEEP_ROUNDING_RATIO
	if extentY > extent.y:
		extent.y = extentY * SWEEP_ROUNDING_RATIO
	result.nearbyUnitCount = occupancy.FindCollisionBodiesInRect(center, extent, _travelBodies)
	_latestTravel = result
	var unitIds: PackedInt32Array = _travelBodies.unitIds
	var positions: PackedVector2Array = _travelBodies.positions
	var halfSizes: PackedInt32Array = _travelBodies.halfSizes
	for index: int in result.nearbyUnitCount:
		var otherId: int = unitIds[index]
		if otherId == data.unitId:
			continue
		var contactDistance: float = FirstContactDistance(
			data.startPosition, direction, positions[index], float(data.halfSize + halfSizes[index]),
		)
		if contactDistance < distance:
			result.blockerIds.append(otherId)
			result.distance = minf(result.distance, contactDistance)
	result.blockerIds.sort()
	# 양의 이동 거리는 끝점 검사에 실제 주변 몸체 목록이 필요하다.
	if topologyRevision >= 0 and result.distance == 0.0 and not result.blockerIds.is_empty():
		if unitCache == null:
			unitCache = BlockedTravelForUnit.new()
			unitCache.position = data.startPosition
			unitCache.halfSize = data.halfSize
			_blockedTravelByUnit[data.unitId] = unitCache
		# 인덱스 구성과 후보가 같으면 조회 영역도 같다.
		if entry == null:
			entry = BlockedTravel.new()
			entry.direction = direction
			entry.requestedDistance = distance
			if unitCache.entries.size() >= BLOCKED_TRAVEL_CACHE_PER_UNIT:
				unitCache.entries.pop_front()
			entry.regions = occupancy.GetCollisionQueryRegions(center, extent)
			unitCache.entries.append(entry)
		entry.regionRevision = occupancy.GetCollisionRegionRevision()
		entry.blockerIds = result.blockerIds
		entry.nearbyUnitCount = result.nearbyUnitCount
	return result


func PreserveTravelNeighbors(travel: TravelQuery) -> void:
	# A suspended candidate with a positive step may need the list after a child runs.
	if travel == _latestTravel and travel.distance > 0.0 and travel.savedNearbyBodies == null:
		var saved := StageSnapshot.CollisionBodies.new()
		saved.unitIds = _travelBodies.unitIds.slice(0, travel.nearbyUnitCount)
		saved.positions = _travelBodies.positions.slice(0, travel.nearbyUnitCount)
		saved.halfSizes = _travelBodies.halfSizes.slice(0, travel.nearbyUnitCount)
		travel.savedNearbyBodies = saved


func GetStaticTravelDistance(
	data: CollisionGroup.AgentData,
	direction: Vector2,
	maxDistance: float,
	forYield: bool = false,
) -> float:
	if _staticCollisionRevision < 0:
		return _MeasureStaticTravelDistance(data, direction, maxDistance)
	var key: Array = [data.startPosition, direction, maxDistance, data.halfSize]
	var yieldEntry: YieldStaticDistance = _yieldStaticDistances.get(key) if forYield else null
	var current: Variant = _staticDistances.get(key)
	if current != null:
		if forYield:
			_RememberYieldStaticDistance(key, yieldEntry, current)
		return current
	var cached: Variant = _previousStaticDistances.get(key)
	if cached == null:
		cached = _twoTicksBackStaticDistances.get(key)
	if cached == null and yieldEntry != null:
		cached = yieldEntry.distance
	var distance: float = cached if cached != null else _MeasureStaticTravelDistance(
		data, direction, maxDistance,
	)
	_staticDistances[key] = distance
	if forYield:
		_RememberYieldStaticDistance(key, yieldEntry, distance)
	return distance


func _ExpireYieldStaticDistances() -> void:
	var expiredKeys: Array = _yieldStaticKeysByTick[_staticTravelTick % YIELD_STATIC_CACHE_BUCKET_COUNT]
	for key: Array in expiredKeys:
		var entry: YieldStaticDistance = _yieldStaticDistances.get(key)
		# 최근에 다시 사용된 키는 새로 등록된 버킷에서 만료를 처리한다.
		if entry != null and _staticTravelTick - entry.lastUsedTick > YIELD_STATIC_CACHE_TICKS:
			_yieldStaticDistances.erase(key)
	expiredKeys.clear()


func _RememberYieldStaticDistance(key: Array, entry: YieldStaticDistance, distance: float) -> void:
	if entry == null:
		entry = YieldStaticDistance.new()
		entry.distance = distance
		_yieldStaticDistances[key] = entry
	if entry.lastUsedTick == _staticTravelTick:
		return
	if _yieldStaticKeysByTick.is_empty():
		for index: int in range(YIELD_STATIC_CACHE_BUCKET_COUNT):
			_yieldStaticKeysByTick.append([])
	entry.lastUsedTick = _staticTravelTick
	_yieldStaticKeysByTick[_staticTravelTick % YIELD_STATIC_CACHE_BUCKET_COUNT].append(key)


func _MeasureStaticTravelDistance(
	data: CollisionGroup.AgentData,
	direction: Vector2,
	maxDistance: float,
) -> float:
	if _StaticSegmentClear(data, data.startPosition + direction * maxDistance):
		return maxDistance
	var clearDistance: float = 0.0
	var blockedDistance: float = maxDistance
	for iteration: int in range(SEARCH_ITERATIONS):
		var distance: float = (clearDistance + blockedDistance) * 0.5
		if _StaticSegmentClear(data, data.startPosition + direction * distance):
			clearDistance = distance
		else:
			blockedDistance = distance
	return clearDistance


func GetSafeEndpoint(
	data: CollisionGroup.AgentData,
	direction: Vector2,
	travel: TravelQuery,
	occupancy: StageSnapshot,
	reservationRevision: int,
) -> Vector2:
	if (
		travel.reservationRevision != reservationRevision
		or (travel.distance > 0.0 and travel != _latestTravel and travel.savedNearbyBodies == null)
	):
		travel = QueryTravel(data, direction, travel.requestedDistance, occupancy, reservationRevision)
	var distance: float = travel.distance
	if distance == 0.0:
		return data.startPosition
	var bodies: StageSnapshot.CollisionBodies = (
		_travelBodies if travel == _latestTravel else travel.savedNearbyBodies
	)
	var endpoint: Vector2 = data.startPosition + direction * distance
	if _IsPositionClearInList(
		endpoint, data.halfSize, data.unitId, bodies, travel.nearbyUnitCount,
	):
		return endpoint
	var clearDistance: float = 0.0
	var blockedDistance: float = distance
	for iteration: int in range(SEARCH_ITERATIONS):
		var testDistance: float = (clearDistance + blockedDistance) * 0.5
		var testPosition: Vector2 = data.startPosition + direction * testDistance
		if _IsPositionClearInList(
			testPosition, data.halfSize, data.unitId, bodies, travel.nearbyUnitCount,
		):
			clearDistance = testDistance
		else:
			blockedDistance = testDistance
	return data.startPosition + direction * clearDistance


func IsPositionClear(
	position: Vector2,
	halfSize: int,
	ignoredUnitId: int,
	occupancy: StageSnapshot,
) -> bool:
	var extent: Vector2 = Vector2.ONE * float(halfSize)
	var nearbyUnitCount: int = occupancy.FindCollisionBodiesInRect(
		position,
		extent,
		_nearbyBodies,
	)
	return _IsPositionClearInList(
		position, halfSize, ignoredUnitId, _nearbyBodies, nearbyUnitCount,
	)


func _IsPositionClearInList(
	position: Vector2,
	halfSize: int,
	ignoredUnitId: int,
	bodies: StageSnapshot.CollisionBodies,
	nearbyUnitCount: int,
) -> bool:
	var unitIds: PackedInt32Array = bodies.unitIds
	var positions: PackedVector2Array = bodies.positions
	var halfSizes: PackedInt32Array = bodies.halfSizes
	for index: int in nearbyUnitCount:
		var otherId: int = unitIds[index]
		if otherId == ignoredUnitId:
			continue
		if Overlaps(position, halfSize, positions[index], halfSizes[index]):
			return false
	return true


static func Overlaps(
	firstPosition: Vector2,
	firstHalfSize: int,
	secondPosition: Vector2,
	secondHalfSize: int,
) -> bool:
	var extent: float = float(firstHalfSize + secondHalfSize)
	return (
		absf(firstPosition.x - secondPosition.x) < extent
		and absf(firstPosition.y - secondPosition.y) < extent
	)


static func FirstContactDistance(
	origin: Vector2,
	direction: Vector2,
	center: Vector2,
	expandedHalfSize: float,
) -> float:
	var relative: Vector2 = center - origin
	var horizontal: bool = direction.y == 0.0
	if horizontal or direction.x == 0.0:
		var lateralOffset: float = relative.y if horizontal else relative.x
		if absf(lateralOffset) >= expandedHalfSize:
			return INF
		var forwardOffset: float = relative.x if horizontal else relative.y
		var speed: float = direction.x if horizontal else direction.y
		if speed == 0.0:
			return INF if absf(forwardOffset) >= expandedHalfSize else 0.0
		var nearHalfSize: float = expandedHalfSize if speed > 0.0 else -expandedHalfSize
		var enter: float = (forwardOffset - nearHalfSize) / speed
		var exit: float = (forwardOffset + nearHalfSize) / speed
		if enter >= exit or exit <= 0.0:
			return INF
		return maxf(0.0, enter)

	var enterDistance: float = -INF
	var exitDistance: float = INF
	for axis: int in range(2):
		var first: float = (relative[axis] - expandedHalfSize) / direction[axis]
		var second: float = (relative[axis] + expandedHalfSize) / direction[axis]
		enterDistance = maxf(enterDistance, minf(first, second))
		exitDistance = minf(exitDistance, maxf(first, second))
	if enterDistance >= exitDistance or exitDistance <= 0.0:
		return INF
	return maxf(0.0, enterDistance)


func _StaticSegmentClear(data: CollisionGroup.AgentData, endpoint: Vector2) -> bool:
	return (
		_navigationService == null
		or _navigationService.SegmentClear(data.startPosition, endpoint, data.halfSize)
	)
