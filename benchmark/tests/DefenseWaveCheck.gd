extends SceneTree

var _failures: int = 0


func _initialize() -> void:
	_Run.call_deferred()


func _Check(ok: bool, label: String) -> void:
	if not ok:
		push_error(label)
		_failures += 1


func _Run() -> void:
	var scene: PackedScene = load("res://scene/DefenseScene.tscn")
	var battle: Node = scene.instantiate()
	battle.Initialize(DefenseStartData.CreateStandalone())
	# 이름이 바뀌어도 맵에 지정한 Key로 생성해야 한다.
	battle.get_node("SpawnPoints/SpawnPoint0").name = "Front"
	root.add_child(battle)
	var manager: Node = battle.get_node("DefenseSceneManager")
	manager.enableTimingDiagnostics = false
	var spawn: RefCounted = manager._spawnController
	var schedule: Array[DefenseSpawnData] = [
		DefenseSpawnData.new(0, 0, 1003, 1, 1),
		DefenseSpawnData.new(16, 1, 1004, 1, 1),
		DefenseSpawnData.new(17, 0, 1005, 1, 2),
	]
	var invalid: Array[DefenseSpawnData] = []
	_Check(not spawn.PrepareSchedule(invalid).is_empty(), "빈 전투 방지")
	invalid.append(DefenseSpawnData.new(0, 99, 1000, 1))
	_Check(not spawn.PrepareSchedule(invalid).is_empty(), "누락된 스폰 지점")
	invalid[0] = DefenseSpawnData.new(0, 0, 0, 1)
	_Check(not spawn.PrepareSchedule(invalid).is_empty(), "아군 스폰 방지")
	schedule[0].count = 101
	_Check(not spawn.PrepareSchedule(schedule).is_empty(), "한 행 생성 한도")
	schedule[0].count = 1
	schedule[0].wave = 2
	_Check(not spawn.PrepareSchedule(schedule).is_empty(), "웨이브 번호 역행")
	schedule[0].wave = 1
	_Check(spawn.PrepareSchedule(schedule).is_empty(), "여러 시각을 포함한 웨이브")

	var ready: bool = (
		battle.initialized
		and manager.AddDeployment(Vector2i(4, 2), 2, 100, Vector2(576, 320))
		and manager.ConfirmDeployment()
		and manager.AddInstallableDeployment(Vector2i(6, 6), 500, Vector2(832, 832))
		and manager.ConfirmInstallableDeployment()
		and manager.AssignMercenaryToCP(0)
		and manager.ConfirmMercenaryAssignment()
	)
	_Check(ready, "전투 준비")
	if ready:
		manager.set_physics_process(false)
		manager._spawnManager.Initialize(schedule)
		_CheckBattle(manager)
	battle.free()
	print("DefenseWaveCheck failures=", _failures)
	quit(1 if _failures > 0 else 0)


func _CheckBattle(manager: Node) -> void:
	var enemies: DefenseEnemyManager = manager._enemyManager
	manager._physics_process(1.0 / 60.0)
	_Check(manager.GetCurrentWave() == 1 and enemies.GetActiveCount() == 2, "0ms와 16ms 동시 처리")
	manager._physics_process(1.0 / 60.0)
	_Check(manager.GetCurrentWave() == 2 and enemies.GetActiveCount() == 3, "생존 적이 있어도 17ms에 다음 웨이브")
	if enemies.GetActiveCount() != 3:
		return
	var siege: Enemy = enemies.GetCharacterByIndex(0)
	var machine: Unit = manager._machineManager.GetCharacterByIndex(0)
	var targeting: DefenseTargetingManager = manager._targetingManager
	_Check(targeting.GetTarget(siege) == machine, "병기 우선 추격")
	manager._machineManager.TakeDamage(machine, machine.currentHp)
	for i: int in 8:
		manager._physics_process(1.0 / 60.0)
	_Check(targeting.GetTarget(siege) == manager._cp, "병기 파괴 후 일반 추격 복귀")

	# 횟수 제한을 우회하는 비정상 입력도 승리 처리하지 않는다.
	var errors: Array[String] = []
	var results: Array[DefenseResult] = []
	manager.BattleFailed.connect(errors.append)
	manager.DefenseFinished.connect(results.append)
	manager._OnEnemySpawnBatchRequested(0, 1000, 201)
	_Check(errors.size() == 1 and results.is_empty(), "스폰 실패와 승패 판정 분리")
	_Check(manager.GetPhase() == manager.DefensePhase.FINISHED, "실패 시 전투 중단")
