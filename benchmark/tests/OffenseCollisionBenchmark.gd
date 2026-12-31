extends SceneTree

const DELTA: float = 1.0 / 60.0
const TARGET := Vector2(1204, 461)
const NARROW_UNITS: int = 5
const LOAD_UNITS: int = 500
const FIXED_UNITS: int = 8
const NARROW_SAMPLE_END: int = 600
const NARROW_TIMEOUT: int = 1200
const LOAD_SAMPLE_END: int = 241

var _verify: bool
var _trace: bool
var _samples: bool


func _initialize() -> void:
	_Run.call_deferred()


func _Run() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	_verify = args.has("--verify")
	_trace = args.has("--trace")
	_samples = args.has("--samples")
	var packed: PackedScene = load("res://scene/OffenseScene.tscn")
	var ally: PackedScene = load("res://unit/types/scenes/Ally.tscn")
	if packed == null or ally == null:
		printerr("FAIL: Offense benchmark scene or ally resource failed to load.")
		quit(1)
		return
	var narrowPassed: bool = _RunCase(packed, ally, NARROW_UNITS)
	var loadPassed: bool = _RunCase(packed, ally, LOAD_UNITS)
	quit(0 if narrowPassed and loadPassed else 1)


func _RunCase(packed: PackedScene, ally: PackedScene, count: int) -> bool:
	var scene: Node = packed.instantiate()
	root.add_child(scene)
	var manager: OffenseSceneManager = scene.get_node("OffenseSceneManager")
	manager.set_physics_process(false)
	var runtime: UnitRuntime = manager._unitRuntime
	var simulator: MovementSimulator = runtime._movementSimulator
	var snapshot: StageSnapshot = runtime.GetStageSnapshot()
	var metrics := MovementProfileMetrics.new()
	simulator.SetProfileMetrics(metrics)
	simulator.capturePathRebuildTiming = _trace
	var navigationMetrics: NavigationProfileMetrics
	if _trace:
		navigationMetrics = NavigationProfileMetrics.new()
		manager._navigationService.SetProfileMetrics(navigationMetrics)

	var units: Array[Unit] = []
	for index: int in NARROW_UNITS:
		units.append(scene.get_node("UnitRoot/Unit%d" % index))
	if count > NARROW_UNITS and not _RegisterExtraAllies(manager, snapshot, ally, units, count - NARROW_UNITS):
		return _Fail(scene, "extra ally registration failed")
	if units.size() != count or snapshot.GetUnitCount() != count + FIXED_UNITS:
		return _Fail(scene, "unexpected unit count")
	var fixedPositions: Dictionary[int, Vector2] = {}
	if _verify:
		for index: int in range(NARROW_UNITS, NARROW_UNITS + FIXED_UNITS):
			var unit: Unit = scene.get_node("UnitRoot/Unit%d" % index)
			fixedPositions[unit.unitId] = unit.global_position

	var selector: SelectController = scene.get_node("SelectController")
	var controller: CommandController = scene.get_node("CommandController")
	selector._ApplySelection(units, false)
	if controller.IssueMoveCommand(TARGET) != count:
		return _Fail(scene, "movement command was not accepted")

	var totalUsec: Array[int] = []
	var collisionUsec: Array[int] = []
	var recoveryUsec: Array[int] = []
	var tickSamples: Array[Array] = []
	var firstTickUsec: int = 0
	var completedAt: int = -1
	var lastTick: int = 0
	var isNarrow: bool = count == NARROW_UNITS
	var sampleEnd: int = NARROW_SAMPLE_END if isNarrow else LOAD_SAMPLE_END
	var timeout: int = NARROW_TIMEOUT if isNarrow else LOAD_SAMPLE_END
	for tick: int in range(1, timeout + 1):
		var collisionBefore: int = metrics.collisionResolveUsec
		var recoveryBefore: int = metrics.pathRebuildUsec
		var sidesBefore: int = metrics.alternateCandidateQueries
		var dynamicBefore: int = metrics.dynamicRepathRequests
		var expandedBefore: int = navigationMetrics.gridExpanded if _trace else 0
		var started: int = Time.get_ticks_usec()
		manager._physics_process(DELTA)
		var elapsed: int = Time.get_ticks_usec() - started

		if simulator._collisionResolver._tickNumber != tick or not simulator.lastError.is_empty():
			return _Fail(scene, "simulation failed at tick %d" % tick)
		lastTick = tick
		if tick == 1:
			firstTickUsec = elapsed
		elif tick <= sampleEnd:
			totalUsec.append(elapsed)
			collisionUsec.append(metrics.collisionResolveUsec - collisionBefore)
			recoveryUsec.append(metrics.pathRebuildUsec - recoveryBefore)
			tickSamples.append([tick, elapsed, collisionUsec[-1], recoveryUsec[-1]])

		if _verify:
			var sideQueries: int = metrics.alternateCandidateQueries - sidesBefore
			var error: String = _CheckReservations(simulator, snapshot, fixedPositions, sideQueries)
			if not error.is_empty():
				return _Fail(scene, "tick %d: %s" % [tick, error])
		if _trace:
			_TraceRecovery(simulator, metrics, tick, dynamicBefore, expandedBefore, navigationMetrics)
		if isNarrow:
			if completedAt < 0 and _CountMoving(units, simulator) == 0:
				completedAt = tick
			if tick >= sampleEnd and completedAt >= 0:
				break

	var remaining: int = _CountMoving(units, simulator)
	var result: Dictionary = {
		"moving_units": count,
		"occupancy": snapshot.GetUnitCount(),
		"elapsed_ticks": lastTick,
		"sample_count": totalUsec.size(),
		"first_tick_us": firstTickUsec,
		"completed_at": completedAt,
		"completed_units": count - remaining,
		"callback": _Summarize(totalUsec),
		"collision": _Summarize(collisionUsec),
		"rebuild": _Summarize(recoveryUsec),
		"dynamic_requests": metrics.dynamicRepathRequests,
		"dynamic_success": metrics.dynamicRepathSuccesses,
		"static_rebuild_requests": metrics.pathRebuildRequests,
		"static_rebuild_failures": metrics.pathRebuildFailures,
	}
	if _samples:
		result["samples_tick_callback_collision_rebuild_us"] = tickSamples
	print("MEASURE ", JSON.stringify(result))
	if isNarrow and completedAt < 0:
		return _Fail(scene, "five-unit case did not finish within %d ticks" % timeout)
	scene.free()
	return true


