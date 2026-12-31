class_name DefenseSceneManager
extends Node

const DefenseBattleMapData = DefenseStartData.DefenseBattleMapData
const BASE_PHYSICS_TICKS_PER_SECOND: int = DefenseBattleMapData.TICKS_PER_SECOND
const ATTACK_BUFFER_CAPACITY_MULTIPLIER: int = 2

signal DefenseFinished(result: DefenseResult)
signal BattleFailed(message: String)

enum DefensePhase {
	TOWER_DEPLOYMENT,
	INSTALLABLE_DEPLOYMENT,
	MERCENARY_ASSIGNMENT,
	BATTLE,
	FINISHED,
}


@export_group("Scene")
@export var _spawnPoints: Node2D
@export var _pools: Node
@export var _friendlyUnits: Node2D

@export_group("Navigation")
@export var navigationData: NavigationData
@export_range(8, 256, 8) var navigationLocalSearchMarginCells: int = 64
@export_range(8, 256, 8) var navigationAnchorConnectionCacheCapacity: int = 64

@export_group("Timing Diagnostics")
@export var enableTimingDiagnostics: bool = false
@export var enableDetailedTimingDiagnostics: bool = false
@export_range(1.0, 1000.0, 1.0) var slowCallbackThresholdMs: float = 100.0

var _timingHeaderPrinted: bool = false
var _timingCPFollowup: bool = false
var _timingCPEventPending: bool = false
var _retargetPhysicsUsec: Array[int] = []

var _startData: DefenseStartData

var _cp: CommandPost

@export_group("Simulation")
@export_range(0, 100000, 1)
var initialUnitCapacity: int = StageSnapshot.DEFAULT_SLOT_CAPACITY

var _navigationService: NavigationService
var _unitRuntime: UnitRuntime

var _spawnDataList: Array[DefenseSpawnData] = []
var _spawnedThisTick: int = 0

var _mercenaryAssignmentManager: DefenseMercenaryAssignmentManager

var _towerManager: DefenseTowerManager
var _machineManager: DefenseMachineManager
var _trapManager: DefenseTrapManager
var _enemyManager: DefenseEnemyManager
var _cpManager: DefenseCPManager
var _spawnManager: DefenseSpawnManager
var _targetingManager: DefenseTargetingManager
var _combatManager: DefenseCombatManager
var _unitLifecycle: DefenseUnitLifecycle
var _mercenaryBuffService: DefenseMercenaryBuffService
var _characterRemovalService: DefenseCharacterRemovalService
var _deploymentController: DefenseDeploymentController
var _installableDeploymentController: DefenseInstallableDeploymentController
var _spawnController: DefenseSpawnController

var _pendingDefeat: bool = false
var _cpDestroyed: bool = false

var _elapsedBattleTimeSeconds: float = 0.0
var _battleTick: int = 0

var _phase: DefensePhase = DefensePhase.TOWER_DEPLOYMENT

@onready var _actives: DefenseActiveController = $ActiveController


#region Lifecycle

func _ready() -> void:
	set_physics_process(false)

	if PrepareNavigation() == null:
		return

	_unitRuntime = UnitRuntime.new()
	if not _unitRuntime.Initialize(_navigationService, initialUnitCapacity):
		return

	_InitializeRuntime()


func IsRuntimeReady() -> bool:
	return _spawnManager != null


func BindCP(cp: CommandPost) -> bool:
	if cp == null:
		push_error("DefenseSceneManager: CP가 없습니다.")
		return false

	if cp.characterType != CharacterType.COMMAND_POST:
		push_error("DefenseSceneManager: CP 타입이 올바르지 않습니다.")
		return false

	if _cp != null:
		push_error("DefenseSceneManager: CP가 이미 등록되어 있습니다.")
		return false

	_cp = cp
	return true


