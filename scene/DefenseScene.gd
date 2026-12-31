extends Node2D

signal DefenseFinished(result: DefenseResult)
signal BattleFailed(message: String)

@onready var _defenseSceneManager: DefenseSceneManager = $DefenseSceneManager
@onready var _selectController: SelectController = $SelectController
@onready var _deploymentGridView: DefenseDeploymentGridView = $DeploymentGridView
@onready var _deploymentInfoView: DefenseDeploymentInfoView = $DeploymentInfoView
@onready var _worldCamera: WorldCamera2D = $Camera2D
@onready var _worldMap: Sprite2D = $WorldMap
@onready var _friendlyUnits: Node2D = $FriendlyUnits

@onready var _deploymentView: DefenseDeploymentView = %DeploymentView
@onready var _battleHUDView: DefenseBattleHUDView = %BattleHUDView
@onready var _activeView: DefenseActiveView = $ActiveView
@onready var _minimapView: MinimapView = $CanvasLayer/MinimapView
@onready var _deploymentDock: Control = $CanvasLayer/DeploymentView/DeploymentDock
@onready var _resultView: DefenseResultView = %ResultView

var _deploymentFlowController: DefenseDeploymentFlowController

var _startData: DefenseStartData
var _standalone: bool = false

var _cp: CommandPost

var _isBattlePaused: bool = false
var initialized: bool = false


#region Lifecycle

func _ready() -> void:
	_selectController.SetSelectionEnabled(false)

	if _startData == null:
		_standalone = true
		_startData = DefenseStartData.CreateStandalone()
	if not _defenseSceneManager.IsRuntimeReady():
		return

	if not _CreateCP():
		return

	_deploymentFlowController = DefenseDeploymentFlowController.new(
		_defenseSceneManager,
		_startData,
		_cp,
		_deploymentGridView,
		_deploymentInfoView,
		_deploymentView,
	)

	_deploymentFlowController.CreateDeploymentGrid()

	_defenseSceneManager.BattleFailed.connect(_OnBattleFailed)
	if not _defenseSceneManager.Initialize(_startData):
		return

	_worldCamera.SetWorldRect(_defenseSceneManager.GetNavigationWorldRect())
	if _startData.battleMapData != null:
		_FocusCommandPost()

	_deploymentFlowController.InitializeGridView()
	_deploymentFlowController.ConnectSignals()
	_deploymentFlowController.DeploymentFinished.connect(_OnDeploymentFinished)

	_InitializeUI()

	_defenseSceneManager.DefenseFinished.connect(_OnDefenseFinished)

	initialized = _deploymentFlowController.Start()


func _process(_delta: float) -> void:
	if _defenseSceneManager.GetPhase() == DefenseSceneManager.DefensePhase.BATTLE:
		_UpdateBattleHUD()


func Initialize(startData: DefenseStartData) -> void:
	_startData = startData
	if startData == null or startData.battleMapData == null:
		return
	if startData.battleMapData.navigation != null:
		$DefenseSceneManager.navigationData = startData.battleMapData.navigation
		$WorldMap.texture = startData.battleMapData.background

	# 자식 매니저가 _ready에서 참조하는 루트는 유지하고 인스턴스의 마커만 교체한다.
	var points: Node2D = $SpawnPoints
	for child: Node in points.get_children():
		if child is Marker2D:
			child.free()
	for key: int in startData.battleMapData.spawnPositions:
		var marker: DefenseSpawnPoint = DefenseSpawnPoint.new()
		marker.spawnPointKey = key
		marker.name = "SpawnPoint" + str(key)
		marker.position = startData.battleMapData.spawnPositions[key]
		points.add_child(marker)

#endregion


#region Initialize

