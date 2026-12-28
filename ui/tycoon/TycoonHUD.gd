class_name TycoonHUD
extends Control

signal EndTurnRequested
signal BuildMenuRequested
signal DetailsRequested
signal VisitRequested

@onready var _buildButton: BasicButton = %BuildButton
@onready var _endTurnButton: BasicButton = %EndTurnButton
@onready var _hint: Container = %Hint
@onready var _hintText: Label = %Hint/Text
@onready var _expand: TextureButton = %Expand
@onready var _details: BasicButton = %Details
@onready var _summary: ColorRect = %Summary
@onready var _stats: HBoxContainer = %Stats
@onready var _table: GridContainer = %Table

var _indicators: Array[TycoonResourceButton] = []
var _rows: Dictionary[TycoonResourceButton, Array] = {}
var _expanded := false
var _roll: Tween
var _actionsEnabled := false
var _hovered: TycoonResourceButton


func _ready() -> void:
	set_process(false)
	_endTurnButton.get_node("ParchmentFrame/Paper").modulate = Color("146863")
	var turnAction: Button = _endTurnButton.get_node("Button")
	for key: String in ["font_color", "font_hover_color", "font_focus_color", "font_pressed_color", "font_hover_pressed_color"]:
		turnAction.add_theme_color_override(key, Color("fff1c0"))
	_summary.visibility_changed.connect(_UpdateButtons)
	_buildButton.pressed.connect(BuildMenuRequested.emit)
	_endTurnButton.pressed.connect(EndTurnRequested.emit)
	%Residents.pressed.connect(VisitRequested.emit)
	_details.pressed.connect(DetailsRequested.emit)
	_expand.pressed.connect(_ToggleChanges)
	%Close.pressed.connect(_summary.hide)
	for title: String in ["자원", "보유", "생산", "소비", "순변화"]:
		_AddCell(title, true)
	for child in _stats.get_children():
		if child is TycoonResourceButton:
			_RegisterIndicator(child)
	_expand.tooltip_text = "다음 턴 예상 변화량 보기"
	_expand.mouse_entered.connect(_HighlightRing.bind(true))
	_expand.mouse_exited.connect(_HighlightRing.bind(false))


func _RegisterIndicator(button: TycoonResourceButton) -> void:
	_indicators.append(button)
	button.mouse_entered.connect(_ShowHint.bind(button))
	button.mouse_exited.connect(_HideHint)
	button.gui_input.connect(_OnIndicatorInput.bind(button))
	# 인구와 안정도는 자원 수지 표 대신 마을 요약에 표시한다.
	if button.stockKey in [&"population", &"stability"]:
		return
	_AddCell(button.displayName, false)
	var cells: Array[Label] = []
	for column in 4:
		cells.append(_AddCell("", false))
	_rows[button] = cells


func _AddCell(text: String, header: bool) -> Label:
	var cell := Label.new()
	cell.text = text
	cell.theme_type_variation = &"ParchmentTitleLabel" if header else &"ParchmentLabel"
	cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cell.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_table.add_child(cell)
	return cell


func _ShowHint(button: TycoonResourceButton) -> void:
	if not _actionsEnabled or _summary.visible:
		return
	_hovered = button
	_hintText.text = button.GetHintText()
	_hint.show()
	_hint.reset_size()
	_PositionHint(get_local_mouse_position())
	set_process(true)


func _HideHint() -> void:
	set_process(false)
	_hovered = null
	_hint.hide()


# 입력 이벤트 이후 이동한 커서 위치도 표시 직전에 반영한다.
func _process(_delta: float) -> void:
	var cursor := get_local_mouse_position()
	if _hovered.get_global_rect().has_point(global_position + cursor):
		_PositionHint(cursor)


func _OnIndicatorInput(event: InputEvent, button: TycoonResourceButton) -> void:
	if _hint.visible and event is InputEventMouseMotion:
		_PositionHint(button.global_position - global_position + event.position)


func _PositionHint(cursor: Vector2) -> void:
	var target := cursor + Vector2(8, 14)
	# 한 버튼 안에서 이동할 때 툴팁이 좌우로 튀지 않도록 기준을 고정한다.
	if _hovered.get_global_rect().end.x - global_position.x + _hint.size.x + 8 > size.x:
		target.x = cursor.x - _hint.size.x - 8
	if target.y + _hint.size.y > size.y:
		target.y = cursor.y - _hint.size.y - 14
	_hint.position = target.clamp(Vector2.ZERO, (size - _hint.size).max(Vector2.ZERO))


