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
	root.add_child(battle)
	var manager: Node = battle.get_node("DefenseSceneManager")
	var cell: Vector2i = Vector2i(4, 2)
	var ready: bool = (
		manager.AddDeployment(cell, 2, 100, Vector2(576, 320))
		and manager.ConfirmDeployment()
		and manager.AddInstallableDeployment(Vector2i(6, 6), 500, Vector2(832, 832))
		and manager.AddInstallableDeployment(Vector2i(4, 5), 751, Vector2(576, 704))
		and manager.ConfirmInstallableDeployment()
		and manager.AssignMercenaryToUnit(0, cell)
		and manager.AssignMercenaryToCP(1)
		and manager.ConfirmMercenaryAssignment()
	)
	_Check(ready, "주인공 타워와 지휘소 용병 배치")
	if ready:
		manager.set_physics_process(false)
		await _CheckRush(manager, cell)
	battle.free()
	print("DefenseRushCheck failures=", _failures)
	quit(1 if _failures > 0 else 0)


func _CheckRush(manager: Node, cell: Vector2i) -> void:
	var tower: Tower = manager._towerManager.GetTowerByCell(cell)
	var cp: CommandPost = manager._cpManager.GetCP()
	var targets: DefenseTargetingManager = manager._targetingManager
	var enemies: DefenseEnemyManager = manager._enemyManager
	var rush: CharacterData = root.get_node("GameDataManager").GetCharacterData(1002)
	var buffedAttack: int = tower.GetStat(CharacterStats.Type.ATK)
	if manager._spawnController.SpawnBatch(0, rush, 1) != 1:
		_Check(false, "지휘소 파괴 전 돌격형 생성")
		return
	var first: Enemy = enemies.GetCharacterByIndex(0) as Enemy
	_Check(targets.GetTarget(first) == cp, "지휘소가 살아 있으면 지휘소 우선")
	var machine: Unit = manager._machineManager.GetCharacterByIndex(0)
	var machineHp: int = machine.currentHp
	for tick: int in 6:
		_Tick(manager)
	_Check(targets.GetTarget(first) == cp, "돌격 중 근처 병기 무시")
	# 이동 복구가 실패해 경로만 소진되고 추격 명령과 고정 표적은 남은 상황.
	_Check(manager._unitRuntime.StopUnit(first.unitId), "추격 경로 제거")
	_Check(first.fsm.GetStateId() == UnitFSM.State.CHASE, "지휘소 추격 상태 유지")
	for tick: int in 6:
		_Tick(manager)
	_Check(
		manager._unitRuntime.IsUnitMoving(first.unitId) and targets.GetTarget(first) == cp,
		"표적 이동 없이도 지휘소 추격 재개",
	)
	var hp: int = first.currentHp
	manager._cpManager.TakeDamage(cp.currentHp)
	_Check(tower.GetStat(CharacterStats.Type.ATK) < buffedAttack, "지휘소 공격력 버프 해제")
	for tick: int in 6:
		_Tick(manager)
	_Check(targets.GetTarget(first) == machine, "기존 돌격형의 일반 적 탐색 전환")
	if manager._spawnController.SpawnBatch(1, rush, 1) != 1:
		_Check(false, "지휘소 파괴 후 돌격형 생성")
		return
	var second: Enemy = enemies.GetCharacterByIndex(1) as Enemy
	_Check(targets.GetTarget(second) == tower, "새 돌격형의 타워 추격")
	var secondHp: int = second.currentHp
	var trap: Unit = manager._trapManager.GetCharacterByIndex(0)
	for tick: int in 30:
		_Tick(manager)
		if is_instance_valid(trap) and trap.is_queued_for_deletion():
			_Check(second.fsm.GetOrderTarget() != trap, "소모된 함정 추격 명령 해제")
			await process_frame
			await process_frame
			_Check(not is_instance_valid(trap), "다음 틱 전에 함정 해제")
	_Check(first.currentHp < hp, "자동 석궁 공격")
	_Check(second.currentHp < secondHp and manager._trapManager.GetActiveCount() == 0, "함정 피해와 소모")
	_Check(targets.GetTarget(second) == tower, "함정 소모 후 타워 재추격")
	# 적 최대 체력과 관계없이 타워가 사거리 진입 후 직접 처치하는 상황을 만든다.
	second.TakeDamage(maxi(0, second.currentHp - maxi(1, tower.CalculateDamage(second))))
	var towerAttacked: bool = false
	for tick: int in 180:
		_Tick(manager)
		if tower.fsm.GetAttackTarget() == second:
			towerAttacked = true
		if not enemies.HasCharacter(second) and machine.currentHp < machineHp:
			break
	_Check(machine.currentHp < machineHp, "돌격형의 병기 공격")
	_Check(towerAttacked and not enemies.HasCharacter(second), "타워 사거리 진입 후 적 처치")
	# 적이 공격 진입을 예약한 틱에 다른 공격이 먼저 병기를 파괴하는 경우.
	var index: int = enemies.GetActiveCount()
	if manager._spawnController.SpawnBatch(0, rush, 1) != 1:
		_Check(false, "병기 추격 적 생성")
		return
	var attacker: Enemy = enemies.GetCharacterByIndex(index) as Enemy
	for tick: int in 90:
		_Tick(manager)
		if targets.GetTarget(attacker) == machine and attacker.fsm.nextState is AttackState:
			manager._combatManager.QueueAttack(first.unitId, machine.unitId, machine.currentHp)
			manager._combatManager.FlushAttacks()
			_Check(not attacker.fsm.nextState is AttackState, "파괴된 병기 공격 예약 취소")
			await process_frame
			await process_frame
			_Check(not is_instance_valid(machine), "다음 틱 전에 병기 해제")
			for step: int in 4:
				_Tick(manager)
			_Check(targets.GetTarget(attacker) == tower, "병기 파괴 후 타워 재추격")
			return
	_Check(false, "병기에 대한 공격 진입 예약 재현")


func _Tick(manager: Node) -> void:
	# 기본 웨이브를 진행하지 않고 직접 생성한 적만 시뮬레이션한다.
	_Check(manager._unitRuntime.Simulate(1.0 / 60.0), "이동 처리")
	manager._targetingManager.Update()
	manager._combatManager.Update()
	manager._combatManager.FlushAttacks()