func Initialize(startData: DefenseStartData) -> bool:
	if startData == null:
		push_error("DefenseSceneManager: DefenseStartData가 없습니다.")
		return false

	if _navigationService == null or not _navigationService.IsReady():
		push_error("DefenseSceneManager: NavigationService가 준비되지 않았습니다.")
		return false

	if not _actives.Configure(GameDataManager.GetDefenseActiveDataByKey()):
		return false

	_startData = startData
	if startData.battleMapData == null:
		_spawnDataList = GameDataManager.GetDefenseSpawnData(_startData.cycle)
	else:
		_spawnDataList = startData.battleMapData.waves
		if not DefenseBattleMapData.ValidateScale(_spawnDataList).is_empty():
			return false

	if not _deploymentController.Initialize(_startData.population):
		push_error("DefenseSceneManager: DeploymentController 초기화에 실패했습니다.")
		return false
	if not _installableDeploymentController.Initialize(_startData.installableCountByCharacterKey):
		push_error("DefenseSceneManager: InstallableDeploymentController 초기화에 실패했습니다.")
		return false
	if not _mercenaryAssignmentManager.Initialize(_startData.availableMercenaryKeys):
		push_error("DefenseSceneManager: MercenaryAssignmentManager 초기화에 실패했습니다.")
		return false

	var initialAttackCapacity: int = _CalculateAttackBufferCapacity()
	if not _combatManager.Initialize(initialAttackCapacity):
		push_error("DefenseSceneManager: CombatManager 초기화에 실패했습니다.")
		return false

	return true


func _physics_process(fixedDelta: float) -> void:
	if _phase != DefensePhase.BATTLE:
		return

	_BeginTimingSample()
	var callbackStart: int = Time.get_ticks_usec() if enableTimingDiagnostics else 0

	_elapsedBattleTimeSeconds += fixedDelta
	_battleTick += 1
	_spawnedThisTick = 0
	_spawnManager.Update(GetElapsedTimeMs())
	if _phase != DefensePhase.BATTLE:
		return

	_unitRuntime.Simulate(fixedDelta)
	var movementEnd: int = Time.get_ticks_usec() if enableTimingDiagnostics else 0

	var pendingRetargets: bool = (
		enableTimingDiagnostics and _targetingManager.HasPendingEnemyRetargets()
	)

	_targetingManager.Update()
	var targetingEnd: int = Time.get_ticks_usec() if enableTimingDiagnostics else 0

	_combatManager.Update()
	_actives.Update(_unitRuntime, _combatManager)
	_combatManager.FlushAttacks()

	_ResolvePendingBattleEnd()

	if _phase == DefensePhase.BATTLE:
		_CheckVictory()

	if enableTimingDiagnostics:
		var callbackEnd: int = Time.get_ticks_usec()
		var elapsed: int = callbackEnd - callbackStart
		_RecordRetargetTiming(elapsed, pendingRetargets)
		var cpChanged: bool = _timingCPEventPending
		_timingCPEventPending = false
		if elapsed >= slowCallbackThresholdMs * 1000.0 or cpChanged or _timingCPFollowup:
			print(
				"[디펜스 계측/physics] 틱=%d 콜백전체=%.3fms 이동=%.3f 목표갱신=%.3f 전투및종료=%.3fms"
				% [
					Engine.get_physics_frames(),
					elapsed / 1000.0,
					(movementEnd - callbackStart) / 1000.0,
					(targetingEnd - movementEnd) / 1000.0,
					(callbackEnd - targetingEnd) / 1000.0,
				],
				" | CP파괴=%s 파괴감지=%s 파괴다음틱=%s" % [_cpDestroyed, cpChanged, _timingCPFollowup],
			)

			if enableDetailedTimingDiagnostics:
				_PrintTargetTimingSample()
				_unitRuntime.PrintTimingSample(movementEnd - callbackStart)

		_timingCPFollowup = cpChanged


func PrepareNavigation() -> NavigationService:
	if _navigationService != null:
		return _navigationService
	if navigationData == null:
		push_error("DefenseSceneManager: NavigationData가 지정되지 않았습니다.")
		return null

	_navigationService = NavigationService.new()
	_navigationService.navigationData = navigationData
	_navigationService.localSearchMarginCells = navigationLocalSearchMarginCells
	_navigationService.anchorConnectionCacheCapacity = navigationAnchorConnectionCacheCapacity
	_navigationService.Reload()

	if not _navigationService.IsReady():
		push_error("DefenseSceneManager: NavigationService 초기화에 실패했습니다.")
		_navigationService = null
	return _navigationService


