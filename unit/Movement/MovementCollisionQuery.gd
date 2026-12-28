class_name MovementCollisionQuery
extends RefCounted

const SEARCH_ITERATIONS: int = 24
const SWEEP_ROUNDING_RATIO: float = 1.00000012
const YIELD_STATIC_CACHE_TICKS: int = 13
const YIELD_STATIC_CACHE_BUCKET_COUNT: int = YIELD_STATIC_CACHE_TICKS + 1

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
	var result: TravelQuery = TravelQuery.new()
	result.distance = distance
	result.requestedDistance = distance
	result.reservationRevision = reservationRevision
	result.nearbyUnitCount = _FindNearbyUnitCount(data, direction, distance, occupancy)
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


func _FindNearbyUnitCount(
	data: CollisionGroup.AgentData,
	direction: Vector2,
	distance: float,
	occupancy: StageSnapshot,
) -> int:
	var movement: Vector2 = direction * distance
	var center: Vector2 = data.startPosition + movement * 0.5
	var extent: Vector2 = movement.abs() * 0.5 + Vector2.ONE * float(data.halfSize)
	# The separately rounded endpoint must still fit inside the shared broad-phase bounds.
	var endpoint: Vector2 = data.startPosition + movement
	var extentX: float = maxf(absf(data.startPosition.x - center.x), absf(endpoint.x - center.x)) + data.halfSize
	var extentY: float = maxf(absf(data.startPosition.y - center.y), absf(endpoint.y - center.y)) + data.halfSize
	if extentX > extent.x:
		extent.x = extentX * SWEEP_ROUNDING_RATIO
	if extentY > extent.y:
		extent.y = extentY * SWEEP_ROUNDING_RATIO
	return occupancy.FindCollisionBodiesInRect(center, extent, _travelBodies)


func _StaticSegmentClear(data: CollisionGroup.AgentData, endpoint: Vector2) -> bool:
	return (
		_navigationService == null
		or _navigationService.SegmentClear(data.startPosition, endpoint, data.halfSize)
	)
