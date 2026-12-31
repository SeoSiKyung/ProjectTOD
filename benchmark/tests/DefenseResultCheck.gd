extends SceneTree

const FIRST: Vector2i = Vector2i(4, 2)
const SECOND: Vector2i = Vector2i(5, 2)
const STEP: float = 1.0 / 60.0

enum Outcome { VICTORY, HERO_CP_DESTROYED, HERO_TOWER_DESTROYED }

var _failures: int = 0


func _initialize() -> void:
	_Run.call_deferred()


func _Check(ok: bool, label: String) -> void:
	if not ok:
		push_error(label)
		_failures += 1


func _Run() -> void:
	_CheckBattle(Outcome.VICTORY, 11)
	_CheckBattle(Outcome.HERO_CP_DESTROYED, 0)
	_CheckBattle(Outcome.HERO_TOWER_DESTROYED, 10)
	print("DefenseResultCheck failures=", _failures)
	quit(1 if _failures > 0 else 0)


func _CheckBattle(outcome: Outcome, expectedDead: int) -> void:
	var heroAtCP: bool = outcome != Outcome.HERO_TOWER_DESTROYED
	var battle: Node = load("res://scene/DefenseScene.tscn").instantiate()
	root.add_child(battle)
	var manager: Node = battle.get_node("DefenseSceneManager")
	manager.enableTimingDiagnostics = false
	var results: Array[DefenseResult] = []
	battle.DefenseFinished.connect(results.append)
	var ready: bool = (
		manager.AddDeployment(FIRST, 2, 100, Vector2(576, 320))
		and manager.AddDeployment(SECOND, 0, 100, Vector2(704, 320))
		and manager.ConfirmDeployment()
		and manager.ConfirmInstallableDeployment()
		and (heroAtCP or manager.AssignMercenaryToUnit(0, FIRST))
		and manager.AssignMercenaryToCP(0 if heroAtCP else 1)
		and manager.ConfirmMercenaryAssignment()
	)
	if not ready:
		_Check(false, "전투 준비")
		battle.free()
		return
	manager.set_physics_process(false)
	# 기본 CSV와 독립적으로 두 무리 사이에 적이 없는 틱을 만든다.
	var waves: Array[DefenseSpawnData] = [
		DefenseSpawnData.new(0, 0, 1001, 1),
		DefenseSpawnData.new(50, 0, 1001, 1),
	]
	manager._spawnManager.Initialize(waves)
	var towers: DefenseTowerManager = manager._towerManager
	var first: Tower = towers.GetTowerByCell(FIRST)
	if outcome == Outcome.VICTORY:
		var second: Tower = towers.GetTowerByCell(SECOND)
		towers.TakeDamage(first, first.GetStat(CharacterStats.Type.MAX_HP))
		towers.TakeDamage(second, second.currentHp)
		var enemies: DefenseEnemyManager = manager._enemyManager
		var defeated: int = 0
		for tick: int in 4:
			manager._physics_process(STEP)
			if enemies.GetActiveCount() > 0:
				var enemy: Unit = enemies.GetCharacterByIndex(0)
				enemies.TakeDamage(enemy, enemy.currentHp)
				defeated += 1
			if tick == 1:
				_Check(defeated == 1 and manager.GetPhase() == manager.DefensePhase.BATTLE, "다음 등장 전 조기 승리 방지")
		_Check(defeated == 2, "두 무리 모두 처치")
	else:
		manager._cpManager.TakeDamage(manager.GetCPCurrentHp())
		manager._physics_process(STEP)
		if not heroAtCP:
			_Check(manager.GetPhase() == manager.DefensePhase.BATTLE, "주인공이 없는 지휘소 파괴 후 전투 지속")
			towers.TakeDamage(first, first.currentHp)
			manager._physics_process(STEP)

	_Check(results.is_empty(), "확인 전 결과 전달 금지")
	# 중복 전달 방지는 결과 확인 처리에 있으므로 같은 확인 요청을 두 번 보낸다.
	battle._resultView._OnConfirmButtonPressed()
	battle._resultView._OnConfirmButtonPressed()
	_Check(results.size() == 1, "결과 한 번만 전달")
	if results.size() == 1:
		var result: DefenseResult = results[0]
		_Check(result.isVictory == (outcome == Outcome.VICTORY), "승패 판정")
		_Check(result.cpDestroyed == (outcome != Outcome.VICTORY), "지휘소 파괴 여부")
		_Check(result.recruitedPopulation == 20, "두 타워의 총 징집 인원")
		_Check(result.deadPopulation == expectedDead, "전멸과 부분 손실 합산")
		_Check(result.survivingPopulation == 20 - expectedDead, "생존 인원")
	battle.free()