func _InitializeRuntime() -> void:
	var runtime := DefenseRuntimeFactory.Create(
		_spawnPoints,
		_pools,
		_friendlyUnits,
		_navigationService,
		_unitRuntime,
	)

	_AssignRuntimeReferences(runtime)
	_ConnectRuntimeSignals()


func _AssignRuntimeReferences(runtime: DefenseRuntime) -> void:
	_mercenaryAssignmentManager = runtime.mercenaryAssignmentManager

	_towerManager = runtime.towerManager
	_machineManager = runtime.machineManager
	_trapManager = runtime.trapManager
	_enemyManager = runtime.enemyManager

	_cpManager = runtime.cpManager
	_spawnManager = runtime.spawnManager
	_targetingManager = runtime.targetingManager
	_combatManager = runtime.combatManager

	_unitLifecycle = runtime.unitLifecycle
	_mercenaryBuffService = runtime.mercenaryBuffService
	_characterRemovalService = runtime.characterRemovalService

	_deploymentController = runtime.deploymentController
	_installableDeploymentController = runtime.installableDeploymentController
	_spawnController = runtime.spawnController


func _ConnectRuntimeSignals() -> void:
	_towerManager.CharacterDied.connect(_OnCharacterDied)
	_machineManager.CharacterDied.connect(_OnCharacterDied)
	_trapManager.CharacterDied.connect(_OnCharacterDied)
	_enemyManager.CharacterDied.connect(_OnCharacterDied)

	_cpManager.CPDestroyed.connect(_OnCPDestroyed)

	_spawnManager.EnemySpawnBatchRequested.connect(_OnEnemySpawnBatchRequested)


func _PrepareBattle() -> bool:
	if not _deploymentController.PrepareTowers():
		return false

	if not _cpManager.Initialize(_cp, _startData.commandPostKey):
		push_error("DefenseSceneManager: 지휘소 초기화에 실패했습니다.")
		_RollbackBattlePreparation()
		return false

	if not _unitLifecycle.RegisterUnit(_cp):
		push_error("DefenseSceneManager: CP Runtime 등록에 실패했습니다.")
		_RollbackBattlePreparation()
		return false

	if not _deploymentController.BindPreparedUnits():
		_RollbackBattlePreparation()
		return false

	if not _installableDeploymentController.BindPreparedInstallables():
		_RollbackBattlePreparation()
		return false

	if not _mercenaryBuffService.Apply():
		push_error("DefenseSceneManager: 용병 버프 적용에 실패했습니다.")
		_RollbackBattlePreparation()
		return false

	# 전투 시작 시에는 버프가 반영된 최대 체력으로 시작한다.
	_towerManager.ResetVitals()
	return true


func _RollbackBattlePreparation() -> void:
	if _unitLifecycle.IsManagedUnit(_cp):
		_unitLifecycle.UnregisterUnit(_cp)

	_mercenaryBuffService.Clear()
	_towerManager.ResetVitals()
	_deploymentController.RollbackBattlePreparation()
	_installableDeploymentController.RollbackBattlePreparation()

	_cpManager.Clear()


func _StartBattle() -> void:
	_deploymentController.CompleteDeployment()
	_installableDeploymentController.CompleteDeployment()

	_targetingManager.Reset()
	_timingHeaderPrinted = false
	_timingCPFollowup = false
	_timingCPEventPending = false
	_retargetPhysicsUsec.clear()

	_pendingDefeat = false
	_cpDestroyed = false

	_spawnManager.Initialize(_spawnDataList)
	_actives.Initialize(_cp, GetNavigationWorldRect())
	_elapsedBattleTimeSeconds = 0.0
	_battleTick = 0

	SetBattleSpeed(1)
	get_tree().paused = false

	_phase = DefensePhase.BATTLE
	set_physics_process(true)


func PauseBattle() -> void:
	if _phase != DefensePhase.BATTLE:
		return

	get_tree().paused = true


func ResumeBattle() -> void:
	if _phase != DefensePhase.BATTLE:
		return

	get_tree().paused = false


