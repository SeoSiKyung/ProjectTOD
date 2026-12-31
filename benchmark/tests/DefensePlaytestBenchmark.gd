extends SceneTree

const SAMPLE_COUNT: int = 90
const POINTS: Array[Vector2] = [Vector2(800, 1000), Vector2(600, 800), Vector2(400, 800)]


func _initialize() -> void:
	_Run.call_deferred()


func _Run() -> void:
	var editor: Node = load("res://editor/Editor.tscn").instantiate()
	root.add_child(editor)
	editor.OpenWorkspace()
	var data: RefCounted = editor.GetActiveContent()._editor.GetMapData()
	var playtest: Node = editor.GetActiveContent()._playtest
	print(Engine.get_version_info().string, " / ", OS.get_processor_name())
	for i: int in POINTS.size():
		if data.spawnPoints[i].key != i or data.spawnPoints[i].position != POINTS[i]:
			push_error("기준 스폰 위치가 달라졌습니다.")
			quit(1)
			return

	for total: int in [10, 50, 100, 200, 500]:
		data.waves.clear()
		var remaining: int = total
		var row: int = 0
		while remaining > 0:
			var timeMs: int = row * 100 if total > 200 else 0
			data.waves.append(DefenseSpawnData.new(timeMs, row % 3, 1001, mini(remaining, 100)))
			remaining -= 100
			row += 1

		var start: int = Time.get_ticks_usec()
		editor._Play()
		var initUsec: int = Time.get_ticks_usec() - start
		if not playtest.IsActive():
			push_error(editor._message.dialog_text)
			quit(1)
			return
		var manager: Node = playtest._battle.get_node("DefenseSceneManager")
		manager.enableTimingDiagnostics = false
		if not _Deploy(manager) or not _Measure(manager, total, initUsec):
			push_error("전투 계측 실패 (%d마리)" % total)
			quit(1)
			return
		playtest.Stop()
		for frame: int in 3:
			await process_frame
		if playtest.IsActive() or editor._message.visible:
			quit(1)
			return
	print("DefensePlaytestBenchmark PASS")
	quit(0)


func _Deploy(manager: Node) -> bool:
	return (
		manager.AddDeployment(Vector2i(4, 2), 2, 100, Vector2(576, 320))
		and manager.ConfirmDeployment()
		and manager.ConfirmInstallableDeployment()
		and manager.AssignMercenaryToCP(0)
		and manager.ConfirmMercenaryAssignment()
	)


func _Measure(manager: Node, total: int, initUsec: int) -> bool:
	if Engine.time_scale != 1.0 or Engine.physics_ticks_per_second != 60:
		return false
	manager.set_physics_process(false)
	var samples: Array[int] = []
	var peak: int = 0
	var sum: int = 0
	for tick: int in SAMPLE_COUNT:
		var begin: int = Time.get_ticks_usec()
		manager._physics_process(1.0 / 60.0)
		var duration: int = Time.get_ticks_usec() - begin
		samples.append(duration)
		sum += duration
		peak = maxi(peak, manager._enemyManager.GetActiveCount())
		if manager.GetPhase() != manager.DefensePhase.BATTLE:
			return false

	samples.sort()
	print("total=%d init_us=%d n=%d peak=%d mean_us=%.2f p95_us=%d max_us=%d" % [
		total, initUsec, SAMPLE_COUNT, peak, float(sum) / SAMPLE_COUNT,
		samples[int(0.95 * SAMPLE_COUNT)], samples.back()
	])
	return peak == total
