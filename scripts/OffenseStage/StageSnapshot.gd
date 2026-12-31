class_name StageSnapshot
extends RefCounted

const SPATIAL_CELL_SIZE: int = 64
const DEFAULT_SLOT_CAPACITY: int = 512

class CollisionBodies:
	var unitIds: PackedInt32Array = []
	var positions: PackedVector2Array = []
	var halfSizes: PackedInt32Array = []


var _slots: UnitSlotStorage
var _slotsByCell: Dictionary[Vector2i, Array] = { }
var _spatialCellSize: int = SPATIAL_CELL_SIZE
var _indexByCenter: bool
var _halfSizeCounts: Dictionary[int, int] = {}
var _maxIndexedHalfSize: int = 0
var _membershipRevision: int = 0
var _collisionTopologyRevision: int = -1
var _collisionRegionRevision: int = 0
var _collisionRegionRevisions: Dictionary[Vector2i, int] = {}


func _init(
	initialCapacity: int = DEFAULT_SLOT_CAPACITY,
	spatialCellSize: int = SPATIAL_CELL_SIZE,
	indexByCenter: bool = false,
	trackCollisionRegions: bool = false,
) -> void:
	_slots = UnitSlotStorage.new(initialCapacity)
	_indexByCenter = indexByCenter
	if _indexByCenter and trackCollisionRegions:
		_collisionTopologyRevision = 0
	if is_finite(spatialCellSize) and spatialCellSize > 0.0:
		_spatialCellSize = spatialCellSize


func GetUnitCount() -> int:
	return _slots.GetUnitCount()


func GetMembershipRevision() -> int:
	return _membershipRevision


func GetSlotCapacity() -> int:
	return _slots.GetSlotCapacity()


func HasUnit(unitId: int) -> bool:
	return _slots.HasUnit(unitId)


func GetPosition(unitId: int) -> Vector2:
	var slot: int = _getSlotOrError(unitId)

	if slot == UnitSlotStorage.INVALID_SLOT:
		return Vector2.ZERO

	return _slots.GetPosition(slot)


func GetHalfSize(unitId: int) -> int:
	var slot: int = _getSlotOrError(unitId)

	if slot == UnitSlotStorage.INVALID_SLOT:
		return 0

	return _slots.GetHalfSize(slot)


func GetUnitIds() -> Array[int]:
	return _slots.GetUnitIds()


func RegisterUnit(unitId: int, position: Vector2, halfSize: int) -> void:
	var slot: int = _slots.Allocate(unitId, position, halfSize)

	if slot == UnitSlotStorage.INVALID_SLOT:
		return

	if _indexByCenter:
		_halfSizeCounts[halfSize] = _halfSizeCounts.get(halfSize, 0) + 1
		_maxIndexedHalfSize = maxi(_maxIndexedHalfSize, halfSize)
	var extent: Vector2 = Vector2.ZERO if _indexByCenter else Vector2.ONE * float(halfSize)
	var minCell: Vector2i = _getCell(position - extent)
	var maxCell: Vector2i = minCell if _indexByCenter else _getCell(position + extent)

	_slots.SetCellBounds(slot, minCell, maxCell)
	_addSlotToCells(slot, minCell, maxCell)
	_membershipRevision += 1
	if _collisionTopologyRevision >= 0:
		_collisionTopologyRevision += 1


func UnregisterUnit(unitId: int) -> void:
	var slot: int = _slots.FindSlot(unitId)

	if slot == UnitSlotStorage.INVALID_SLOT:
		return

	var minCell: Vector2i = _slots.GetMinCell(slot)
	var maxCell: Vector2i = _slots.GetMaxCell(slot)

	_removeSlotFromCells(slot, minCell, maxCell)
	if _indexByCenter:
		var halfSize: int = _slots.GetHalfSize(slot)
		var remaining: int = _halfSizeCounts[halfSize] - 1
		if remaining > 0:
			_halfSizeCounts[halfSize] = remaining
		else:
			_halfSizeCounts.erase(halfSize)
			if halfSize == _maxIndexedHalfSize:
				_maxIndexedHalfSize = 0
				for size: int in _halfSizeCounts:
					_maxIndexedHalfSize = maxi(_maxIndexedHalfSize, size)
	_slots.ReleaseSlot(slot)
	_membershipRevision += 1
	if _collisionTopologyRevision >= 0:
		_collisionTopologyRevision += 1