func _FinishDefense(isVictory: bool) -> DefenseResult:
	if _phase != DefensePhase.BATTLE:
		return null

	var result: DefenseResult = _CreateResult(isVictory)

	_phase = DefensePhase.FINISHED
	set_physics_process(false)

	if not _CleanupBattle():
		push_error("DefenseSceneManager: 전투 종료 정리가 완전히 완료되지 않았습니다.")

	get_tree().paused = false
	SetBattleSpeed(1)
	DefenseFinished.emit(result)

	return result


func _CheckVictory() -> void:
	if not _spawnManager.IsSpawnFinished():
		return

	if _enemyManager.GetActiveCount() > 0:
		return

	_FinishDefense(true)


func _ResolvePendingBattleEnd() -> void:
	if _phase != DefensePhase.BATTLE:
		return

	if not _pendingDefeat:
		return

	_pendingDefeat = false

	_FinishDefense(false)


func _CreateResult(isVictory: bool) -> DefenseResult:
	var result: DefenseResult = DefenseResult.new()
	result.isVictory = isVictory
	result.cpDestroyed = _cpDestroyed

	result.recruitedPopulation = _towerManager.GetRecruitedPopulation()
	result.survivingPopulation = _towerManager.GetSurvivingPopulation()
	result.deadPopulation = _towerManager.GetDeadPopulation()

	result.elapsedTimeMs = GetElapsedTimeMs()

	return result


func _CleanupBattle() -> bool:
	_actives.Clear()
	if not _characterRemovalService.CleanupAll():
		push_error("DefenseSceneManager: Character 정리에 실패했습니다.")
		return false

	if _unitLifecycle.IsManagedUnit(_cp):
		if not _unitLifecycle.UnregisterUnit(_cp):
			push_error("DefenseSceneManager: CP Runtime 해제에 실패했습니다.")
			return false

	_towerManager.Clear()
	_machineManager.Clear()
	_trapManager.Clear()
	_enemyManager.Clear()
	_cpManager.Clear()

	return true

#endregion


func _exit_tree() -> void:
	PathFollower.ClearNavigationService(_navigationService)
	get_tree().paused = false

	Engine.time_scale = 1
	Engine.physics_ticks_per_second = BASE_PHYSICS_TICKS_PER_SECOND


func SetBattleSpeed(speed: int) -> void:
	if speed != 1 and speed != 2:
		return

	Engine.time_scale = speed
	Engine.physics_ticks_per_second = BASE_PHYSICS_TICKS_PER_SECOND * speed


#region Public API

func GetPhase() -> DefensePhase:
	return _phase


func GetNavigationWorldRect() -> Rect2:
	if navigationData == null:
		return Rect2()

	return navigationData.GetWorldRect()


func CanPlaceStatic(position: Vector2, halfSize: int) -> bool:
	if _navigationService == null or not _navigationService.IsReady():
		return false

	return _navigationService.CanPlaceStatic(position, halfSize)


func GetDeploymentByCell(cell: Vector2i) -> DefenseDeploymentManager.DefenseDeployment:
	return _deploymentController.GetDeploymentByCell(cell)


func GetTotalRecruitRatio() -> int:
	return _deploymentController.GetTotalRecruitRatio()


func GetMaxRecruitRatio() -> int:
	return DefenseDeploymentManager.MAX_RECRUIT_RATIO


func GetMaxRecruitRatioForCell(cell: Vector2i) -> int:
	return _deploymentController.GetMaxRecruitRatioForCell(cell)


func GetTotalRecruitedPopulation() -> int:
	return _deploymentController.GetTotalRecruitedPopulation()


func GetElapsedTimeMs() -> int:
	# 제작 맵의 GetSpawnTick과 같은 60Hz 경계. 2배속에서도 게임 시간 한 틱은 동일하다.
	if _startData != null and _startData.battleMapData != null:
		@warning_ignore("integer_division")
		return _battleTick * 1000 / BASE_PHYSICS_TICKS_PER_SECOND
	return int(_elapsedBattleTimeSeconds * 1000.0)


func GetCPMaxHp() -> int:
	var cp: Unit = _cpManager.GetCP()
	if cp == null:
		return 0

	return cp.maxHp


