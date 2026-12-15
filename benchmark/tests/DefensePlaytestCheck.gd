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
	var bridge := DefenseBridge.new()
	var campaign := CampaignState.new()
	for start: DefenseStartData in [null, bridge.CreateStartData(campaign, 100)]:
		var battle: Node = scene.instantiate()
		if start != null:
			battle.Initialize(start)
		root.add_child(battle)
		var manager: Node = battle.get_node("DefenseSceneManager")
		_Check(battle.initialized and manager._spawnDataList.size() == 4, "1주기 CSV 초기화")
		if battle.initialized and _Deploy(manager):
			manager._physics_process(1.0 / 60.0)
			_Check(manager._enemyManager.GetActiveCount() == 10, "CSV 첫 등장")
		else:
			_Check(false, "CSV 배치")
		battle.free()
	bridge.free()

	var editor: Node = load("res://editor/Editor.tscn").instantiate()
	root.add_child(editor)
	var data: RefCounted = editor._editor.GetMapData()
	var playtest: Node = editor._playtest
	var point: RefCounted = data.spawnPoints[0]
	var key: int = 9223372036854775807
	point.key = key
	point.position = Vector2(660, 750)
	data.waves.clear()
	_Reject(editor, "빈 웨이브")
	for count: int in [0, 101, 9223372036854775807]:
		data.waves.assign([DefenseSpawnData.new(0, key, 1001, count)])
		_Reject(editor, "수량 %d" % count)
	data.waves.clear()
	for i: int in 3:
		data.waves.append(DefenseSpawnData.new(i, key, 1001, 100 if i < 2 else 1))
	_Reject(editor, "첫 틱 201마리")
	data.waves.clear()
	for i: int in 11:
		data.waves.append(DefenseSpawnData.new(i * 100, key, 1001, 100 if i < 10 else 1))
	_Reject(editor, "총 1001마리")
	data.waves.assign([DefenseSpawnData.new(0, key, 1001, 3)])
	point.position = Vector2(4095, 0)
	_Reject(editor, "Navigation 배치 불가")
	point.position = Vector2(660, 750)
	data.waves.append(DefenseSpawnData.new(250, key, 1000, 2))
	data.waves.append(DefenseSpawnData.new(250, key, 1002, 1))
	editor._UpdateStatus()
	var before: String = editor._file.Encode(data)
	Engine.time_scale = 1.25
	Engine.physics_ticks_per_second = 75
	editor._Play()
	if not playtest.IsActive():
		push_error(editor._message.dialog_text)
		quit(1)
		return
	var runtime: Node = playtest._battle.get_node("DefenseSceneManager")
	_Check(runtime._spawnDataList[0] != data.waves[0], "웨이브 복사")
	if not _Deploy(runtime):
		quit(1)
		return
	runtime.SetBattleSpeed(2)
	for tick: int in 17:
		runtime._physics_process(1.0 / 60.0)
		var expected: int = 3 if runtime.GetElapsedTimeMs() < 250 else 6
		_Check(runtime._enemyManager.GetActiveCount() == expected, "시간별 등장 수")
		if tick == 0:
			var first: Node2D = runtime._enemyManager.GetCharacterByIndex(0)
			_Check(first.global_position.distance_to(point.position) < 30, "편집 위치 적용")
	var keys: Array[int] = [1001, 1001, 1001, 1000, 1000, 1002]
	for i: int in runtime._enemyManager.GetActiveCount():
		_Check(i < keys.size() and runtime._enemyManager.GetCharacterByIndex(i).characterKey == keys[i], "등장 순서")
	runtime.PauseBattle()
	_Check(paused, "일시정지")
	playtest.Stop()
	await process_frame
	await process_frame
	_Check(not paused and Engine.time_scale == 1.25 and Engine.physics_ticks_per_second == 75, "시간 복원")
	_Check(editor.visible and editor._dirty and editor._file.Encode(data) == before, "미저장 편집본 복원")
	print("DefensePlaytestCheck failures=", _failures)
	quit(0 if _failures == 0 else 1)


func _Reject(editor: Node, label: String) -> void:
	editor._Play()
	_Check(not editor._playtest.IsActive() and editor._message.visible and editor.visible, label)
	editor._message.hide()


func _Deploy(manager: Node) -> bool:
	manager.enableTimingDiagnostics = false
	var ready: bool = (
		manager.AddDeployment(Vector2i(4, 2), 2, 100, Vector2(576, 320))
		and manager.ConfirmDeployment()
		and manager.ConfirmInstallableDeployment()
		and manager.AssignMercenaryToCP(0)
		and manager.ConfirmMercenaryAssignment()
	)
	manager.set_physics_process(false)
	return ready