func _CreateCP() -> bool:
	var characterData: CharacterData = GameDataManager.GetCharacterData(_startData.commandPostKey)
	if characterData == null:
		push_error(
			"DefenseScene: CP CharacterData를 찾을 수 없습니다. key: " + str(_startData.commandPostKey)
		)
		return false

	if characterData.characterType != CharacterType.COMMAND_POST:
		push_error("DefenseScene: COMMAND_POST 타입이 아닙니다.")
		return false

	var unit: Unit = UnitFactory.Create(characterData)
	var cp: CommandPost = unit as CommandPost
	if cp == null:
		if unit != null:
			unit.free()

		push_error("DefenseScene: CommandPost 생성에 실패했습니다.")
		return false

	cp.name = "CP"
	cp.playerControllable = false
	cp.moveSpeed = 0

	if not _defenseSceneManager.BindCP(cp):
		cp.free()
		return false

	_cp = cp
	add_child(_cp)

	return true


func _FocusCommandPost() -> void:
	if _startData.battleMapData.navigation != null:
		var worldSize: Vector2 = _worldCamera.worldRect.size
		var available: Vector2 = get_viewport_rect().size
		available.y += 2.0 * (_deploymentDock.offset_top - 16.0)
		# 큰 사용자 맵에서도 마지막 줄까지 배치 패널 위로 축소할 수 있게 한다.
		var fit: Vector2 = available / worldSize
		var scaleToFit: float = clampf(minf(fit.x, fit.y), 0.05, _worldCamera.maxZoom)
		_worldCamera.minZoom = minf(_worldCamera.minZoom, scaleToFit)
		_worldCamera.zoom = Vector2.ONE * scaleToFit
		_worldCamera.MoveToWorldPosition(_cp.global_position)
		return
	# 맵 끝에서 카메라가 제한될 때에도 배치 패널 위로 지휘소 셀이 보이게 한다.
	var halfCell: float = DefenseDeploymentFlowController.DEPLOYMENT_CELL_SIZE * 0.5
	var clearance: float = _worldCamera.worldRect.end.y - _cp.global_position.y - halfCell
	var panelHeight: float = -_deploymentDock.offset_top + 16.0
	if clearance * _worldCamera.zoom.y < panelHeight:
		var scale: float = minf(_worldCamera.maxZoom, panelHeight / maxf(1.0, clearance))
		_worldCamera.zoom = Vector2.ONE * scale
	_worldCamera.MoveToWorldPosition(_cp.global_position)


func _InitializeUI() -> void:
	_battleHUDView.pause_pressed.connect(_OnPauseButtonPressed)
	_battleHUDView.SpeedPressed.connect(_OnSpeedPressed)
	_battleHUDView.CloseSelectionPressed.connect(_selectController.ClearSelection)
	_activeView.HUDVisibilityRequested.connect($CanvasLayer.set_visible)
	_selectController.selection_changed.connect(_OnSelectionChanged)

	_minimapView.Initialize(_worldCamera, _worldMap.texture)

	_minimapView.DockSideChanged.connect(_OnMinimapDockSideChanged)
	_OnMinimapDockSideChanged(_minimapView.dockSide)

	_resultView.Confirmed.connect(_OnResultConfirmed)
	_resultView.RetryRequested.connect(_OnRetryRequested)

#endregion


#region Battle

func _OnDeploymentFinished() -> void:
	_selectController.SetSelectionEnabled(true)

	_deploymentInfoView.show()
	for child: Node in _friendlyUnits.get_children():
		if child is Tower and not child.is_queued_for_deletion():
			_deploymentInfoView.ShowTower(child, _GetMercenary(child))
	var cpMercenary: MercenaryData = _GetMercenary(_cp)
	_deploymentInfoView.ShowCommandPost(_cp, cpMercenary)
	_battleHUDView.ShowBattle(cpMercenary)
	_activeView.Initialize(%ActiveController, _battleHUDView, _selectController)
	_battleHUDView.SetSpeed(int(Engine.time_scale))
	_UpdateBattleHUD()


func _GetMercenary(unit: Unit) -> MercenaryData:
	var key: int = -1
	if unit == _cp:
		key = _defenseSceneManager.GetCPMercenaryKey()
	elif unit is Tower:
		key = _defenseSceneManager.GetMercenaryKeyByUnitCell(_deploymentInfoView.GetUnitCell(unit))
	return GameDataManager.GetMercenaryData(key) if key >= 0 else null


