extends SceneTree

const SIZE := Vector2i(1152, 768)
var _folder: String
var _project: String
var _ui: Node
var _editor: Node
var _checks: int = 0
var _failures: int = 0


func _initialize() -> void:
	_Run.call_deferred()


func _Check(ok: bool, label: String) -> bool:
	_checks += 1
	if not ok:
		_failures += 1
		push_error(label)
	return ok


func _Run() -> void:
	_folder = ProjectSettings.globalize_path("user://terrain-tests/%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()])
	_project = _folder.path_join("project")
	print("Terrain fixtures ", _folder)
	if DirAccess.make_dir_recursive_absolute(_project) != OK or not _Fixtures():
		quit(1)
		return
	_ui = load("res://editor/Editor.tscn").instantiate()
	root.add_child(_ui)
	_ui.OpenWorkspace()
	_editor = _ui.GetActiveContent()._editor
	_Check(_Import(), "가져오기 완료")
	if _failures == 0:
		_Check(_Bake(), "베이크 검사 완료")
	if _failures == 0:
		_Check(_Battle(), "전투 완료")
		await process_frame
		await process_frame
		_Check(_ui.visible and not _ui.GetActiveContent()._playtest.IsActive(), "편집 복귀")
	print("Terrain checks=", _checks, " failures=", _failures)
	quit(0 if _failures == 0 else 1)


func _Fixtures() -> bool:
	# 꺾인 통로를 두 번 자른다. 직선으로는 출발지에서 지휘소에 닿을 수 없다.
	var mask := Image.create_empty(SIZE.x, SIZE.y, false, Image.FORMAT_RGB8)
	mask.fill(Color.BLACK)
	mask.fill_rect(Rect2i(64, 128, 832, 128), Color.WHITE)
	mask.fill_rect(Rect2i(768, 128, 128, 512), Color.WHITE)
	mask.fill_rect(Rect2i(128, 128, 128, 512), Color.WHITE)
	var picture := Image.create_empty(SIZE.x, SIZE.y, false, Image.FORMAT_RGB8)
	picture.fill(Color("30483d"))
	picture.fill_rect(Rect2i(64, 128, 832, 128), Color("dcbd88"))
	picture.fill_rect(Rect2i(768, 128, 128, 512), Color("dcbd88"))
	picture.fill_rect(Rect2i(128, 128, 128, 512), Color("dcbd88"))
	if picture.save_png(_folder.path_join("land.png")) != OK or picture.save_jpg(_folder.path_join("land.jpg")) != OK:
		return false
	if mask.save_png(_folder.path_join("none.png")) != OK:
		return false
	mask.fill_rect(Rect2i(448, 128, 4, 64), Color.RED)
	if mask.save_png(_folder.path_join("invalid.png")) != OK:
		return false
	mask.fill_rect(Rect2i(448, 128, 4, 128), Color.RED)
	mask.fill_rect(Rect2i(768, 384, 128, 4), Color.RED)
	if mask.save_png(_folder.path_join("portals.png")) != OK:
		return false
	mask.fill_rect(Rect2i(768, 320, 40, 128), Color.BLACK)
	mask.fill_rect(Rect2i(856, 320, 40, 128), Color.BLACK)
	if mask.save_png(_folder.path_join("narrow.png")) != OK:
		return false
	mask.set_pixel(810, 384, Color.BLACK)
	if mask.save_png(_folder.path_join("mixed.png")) != OK:
		return false
	mask.fill_rect(Rect2i(808, 320, 16, 128), Color.BLACK)
	mask.fill_rect(Rect2i(840, 320, 16, 128), Color.BLACK)
	return mask.save_png(_folder.path_join("blocked.png")) == OK


func _Import() -> bool:
	var original: RefCounted = _editor.GetMapData()
	var picture: String = _folder.path_join("land.png")
	var mask: String = _folder.path_join("portals.png")
	_ui.GetActiveContent()._imageAction = _ui.GetActiveContent().Action.IMPORT
	_ui.GetActiveContent()._backgroundPath = picture
	_ui.GetActiveContent()._OnImageSelected(mask)
	var data: RefCounted = _editor.GetMapData()
	if not _Check(data != original and data.terrain != null, "새 외부 맵"):
		return false
	_Check(_editor.GetMapSize() == Vector2(SIZE) and _ui._dirty, "이미지 크기와 편집 상태")
	_Check(_editor.commandPostPlacement.grid.gridSize == Vector2i(9, 6), "직사각형 그리드")
	_Check(data.terrain.Replace(_folder.path_join("land.jpg"), false).is_empty(), "JPG")
	_Check(not data.terrain.Replace(_folder.path_join("land.jpg"), true).is_empty(), "마스크 JPG 거부")
	_Check(data.terrain.Replace(picture, false).is_empty(), "PNG")
	var small := Image.create_empty(256, 256, false, Image.FORMAT_RGB8)
	var other := _folder.path_join("small.png")
	_Check(small.save_png(other) == OK and not data.terrain.Replace(other, true).is_empty() \
			and data.terrain.mask.get_size() == SIZE, "다른 크기 거부 및 원본 유지")
	_ui._Play()
	_Check(not _ui.GetActiveContent()._playtest.IsActive() and _ui._message.visible, "미베이킹 실행 차단")
	_ui._message.hide()
	_ui._Write(_project)
	_Check(not _ui._dirty and _ui._currentFolder == _project, "맵 프로젝트 저장")
	var restored: RefCounted = _ui.GetActiveContent()._file.Read(_project)
	if not _Check(restored != null, "프로젝트 복원 " + _ui.GetActiveContent()._file.errorMessage):
		return false
	_Check(_ui.GetActiveContent()._file.EditState(data) == _ui.GetActiveContent()._file.EditState(restored), "이미지 왕복")
	_Check(not FileAccess.get_file_as_string(_project.path_join("map.json")).contains(_folder), "상대 경로")
	return true


func _Bake() -> bool:
	var data: RefCounted = _editor.GetMapData()
	var terrain: RefCounted = data.terrain
	for file: String in ["none.png", "invalid.png", "mixed.png", "blocked.png"]:
		_Check(terrain.Replace(_folder.path_join(file), true).is_empty(), "마스크 교체")
		_Check(not terrain.Bake() and not terrain.bakeError.is_empty(), file)
		print(file, " ", terrain.bakeError)
		_ui._Play()
		_Check(not _ui.GetActiveContent()._playtest.IsActive() and _ui._message.visible, "잘못된 마스크 차단")
		_ui._message.hide()
	terrain.Replace(_folder.path_join("narrow.png"), true)
	if not terrain.Bake():
		print(terrain.bakeError)
		return false
	print("narrow ", terrain.Report())
	var narrow: NavigationData = terrain.navigation
	_Check(not narrow.footprints[0].portals[1].anchors.is_empty(), "16 좁은 통로")
	_Check(narrow.footprints[1].portals[1].anchors.is_empty(), "32 좁은 통로 차단")
	var service := NavigationService.new()
	service.navigationData = narrow
	service.Reload()
	var start := Vector2(192, 192)
	var end := Vector2(832, 576)
	for half: int in [16, 32]:
		var passes: bool = half == 16
		_Check((service.GetComponentId(start, half) == service.GetComponentId(end, half)) == passes \
				and service.FindPath(start, end, half).is_empty() != passes, "좁은 통로 실제 경로 %d" % half)
	terrain.Replace(_folder.path_join("portals.png"), true)
	_Check(terrain.navigation == null, "마스크 무효화")
	if not terrain.Bake():
		print(terrain.bakeError)
		return false
	print("wide ", terrain.Report())
	var nav: NavigationData = terrain.navigation
	_Check(nav.regions.size() == 3 and nav.portals.size() == 2, "3개 Region, 2개 Portal")
	for i: int in 2:
		var portal: NavigationPortalData = nav.portals[i]
		_Check(portal.regionA == i and portal.regionB == i + 1, "Region 연결")
		for footprint: NavigationFootprintData in nav.footprints:
			_Check(not footprint.portals[i].anchors.is_empty(), "통과 Anchor")
	terrain.Replace(_folder.path_join("land.jpg"), false)
	_Check(terrain.navigation == nav, "배경 교체 후 유지")
	data.commandPostCell = Vector2i(6, 4)
	data.spawnPoints.append(data.DefenseSpawnPointData.new(73, Vector2(192, 192)))
	data.waves.append(DefenseSpawnData.new(0, 73, 1001, 1))
	if not _ui.GetActiveContent()._file.Write(_project, data):
		print(_ui.GetActiveContent()._file.errorMessage)
		return false
	var restored: RefCounted = _ui.GetActiveContent()._file.Read(_project)
	if restored == null or restored.terrain.navigation == null:
		return false
	_Check(terrain.Report() == restored.terrain.Report(), "결과 복원")
	if not _Check(_Cache(restored), "베이크 복구"):
		return false
	_editor.SetMapData(restored)
	return true


func _Cache(data: RefCounted) -> bool:
	# 이 실행에서 만든 임시 프로젝트만 변조한다.
	var io: RefCounted = _ui.GetActiveContent()._file
	var mask := _project.path_join("navigation_mask.png")
	var res := _project.path_join("baked/navigation.res")
	var meta := _project.path_join("baked/navigation_meta.json")
	var digest := FileAccess.get_sha256(res)
	if DirAccess.copy_absolute(_folder.path_join("none.png"), mask) != OK:
		return false
	var stale: RefCounted = io.Read(_project)
	_Check(stale != null and stale.terrain.navigation == null and not stale.terrain.Bake() \
			and FileAccess.get_sha256(res) == digest, "외부 마스크 변경 및 재베이크 실패 시 기존 파일 보호")
	if data.terrain.mask.save_png(mask) != OK:
		return false
	var settings: String = FileAccess.get_file_as_string(meta)
	var info: Dictionary = JSON.parse_string(settings)
	info.cellSize = 8
	var file := FileAccess.open(meta, FileAccess.WRITE)
	file.store_string(JSON.stringify(info))
	file.close()
	_Check(io.Read(_project).terrain.navigation == null, "설정 불일치")
	file = FileAccess.open(meta, FileAccess.WRITE)
	file.store_string(settings)
	file.close()
	if DirAccess.rename_absolute(res, res + ".test") != OK:
		return false
	_Check(io.Read(_project).terrain.navigation == null, "결과 파일 누락")
	if DirAccess.rename_absolute(res + ".test", res) != OK:
		return false
	file = FileAccess.open(res, FileAccess.READ_WRITE)
	file.seek_end()
	file.store_8(1)
	file.close()
	_Check(io.Read(_project).terrain.navigation == null, "결과 파일 손상")
	return io.Write(_project, data) and io.Read(_project).terrain.navigation != null


func _Battle() -> bool:
	var data: RefCounted = _editor.GetMapData()
	_ui._Play()
	if not _ui.GetActiveContent()._playtest.IsActive():
		print(_ui._message.dialog_text)
		return false
	var battle: Node = _ui.GetActiveContent()._playtest._battle
	var manager: Node = battle._defenseSceneManager
	var service: NavigationService = manager._navigationService
	_Check(service.navigationData == data.terrain.navigation, "사용자 Navigation")
	_Check(battle._worldMap.texture == data.terrain.texture and battle._minimapView.mapTexture == data.terrain.texture, "배경 및 미니맵")
	_Check(battle._worldCamera.worldRect.size == Vector2(SIZE), "카메라")
	_Check(battle._cp.global_position == Vector2(832, 576), "지휘소")
	for half: int in [16, 32]:
		var probe := NavigationProfileMetrics.new()
		service.SetProfileMetrics(probe)
		var path: PackedVector2Array = service.FindPath(Vector2(192, 192), Vector2(832, 576), half)
		print("half=", half, " graph=", probe.graphPathsUsed, " grid=", probe.fallbackGridCalls, " path=", path)
		_Check(not path.is_empty() and probe.graphPathsUsed == 1 and probe.fallbackGridCalls == 0, "크기별 계층 경로")
	manager.enableTimingDiagnostics = false
	if not manager.AddDeployment(Vector2i(1, 4), 2, 100, Vector2(192, 576)) or not manager.ConfirmDeployment() \
			or not manager.ConfirmInstallableDeployment() or not manager.AssignMercenaryToCP(0) or not manager.ConfirmMercenaryAssignment():
		return false
	manager.set_physics_process(false)
	# 위의 별도 FindPath 검사와 분리해 실제 몬스터 추격 명령만 계측한다.
	var metrics := NavigationProfileMetrics.new()
	service.SetProfileMetrics(metrics)
	var hp: int = manager.GetCPCurrentHp()
	var crossed: Array[int] = []
	var previous := Vector2(192, 192)
	for tick: int in 1200:
		manager._physics_process(1.0 / 60.0)
		if manager._enemyManager.GetActiveCount() != 1:
			break
		var enemy: Node2D = manager._enemyManager.GetCharacterByIndex(0)
		var pos: Vector2 = enemy.global_position
		if previous.x < 448 and pos.x >= 448 and pos.y >= 128 and pos.y < 256:
			crossed.append(0)
		if previous.y < 384 and pos.y >= 384 and pos.x >= 768 and pos.x < 896:
			crossed.append(1)
		previous = pos
		if manager.GetCPCurrentHp() < hp:
			break
	print("battle graph=", metrics.graphPathsUsed, " grid=", metrics.fallbackGridCalls, " crossed=", crossed, " position=", previous, " HP ", hp, " -> ", manager.GetCPCurrentHp())
	_Check(metrics.graphPathsUsed > 0 and metrics.fallbackGridCalls == 0, "실제 추격 계층 경로")
	_Check(crossed == [0, 1], "Portal 순차 통과")
	_Check(manager.GetCPCurrentHp() < hp, "지휘소 피해")
	_ui.GetActiveContent()._playtest.Stop()
	return true
