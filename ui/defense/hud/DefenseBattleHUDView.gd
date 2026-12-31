class_name DefenseBattleHUDView
extends Control

signal pause_pressed
signal SpeedPressed
signal CloseSelectionPressed
signal ActivePressed(slot: DefenseActiveController.Slot)

const ACTIVE_BUTTON = preload("res://ui/defense/hud/DefenseActiveButton.tscn")

@onready var _battleHUDContainer: VBoxContainer = $HUDPanel/BattleHUDContainer
@onready var _elapsedTime: Label = _battleHUDContainer.get_node("BattleHeader/ElapsedTime")
@onready var _pauseButton: BasicButton = _battleHUDContainer.get_node("BattleHeader/PauseButton")
@onready var _speedButton: BasicButton = _battleHUDContainer.get_node("BattleHeader/SpeedButton")
@onready var _selectionPanel: Container = $SelectionPanel
@onready var _activeRow: HBoxContainer = $ActivePanel/Row
@onready var _activeHint: Label = $ActiveHint
@onready var _title: Label = $SelectionPanel/Details/Header/Title
@onready var _close: BasicButton = $SelectionPanel/Details/Header/Close
@onready var _vitals: Label = $SelectionPanel/Details/Vitals
@onready var _stats: Label = $SelectionPanel/Details/Stats

@onready var _cpHUD: VBoxContainer = _battleHUDContainer.get_node("CPHUD")
@onready var _cpTitle: Label = _cpHUD.get_node("CPLabel")
@onready var _cpHp: HBoxContainer = _cpHUD.get_node("Hp")
@onready var _cpHpLabel: Label = _cpHp.get_node("HpLabel")
@onready var _cpHpBar: ProgressBar = _cpHp.get_node("HpBar")
@onready var _cpMp: HBoxContainer = _cpHUD.get_node("Mp")
@onready var _cpMpLabel: Label = _cpMp.get_node("MpLabel")
@onready var _cpMpBar: ProgressBar = _cpMp.get_node("MpBar")

@onready var _population: HBoxContainer = _battleHUDContainer.get_node("Population")
@onready var _recruitedPopulation: Label = _population.get_node("Recruited/Value")
@onready var _survivingPopulation: Label = _population.get_node("Surviving/Value")
@onready var _deadPopulation: Label = _population.get_node("Dead/Value")

var _displayedBattleTimeSeconds: int = -1

var _displayedCPHp: int = -1
var _displayedCPMaxHp: int = -1
var _displayedCPMp: int = -1
var _displayedCPMaxMp: int = -1

var _displayedRecruitedPopulation: int = -1
var _displayedSurvivingPopulation: int = -1
var _displayedDeadPopulation: int = -1
var _selected: Unit


func _ready() -> void:
	_pauseButton.pressed.connect(_OnPauseButtonPressed)
	_speedButton.pressed.connect(SpeedPressed.emit)
	_close.pressed.connect(CloseSelectionPressed.emit)


func ShowBattle(cpMercenary: MercenaryData) -> void:
	_ResetDisplayCache()
	_cpTitle.text = "지휘소  ·  " + cpMercenary.name
	SetPaused(false)
	SetPauseDisabled(false)
	visible = true


func HideBattle() -> void:
	ShowSelection(null, null, 0)
	visible = false


func SetSpeed(speed: int) -> void:
	_speedButton.textKey = "%d배속" % speed


func SetupActives(slots: Array[DefenseActiveController.Slot]) -> void:
	for slot: DefenseActiveController.Slot in slots:
		var button: DefenseActiveButton = ACTIVE_BUTTON.instantiate()
		_activeRow.add_child(button)
		button.Setup(slot.data)
		button.selected.connect(ActivePressed.emit.bind(slot))


func UpdateActive(index: int, status: String, aiming: bool, disabled: bool) -> void:
	var button: DefenseActiveButton = _activeRow.get_child(index)
	button.UpdateStatus(status, aiming, disabled)


func SetActiveHint(hint: String) -> void:
	if _activeHint.text == hint:
		return
	_activeHint.text = hint
	_activeHint.visible = not hint.is_empty()


func ShowSelection(unit: Unit, mercenary: MercenaryData, count: int) -> void:
	if is_instance_valid(_selected):
		_selected.HealthChanged.disconnect(_OnSelectedHealthChanged)
	_selected = unit
	_selectionPanel.visible = unit != null
	if unit == null:
		return

	_title.text = GameDataManager.GetCharacterData(unit.characterKey).characterName
	if mercenary != null:
		_title.text += "  ·  " + mercenary.name
	if count > 1:
		_title.text += "  (%d개 선택)" % count
	# Tower는 HealthChanged를 보낸 뒤 생존 인원을 계산한다.
	unit.HealthChanged.connect(_OnSelectedHealthChanged, CONNECT_DEFERRED)
	_UpdateSelection()