func UpdatePosition(unitId: int, position: Vector2) -> void:
	var slot: int = _getSlotOrError(unitId)

	if slot == UnitSlotStorage.INVALID_SLOT:
		return

	_updateSlot(slot, position)


func Clear() -> void:
	_membershipRevision += 1
	if _collisionTopologyRevision >= 0:
		_collisionTopologyRevision += 1
		_collisionRegionRevisions.clear()
	_slotsByCell.clear()
	_slots.Clear()
	_halfSizeCounts.clear()
	_maxIndexedHalfSize = 0


func FindUnitIdsInCircle(center: Vector2, radius: float) -> Array[int]:
	var result: Array[int] = []

	if radius < 0.0:
		push_error("검색 반경은 0 이상이어야 합니다.")
		return result

	var radiusVector: Vector2 = Vector2(radius, radius)
	var minCell: Vector2i = _getQueryCell(center, radiusVector, -1.0)
	var maxCell: Vector2i = _getQueryCell(center, radiusVector, 1.0)
	var radiusSquared: float = radius * radius
	var queryStamp: int = 0 if _indexByCenter else _slots.BeginQuery()

	for cellX: int in range(minCell.x, maxCell.x + 1):
		for cellY: int in range(minCell.y, maxCell.y + 1):
			var cell: Vector2i = Vector2i(cellX, cellY)

			if not _slotsByCell.has(cell):
				continue

			var cellSlots: Array = _slotsByCell[cell]

			for slot: int in cellSlots:
				if not _indexByCenter and not _slots.TryMarkQuerySlot(slot, queryStamp):
					continue

				if _intersectsCircle(slot, center, radiusSquared):
					result.append(_slots.GetUnitId(slot))

	return result


func FindUnitIdsInRect(center: Vector2, halfExtent: Vector2, resultBuffer: PackedInt32Array) -> int:
	return _FindUnitsInRect(center, halfExtent, resultBuffer)


func FindCollisionBodiesInRect(center: Vector2, halfExtent: Vector2, bodies: CollisionBodies) -> int:
	return _FindUnitsInRect(center, halfExtent, bodies.unitIds, bodies)


func FindOverlappingUnitId(center: Vector2, halfSize: int, excludedUnitId: int) -> int:
	var extent: Vector2 = Vector2.ONE * float(halfSize)
	var first: Vector2i = _getQueryCell(center, extent, -1.0)
	var last: Vector2i = _getQueryCell(center, extent, 1.0)
	var unitIds: PackedInt32Array = _slots.GetUnitIdsForQuery()
	var positions: PackedVector2Array = _slots.GetPositionsForQuery()
	var halfSizes: PackedInt32Array = _slots.GetHalfSizesForQuery()
	for x: int in range(first.x, last.x + 1):
		for y: int in range(first.y, last.y + 1):
			var cell: Vector2i = Vector2i(x, y)
			if not _slotsByCell.has(cell):
				continue
			for slot: int in _slotsByCell[cell]:
				if unitIds[slot] == excludedUnitId:
					continue
				var reach: float = float(halfSize + halfSizes[slot])
				var position: Vector2 = positions[slot]
				if absf(position.x - center.x) < reach and absf(position.y - center.y) < reach:
					return unitIds[slot]
	return -1


func GetCollisionTopologyRevision() -> int:
	return _collisionTopologyRevision


func GetCollisionRegionRevision() -> int:
	return _collisionRegionRevision