func GetCPCurrentHp() -> int:
	var cp: Unit = _cpManager.GetCP()
	if cp == null:
		return 0

	return cp.currentHp


func GetCPMaxMp() -> int:
	var cp: Unit = _cpManager.GetCP()
	if cp == null:
		return 0

	return cp.maxMp


func GetCPCurrentMp() -> int:
	var cp: Unit = _cpManager.GetCP()
	if cp == null:
		return 0

	return cp.currentMp


func GetRecruitedPopulation() -> int:
	return _towerManager.GetRecruitedPopulation()


func GetSurvivingPopulation() -> int:
	return _towerManager.GetSurvivingPopulation()


func GetDeadPopulation() -> int:
	return _towerManager.GetDeadPopulation()


func CalculateRecruitedPopulation(recruitRatio: int) -> int:
	return _deploymentController.CalculateRecruitedPopulation(recruitRatio)


func ReturnToPreviousDeploymentPhase() -> bool:
	match _phase:
		DefensePhase.INSTALLABLE_DEPLOYMENT:
			_phase = DefensePhase.TOWER_DEPLOYMENT
			return true
		DefensePhase.MERCENARY_ASSIGNMENT:
			_phase = DefensePhase.INSTALLABLE_DEPLOYMENT
			return true
		_:
			return false

#endregion


#region Deployment

func AddDeployment(cell: Vector2i, characterKey: int, recruitRatio: int, position: Vector2) -> bool:
	if _phase != DefensePhase.TOWER_DEPLOYMENT:
		return false

	var characterData: CharacterData = GameDataManager.GetCharacterData(characterKey)
	if characterData == null:
		return false

	return _deploymentController.AddDeployment(cell, characterData, recruitRatio, position)


func RemoveDeployment(cell: Vector2i) -> bool:
	if _phase != DefensePhase.TOWER_DEPLOYMENT:
		return false

	if not _deploymentController.RemoveDeployment(cell):
		return false

	var mercenaryKey: int = _mercenaryAssignmentManager.GetMercenaryKeyByUnitCell(cell)
	if mercenaryKey >= 0:
		_mercenaryAssignmentManager.Unassign(mercenaryKey)

	return true


func UpdateDeployment(cell: Vector2i, characterKey: int, recruitRatio: int) -> bool:
	if _phase != DefensePhase.TOWER_DEPLOYMENT:
		return false

	var characterData: CharacterData = GameDataManager.GetCharacterData(characterKey)
	if characterData == null:
		return false

	return _deploymentController.UpdateDeployment(cell, characterData, recruitRatio)


func ConfirmDeployment() -> bool:
	if _phase != DefensePhase.TOWER_DEPLOYMENT:
		return false

	if not _deploymentController.HasDeployment():
		push_error("DefenseSceneManager: 배치된 병력이 없습니다.")
		return false

	_phase = DefensePhase.INSTALLABLE_DEPLOYMENT
	return true

#endregion


#region Installable Deployment

func GetInstallableDeploymentByCell(
	cell: Vector2i,
) -> DefenseInstallableDeploymentManager.DefenseInstallableDeployment:
	return _installableDeploymentController.GetDeploymentByCell(cell)


func GetInstallableAvailableCount(characterKey: int) -> int:
	return _installableDeploymentController.GetAvailableCount(characterKey)


func GetInstallableDeployedCount(characterKey: int) -> int:
	return _installableDeploymentController.GetDeployedCount(characterKey)


func GetInstallableRemainingCount(characterKey: int) -> int:
	return _installableDeploymentController.GetRemainingCount(characterKey)


func AddInstallableDeployment(cell: Vector2i, characterKey: int, position: Vector2) -> bool:
	if _phase != DefensePhase.INSTALLABLE_DEPLOYMENT:
		return false

	var characterData: CharacterData = GameDataManager.GetCharacterData(characterKey)
	if characterData == null:
		return false

	return _installableDeploymentController.AddDeployment(cell, characterData, position)


func RemoveInstallableDeployment(cell: Vector2i) -> bool:
	if _phase != DefensePhase.INSTALLABLE_DEPLOYMENT:
		return false

	return _installableDeploymentController.RemoveDeployment(cell)