func _RegisterExtraAllies(
	manager: OffenseSceneManager, snapshot: StageSnapshot, ally: PackedScene,
	units: Array[Unit], extraCount: int,
) -> bool:
	var placements: Array[Vector2] = []
	var limit: Vector2 = manager.GetNavigationWorldRect().end - Vector2(30.0, 30.0)
	for y: int in range(42, int(limit.y), 40):
		for x: int in range(40, mini(1210, int(limit.x)), 40):
			var position := Vector2(x, y)
			if not manager._navigationService.SegmentClear(position, position, 16):
				continue
			if not snapshot.FindUnitIdsInRadius(position, 24.0).is_empty():
				continue
			placements.append(position)
			if placements.size() == extraCount:
				break
		if placements.size() == extraCount:
			break
	if placements.size() != extraCount:
		return false
	for position: Vector2 in placements:
		var unit: Unit = ally.instantiate()
		if manager.RegisterUnit(unit, position) < 0:
			unit.free()
			return false
		units.append(unit)
	return true


func _CheckReservations(
	simulator: MovementSimulator, snapshot: StageSnapshot, fixedPositions: Dictionary[int, Vector2],
	sideQueries: int,
) -> String:
	var resolver: OffenseCollisionResolver = simulator._collisionResolver as OffenseCollisionResolver
	if resolver == null:
		return "offense collision resolver is unavailable"
	var sideLimit: int = (
		OffenseCollisionResolver.CROWDED_SIDE_QUERIES_PER_TICK
		if resolver.IsCrowded() else OffenseCollisionResolver.SIDE_QUERIES_PER_TICK
	)
	if sideQueries > sideLimit:
		return "side query limit exceeded"
	for data: CollisionGroup.AgentData in resolver._group.agents:
		if fixedPositions.has(data.unitId) and data.nextPosition != fixedPositions[data.unitId]:
			return "fixed unit %d moved" % data.unitId
		var otherId: int = snapshot.FindOverlappingUnitId(data.nextPosition, data.halfSize, data.unitId)
		if otherId >= 0:
			return "units %d and %d overlap" % [data.unitId, otherId]
	return ""


func _TraceRecovery(
	simulator: MovementSimulator, metrics: MovementProfileMetrics, tick: int, dynamicBefore: int,
	expandedBefore: int, navigationMetrics: NavigationProfileMetrics,
) -> void:
	if simulator.lastPathRebuildMetrics != null:
		print("STATIC_RECOVERY ", JSON.stringify({
			"tick": tick,
			"unit_id": simulator.lastPathRebuildUnitId,
			"elapsed_us": simulator.lastPathRebuildUsec,
			"success": simulator.lastPathRebuildSucceeded,
			"navigation": simulator.lastPathRebuildMetrics.ToDictionary(),
			"portal_search": simulator.lastPathRebuildMetrics.GetPortalBatchDetails(),
		}))
	elif metrics.dynamicRepathRequests > dynamicBefore:
		print("DYNAMIC_REPATH ", JSON.stringify({
			"tick": tick,
			"grid_expanded": navigationMetrics.gridExpanded - expandedBefore,
		}))


func _CountMoving(units: Array[Unit], simulator: MovementSimulator) -> int:
	var remaining: int = 0
	for unit: Unit in units:
		if unit.fsm.GetStateId() != UnitFSM.State.IDLE or simulator.IsUnitMoving(unit.unitId):
			remaining += 1
	return remaining


func _Summarize(samples: Array[int]) -> Dictionary:
	var total: int = 0
	for sample: int in samples:
		total += sample
	samples.sort()
	return {
		"avg_us": float(total) / samples.size(),
		"p95_us": samples[ceili(samples.size() * 0.95) - 1],
		"max_us": samples[-1],
	}


func _Fail(scene: Node, reason: String) -> bool:
	printerr("FAIL: ", reason)
	scene.free()
	return false
