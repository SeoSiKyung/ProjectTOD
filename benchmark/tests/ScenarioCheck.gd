extends "res://benchmark/tests/NavigationViewCheck.gd"

const ScenarioFile = preload("res://editor/ScenarioFile.gd")


func _Run() -> void:
	_folder = ProjectSettings.globalize_path("user://scenario-tests/%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()])
	print("Scenario fixtures ", _folder)
	if DirAccess.make_dir_recursive_absolute(_folder) != OK:
		quit(1)
		return
	_ui = load("res://editor/Editor.tscn").instantiate()
	root.add_child(_ui)
	_ui.OpenWorkspace()
	await _Frames()
	_Check(await _Project(), "시나리오 검사 완료")
	print("Scenario checks=", _checks, " failures=", _failures)
	quit(0 if _failures == 0 else 1)


func _Project() -> bool:
	_ui._Request(_ui.Action.CREATE_PROJECT)
	await _Frames()
	_ui._folder.hide()
	_ui._folder.dir_selected.emit(_folder)
	await _Frames()
	_Check(_ui._form.visible and _ui._form.get_ok_button().disabled, "빈 이름")
	var key := InputEventKey.new()
	key.keycode = KEY_A
	key.unicode = 97
	key.pressed = true
	_ui._form.push_input(key, true)
	await _Frames()
	_Check(not _ui._form.get_ok_button().disabled, "이름 입력 후 만들기 활성화")
	_EnterName("북부 원정")
	_ui._tycoon.button_pressed = true
	await _Capture("create")
	_ui._form.get_ok_button().pressed.emit()
	await _Frames()
	if not _Check(_ui._Empty() and _ui._sidebar.visible and not _ui._play.visible, "빈 시나리오"):
		return false
	await _Capture("empty")
	var path := _folder.path_join("북부 원정")
	var doc := ScenarioFile.new()
	_Check(doc.Open(path) and doc.data.includeTycoon, "생성")
	_Check(not ScenarioFile.new().Create(_folder, "북부 원정", false), "기존 폴더 보호")
	_Check(not ScenarioFile.new().Create(_folder, "../escape", false), "상위 경로 거부")
	_ui._Request(_ui.Action.SETTINGS)
	_ui._title.text = "겨울 원정"
	_ui._tycoon.button_pressed = false
	_ui._form.confirmed.emit()
	await _Frames()
	_Check(_ui._dirty, "설정 변경")
	_ui._Request(_ui.Action.CLOSE_PROJECT)
	_Check(_ui._unsaved.visible, "시나리오 변경 보호")
	_ui._unsaved.get_cancel_button().pressed.emit()
	await _Frames()
	_CtrlSave()
	await _Frames()
	_Check(not _ui._dirty and doc.Open(path) and doc.data.name == "겨울 원정" and not doc.data.includeTycoon, "설정 저장")
	_ui._Request(_ui.Action.CLOSE_PROJECT)
	await _Frames()
	_Check(_ui._project == null and _ui._play.visible, "단독 복귀")
	_ui._OpenProject(path)
	await _Frames()
	_Check(_ui._Empty() and _ui._project.data.name == "겨울 원정", "빈 프로젝트 복원")
	_ui._OpenProject(_folder)
	_Check(_ui._message.visible and _ui._project.folder == path, "잘못된 폴더")
	_ui._message.hide()
	return await _Maps(path)


func _Maps(path: String) -> bool:
	_editor = _ui.GetActiveContent()._editor
	_Press(_ui._column.get_node("New"))
	await _Frames()
	_EnterName("북부 성벽")
	_ui._form.get_ok_button().pressed.emit()
	await _Frames()
	if not _Check(_ui._list.item_count == 1 and _ui._dirty and _editor.GetMapData().waves.is_empty(), "첫 맵 추가"):
		return false
	var first: String = _ui._currentFolder
	var source := _folder.path_join("수도 방어전")
	if DirAccess.make_dir_absolute(source) != OK or not _Fixtures():
		return false
	var map: RefCounted = _ui.GetActiveContent().DefenseMapData.new()
	map.terrain = map.DefenseTerrain.new()
	if not map.terrain.Import(_folder.path_join("land.png"), _folder.path_join("portals.png")).is_empty() or not map.terrain.Bake():
		return false
	map.commandPostCell = Vector2i(6, 4)
	map.spawnPoints.append(map.DefenseSpawnPointData.new(73, Vector2(192, 192)))
	map.waves.append(DefenseSpawnData.new(0, 73, 1001, 1))
	if not _ui.GetActiveContent()._file.Write(source, map):
		return false
	var originals: Dictionary = {}
	for file: String in ["map.json", "background.png", "navigation_mask.png", "baked/navigation.res", "baked/navigation_meta.json"]:
		originals[file] = FileAccess.get_sha256(source.path_join(file))
	_Press(_ui._column.get_node("Open"))
	await _Frames()
	_Check(_ui._folder.visible, "가져오기 폴더")
	_ui._folder.hide()
	_ui._folder.dir_selected.emit(source)
	await _Frames()
	_Check(_ui._title.text == "수도 방어전", "원본 이름")
	_ui._form.get_ok_button().pressed.emit()
	await _Frames()
	if not _Check(_ui._list.item_count == 2 and _editor.GetMapData().terrain.navigation != null, "베이크 복원"):
		return false
	var second: String = _ui._currentFolder
	for file: String in originals:
		_Check(originals[file] == FileAccess.get_sha256(second.path_join(file)), "복사 " + file)
	_ui._menuBar.editMenu.id_pressed.emit(_ui.Action.RENAME)
	await _Frames()
	_EnterName("북부 성벽")
	_Check(_ui._form.get_ok_button().disabled, "이름 중복")
	_EnterName("강변 요새")
	_ui._form.get_ok_button().pressed.emit()
	await _Frames()
	_Check(_ui._currentFolder == second and _ui._list.get_item_text(1) == "강변 요새", "이름 변경")
	_CtrlSave()
	await _Frames()
	var manifest := path.path_join("scenario.json")
	var doc := ScenarioFile.new()
	_Check(not _ui._dirty and doc.Open(path) and doc.data.contents.size() == 2, "복수 맵 저장")
	_ui._Request(_ui.Action.SETTINGS)
	_ui._tycoon.button_pressed = true
	_ui._form.get_ok_button().pressed.emit()
	await _Frames()
	_CtrlSave()
	await _Frames()
	_Check(doc.Open(path) and doc.data.includeTycoon and doc.data.contents.size() == 2, "타이쿤 변경")
	for file: String in originals:
		_Check(originals[file] == FileAccess.get_sha256(second.path_join(file)), "설정 변경 후 보존 " + file)
	await _Capture("maps")
	_ui._Play()
	if not _Check(_ui.GetActiveContent().IsPlaying(), "가져온 맵 전투"):
		return false
	_ui._SelectItem(0)
	_Check(_ui._currentFolder == second, "전투 중 전환 차단")
	_ui.GetActiveContent().StopPlaytest()
	await _Frames()
	_ui.free()
	_ui = load("res://editor/Editor.tscn").instantiate()
	root.add_child(_ui)
	_ui.OpenWorkspace()
	await _Frames()
	_editor = _ui.GetActiveContent()._editor
	_ui._Request(_ui.Action.OPEN_PROJECT)
	await _Frames()
	_ui._folder.hide()
	_ui._folder.dir_selected.emit(path)
	await _Frames()
	_Check(_ui._currentFolder == first and _ui._list.item_count == 2 and _ui._list.get_item_text(1) == "강변 요새", "첫 맵 복원")
	var list: ItemList = _ui._list
	_Click(list.get_global_rect().position + list.get_item_rect(1).get_center() + Vector2(8, 10))
	await _Frames()
	if not _Check(_ui._currentFolder == second, "목록 클릭"):
		return false
	_editor.GetMapData().spawnPoints[0].position.x += 4
	_editor.MapChanged.emit()
	_ui._SelectItem(0)
	_Check(_ui._unsaved.visible and list.is_selected(1), "미저장 전환 확인")
	_ui._unsaved.get_cancel_button().pressed.emit()
	await _Frames()
	_Check(_ui._currentFolder == second and _ui._dirty, "취소")
	_ui._Request(_ui.Action.RENAME)
	_EnterName("동쪽 요새")
	_ui._form.confirmed.emit()
	await _Frames()
	# 검사 전용 폴더의 파일을 옮겨 쓰기 실패와 부분 성공을 각각 유도한다.
	if DirAccess.rename_absolute(second, second + "-hold") != OK:
		return false
	_CtrlSave()
	await _Frames()
	_Check(_ui._message.visible and _ui._MapDirty() and _ui._project.HasChanges(), "맵 저장 실패")
	_ui._message.hide()
	if DirAccess.rename_absolute(second + "-hold", second) != OK or DirAccess.rename_absolute(manifest, manifest + ".hold") != OK:
		return false
	_ui._SelectItem(0)
	_ui._unsaved.get_ok_button().pressed.emit()
	await _Frames()
	_Check(_ui._message.visible and _ui._dirty and not _ui._MapDirty() and _ui._project.HasChanges() and _ui._currentFolder == second, "부분 저장 및 전환 중단")
	_ui._message.hide()
	if DirAccess.rename_absolute(manifest + ".hold", manifest) != OK:
		return false
	_CtrlSave()
	await _Frames()
	_Check(not _ui._dirty and doc.Open(path) and doc.data.contents[1].name == "동쪽 요새", "재시도")
	for file: String in originals:
		_Check(originals[file] == FileAccess.get_sha256(source.path_join(file)), "원본 보존 " + file)
	_Check(_RejectPaths(manifest, path), "경로 검사")
	var copiedMap := second.path_join("map.json")
	var savedMap := FileAccess.get_file_as_string(copiedMap)
	var unsafe: Dictionary = JSON.parse_string(savedMap)
	unsafe.background = "../../background.png"
	var modified := FileAccess.open(copiedMap, FileAccess.WRITE)
	modified.store_string(JSON.stringify(unsafe))
	modified.close()
	_Check(_ui.GetActiveContent()._file.Read(second) == null, "맵 외부 이미지 거부")
	modified = FileAccess.open(copiedMap, FileAccess.WRITE)
	modified.store_string(savedMap)
	modified.close()
	_Check(_ui.GetActiveContent()._file.Read(second).spawnPoints[0].position.x == 196, "부분 성공한 맵 복원")
	_ui._Request(_ui.Action.IMPORT_MAP)
	_ui._folder.hide()
	_ui._folder.dir_selected.emit(_folder)
	_ui._form.confirmed.emit()
	_Check(_ui._form.visible and _ui._list.item_count == 2 and _ui._currentFolder == second, "가져오기 실패")
	_ui._form.hide()
	await _Frames()
	_ui._menuBar.editMenu.id_pressed.emit(_ui.Action.REMOVE)
	await _Frames()
	_Check(_ui.get_node("Remove").visible, "제거 확인")
	_ui.get_node("Remove").get_ok_button().pressed.emit()
	await _Frames()
	_Check(_ui._currentFolder == first and _ui._list.item_count == 1 and FileAccess.file_exists(second.path_join("map.json")), "제거 후 폴더 보존")
	_ui._Request(_ui.Action.REMOVE)
	_ui.get_node("Remove").get_ok_button().pressed.emit()
	await _Frames()
	_CtrlSave()
	await _Frames()
	return _ui._Empty() and doc.Open(path) and doc.data.contents.is_empty() and FileAccess.file_exists(first.path_join("map.json"))


func _RejectPaths(manifest: String, path: String) -> bool:
	var text := FileAccess.get_file_as_string(manifest)
	var doc: Dictionary = JSON.parse_string(text)
	for value: String in ["../other", "defense/../other", "C:/outside", "user://other", doc.contents[1].path]:
		doc.contents[0].path = value
		var bad := FileAccess.open(manifest, FileAccess.WRITE)
		bad.store_string(JSON.stringify(doc))
		bad.close()
		_Check(not ScenarioFile.new().Open(path), "경로 거부 " + value)
	for field: String in ["id", "name", "type", "formatVersion"]:
		doc = JSON.parse_string(text)
		match field:
			"id":
				doc.contents[1].id = doc.contents[0].id
				doc.contents[1].path = doc.contents[0].path
			"name":
				doc.contents[1].name = doc.contents[0].name
			"type":
				doc.contents[1].type = "unknown"
			"formatVersion":
				doc.formatVersion = 2
		var invalid := FileAccess.open(manifest, FileAccess.WRITE)
		invalid.store_string(JSON.stringify(doc))
		invalid.close()
		_Check(not ScenarioFile.new().Open(path), "잘못된 항목 거부 " + field)
	var restore := FileAccess.open(manifest, FileAccess.WRITE)
	restore.store_string(text)
	restore.close()
	return ScenarioFile.new().Open(path)


func _EnterName(title: String) -> void:
	_ui._title.text = title
	_ui._title.text_changed.emit(title)


func _CtrlSave() -> void:
	var key := InputEventKey.new()
	key.keycode = KEY_S
	key.ctrl_pressed = true
	key.pressed = true
	root.push_input(key, true)