func GetCollisionQueryRegions(center: Vector2, halfExtent: Vector2) -> Rect2i:
	var extent: Vector2 = halfExtent.abs()
	var first: Vector2i = _GetCollisionRegion(_getQueryCell(center, extent, -1.0))
	var last: Vector2i = _GetCollisionRegion(_getQueryCell(center, extent, 1.0))
	return Rect2i(first, last - first + Vector2i.ONE)


func AreCollisionRegionsUnchanged(bounds: Rect2i, revision: int) -> bool:
	for x: int in range(bounds.position.x, bounds.end.x):
		for y: int in range(bounds.position.y, bounds.end.y):
			if _collisionRegionRevisions.get(Vector2i(x, y), 0) > revision:
				return false
	return true


func _FindUnitsInRect(
	center: Vector2,
	halfExtent: Vector2,
	resultBuffer: PackedInt32Array,
	bodies: CollisionBodies = null,
) -> int:
	var requiredCapacity: int = _slots.GetSlotCapacity()
	if resultBuffer.size() < requiredCapacity:
		resultBuffer.resize(requiredCapacity)
	var includeBodies: bool = bodies != null
	var positions: PackedVector2Array
	var halfSizes: PackedInt32Array
	if includeBodies:
		positions = bodies.positions
		halfSizes = bodies.halfSizes
		if positions.size() < requiredCapacity:
			positions.resize(requiredCapacity)
			halfSizes.resize(requiredCapacity)

	var slotUnitIds: PackedInt32Array = _slots.GetUnitIdsForQuery()
	var slotPositions: PackedVector2Array = _slots.GetPositionsForQuery()
	var slotHalfSizes: PackedInt32Array = _slots.GetHalfSizesForQuery()
	var resultCount: int = 0
	var extent: Vector2 = Vector2(absf(halfExtent.x), absf(halfExtent.y))
	var minCell: Vector2i = _getQueryCell(center, extent, -1.0)
	var maxCell: Vector2i = _getQueryCell(center, extent, 1.0)
	var queryStamp: int = 0 if _indexByCenter else _slots.BeginQuery()

	for cellX: int in range(minCell.x, maxCell.x + 1):
		for cellY: int in range(minCell.y, maxCell.y + 1):
			var cell: Vector2i = Vector2i(cellX, cellY)

			if not _slotsByCell.has(cell):
				continue

			var cellSlots: Array = _slotsByCell[cell]

			for slot: int in cellSlots:
				if not _indexByCenter and not _slots.TryMarkQuerySlot(slot, queryStamp):
					continue

				var position: Vector2 = slotPositions[slot]
				var halfSize: int = slotHalfSizes[slot]
				if not (
					absf(position.x - center.x) <= extent.x + halfSize
					and absf(position.y - center.y) <= extent.y + halfSize
				):
					continue

				resultBuffer[resultCount] = slotUnitIds[slot]
				if includeBodies:
					positions[resultCount] = position
					halfSizes[resultCount] = halfSize
				resultCount += 1

	return resultCount


func FindUnitIdsInRadius(center: Vector2, radius: float) -> Array[int]:
	return FindUnitIdsInCircle(center, radius)


func FindUnitIdsInBounds(
	center: Vector2,
	halfExtent: Vector2,
	resultBuffer: PackedInt32Array,
) -> int:
	return FindUnitIdsInRect(center, halfExtent, resultBuffer)


func _getSlotOrError(unitId: int) -> int:
	var slot: int = _slots.FindSlot(unitId)

	if slot == UnitSlotStorage.INVALID_SLOT:
		push_error("StageSnapshot에 unitId %d가 없습니다." % unitId)

	return slot


