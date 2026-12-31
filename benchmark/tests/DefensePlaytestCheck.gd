extends SceneTree

var _failures: int = 0


# 내장 맵의 모든 지휘소 후보가 같은 영역에 있어 사거리 경계는 목적지 보정을 모의한다.
class ApproachNavigation extends NavigationService:
	var offset: float

	func GetComponentId(_position: Vector2, _halfSize: int) -> int:
		return 0

	func GetNearestReachablePoint(position: Vector2, _halfSize: int, _reference: Vector2) -> Vector2:
		return position + Vector2(offset, 0)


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
		_Check(battle._cp.global_position == Vector2(576, 192), "기존 지휘소 위치")
		var manager: Node = battle.get_node("DefenseSceneManager")
		var entries: Array[DefenseSpawnData] = root.get_node("GameDataManager").GetDefenseSpawnData(1)
		_Check(battle.initialized and not entries.is_empty() and manager._spawnDataList == entries, "1주기 CSV 초기화")
		if battle.initialized and _Deploy(manager):
			manager._physics_process(1.0 / 60.0)
			_Check(manager._enemyManager.GetActiveCount() == 10, "CSV 첫 등장")
		else:
			_Check(false, "CSV 배치")
		battle.free()
	bridge.free()

	var editor: Node = load("res://editor/Editor.tscn").instantiate()
	root.add_child(editor)
	editor.OpenWorkspace()
	var data: RefCounted = editor.GetActiveContent()._editor.GetMapData()
	var playtest: Node = editor.GetActiveContent()._playtest
	_Check(data.commandPostCell == Vector2i(4, 1), "기본 지휘소 셀")
	_Check(_CheckMapFiles(editor.GetActiveContent()._file, data), "지휘소 파일 검증 완료")
	_Check(_CheckApproach(), "지휘소 접근 검사 완료")
	data.commandPostCell = Vector2i.ZERO
	_Reject(editor, "막힌 지휘소")
	data.commandPostCell = Vector2i(32, 0)
	_Reject(editor, "맵 밖 지휘소")
	data.commandPostCell = Vector2i(12, 15)
	if _failures > 0:
		quit(1)
		return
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
	var before: String = editor.GetActiveContent()._file.Encode(data)
	Engine.time_scale = 1.25
	Engine.physics_ticks_per_second = 75
	editor._Play()
	if not playtest.IsActive():
		push_error(editor._message.dialog_text)
		quit(1)
		return
	var runtime: Node = playtest._battle.get_node("DefenseSceneManager")
	_Check(runtime._spawnDataList[0] != data.waves[0], "웨이브 복사")
	if not _CheckDeployment(playtest._battle):
		push_error("지휘소 이동 후 배치 실패")
		quit(1)
		return
	# 물리 틱의 마지막 밀리초와 바로 다음 예약이 사전 검사와 같은 틱으로 배정되어야 한다.
	var schedule: Dictionary = {0: 1, 16: 1, 17: 2, 100: 6, 101: 7, 250: 15, 251: 16, 1000: 60}
	for timeMs: int in schedule:
		_Check(DefenseStartData.DefenseBattleMapData.GetSpawnTick(timeMs) == schedule[timeMs], "예약 틱 %dms" % timeMs)
	runtime.SetBattleSpeed(2)
	for tick: int in 17:
		runtime._physics_process(1.0 / 60.0)
		for timeMs: int in schedule:
			_Check((runtime.GetElapsedTimeMs() >= timeMs) == (tick + 1 >= schedule[timeMs]), "실제 틱 %d / %dms" % [tick + 1, timeMs])
		var expected: int = 3 if tick + 1 < DefenseStartData.DefenseBattleMapData.GetSpawnTick(250) else 6
		_Check(runtime._enemyManager.GetActiveCount() == expected, "시간별 등장 수")
		if tick == 0:
			var first: Node2D = runtime._enemyManager.GetCharacterByIndex(0)
			_Check(first.global_position.distance_to(point.position) < 30, "편집 위치 적용")
	var keys: Array[int] = [1001, 1001, 1001, 1000, 1000, 1002]
	for i: int in runtime._enemyManager.GetActiveCount():
		_Check(i < keys.size() and runtime._enemyManager.GetCharacterByIndex(i).characterKey == keys[i], "등장 순서")
	_Check(PathFollower._navigationService == runtime._navigationService, "전투 Navigation 연결")
	runtime.PauseBattle()
	_Check(paused, "일시정지")
	playtest.Stop()
	await process_frame
	await process_frame
	_Check(PathFollower._navigationService == null, "테스트 종료 후 Navigation 해제")
	_Check(not paused and Engine.time_scale == 1.25 and Engine.physics_ticks_per_second == 75, "시간 복원")
	_Check(editor.visible and editor._dirty and editor.GetActiveContent()._file.Encode(data) == before, "미저장 편집본 복원")
	_Check(_CheckAttack(editor), "이동한 지휘소 추격 및 공격")
	await process_frame
	await process_frame
	_Check(PathFollower._navigationService == null, "재실행 후 Navigation 해제")
	editor._Play()
	if playtest.IsActive():
		var replacement := NavigationService.new()
		PathFollower.SetNavigationService(replacement)
		playtest.Stop()
		await process_frame
		await process_frame
		_Check(PathFollower._navigationService == replacement, "다른 Navigation 참조 유지")
		PathFollower.ClearNavigationService(replacement)
	else:
		_Check(false, "Navigation 교체 검사 시작")
	print("DefensePlaytestCheck failures=", _failures)
	quit(0 if _failures == 0 else 1)


