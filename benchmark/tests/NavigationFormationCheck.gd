extends SceneTree

const HALF_SIZE: int = 16

var _failures: int = 0


class CountingNavigation extends NavigationService:
	var searchCount: int = 0

	func FindPath(start: Vector2, target: Vector2, halfSize: int) -> PackedVector2Array:
		searchCount += 1
		return super.FindPath(start, target, halfSize)


func _initialize() -> void:
	_Run.call_deferred()


func _Check(ok: bool, label: String) -> void:
	if not ok:
		push_error(label)
		_failures += 1


func _Run() -> void:
	var battle: Node = load("res://scene/DefenseScene.tscn").instantiate()
	root.add_child(battle)
	var manager: Node = battle.get_node("DefenseSceneManager")
	var ready: bool = (
		manager.AddDeployment(Vector2i(4, 2), 2, 100, Vector2(576, 320))
		and manager.ConfirmDeployment()
		and manager.ConfirmInstallableDeployment()
		and manager.AssignMercenaryToCP(0)
		and manager.ConfirmMercenaryAssignment()
	)
	_Check(ready, "지휘소에 주인공 배치")
	if ready:
		manager.set_physics_process(false)
		var navigation: CountingNavigation = CountingNavigation.new()
		navigation.navigationData = manager.navigationData
		navigation.Ready()
		var target: Vector2 = manager._cpManager.GetCP().global_position
		_CheckSkeletons(manager, navigation, target)
		_CheckDetour(navigation, target)
	battle.free()
	print("NavigationFormationCheck failures=", _failures)
	quit(1 if _failures > 0 else 0)


func _CheckSkeletons(manager: Node, navigation: CountingNavigation, target: Vector2) -> void:
	# 기본 맵 1번 스폰 지점에서 지휘소를 향하는 해골병 7마리만 시뮬레이션한다.
	var skeleton: CharacterData = root.get_node("GameDataManager").GetCharacterData(1002)
	if manager._spawnController.SpawnBatch(1, skeleton, 7) != 7:
		_Check(false, "해골병 7마리 생성")
		return
	var snapshot: StageSnapshot = manager._unitRuntime.GetStageSnapshot()
	var starts: PackedVector2Array = []
	var ids: Array[int] = []
	var center: Vector2 = Vector2.ZERO
	for index: int in 7:
		var enemy: Unit = manager._enemyManager.GetCharacterByIndex(index)
		ids.append(enemy.unitId)
		var start: Vector2 = snapshot.GetPosition(enemy.unitId)
		starts.append(start)
		center += start
	center /= float(starts.size())

	var paths: Array[PackedVector2Array] = navigation.BuildPaths(starts, target, HALF_SIZE)
	_Check(navigation.searchCount == 1, "직선 진형의 공용 경로 탐색 1회")
	var blocked: int = 0
	for index: int in starts.size():
		var goal: Vector2 = target + (starts[index] - center)
		if not navigation.CanPlaceStatic(goal, HALF_SIZE):
			blocked += 1
			goal = target
		_Check(
			index < paths.size() and not paths[index].is_empty() and Math.IsSamePoint(paths[index][-1], goal),
			"해골병 %d의 진형 유지 또는 지휘소 합류" % index,
		)
	_Check(blocked == 3, "진형 목적지 7개 중 3개가 지형에 막히는 조건")

	for tick: int in 30:
		_Check(manager._unitRuntime.Simulate(1.0 / 60.0), "이동 처리")
		manager._targetingManager.Update()
	for index: int in ids.size():
		var position: Vector2 = snapshot.GetPosition(ids[index])
		_Check(
			position.distance_to(target) < starts[index].distance_to(target) - HALF_SIZE,
			"해골병 %d의 지휘소 접근" % index,
		)


func _CheckDetour(navigation: CountingNavigation, target: Vector2) -> void:
	# 오른쪽 방에서 출발하면 직진이 불가능하므로 꺾이는 공용 경로를 재사용해야 한다.
	var starts: PackedVector2Array = [Vector2(2800, 982), Vector2(2800, 1018)]
	_Check(not navigation.SegmentClear(starts[0], target, HALF_SIZE), "직선 이동이 막힌 조건")
	navigation.searchCount = 0
	var paths: Array[PackedVector2Array] = navigation.BuildPaths(starts, target, HALF_SIZE)
	_Check(navigation.searchCount == 1, "우회 진형의 공용 경로 탐색 1회")
	if paths.size() != 2 or paths[0].size() < 2 or paths[1].is_empty():
		_Check(false, "우회 경로 생성")
		return
	_Check(Math.IsSamePoint(paths[0][-1], target), "막힌 자리만 공용 목적지 사용")
	_Check(Math.IsSamePoint(paths[1][-1], target + Vector2(0, 18)), "가능한 자리의 진형 유지")
	var previous: Vector2 = starts[0]
	for point: Vector2 in paths[0]:
		_Check(navigation.SegmentClear(previous, point, HALF_SIZE), "공용 경로 합류 및 이동 가능")
		previous = point