func _HighlightRing(active: bool) -> void:
	_expand.modulate = Color(1.25, 1.18, 1.08) if active else Color.WHITE


func _ToggleChanges() -> void:
	_expanded = not _expanded
	_expand.tooltip_text = "접기" if _expanded else "다음 턴 예상 변화량 보기"
	if _roll != null and _roll.is_valid():
		_roll.kill()
	_roll = create_tween().set_parallel().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	for button in _indicators:
		button.Roll(_roll, _expanded)


func Refresh(
	campaign: CampaignState, town: SettlementState, forecast: TurnContext,
	capacity: int, blessing: String = "", restoredTech: String = ""
) -> void:
	%ResearchNotice.visible = campaign.currentTurn == 1 and not restoredTech.is_empty()
	if %ResearchNotice.visible:
		%ResearchText.text = tr("제국 기술 복원   ·   %s") % restoredTech
	%CycleLabel.text = "%d 사이클" % campaign.cycle
	%TurnLabel.text = "%d / %d 턴" % [campaign.currentTurn, campaign.cycleTurnLimit]
	for button in _indicators:
		if button.stockKey == &"population":
			button.SetAmounts("%d/%d" % [town.population, capacity], forecast.populationChange)
		elif button.stockKey == &"stability":
			button.SetAmounts(str(town.stability), forecast.stabilityChange)
		else:
			_RefreshResource(button, town, forecast)

	%Overview.text = "인구 %d / %d (%+d)      안정도 %d (%+d)      기술력 %d      발전수치 %d" % [
		town.population, capacity, forecast.populationChange, town.stability, forecast.stabilityChange,
		forecast.stats.technology, forecast.stats.development,
	]
	var built := 0
	for facility in town.facilities:
		if facility.IsBuilt():
			built += 1
	var note := "완공 시설 %d개    ·    공사 중 %d건\n현재 시설과 인구 기준 다음 턴 예상치입니다." % [
		built, town.constructionTasks.size()
	]
	if not restoredTech.is_empty():
		note += "\n" + tr("이번 사이클 복원   ·   %s") % restoredTech
	if not blessing.is_empty():
		note += "\n" + blessing
	if forecast.foodShortage > 0:
		note += "\n식량 %d 부족 예상" % forecast.foodShortage
	%Note.text = note
	if _hovered != null:
		_ShowHint(_hovered)


func _RefreshResource(button: TycoonResourceButton, town: SettlementState, forecast: TurnContext) -> void:
	var cells: Array[Label] = _rows[button]
	var stock: Variant = town.get(button.stockKey)
	var income: Variant = forecast.get(button.incomeKey) if button.incomeKey != &"" else 0
	var used: Variant = forecast.get(button.consumptionKey) if button.consumptionKey != &"" else 0
	if not (stock is int and income is int and used is int):
		push_error("HUD: %s의 자원 필드 설정을 확인하세요." % button.name)
		button.SetAmounts("—", 0)
		for cell in cells:
			cell.text = "—"
		return
	var change: int = income - used
	button.SetAmounts(str(stock), change)
	cells[0].text = str(stock)
	cells[1].text = str(income)
	cells[2].text = str(used)
	TycoonResourceButton.SetDelta(cells[3], change)


func ShowDetails() -> void:
	_summary.show()
	%Close.get_node("Button").grab_focus()


func _unhandled_input(event: InputEvent) -> void:
	if _summary.visible and event.is_action_pressed("ui_cancel"):
		_summary.hide()
		get_viewport().set_input_as_handled()


func SetActionsEnabled(enabled: bool) -> void:
	_actionsEnabled = enabled
	if not enabled:
		_summary.hide()
	_UpdateButtons()


func _UpdateButtons() -> void:
	_expand.disabled = not _actionsEnabled or _summary.visible
	if _expand.disabled:
		_HideHint()
	for button: BasicButton in [_buildButton, _endTurnButton, _details, %Residents]:
		button.SetDisabled(not _actionsEnabled or _summary.visible)


func ShowVisitNotice(available: bool) -> void:
	%Residents.textKey = "시설 방문  ●" if available else "시설 방문"
