extends SceneTree

const FRAMES: int = 120
const MAX_TICKS: int = 7200

var _ui: Node
var _editor: Node
var _folder: String
var _checks: int = 0
var _failures: Array[String] = []
var _results: Array[Dictionary] = []
var _row: Dictionary


func _initialize() -> void:
	_Run.call_deferred()


func _Check(condition: bool, label: String) -> bool:
	_checks += 1
	if not condition:
		var message: String = _row.id + " " + label
		_failures.append(message)
		push_error(message)
	return condition


# Portal은 위에서 아래, 같은 행에서는 좌측부터 번호가 매겨진다.
# connections는 순서대로 양쪽 Region ID, routes는 반폭 16·32의 예상 통과 순서다.
func _Cases() -> Array[Dictionary]:
	return [
		{"id": "small", "size": Vector2i(512, 512), "regions": 3, "connections": [[0, 1], [1, 2]],
			"gates": [Rect2i(256, 0, 4, 128), Rect2i(384, 256, 128, 4)], "routes": [[0, 1], [0, 1]]},
		{"id": "parallel", "size": Vector2i(1024, 1024), "regions": 2, "connections": [[0, 1], [0, 1]],
			"gates": [Rect2i(512, 128, 4, 128), Rect2i(512, 768, 4, 128)], "routes": [[0], [0]]},
		{"id": "ring", "size": Vector2i(2048, 1024), "regions": 4, "connections": [[1, 2], [0, 1], [0, 3], [2, 3]],
			"gates": [Rect2i(1408, 128, 4, 128), Rect2i(640, 168, 4, 48), Rect2i(640, 768, 4, 128), Rect2i(1408, 768, 4, 128)],
			"routes": [[1, 0], [2, 3]]},
		{"id": "tall", "size": Vector2i(1024, 2048), "regions": 5, "connections": [[0, 1], [1, 2], [2, 3], [3, 4]],
			"gates": [Rect2i(512, 128, 4, 128), Rect2i(768, 512, 128, 4), Rect2i(768, 1024, 128, 4), Rect2i(768, 1536, 128, 4)],
			"routes": [[0, 1, 2, 3], [0, 1, 2, 3]]},
		{"id": "rooms", "size": Vector2i(2048, 2048), "regions": 2, "connections": [[0, 1]],
			"gates": [Rect2i(1024, 448, 4, 128)], "routes": [[0], [0]]},
		{"id": "island", "size": Vector2i(1024, 1024), "regions": 3, "connections": [[0, 1]],
			"gates": [Rect2i(512, 128, 4, 128)], "routes": [[], []]},
		{"id": "junction", "size": Vector2i(1024, 1024), "regions": 3, "connections": [],
			"gates": [Rect2i(448, 448, 128, 128)], "neighbors": [0, 1, 2]},
		{"id": "maximum", "size": Vector2i(4096, 4096), "regions": 3, "connections": [[0, 1], [1, 2]],
			"gates": [Rect2i(3584, 128, 4, 128), Rect2i(3840, 512, 128, 4)], "routes": [[0, 1], [0, 1]]}
	]


