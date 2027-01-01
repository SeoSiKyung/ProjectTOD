extends "res://benchmark/tests/DefenseTerrainCheck.gd"

var _panel: Node


func _Run() -> void:
	_folder = ProjectSettings.globalize_path("user://terrain-tests/view-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()])
	_project = _folder.path_join("project")
	print("View fixtures ", _folder)
	if DirAccess.make_dir_recursive_absolute(_project) != OK or not _Fixtures():
		quit(1)
		return
	_ui = load("res://editor/Editor.tscn").instantiate()
	root.add_child(_ui)
	_ui.OpenWorkspace()
	_editor = _ui.GetActiveContent()._editor
	_panel = _editor.navigationView
	await _Frames()
	_Check(not _panel.visible and not _panel._layer.visible, "기본 접힘")
	_Check(_Import(), "맵 준비")
	if _failures == 0:
		_Check(await _Display(), "시각화 완료")
	print("NavigationView checks=", _checks, " failures=", _failures)
	quit(0 if _failures == 0 else 1)


func _Frames() -> void:
	for i: int in 4:
		await process_frame


func _Capture(name: String) -> void:
	await _Frames()
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		_Check(root.get_texture().get_image().save_png(_folder.path_join(name + ".png")) == OK, name)


func _Click(pos: Vector2, button: MouseButton = MOUSE_BUTTON_LEFT) -> void:
	var motion := InputEventMouseMotion.new()
	motion.position = pos
	motion.global_position = pos
	root.push_input(motion, true)
	for down: bool in [true, false]:
		var event := InputEventMouseButton.new()
		event.position = pos
		event.global_position = pos
		event.button_index = button
		event.pressed = down
		root.push_input(event, true)


func _Press(control: Control) -> void:
	_Click(control.get_global_rect().get_center())


func _Display() -> bool:
	var data: RefCounted = _editor.GetMapData()
	var terrain: RefCounted = data.terrain
	_Press(_ui.GetActiveContent().tools.get_node("Navigation"))
	await _Frames()
	if not _Check(_panel.visible and _panel._regions.disabled, "미베이크 표시"):
		return false
	_Check(_ui.size.x <= root.get_visible_rect().size.x, "지형 보기 가로 폭")
	_Check(_panel._regions.get_theme_stylebox("pressed") == _ui.theme.get_stylebox("pressed", "CheckBox"), "지형 체크박스에 공통 에디터 테마 적용")
	_Press(_panel._mask)
	await _Frames()
	_Check(_panel._maskTexture != null, "마스크 표시")
	_Press(_panel._mask)
	if not terrain.Bake():
		return false
	_editor.RefreshTerrain()
	await _Frames()
	_Check(_panel._list.item_count == 2 and _panel._regionTexture != null, "결과 표시")
	_Check(_panel.Describe(Vector2(192, 192)).contains("Region 0") and _panel.Describe(Vector2(832, 576)).contains("Region 2"), "좌표 판별")
	_Check(_panel.Describe(Vector2(449, 150)).contains("Portal") and _panel.Describe(Vector2.ZERO).contains("장애물"), "경계 판별")
	_Press(_panel._blocked)
	_Press(_panel._anchors)
	await _Frames()
	_Check(_panel._blockedTexture != null and _panel._anchors.button_pressed, "장애물 및 Anchor")
	_panel._opacity.value = 85
	_Check(is_equal_approx(_panel._layer.self_modulate.a, 0.85), "불투명도")
	_Click(_editor._map.to_global(Vector2(450, 192)))
	await _Frames()
	_Check(_panel._selected == 0 and _panel._detail.text.contains("Region 0 ↔ 1"), "지도 선택")
	await _Capture("regions")
	var texture: Texture2D = _panel._regionTexture
	var oldZoom: float = _editor._zoom
	_Click(_editor._map.to_global(Vector2(450, 192)), MOUSE_BUTTON_WHEEL_UP)
	_Check(_editor._zoom > oldZoom and _panel._regionTexture == texture, "확대 시 셀 재사용")
	_editor.FitMap()
	_Check(terrain.Replace(_folder.path_join("narrow.png"), true).is_empty(), "좁은 지형 교체")
	_editor.RefreshTerrain()
	_Check(_panel._regionTexture == null and _panel._blockedTexture == null and _panel._list.item_count == 0 \
		and _panel.Describe(Vector2(192, 192)).is_empty(), "이전 결과 제거")
	if not terrain.Bake():
		return false
	_editor.RefreshTerrain()
	_panel._size.select(1)
	_panel._size.item_selected.emit(1)
	await _Frames()
	_Click(_editor._map.to_global(Vector2(832, 386)))
	_Check(_panel._selected == 1 and _panel._detail.text.contains("통과 불가"), "32 통과 불가")
	await _Capture("narrow_view")
	_panel._size.select(0)
	_panel._size.item_selected.emit(0)
	_Check(_panel._detail.text.contains("통과 가능"), "16 통과")
	_Check(_panel._issues.item_count == 1 and _panel._issues.get_item_text(0).begins_with("경고"), "크기별 경고")
	await _ClickIssue()
	_Check(_panel._size.selected == 1 and _editor._center == Vector2(832, 386), "경고 크기 및 카메라")
	_Check(await _Errors(data), "오류 표시")
	_Press(_ui.GetActiveContent().tools.get_node("Navigation"))
	await _Frames()
	_Check(not _panel.visible and not _panel._layer.visible, "닫기")
	_editor.SetMapData(_ui.GetActiveContent().DefenseMapData.new())
	_Press(_ui.GetActiveContent().tools.get_node("Navigation"))
	await _Frames()
	_Check(_panel._nav == load("res://maps/2_navigation.res") and _panel._list.item_count == _panel._nav.portals.size(), "내장 맵 복귀")
	_Check(_ui.size.x <= root.get_visible_rect().size.x, "내장 맵 패널 폭")
	_Press(_ui.GetActiveContent().tools.get_node("Navigation"))
	return true


func _ClickIssue() -> void:
	await _Frames()
	_Click(_panel._issues.get_global_rect().position + Vector2(55, 19))
	await _Frames()


func _Errors(data: RefCounted) -> bool:
	var terrain: RefCounted = data.terrain
	data.commandPostCell = Vector2i.ZERO
	data.spawnPoints.append(data.DefenseSpawnPointData.new(73, Vector2(192, 192)))
	data.waves.append(DefenseSpawnData.new(0, 73, 1001, 1))
	_ui._Play()
	_Check(_ui._message.visible and _panel._placementPoint == Vector2(64, 64), "지휘소 배치 오류")
	_ui._message.hide()
	await _ClickIssue()
	_Check(_editor._center == Vector2(64, 64), "배치 오류 이동")
	_editor.MapChanged.emit()
	_Check(_panel._placementPoint == Vector2.INF, "편집 시 배치 안내 제거")
	data.commandPostCell = Vector2i(6, 4)
	var expected := {
		"invalid.png": Vector2(450, 160),
		"mixed.png": Vector2(810, 386),
		"blocked.png": Vector2(832, 386),
		"none.png": Vector2.INF,
	}
	for file: String in expected:
		if not terrain.Replace(_folder.path_join(file), true).is_empty():
			return false
		_editor.RefreshTerrain()
		_Check(_panel._issues.item_count == 0 and _panel._errorTexture == null, "마스크 교체 " + file)
		await _ui.GetActiveContent()._Bake()
		_Check(_ui._message.visible and terrain.navigation == null and _panel._issues.item_count == 1, "실패 " + file)
		_ui._message.hide()
		_Check(_panel._issues.get_item_text(0).begins_with("오류") and _panel._errorPoint == expected[file], "오류 위치 " + file)
		await _ClickIssue()
		var center: Vector2 = Vector2(SIZE) * 0.5 if expected[file] == Vector2.INF else expected[file]
		_Check(_editor._center == center, "오류 카메라 " + file)
		if file == "invalid.png":
			_Check(terrain.errorLocation.regionIds == [0] and terrain.errorLocation.cells.size() == 16, "인접 Region과 Portal 셀")
			await _Capture("error_view")
		if file == "none.png":
			_Check(_panel._regionTexture == null and _panel._errorTexture == null, "전체 오류에서 이전 셀 제거")
	terrain.Replace(_folder.path_join("portals.png"), true)
	if not terrain.Bake():
		return false
	_editor.RefreshTerrain()
	_Check(_panel._issues.item_count == 0 and _panel._list.item_count == 2 and terrain.errorLocation == null, "재베이크 복구")
	var split: Image = terrain.mask.duplicate()
	split.fill_rect(Rect2i(568, 128, 64, 128), Color.BLACK)
	var path: String = _folder.path_join("split.png")
	if split.save_png(path) != OK or not terrain.Replace(path, true).is_empty() or not terrain.Bake():
		return false
	_editor.RefreshTerrain()
	_ui._Play()
	_Check(not _ui.GetActiveContent()._playtest.IsActive() and _panel._placementPoint == Vector2(192, 192), "스폰 접근 오류")
	_ui._message.hide()
	await _ClickIssue()
	_Check(_editor._center == Vector2(192, 192) and _panel._detail.text.contains("스폰 Key 73"), "스폰 접근 오류 이동")
	var selectedRow: StyleBox = _panel._issues.get_theme_stylebox("hovered_selected_focus")
	var rowBackground: Color = selectedRow.get("bg_color")
	var rowText: Color = _panel._issues.get_theme_color("font_selected_color")
	var backgroundLight: float = rowBackground.srgb_to_linear().get_luminance()
	var foregroundLight: float = rowText.srgb_to_linear().get_luminance()
	_Check((maxf(backgroundLight, foregroundLight) + 0.05) / (minf(backgroundLight, foregroundLight) + 0.05) >= 4.5, "선택 행 대비")
	return true