func UpdateInstallableDeployment(cell: Vector2i, characterKey: int) -> bool:
	if _phase != DefensePhase.INSTALLABLE_DEPLOYMENT:
		return false

	var characterData: CharacterData = GameDataManager.GetCharacterData(characterKey)
	if characterData == null:
		return false

	return _installableDeploymentController.UpdateDeployment(cell, characterData)


func ConfirmInstallableDeployment() -> bool:
	if _phase != DefensePhase.INSTALLABLE_DEPLOYMENT:
		return false

	_phase = DefensePhase.MERCENARY_ASSIGNMENT
	return true

#endregion


#region Mercenary Assignment

func AssignMercenaryToUnit(mercenaryKey: int, cell: Vector2i) -> bool:
	if _phase != DefensePhase.MERCENARY_ASSIGNMENT:
		return false

	return _mercenaryAssignmentManager.AssignToUnit(mercenaryKey, cell)


func AssignMercenaryToCP(mercenaryKey: int) -> bool:
	if _phase != DefensePhase.MERCENARY_ASSIGNMENT:
		return false

	return _mercenaryAssignmentManager.AssignToCP(mercenaryKey)


func UnassignMercenary(mercenaryKey: int) -> bool:
	if _phase != DefensePhase.MERCENARY_ASSIGNMENT:
		return false

	return _mercenaryAssignmentManager.Unassign(mercenaryKey)


func GetMercenaryKeyByUnitCell(cell: Vector2i) -> int:
	return _mercenaryAssignmentManager.GetMercenaryKeyByUnitCell(cell)


func GetCPMercenaryKey() -> int:
	return _mercenaryAssignmentManager.GetCPMercenaryKey()


func GetMercenaryAssignment(
	mercenaryKey: int,
) -> DefenseMercenaryAssignmentManager.DefenseMercenaryAssignment:
	return _mercenaryAssignmentManager.GetAssignment(mercenaryKey)


func CanConfirmMercenaryAssignment() -> bool:
	return _mercenaryAssignmentManager.CanConfirmAssignment()


func IsMercenaryAssigned(mercenaryKey: int) -> bool:
	return _mercenaryAssignmentManager.IsAssigned(mercenaryKey)


func ConfirmMercenaryAssignment() -> bool:
	if _phase != DefensePhase.MERCENARY_ASSIGNMENT:
		return false

	if not _mercenaryAssignmentManager.CanConfirmAssignment():
		push_error("DefenseSceneManager: 주인공 배치와 지휘소 용병 배치가 필요합니다.")
		return false

	if not _PrepareBattle():
		return false

	_StartBattle()
	return true


func _IsHeroTower(character: Unit) -> bool:
	if not character is Tower:
		return false

	var heroAssignment: DefenseMercenaryAssignmentManager.DefenseMercenaryAssignment = _mercenaryAssignmentManager.GetHeroAssignment()
	if heroAssignment == null:
		return false
	if heroAssignment.targetType != DefenseMercenaryAssignmentManager.TargetType.TOWER:
		return false

	return character == _towerManager.GetTowerByCell(heroAssignment.unitCell)


func _IsHeroAssignedToCP() -> bool:
	var heroAssignment: DefenseMercenaryAssignmentManager.DefenseMercenaryAssignment = _mercenaryAssignmentManager.GetHeroAssignment()
	if heroAssignment == null:
		return false

	return heroAssignment.targetType == DefenseMercenaryAssignmentManager.TargetType.CP

#endregion


#region Spawn