func _Run() -> void:
	var args := OS.get_cmdline_user_args()
	var window: bool = DisplayServer.get_name() != "headless"
	_folder = ProjectSettings.globalize_path("user://terrain-tests/suite-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()])
	print("Terrain suite ", _folder)
	_ui = load("res://editor/Editor.tscn").instantiate()
	root.add_child(_ui)
	_ui.OpenWorkspace()
	_editor = _ui.GetActiveContent()._editor
	await process_frame
	await process_frame
	var report := {"engine": Engine.get_version_info().string, "cpu": OS.get_processor_name(),
		"gpu": RenderingServer.get_video_adapter_name(), "renderer": RenderingServer.get_current_rendering_method(),
		"window": str(root.size), "vsync": DisplayServer.window_get_vsync_mode(), "fps_limit": Engine.max_fps, "headless": not window, "args": Array(args), "cases": _results, "failures": _failures}
	for sample: Dictionary in _Cases():
		if (sample.id == "maximum") != args.has("--maximum"):
			continue
		_row = {"id": sample.id, "size": str(sample.size), "expected": sample}
		_results.append(_row)
		var before: int = _checks
		print("START ", sample.id, " ", sample.size)
		_Check(await _Case(sample), "완주")
		_row.peak_end = OS.get_static_memory_peak_usage()
		_row.checks = _checks - before
		print(sample.id, " ", _row.get("paths", []), " ", _row.get("battle", {}))
		_editor.SetMapData(_ui.GetActiveContent().DefenseMapData.new())
		await process_frame
		await process_frame
		report.checks = _checks
		var file := FileAccess.open(_folder.path_join("report.json"), FileAccess.WRITE)
		if file == null or not file.store_string(JSON.stringify(report, "\t")):
			quit(1)
			return
		file.close()
	print("TerrainSuite checks=", _checks, " failures=", _failures.size())
	quit(0 if _failures.is_empty() else 1)


func _Generate(sample: Dictionary, folder: String) -> RefCounted:
	var size: Vector2i = sample.size
	var inset: int = 0 if sample.id == "small" else 128
	var end: Vector2i = size - Vector2i.ONE * (128 + inset)
	var start := Vector2(inset + 64, inset + 64)
	var goal := Vector2(end + Vector2i(64, 64))
	var roads: Array[Rect2i] = [Rect2i(inset, inset, size.x - 2 * inset, 128),
		Rect2i(end.x, inset, 128, size.y - 2 * inset)]
	match sample.id:
		"parallel", "ring":
			roads.append(Rect2i(inset, inset, 128, size.y - 2 * inset))
			roads.append(Rect2i(inset, end.y, size.x - 2 * inset, 128))
			start.y = 320
			goal.y = 320
		"rooms":
			roads = [Rect2i(64, 64, 896, 1920), Rect2i(1088, 64, 896, 1920), Rect2i(960, 448, 128, 128)]
			start = Vector2(704, 704)
			goal = Vector2(1344, 704)
		"island":
			roads.append(Rect2i(128, 768, 128, 128))
			start = Vector2(192, 832)
		"junction":
			roads = [Rect2i(128, 448, 768, 128), Rect2i(448, 448, 128, 448)]
		"tall", "maximum":
			roads.append(Rect2i(inset, inset, 128, size.y - 2 * inset))
	if sample.id == "ring":
		roads[0] = Rect2i(128, 128, 448, 128)
		roads.append(Rect2i(576, 168, 128, 48))
		roads.append(Rect2i(704, 128, 1216, 128))
	var image := Image.create_empty(size.x, size.y, false, Image.FORMAT_RGB8)
	for mask: bool in [false, true]:
		image.fill(Color.BLACK if mask else Color("30483d"))
		for rect: Rect2i in roads:
			image.fill_rect(rect, Color.WHITE if mask else Color("dcbd88"))
		if mask:
			for gate: Rect2i in sample.gates:
				image.fill_rect(gate, Color.RED)
		if image.save_png(folder.path_join("mask.png" if mask else "land.png")) != OK:
			return null
	var data: RefCounted = _ui.GetActiveContent().DefenseMapData.new()
	data.terrain = data.DefenseTerrain.new()
	if not data.terrain.Import(folder.path_join("land.png"), folder.path_join("mask.png")).is_empty():
		return null
	data.commandPostCell = Vector2i(goal / 128.0)
	data.spawnPoints.append(data.DefenseSpawnPointData.new(73, start))
	data.waves.append(DefenseSpawnData.new(0, 73, 1001, 1))
	return data


func _Case(sample: Dictionary) -> bool:
	var folder: String = _folder.path_join(sample.id)
	var project: String = folder.path_join("project")
	if DirAccess.make_dir_recursive_absolute(project) != OK:
		return false
	var data: RefCounted = _Generate(sample, folder)
	if data == null:
		return false
	_editor.SetMapData(data)
	await process_frame
	var grid: DefenseDeploymentGrid = _editor.commandPostPlacement.grid
	_Check(grid.gridSize * 128 == sample.size and _editor.GetMapSize() == Vector2(sample.size), "배치 그리드")
	_row.memory_before = OS.get_static_memory_usage()
	_row.peak_before = OS.get_static_memory_peak_usage()
	var sampled: int = _row.memory_before
	# 편집기와 동일한 베이크 호출을 작업 스레드에서 실행한다.
	var worker := Thread.new()
	var begin := Time.get_ticks_usec()
	if worker.start(data.terrain.Bake) != OK:
		return false
	while worker.is_alive():
		sampled = maxi(sampled, OS.get_static_memory_usage())
		await process_frame
	_row.bake_sampled_peak = sampled
	var baked: bool = worker.wait_to_finish()
	_row.bake_ms = (Time.get_ticks_usec() - begin) / 1000.0
	_row.memory_after = OS.get_static_memory_usage()
	_row.peak_after = OS.get_static_memory_peak_usage()
	print("BAKE ", _row.bake_ms, " ms ", data.terrain.bakeError)
	_editor.RefreshTerrain()
	if sample.id == "junction":
		var location: RefCounted = data.terrain.errorLocation
		if not _Check(not baked and location != null and location.regionIds == sample.neighbors \
				and location.portalId == 0 and Array(location.regionMap).max() + 1 == sample.regions, "세 Region에 인접한 Portal"):
			return false
		_row.regions = Array(location.regionMap).max() + 1
		_row.neighbors = location.regionIds
		_row.error = data.terrain.bakeError
		return _Rejected("베이킹")
	if not baked or not _Topology(sample, data.terrain.navigation):
		return false
	begin = Time.get_ticks_usec()
	if not _Check(_ui.GetActiveContent()._file.Write(project, data), "저장 " + _ui.GetActiveContent()._file.errorMessage):
		return false
	_row.save_ms = (Time.get_ticks_usec() - begin) / 1000.0
	begin = Time.get_ticks_usec()
	var restored: RefCounted = _ui.GetActiveContent()._file.Read(project)
	_row.load_ms = (Time.get_ticks_usec() - begin) / 1000.0
	if not _Check(restored != null and restored.terrain.navigation != null and _ui.GetActiveContent()._file.EditState(data) == _ui.GetActiveContent()._file.EditState(restored), "프로젝트 복원"):
		return false
	_Check(_Topology(sample, restored.terrain.navigation) and restored.terrain.Report() == data.terrain.Report(), "연결·Anchor 복원")
	_editor.SetMapData(restored)
	data = null
	await process_frame
	await process_frame
	var service := NavigationService.new()
	service.navigationData = restored.terrain.navigation
	service.Reload()
	_row.paths = []
	var start: Vector2 = restored.spawnPoints[0].position
	var goal := grid.CellToWorldCenter(restored.commandPostCell)
	for half: int in [16, 32]:
		var probe := NavigationProfileMetrics.new()
		service.SetProfileMetrics(probe)
		var path := service.FindPath(start, goal, half)
		var crossed: Array[int] = []
		var prev := start
		for point: Vector2 in path:
			_Crossings(prev, point, sample.gates, crossed)
			_Check(service.SegmentClear(prev, point, half), "경로 구간 %d" % half)
			prev = point
		_row.paths.append({"half": half, "graph": probe.graphPathsUsed, "fallback": probe.fallbackGridCalls, "crossed": crossed, "points": path.size()})
		if sample.id == "island":
			_Check(path.is_empty() and service.GetComponentId(start, half) != service.GetComponentId(goal, half), "고립 경로 없음")
		else:
			_Check(not path.is_empty() and prev.is_equal_approx(goal) and probe.graphPathsUsed == 1 and probe.fallbackGridCalls == 0, "계층 경로 %d" % half)
			_Check(crossed == sample.routes[0 if half == 16 else 1], "통과 순서 %d" % half)
	if sample.id == "island":
		return _Rejected("이동할 수 없습니다")
	if sample.id == "parallel":
		var lower := NavigationProfileMetrics.new()
		service.SetProfileMetrics(lower)
		var last := Vector2(192, 704)
		var bottom: Array[int] = []
		for waypoint: Vector2 in service.FindPath(last, Vector2(832, 704), 16):
			_Crossings(last, waypoint, sample.gates, bottom)
			last = waypoint
		_row.lower = {"crossed": bottom, "graph": lower.graphPathsUsed, "fallback": lower.fallbackGridCalls}
		_Check(bottom == [1] and last == Vector2(832, 704) and lower.graphPathsUsed == 1 and lower.fallbackGridCalls == 0, "같은 Region 쌍의 아래쪽 Portal")
	if sample.id == "ring":
		var fp: Array = restored.terrain.navigation.footprints
		_Check(not fp[0].portals[1].anchors.is_empty() and fp[1].portals[1].anchors.is_empty(), "48px 통로")
	if sample.id == "maximum" and DisplayServer.get_name() != "headless":
		await _MeasureView()
	return await _Combat(sample, restored, grid)


func _Topology(sample: Dictionary, nav: NavigationData) -> bool:
	if not _Check(nav.portals.size() == sample.gates.size(), "Portal 개수"):
		return false
	var pairs: Array = []
	for p: NavigationPortalData in nav.portals:
		pairs.append([p.regionA, p.regionB])
		_Check(sample.gates[p.id].has_point(p.startCell * 4) and sample.gates[p.id].has_point(p.endCell * 4), "Portal 위치")
	_row.regions = nav.regions.size()
	_row.connections = pairs
	return _Check(nav.regions.size() == sample.regions and pairs == sample.connections, "Region·Portal 연결")


func _Rejected(reason: String) -> bool:
	_ui._Play()
	_row.rejection = _ui._message.dialog_text
	var ok: bool = not _ui.GetActiveContent()._playtest.IsActive() and _ui._message.visible and _row.rejection.contains(reason)
	_ui._message.hide()
	return ok


# 경유점 개수 대신 선분과 미리 지정한 Portal 중심선의 교차 순서를 비교한다.
func _Crossings(a: Vector2, b: Vector2, gates: Array, result: Array[int]) -> void:
	for i: int in gates.size():
		var gate: Rect2 = Rect2(gates[i])
		var axis: int = gate.size.min_axis_index()
		if a[axis] == b[axis]:
			continue
		var t: float = inverse_lerp(a[axis], b[axis], gate.get_center()[axis])
		if t >= 0 and t <= 1 and gate.has_point(a.lerp(b, t)) and (result.is_empty() or result.back() != i):
			result.append(i)


func _Combat(sample: Dictionary, data: RefCounted, grid: DefenseDeploymentGrid) -> bool:
	_ui._Play()
	if not _ui.GetActiveContent()._playtest.IsActive():
		print(_ui._message.dialog_text)
		return false
	var battle: Node = _ui.GetActiveContent()._playtest._battle
	var m: Node = battle._defenseSceneManager
	m.enableTimingDiagnostics = false
	m.set_physics_process(false)
	await process_frame
	await process_frame
	var camera: WorldCamera2D = battle._worldCamera
	var mini: MinimapView = battle._minimapView
	var world := Rect2(Vector2.ZERO, Vector2(sample.size))
	var rect: Rect2 = mini._GetMapRect()
	var goal := grid.CellToWorldCenter(data.commandPostCell)
	_Check(camera.worldRect == world and camera.GetVisibleWorldRect().grow(0.1).encloses(world), "전체 카메라")
	_Check(rect.has_area() and mini.mapTexture == data.terrain.texture and is_equal_approx(rect.size.aspect(), world.size.aspect()), "미니맵 비율")
	_Check(mini._MinimapToWorld(mini._WorldToMinimap(goal)).is_equal_approx(goal), "미니맵 좌표")
	_Check(battle._cp.global_position == goal and not battle._deploymentFlowController._CanInteractDeploymentCell(data.commandPostCell), "지휘소 점유")
	_row.zoom = camera.zoom.x
	_row.minimap = str(rect.size)
	if sample.id in ["tall", "maximum", "rooms"]:
		var initial: Vector2 = camera.zoom
		camera.zoom = Vector2.ONE * camera.maxZoom
		var offset := Vector2(0.5, 0.65)
		var click := InputEventMouseButton.new()
		click.pressed = true
		click.button_index = MOUSE_BUTTON_LEFT
		click.position = mini.get_global_transform().affine_inverse() * (mini._mapCanvas.get_global_transform() * (rect.position + rect.size * offset))
		mini._gui_input(click)
		_Check(camera.global_position.is_equal_approx(world.size * offset), "미니맵 클릭 이동")
		camera.zoom = initial
		camera.MoveToWorldPosition(goal)
	if sample.id in ["tall", "maximum"]:
		var cell := Vector2i(1, grid.gridSize.y - 2)
		if not _Check(battle._deploymentFlowController._CanInteractDeploymentCell(cell) and m.AddDeployment(cell, 2, 100, grid.CellToWorldCenter(cell)) \
				and m.ConfirmDeployment() and m.ConfirmInstallableDeployment() and m.AssignMercenaryToCP(0) and m.ConfirmMercenaryAssignment(), "배치"):
			_ui.GetActiveContent()._playtest.Stop()
			return false
		m.set_physics_process(false)
		var probe := NavigationProfileMetrics.new()
		m._navigationService.SetProfileMetrics(probe)
		var hp: int = m.GetCPCurrentHp()
		var prev: Vector2 = data.spawnPoints[0].position
		var crossed: Array[int] = []
		var ticks: int = 0
		for i: int in MAX_TICKS:
			m._physics_process(1.0 / 60.0)
			ticks += 1
			if m._enemyManager.GetActiveCount() != 1:
				break
			var enemy: Node2D = m._enemyManager.GetCharacterByIndex(0)
			_Crossings(prev, enemy.global_position, sample.gates, crossed)
			prev = enemy.global_position
			if m.GetCPCurrentHp() < hp:
				break
		_row.battle = {"ticks": ticks, "hp_before": hp, "hp_after": m.GetCPCurrentHp(), "graph": probe.graphPathsUsed,
			"fallback": probe.fallbackGridCalls, "crossed": crossed, "last": str(prev)}
		_Check(m.GetCPCurrentHp() < hp and crossed == sample.routes[0], "전투 및 통과 순서")
		_Check(probe.graphPathsUsed > 0 and probe.fallbackGridCalls == 0, "실제 전투 계층 경로")
	_ui.GetActiveContent()._playtest.Stop()
	await process_frame
	await process_frame
	return _ui.visible and not _ui.GetActiveContent()._playtest.IsActive() and _editor.GetMapData() == data


func _MeasureView() -> void:
	var panel: Node = _editor.navigationView
	_row.visual = []
	_row.view_memory_before = OS.get_static_memory_usage()
	for mode: String in ["closed", "visible", "hidden"]:
		var enabled: bool = mode == "visible"
		var begin := Time.get_ticks_usec()
		if enabled:
			panel._blocked.button_pressed = true
			panel._anchors.button_pressed = true
			_ui.GetActiveContent()._ToggleNavigation()
			_row.panel_open_cpu_ms = (Time.get_ticks_usec() - begin) / 1000.0
			await RenderingServer.frame_post_draw
			_row.panel_first_draw_ms = (Time.get_ticks_usec() - begin) / 1000.0
			_row.memory_view = OS.get_static_memory_usage()
			begin = Time.get_ticks_usec()
			panel._Select(0)
			_row.select_cpu_ms = (Time.get_ticks_usec() - begin) / 1000.0
			await process_frame
			_Check(panel._regionTexture != null and panel._blockedTexture != null and panel._layer.visible, "최대 크기 오버레이")
		elif mode == "hidden":
			panel._layer.hide()
		var texture: Texture2D = panel._regionTexture
		for run: int in 3:
			var times: Array[float] = []
			for i: int in range(-20, FRAMES):
				var phase: float = TAU * float(i) / FRAMES
				var t := Time.get_ticks_usec()
				_editor._center = Vector2(2048 + 1500 * sin(phase), 192 + 900 * (1.0 - cos(phase)))
				_editor._zoom = 0.4 + 0.2 * cos(phase)
				_editor._UpdateView()
				await process_frame
				if i >= 0:
					times.append((Time.get_ticks_usec() - t) / 1000.0)
			times.sort()
			_row.visual.append({"mode": mode, "view": str(_editor._view.size), "run": run + 1, "median_ms": times[59], "p95_ms": times[113], "max_ms": times.back()})
		_Check(panel._regionTexture == texture, "화면 이동 중 텍스처 유지")
	_ui.GetActiveContent()._ToggleNavigation()
	_editor.FitMap()