func _CheckApproach() -> bool:
	var validator: Script = load("res://editor/defense/DefensePlaytestValidator.gd")
	var navigation := ApproachNavigation.new()
	var stats: CharacterStats = root.get_node("GameDataManager").GetCharacterData(1001).stats
	var target := Vector2(1600, 1984)
	var spawn := target + Vector2(500, 0)
	navigation.offset = stats.Get(CharacterStats.Type.ATK_RANGE) + 32
	_Check(validator._CanReachAttackRange(navigation, spawn, 16, stats, target, 16), "외곽 사거리 경계")
	navigation.offset += 1
	_Check(not validator._CanReachAttackRange(navigation, spawn, 16, stats, target, 16), "접근 불가")
	_Check(validator._CanReachAttackRange(navigation, target + Vector2(64, 0), 16, stats, target, 16), "즉시 공격")
	return true


func _CheckMapFiles(io: RefCounted, data: RefCounted) -> bool:
	var folder: String = "user://cp-check-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	if DirAccess.make_dir_absolute(folder) != OK:
		return false
	var path: String = folder.path_join("map.json")
	var document: Dictionary = JSON.parse_string(io.Encode(data))
	document.erase("commandPostCell")
	for version: int in [2, 1]:
		document.formatVersion = version
		if version == 1:
			document.erase("waves")
		var original: String = JSON.stringify(document)
		if not _WriteFixture(path, original):
			return false
		var legacy: RefCounted = io.Read(folder)
		if legacy == null or legacy.commandPostCell != Vector2i(4, 1):
			return false
		_Check(legacy.waves.size() == (data.waves.size() if version == 2 else 0), "구버전 웨이브")
		_Check(FileAccess.get_file_as_string(path) == original, "구버전 원본 유지")

	document = JSON.parse_string(io.Encode(data))
	_Check(document.formatVersion == 3, "저장 버전")
	for invalid: Variant in [null, {}, {"x": -1, "y": 1}, {"x": 32, "y": 1},
			{"x": 4294967300, "y": 1}, {"x": 4.5, "y": 1}, {"x": "4", "y": 1}, {"x": 0, "y": 0}]:
		document.commandPostCell = invalid
		if not _WriteFixture(path, JSON.stringify(document)):
			return false
		_Check(io.Read(folder) == null, "지휘소 셀 오류 거부 %s" % [invalid])
	data.commandPostCell = Vector2i(12, 15)
	if not io.Write(folder, data):
		return false
	var contents: String = io.Encode(data)
	data.commandPostCell = Vector2i.ZERO
	_Check(not io.Write(folder, data), "막힌 지휘소 저장 거부")
	var result: RefCounted = io.Read(folder)
	_Check(result != null and io.Encode(result) == contents, "버전 3 왕복 및 원본 보존")
	return DirAccess.remove_absolute(path) == OK and DirAccess.remove_absolute(folder) == OK


func _WriteFixture(path: String, contents: String) -> bool:
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return false
	var ok: bool = file.store_string(contents)
	file.close()
	return ok


func _CheckDeployment(battle: Node) -> bool:
	var manager: Node = battle._defenseSceneManager
	manager.enableTimingDiagnostics = false
	var flow: RefCounted = battle._deploymentFlowController
	var cell := Vector2i(12, 15)
	var old := Vector2i(4, 1)
	var center := Vector2(1600, 1984)
	_Check(battle._cp.global_position == center, "지휘소 월드 좌표")
	var camera: Camera2D = battle._worldCamera
	var halfView: Vector2 = camera.get_viewport_rect().size / camera.zoom * 0.5
	var bounds: Rect2 = camera.worldRect
	var expected: Vector2 = center.clamp(bounds.position + halfView, bounds.end - halfView)
	_Check(camera.global_position.is_equal_approx(expected), "지휘소 카메라 경계 보정")
	_Check(not flow._CanInteractDeploymentCell(cell), "지휘소 병력 배치 금지")
	_Check(flow._CanInteractDeploymentCell(old), "이전 셀 병력 배치 허용")
	if not manager.AddDeployment(old, 2, 100, flow._deploymentGrid.CellToWorldCenter(old)):
		return false
	flow._OnConfirmDeploymentPressed()
	_Check(not flow._CanInteractDeploymentCell(cell), "지휘소 설치물 배치 금지")
	flow._OnConfirmDeploymentPressed()
	flow._OnMercenaryButtonPressed(0)
	if not flow._mercenaryAssignmentPhase.Place(cell):
		return false
	_Check(manager.GetCPMercenaryKey() == 0, "지휘소 용병 배정")
	flow._OnConfirmDeploymentPressed()
	manager.set_physics_process(false)
	return manager.GetPhase() == manager.DefensePhase.BATTLE


func _CheckAttack(editor: Node) -> bool:
	var data: RefCounted = editor.GetActiveContent()._editor.GetMapData()
	data.spawnPoints[0].position = Vector2(1792, 1984)
	data.waves.assign([DefenseSpawnData.new(0, data.spawnPoints[0].key, 1001, 1)])
	editor._Play()
	if not editor.GetActiveContent()._playtest.IsActive():
		return false
	var battle: Node = editor.GetActiveContent()._playtest._battle
	var manager: Node = battle._defenseSceneManager
	if not _Deploy(manager):
		return false
	var hp: int = manager.GetCPCurrentHp()
	for tick: int in 240:
		manager._physics_process(1.0 / 60.0)
		if manager.GetCPCurrentHp() < hp:
			break
	var damaged: bool = manager.GetCPCurrentHp() < hp
	editor.GetActiveContent()._playtest.Stop()
	return damaged


func _Reject(editor: Node, label: String) -> void:
	editor._Play()
	_Check(not editor.GetActiveContent()._playtest.IsActive() and editor._message.visible and editor.visible, label)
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