func _OnEnemySpawnBatchRequested(spawnPointKey: int, characterKey: int, count: int) -> void:
	if _phase != DefensePhase.BATTLE:
		return

	var characterData: CharacterData = GameDataManager.GetCharacterData(characterKey)
	if characterData == null:
		if _startData.battleMapData != null:
			_FailSpawn("몬스터 Key %d를 찾지 못했습니다." % characterKey)
			return
		push_error("DefenseSceneManager: CharacterData를 찾을 수 없습니다. key: " + str(characterKey))
		return

	if _startData.battleMapData == null:
		if _spawnController.SpawnBatch(spawnPointKey, characterData, count) != count:
			push_error("DefenseSceneManager: 일부 몬스터를 배치하지 못했습니다. spawnPointKey: " + str(spawnPointKey))
		return

	# 사전 검사와 별개로 실제 생성 수량도 제한한다.
	var context: String = "%dms · 스폰 Key %d · %s" % [GetElapsedTimeMs(), spawnPointKey, characterData.characterName]
	if count > DefenseBattleMapData.MAX_PER_TICK - _spawnedThisTick:
		_FailSpawn("%s\n한 틱의 등장 한도 %d마리를 초과합니다." % [context, DefenseBattleMapData.MAX_PER_TICK])
		return
	if count > DefenseBattleMapData.MAX_ACTIVE - _enemyManager.GetActiveCount():
		_FailSpawn("%s\n동시 생존 한도 %d마리를 초과합니다." % [context, DefenseBattleMapData.MAX_ACTIVE])
		return

	var spawned: int = _spawnController.SpawnBatch(spawnPointKey, characterData, count)
	_spawnedThisTick += spawned
	if spawned != count:
		_FailSpawn("%s\n%d마리 중 %d마리만 등장했습니다. 배치 공간과 유닛 등록을 확인하세요." % [context, count, spawned])


func _FailSpawn(message: String) -> void:
	_actives.Clear()
	_phase = DefensePhase.FINISHED
	set_physics_process(false)
	BattleFailed.emit(message)

#endregion


#region Battle Events

func _OnCharacterDied(character: Unit) -> void:
	if _phase != DefensePhase.BATTLE or character == null:
		return

	if _IsHeroTower(character):
		_pendingDefeat = true

	if not _characterRemovalService.Remove(character):
		return


func _OnCPDestroyed() -> void:
	if _phase != DefensePhase.BATTLE:
		return

	if _cpDestroyed:
		return

	_cpDestroyed = true
	_actives.Disable()
	if enableTimingDiagnostics:
		_timingCPEventPending = true

	if not _mercenaryBuffService.RemoveCPBuffs():
		push_error("DefenseSceneManager: 지휘소 용병 버프 제거에 실패했습니다.")

	if _IsHeroAssignedToCP():
		_pendingDefeat = true

#endregion


#region Helper

func _CalculateAttackBufferCapacity() -> int:
	if _startData == null:
		return 0

	var maxFriendlyCount: int = Math.ApplyRatio(
		_startData.population,
		DefenseDeploymentManager.MAX_RECRUIT_RATIO,
	)

	var totalEnemyCount: int = 0
	for spawnData: DefenseSpawnData in _spawnDataList:
		totalEnemyCount += spawnData.count

	return (maxFriendlyCount + totalEnemyCount) * ATTACK_BUFFER_CAPACITY_MULTIPLIER

#endregion


func _BeginTimingSample() -> void:
	_unitRuntime.BeginTimingSample(enableTimingDiagnostics)
	_targetingManager.BeginTimingSample(enableTimingDiagnostics)
	if not enableTimingDiagnostics:
		_timingCPFollowup = false
		_timingCPEventPending = false
		_retargetPhysicsUsec.clear()
		return
	if _timingHeaderPrinted:
		return
	_timingHeaderPrinted = true
	print(
		"[디펜스 계측/시작] revision=defense-retarget-v1 commit=%s Godot=%s physics_hz=%d 기준=%.1fms"
		% [
			_ReadTimingSourceCommit(),
			Engine.get_version_info().get("string", ""),
			Engine.physics_ticks_per_second,
			slowCallbackThresholdMs,
		],
		" | 실제 플레이 단일 실행; 캐시 초기화/추가 워밍업 없음; 출력 비용은 콜백 시간에서 제외",
	)
	print(
		"[디펜스 계측/조건] 맵=%s local_margin=%d anchor_cache_capacity=%d | 목표상실 재지정=1회/틱 상세출력=%s"
		% [
			navigationData.resource_path,
			navigationLocalSearchMarginCells,
			navigationAnchorConnectionCacheCapacity,
			enableDetailedTimingDiagnostics,
		],
	)
	print(
		"[디펜스 계측/소스] Scene=%s Targeting=%s Runtime=%s IntHeap=%s NavigationHeap=%s Service=%s Grid=%s"
		% [
			FileAccess.get_sha256("res://scripts/defense/DefenseSceneManager.gd"),
			FileAccess.get_sha256("res://scripts/defense/managers/DefenseTargetingManager.gd"),
			FileAccess.get_sha256("res://unit/UnitRuntime.gd"),
			FileAccess.get_sha256("res://scripts/common/dataStructures/IntHeap.gd"),
			FileAccess.get_sha256("res://scripts/navigation/NavigationPathHeap.gd"),
			FileAccess.get_sha256("res://scripts/navigation/NavigationService.gd"),
			FileAccess.get_sha256("res://scripts/navigation/NavigationGridPathfinder.gd"),
		],
	)


