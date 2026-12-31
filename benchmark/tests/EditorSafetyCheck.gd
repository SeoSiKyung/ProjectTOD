extends "res://benchmark/tests/NavigationViewCheck.gd"

const ScenarioFile = preload("res://editor/ScenarioFile.gd")
var _content: Node


func _Run() -> void:
	_folder = ProjectSettings.globalize_path("user://editor-safety/%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()])
	print("Editor safety ", _folder)
	if DirAccess.make_dir_recursive_absolute(_folder) != OK or not _Fixtures():
		quit(1)
		return
	_ui = load("res://editor/Editor.tscn").instantiate()
	root.add_child(_ui)
	_ui.OpenWorkspace()
	await _Frames()
	_content = _ui.GetActiveContent()
	_editor = _content._editor
	_Check(_Files(), "저장 검사 완료")
	_Check(_Rollback(), "복원 검사 완료")
	_Check(await _NoDeployment(), "배치 검사 완료")
	_Check(await _Damaged(), "제거 검사 완료")
	print("EditorSafety checks=", _checks, " failures=", _failures)
	quit(0 if _failures == 0 else 1)


func _Put(path: String, text: String) -> bool:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return false
	var ok := file.store_string(text)
	file.close()
	return ok


func _Files() -> bool:
	var rootPath := _folder.path_join("map")
	if DirAccess.make_dir_absolute(rootPath) != OK:
		return false
	_ui._Write(rootPath)
	var file := rootPath.path_join("map.json")
	var initial := FileAccess.get_file_as_string(file)
	_editor.GetMapData().spawnPoints[0].position.x += 1
	_editor.MapChanged.emit()
	if not _Put(file, initial + " "):
		return false
	_ui._Save()
	_Check(_ui._message.visible and _ui._dirty and FileAccess.get_file_as_string(file) == initial + " ", "외부 JSON 보호")
	_ui._message.hide()
	var map: RefCounted = _content.DefenseMapData.new()
	map.terrain = map.DefenseTerrain.new()
	if not map.terrain.Import(_folder.path_join("land.png"), _folder.path_join("portals.png")).is_empty() or not map.terrain.Bake():
		return false
	var target := _folder.path_join("bake-only")
	if DirAccess.make_dir_recursive_absolute(target.path_join("baked")) != OK:
		return false
	for name: String in ["baked/navigation.res", "baked/navigation_meta.json"]:
		var other := target + name.get_extension()
		if DirAccess.make_dir_recursive_absolute(other.path_join("baked")) != OK or not _Put(other.path_join(name), "original"):
			return false
		_Check(not _content._file.Write(other, map) and FileAccess.get_file_as_string(other.path_join(name)) == "original" and not FileAccess.file_exists(other.path_join("map.json")), "고립 베이크 보호 " + name)
	if not _content._file.Write(target, map) or not _content.LoadContent(target):
		return false
	_ui._SetCurrentFolder(target)
	var otherMap := _folder.path_join("another")
	if DirAccess.make_dir_absolute(otherMap) != OK or not _content._file.Write(otherMap, map):
		return false
	var bakedFile := otherMap.path_join("baked/navigation.res")
	if not _Put(bakedFile, "another bake"):
		return false
	_editor.GetMapData().commandPostCell = Vector2i(1, 1)
	_editor.MapChanged.emit()
	_ui._folderAction = _ui.Action.SAVE
	_ui._OnFolderSelected(otherMap)
	if _ui._overwrite.visible:
		_ui._overwrite.hide()
		_ui._ConfirmOverwrite()
	_Check(_ui._message.visible and _ui._dirty and _ui._currentFolder == target and FileAccess.get_file_as_string(bakedFile) == "another bake", "다른 이름 저장 시 기존 프로젝트 베이크 보존")
	_ui._message.hide()
	for name: String in ["background.png", "navigation_mask.png", "baked/navigation.res", "baked/navigation_meta.json", "map.json"]:
		var path := target.path_join(name)
		if DirAccess.rename_absolute(path, path + ".hold") != OK:
			return false
		_editor.GetMapData().commandPostCell = Vector2i(1, 1)
		_editor.MapChanged.emit()
		_ui._Save()
		_Check(_ui._message.visible and _ui._dirty and not FileAccess.file_exists(path), "외부 삭제 보호 " + name)
		_ui._message.hide()
		if FileAccess.file_exists(path):
			return true
		if DirAccess.rename_absolute(path + ".hold", path) != OK:
			return false
	_ui._Save()
	_Check(not _ui._dirty and not _ui._message.visible, "복구 후 저장")
	return true


func _Rollback() -> bool:
	var to := _folder.path_join("install")
	var temp := _folder.path_join("staging")
	if DirAccess.make_dir_absolute(to) != OK or DirAccess.make_dir_recursive_absolute(temp.path_join("baked")) != OK:
		return false
	var names: Array[String] = ["background.png", "map.json"]
	for name: String in names:
		if not _Put(to.path_join(name), "old"):
			return false
	if not _Put(temp.path_join(names[0]), "new"):
		return false
	# 두 번째 임시 파일 누락으로 첫 교체와 현재 파일의 백업을 모두 복원한다.
	_Check(not _content._file._Install(to, temp, names), "설치 실패")
	for name: String in names:
		_Check(FileAccess.get_file_as_string(to.path_join(name)) == "old", "이전 파일 복원 " + name)
	# 백업 이후 대상 하위 폴더가 사라진 상태를 구성한다.
	names.assign(["baked/navigation.res"])
	var backup := temp.path_join(names[0] + ".bak")
	if not _Put(backup, "only copy"):
		return false
	_content._file._RestoreBackup(backup, to.path_join(names[0]))
	_Check(FileAccess.get_file_as_string(backup) == "only copy" and _content._file.errorMessage.contains(backup), "복원 실패 시 백업 경로 안내")
	return true


func _NoDeployment() -> bool:
	# 좌측 지휘소 셀 외에는 셀 중앙이 모두 막혀 있지만 상단 통로로 몬스터 이동은 가능하다.
	var image := Image.create_empty(384, 128, false, Image.FORMAT_RGB8)
	image.fill(Color.BLACK)
	image.fill_rect(Rect2i(0, 0, 128, 128), Color.WHITE)
	image.fill_rect(Rect2i(128, 0, 256, 56), Color.WHITE)
	image.fill_rect(Rect2i(192, 0, 4, 56), Color.RED)
	var path := _folder.path_join("no-cell.png")
	var data: RefCounted = _content.DefenseMapData.new()
	data.terrain = data.DefenseTerrain.new()
	if image.save_png(path) != OK or not data.terrain.Import(path, path).is_empty() or not data.terrain.Bake():
		print(data.terrain.bakeError)
		return false
	data.commandPostCell = Vector2i.ZERO
	data.spawnPoints.append(data.DefenseSpawnPointData.new(0, Vector2(320, 28)))
	data.waves.append(DefenseSpawnData.new(0, 0, 1001, 1))
	_editor.SetMapData(data)
	_ui._Play()
	_Check(not _content.IsPlaying() and _ui._message.visible and _ui._message.dialog_text.contains("아군"), "아군 배치 칸 없음")
	if _content.IsPlaying():
		_content.StopPlaytest()
		await _Frames()
	_ui._message.hide()
	return true


func _Damaged() -> bool:
	var project := ScenarioFile.new()
	if not project.Create(_folder, "damaged", false):
		return false
	for title: String in ["정상", "손상"]:
		var item := project.NewEntry(title)
		var folder: String = project.folder.path_join(item.path)
		if DirAccess.make_dir_absolute(folder) != OK or not _content._file.Write(folder, _content.DefenseMapData.new()):
			return false
		project.data.contents.append(item)
	var bad := project.folder.path_join(project.data.contents[1].path).path_join("map.json")
	if not project.Save() or not _Put(bad, "{"):
		return false
	_ui._OpenProject(project.folder)
	await _Frames()
	var original: RefCounted = _editor.GetMapData()
	_ui._SelectItem(1)
	await _Frames()
	var remove: ConfirmationDialog = _ui.get_node("Remove")
	if not _Check(remove.visible, "읽기 실패한 항목 제거 확인"):
		return false
	remove.get_cancel_button().pressed.emit()
	await _Frames()
	_Check(_ui._list.item_count == 2 and _editor.GetMapData() == original, "손상 맵 제거 취소")
	original.commandPostCell = Vector2i(12, 15)
	_editor.MapChanged.emit()
	_ui._SelectItem(1)
	_ui._unsaved.custom_action.emit(&"discard")
	await _Frames()
	remove.get_ok_button().pressed.emit()
	await _Frames()
	_Check(_ui._MapDirty() and _editor.GetMapData() == original, "손상된 다른 맵 제거 후 변경 유지")
	var good: String = _ui._currentFolder.path_join("map.json")
	var saved := FileAccess.get_file_as_string(good)
	if not _Put(good, saved + " "):
		return false
	_ui._Save()
	_Check(_ui._message.visible and _ui._MapDirty() and _ui._project.HasChanges() and FileAccess.get_file_as_string(good) == saved + " ", "시나리오 외부 변경 충돌")
	_ui._message.hide()
	if not _Put(good, saved):
		return false
	_ui._Save()
	_Check(_editor.GetMapData() == original and project.Open(project.folder) and project.data.contents.size() == 1, "정상 맵 유지 및 목록 저장")
	_Check(FileAccess.get_file_as_string(bad) == "{", "손상 원본 유지")
	var missing := project.NewEntry("누락")
	project.data.contents.push_front(missing)
	if not project.Save():
		return false
	_ui._OpenProject(project.folder)
	await _Frames()
	_Check(remove.visible and _ui._activeRow == 1 and _ui._currentFolder.path_join("map.json") == good, "첫 폴더 누락 시 정상 맵 열기")
	remove.get_cancel_button().pressed.emit()
	await _Frames()
	_ui._Request(_ui.Action.REMOVE)
	remove.get_ok_button().pressed.emit()
	await _Frames()
	_Check(_ui._list.item_count == 1 and not _ui._play.visible and FileAccess.file_exists(good), "이웃 누락 시에도 선택한 항목만 제거")
	if remove.visible:
		remove.get_cancel_button().pressed.emit()
	await _Frames()
	_ui._Save()
	_ui._OpenProject(project.folder)
	await _Frames()
	_Check(remove.visible and not _ui._play.visible and _ui._activeRow == -1, "누락된 맵만 있는 목록")
	remove.get_ok_button().pressed.emit()
	await _Frames()
	_ui._Save()
	return project.Open(project.folder) and project.data.contents.is_empty()