func _updateSlot(slot: int, position: Vector2) -> void:
	var oldMinCell: Vector2i = _slots.GetMinCell(slot)
	var oldMaxCell: Vector2i = _slots.GetMaxCell(slot)
	var extent: Vector2 = Vector2.ZERO if _indexByCenter else Vector2.ONE * float(_slots.GetHalfSize(slot))
	var newMinCell: Vector2i = _getCell(position - extent)
	var newMaxCell: Vector2i = newMinCell if _indexByCenter else _getCell(position + extent)

	if not _slots.UpdateState(slot, position):
		return

	if _collisionTopologyRevision >= 0:
		# 같은 셀 안에서 움직여도 최초 접촉 거리가 달라질 수 있다.
		_collisionRegionRevision += 1
		var oldRegion: Vector2i = _GetCollisionRegion(oldMinCell)
		var newRegion: Vector2i = _GetCollisionRegion(newMinCell)
		_collisionRegionRevisions[oldRegion] = _collisionRegionRevision
		if newRegion != oldRegion:
			_collisionRegionRevisions[newRegion] = _collisionRegionRevision

	if oldMinCell == newMinCell and oldMaxCell == newMaxCell:
		return

	_removeSlotFromCells(slot, oldMinCell, oldMaxCell)
	_addSlotToCells(slot, newMinCell, newMaxCell)
	_slots.SetCellBounds(slot, newMinCell, newMaxCell)


func _intersectsCircle(slot: int, center: Vector2, radiusSquared: float) -> bool:
	var unitPosition: Vector2 = _slots.GetPosition(slot)
	var halfSize: float = float(_slots.GetHalfSize(slot))
	var minPosition: Vector2 = unitPosition - Vector2(halfSize, halfSize)
	var maxPosition: Vector2 = unitPosition + Vector2(halfSize, halfSize)
	var closestPoint: Vector2 = Vector2(
		clampf(center.x, minPosition.x, maxPosition.x),
		clampf(center.y, minPosition.y, maxPosition.y),
	)

	return center.distance_squared_to(closestPoint) <= radiusSquared


func _addSlotToCells(slot: int, minCell: Vector2i, maxCell: Vector2i) -> void:
	for cellX: int in range(minCell.x, maxCell.x + 1):
		for cellY: int in range(minCell.y, maxCell.y + 1):
			var cell: Vector2i = Vector2i(cellX, cellY)
			var cellSlots: Array = []

			if _slotsByCell.has(cell):
				cellSlots = _slotsByCell[cell]

			cellSlots.append(slot)
			_slotsByCell[cell] = cellSlots


func _removeSlotFromCells(slot: int, minCell: Vector2i, maxCell: Vector2i) -> void:
	for cellX: int in range(minCell.x, maxCell.x + 1):
		for cellY: int in range(minCell.y, maxCell.y + 1):
			var cell: Vector2i = Vector2i(cellX, cellY)

			if not _slotsByCell.has(cell):
				continue

			var cellSlots: Array = _slotsByCell[cell]
			var slotIndex: int = cellSlots.find(slot)

			if slotIndex < 0:
				continue

			var lastIndex: int = cellSlots.size() - 1

			if slotIndex != lastIndex:
				cellSlots[slotIndex] = cellSlots[lastIndex]

			cellSlots.pop_back()

			if cellSlots.is_empty():
				_slotsByCell.erase(cell)
			else:
				_slotsByCell[cell] = cellSlots


func _getCell(position: Vector2) -> Vector2i:
	return Vector2i(floori(position.x / _spatialCellSize), floori(position.y / _spatialCellSize))


func _GetCollisionRegion(cell: Vector2i) -> Vector2i:
	# 인접한 2×2 셀을 묶어 조회당 확인할 버전 수를 줄인다.
	return Vector2i(cell.x >> 1, cell.y >> 1)


func _getQueryCell(center: Vector2, extent: Vector2, side: float) -> Vector2i:
	if not _indexByCenter:
		return _getCell(center + extent * side)
	# Only the cell search is widened; each body still uses its own footprint in the exact test.
	return Vector2i(
		floori((center.x + side * (extent.x + _maxIndexedHalfSize)) / _spatialCellSize),
		floori((center.y + side * (extent.y + _maxIndexedHalfSize)) / _spatialCellSize),
	)