func _PrintTargetTimingSample() -> void:
	print(
		"[디펜스 계측/목표] 기존목표확인=%.3f 일반목표탐색=%.3f 재지정처리=%.3fms | 내부참고 기본목표선택=%.3fms 목표상실적=%d"
		% [
			_targetingManager.timingExistingTargetsUsec / 1000.0,
			_targetingManager.timingAcquisitionUsec / 1000.0,
			_targetingManager.timingRetargetUsec / 1000.0,
			_targetingManager.timingDefaultSelectionUsec / 1000.0,
			_targetingManager.timingMissingEnemyCount,
		],
	)


func _RecordRetargetTiming(elapsed: int, pendingBefore: bool) -> void:
	var summary: Dictionary = _targetingManager.lastRetargetSummary

	if pendingBefore or _targetingManager.HasPendingEnemyRetargets() or not summary.is_empty():
		_retargetPhysicsUsec.append(elapsed)
	if summary.is_empty():
		return

	_retargetPhysicsUsec.sort()
	var total: int = 0
	for sample: int in _retargetPhysicsUsec:
		total += sample

	print(
		"[디펜스 계측/재지정완료] 등록=%d 성공=%d 실패=%d 취소=%d 잔여=0 최대대기=%d 틱수=%d"
		% [
			summary["queued"],
			summary["succeeded"],
			summary["failed"],
			summary["cancelled"],
			summary["max_pending"],
			summary["ticks"],
		],
		" | 재지정합계=%.3fms 최대요청=%.3fms physics평균=%.3f P95=%.3f 최대=%.3fms"
		% [
			summary["request_usec"] / 1000.0,
			summary["max_request_usec"] / 1000.0,
			float(total) / _retargetPhysicsUsec.size() / 1000.0,
			Math.Percentile(_retargetPhysicsUsec, 95) / 1000.0,
			_retargetPhysicsUsec.back() / 1000.0,
		],
	)
	_retargetPhysicsUsec.clear()


func _ReadTimingSourceCommit() -> String:
	var gitDirectory: String = "res://.git"
	if FileAccess.file_exists(gitDirectory):
		var pointer: String = FileAccess.get_file_as_string(gitDirectory).strip_edges()
		if pointer.begins_with("gitdir: "):
			gitDirectory = pointer.trim_prefix("gitdir: ")
			if not gitDirectory.is_absolute_path():
				gitDirectory = ProjectSettings.globalize_path("res://").path_join(gitDirectory)

	var headPath: String = gitDirectory.path_join("HEAD")
	if not FileAccess.file_exists(headPath):
		return "UNAVAILABLE"

	var head: String = FileAccess.get_file_as_string(headPath).strip_edges()
	if not head.begins_with("ref: "):
		return head

	var reference: String = head.trim_prefix("ref: ")
	var referencePath: String = gitDirectory.path_join(reference)
	if FileAccess.file_exists(referencePath):
		return FileAccess.get_file_as_string(referencePath).strip_edges()

	var packedPath: String = gitDirectory.path_join("packed-refs")
	if FileAccess.file_exists(packedPath):
		for line: String in FileAccess.get_file_as_string(packedPath).split("\n"):
			if line.ends_with(" " + reference):
				return line.get_slice(" ", 0)

	return "UNAVAILABLE"