func _OnSelectionChanged(units: Array[Unit]) -> void:
	var unit: Unit = null if units.is_empty() else units.back()
	_battleHUDView.ShowSelection(unit, _GetMercenary(unit), units.size())


func _OnSpeedPressed() -> void:
	if _defenseSceneManager.GetPhase() != DefenseSceneManager.DefensePhase.BATTLE:
		return
	var speed: int = 2 if Engine.time_scale == 1.0 else 1
	_defenseSceneManager.SetBattleSpeed(speed)
	_battleHUDView.SetSpeed(speed)


func _OnPauseButtonPressed() -> void:
	if _isBattlePaused:
		_defenseSceneManager.ResumeBattle()
		_isBattlePaused = false
	else:
		_defenseSceneManager.PauseBattle()
		_isBattlePaused = true

	_battleHUDView.SetPaused(_isBattlePaused)


func _OnDefenseFinished(result: DefenseResult) -> void:
	_CloseBattleUI()
	_resultView.ShowResult(result, _GetMercenary(_cp).isHero, _IsStandaloneScene())


func _OnBattleFailed(message: String) -> void:
	if initialized:
		_CloseBattleUI()
	if _standalone:
		push_error("DefenseScene: " + message)
		_ShowSpawnError.call_deferred(message)
	BattleFailed.emit(message)


func _ShowSpawnError(message: String) -> void:
	if not _IsStandaloneScene():
		return
	var dialog: ConfirmationDialog = ConfirmationDialog.new()
	dialog.title = "디펜스 스폰 오류"
	dialog.dialog_text = message
	dialog.ok_button_text = "재시작"
	dialog.cancel_button_text = "종료"
	dialog.confirmed.connect(_OnRetryRequested)
	dialog.canceled.connect(get_tree().quit)
	add_child(dialog)
	dialog.popup_centered()


func _CloseBattleUI() -> void:
	_activeView.Finish()
	_worldCamera.cameraInputEnabled = false
	_minimapView.hide()
	_deploymentInfoView.hide()
	_selectController.SetSelectionEnabled(false)
	_selectController.ClearSelection()

	_isBattlePaused = false
	_battleHUDView.SetPaused(false)
	_battleHUDView.SetPauseDisabled(true)
	_battleHUDView.HideBattle()


func _UpdateBattleHUD() -> void:
	_battleHUDView.UpdateBattleTime(_defenseSceneManager.GetElapsedTimeMs())
	_battleHUDView.UpdateCP(
		_defenseSceneManager.GetCPCurrentHp(),
		_defenseSceneManager.GetCPMaxHp(),
		_defenseSceneManager.GetCPCurrentMp(),
		_defenseSceneManager.GetCPMaxMp(),
	)
	_battleHUDView.UpdatePopulation(
		_defenseSceneManager.GetRecruitedPopulation(),
		_defenseSceneManager.GetSurvivingPopulation(),
		_defenseSceneManager.GetDeadPopulation(),
	)

#endregion


func _OnMinimapDockSideChanged(side: MinimapView.DockSide) -> void:
	var panelMargin: float = 16.0
	var reservedWidth: float = _minimapView.screenMargin + _minimapView.minimapSize.x + panelMargin

	_deploymentDock.offset_left = panelMargin
	_deploymentDock.offset_right = -panelMargin

	if side == MinimapView.DockSide.LEFT:
		_deploymentDock.offset_left = reservedWidth
	else:
		_deploymentDock.offset_right = -reservedWidth


#region Result Events

func _IsStandaloneScene() -> bool:
	return _standalone and get_tree().current_scene == self


func _OnRetryRequested() -> void:
	if not _IsStandaloneScene():
		return

	var error: Error = get_tree().reload_current_scene()
	if error != OK:
		push_error("DefenseScene: 재시작 실패 - " + error_string(error))
		_resultView.ShowRetryError()


func _OnResultConfirmed(result: DefenseResult) -> void:
	if _IsStandaloneScene():
		get_tree().quit()
	DefenseFinished.emit(result)

#endregion