func _OnSelectedHealthChanged(_hp: int, _maxHp: int) -> void:
	if is_instance_valid(_selected):
		_UpdateSelection()


func _UpdateSelection() -> void:
	if _selected.IsDead():
		_selectionPanel.hide()
		return
	_vitals.text = "HP  %d / %d" % [_selected.currentHp, _selected.maxHp]
	var tower: Tower = _selected as Tower
	var multiplier: int = 1
	if tower != null:
		multiplier = tower.GetSurvivingPopulation()
		_vitals.text += "     병력  %d / %d명" % [multiplier, tower.GetRecruitedPopulation()]

	var attack: int = _selected.GetStat(CharacterStats.Type.ATK) * multiplier
	var magic: int = _selected.GetStat(CharacterStats.Type.MAGIC_ATK) * multiplier
	var defense: int = _selected.GetStat(CharacterStats.Type.DEF)
	var magicDefense: int = _selected.GetStat(CharacterStats.Type.MAGIC_DEF)
	var attackRange: int = _selected.GetStat(CharacterStats.Type.ATK_RANGE)
	_stats.text = "방어력  %d     마법 방어력  %d" % [defense, magicDefense]
	if not _selected is CommandPost:
		_stats.text += "\n공격력  %d     마법 공격력  %d     사거리  %d" % [attack, magic, attackRange]
	_selectionPanel.size.y = 0


func SetPaused(isPaused: bool) -> void:
	_pauseButton.textKey = "계속" if isPaused else "일시정지"


func SetPauseDisabled(isDisabled: bool) -> void:
	_pauseButton.SetDisabled(isDisabled)


func UpdateBattleTime(elapsedTimeMs: int) -> void:
	var elapsedSeconds: int = Math.DivideInt(elapsedTimeMs, 1000)
	if elapsedSeconds == _displayedBattleTimeSeconds:
		return

	_displayedBattleTimeSeconds = elapsedSeconds

	var minutes: int = Math.DivideInt(elapsedSeconds, 60)
	var seconds: int = Math.RemainderInt(elapsedSeconds, 60)
	_elapsedTime.text = "%02d:%02d" % [minutes, seconds]


func UpdateCP(currentHp: int, maxHp: int, currentMp: int, maxMp: int) -> void:
	if currentHp != _displayedCPHp or maxHp != _displayedCPMaxHp:
		if currentHp <= 0:
			_cpTitle.text = "지휘소  ·  파괴됨"
		_displayedCPHp = currentHp
		_displayedCPMaxHp = maxHp

		_cpHpBar.max_value = maxHp
		_cpHpBar.value = currentHp
		_cpHpLabel.text = "%d / %d" % [currentHp, maxHp]

	if maxMp <= 0:
		_cpMp.visible = false
		_displayedCPMp = currentMp
		_displayedCPMaxMp = maxMp
		return

	_cpMp.visible = true
	if currentMp == _displayedCPMp and maxMp == _displayedCPMaxMp:
		return

	_displayedCPMp = currentMp
	_displayedCPMaxMp = maxMp

	_cpMpBar.max_value = maxMp
	_cpMpBar.value = currentMp
	_cpMpLabel.text = "%d / %d" % [currentMp, maxMp]


func UpdatePopulation(
	recruitedPopulation: int,
	survivingPopulation: int,
	deadPopulation: int,
) -> void:
	if (
		recruitedPopulation == _displayedRecruitedPopulation
		and survivingPopulation == _displayedSurvivingPopulation
		and deadPopulation == _displayedDeadPopulation
	):
		return

	_displayedRecruitedPopulation = recruitedPopulation
	_displayedSurvivingPopulation = survivingPopulation
	_displayedDeadPopulation = deadPopulation

	_recruitedPopulation.text = "%d명" % recruitedPopulation
	_survivingPopulation.text = "%d명" % survivingPopulation
	_deadPopulation.text = "%d명" % deadPopulation


func _ResetDisplayCache() -> void:
	_displayedBattleTimeSeconds = -1

	_displayedCPHp = -1
	_displayedCPMaxHp = -1
	_displayedCPMp = -1
	_displayedCPMaxMp = -1

	_displayedRecruitedPopulation = -1
	_displayedSurvivingPopulation = -1
	_displayedDeadPopulation = -1


func _OnPauseButtonPressed() -> void:
	pause_pressed.emit()
