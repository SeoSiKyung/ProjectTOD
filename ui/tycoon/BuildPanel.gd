class_name BuildPanel
extends Control

signal BuildRequested(facilityId: StringName)
signal UpgradeRequested(facilityId: StringName)
signal SelectionChanged
signal VisitRequested(facilityId: StringName)

enum ListFilter { ALL, BUILDABLE, OWNED, IN_PROGRESS }

const TradePanel = preload("res://ui/tycoon/TradePanel.gd")
const Effect = FacilityEffectData.EffectType
const EFFECT_NAMES = {
	Effect.GOLD_INCOME: "턴당 금화", Effect.FOOD_DELTA: "턴당 식량",
	Effect.WOOD_INCOME: "턴당 목재", Effect.STONE_INCOME: "턴당 석재",
	Effect.IRON_INCOME: "턴당 철광석", Effect.MAGIC_STONE_INCOME: "턴당 마법석",
	Effect.TECHNOLOGY: "기술력", Effect.MAX_POPULATION: "최대 인구",
	Effect.DEVELOPMENT: "발전수치", Effect.STABILITY_MINIMUM: "안정도 하한",
	Effect.WALL_MAX_HP: "방어벽 최대 체력",
	Effect.WATCHTOWER_MAX_HP: "망루 최대 체력",
	Effect.WALL_ARCHER_CAPACITY: "성벽 위 궁병",
	Effect.WATCHTOWER_ARCHER_CAPACITY: "망루 내 궁병",
	Effect.BASIC_TROOP_ATTACK_BONUS: "기본 병과 공격력",
}

const ROW: PackedScene = preload("res://ui/tycoon/BuildRow.tscn")
const Reason = BuildCheckResult.Reason
const CATEGORIES = {
	FacilityData.Category.PRODUCTION: "생산",
	FacilityData.Category.DEVELOPMENT: "발전",
	FacilityData.Category.DEFENSE: "방어",
	FacilityData.Category.FUNCTIONAL: "기능",
}

@onready var tradePanel: TradePanel = %TradePanel
@onready var _categories: TabBar = %Categories
@onready var _filters: TabBar = %Filters
@onready var _rows: VBoxContainer = %Rows
@onready var _close: BasicButton = %Close
@onready var _empty: Label = %Empty
@onready var _confirm: BasicButton = %Confirm

var _interactionById: Dictionary[StringName, StringName] = {}
var _guildLimit: int = 0
var _categoryById: Dictionary[StringName, FacilityData.Category] = {}
var _filterById: Dictionary[StringName, ListFilter] = {}
var blessingText: String
var _researchProgress: String
var _restored: PackedStringArray
var _remaining: PackedStringArray
var _selected: FacilityData
var _upgrading: bool
var _entries: Dictionary[StringName, Control] = {}


func _ready() -> void:
	_categories.add_tab(tr("전체"))
	for category: FacilityData.Category in CATEGORIES:
		_categories.add_tab(tr(CATEGORIES[category]))
		_categories.set_tab_metadata(_categories.tab_count - 1, category)
	for label: String in ["모든 상태", "건설 가능", "보유", "공사 중"]:
		_filters.add_tab(tr(label))
	_categories.tab_changed.connect(_OnFilterChanged)
	_filters.tab_changed.connect(_OnFilterChanged)
	_close.pressed.connect(hide)
	%Back.pressed.connect(_ShowList)
	%Talk.pressed.connect(_OnTalk)
	_confirm.pressed.connect(_OnConfirm)
	visibility_changed.connect(_OnVisibilityChanged)


func _unhandled_input(event: InputEvent) -> void:
	if not is_visible_in_tree() or not event.is_action_pressed("ui_cancel"):
		return
	if _selected == null:
		hide()
	else:
		_ShowList()
	get_viewport().set_input_as_handled()


func _OnVisibilityChanged() -> void:
	if not visible:
		_ShowList()


func _ShowList() -> void:
	tradePanel.hide()
	_selected = null
	%Detail.hide()
	%Limits.show()
	%Toolbar.show()
	%Scroll.show()
	%Title.text = tr("시설 건설")


func _ShowDetail(data: FacilityData) -> void:
	_selected = data
	%Title.text = "%s  ·  %s" % [tr(data.displayName), tr(CATEGORIES.get(data.category, "시설"))]
	%Overview.text = tr(data.description)
	%Limits.hide()
	%Toolbar.hide()
	%Scroll.hide()
	%Detail.show()
	%Viewport.scroll_vertical = 0
	SelectionChanged.emit()


func _OnConfirm() -> void:
	if _selected == null:
		return
	if _upgrading:
		UpgradeRequested.emit(_selected.id)
	else:
		BuildRequested.emit(_selected.id)


func AddFacility(data: FacilityData) -> void:
	if _entries.has(data.id):
		return
	var row := ROW.instantiate() as Control
	_rows.add_child(row)
	_entries[data.id] = row
	_categoryById[data.id] = data.category
	if data.groupId == FacilityCatalog.GUILD_GROUP:
		_guildLimit = data.groupMaxCount
	_empty.hide()

	var title: Label = row.get_node("%Title")
	var description: Label = row.get_node("%Description")
	var button: BasicButton = row.get_node("%Build")
	title.text = "%s  ·  %s" % [tr(data.displayName), tr(CATEGORIES.get(data.category, "시설"))]
	description.text = tr(data.description)
	description.visible = not description.text.is_empty()
	var info: BasicButton = row.get_node("%Info")
	_interactionById[data.id] = data.interactionId
	info.pressed.connect(_ShowDetail.bind(data))
	button.actionKey = data.id
	button.action_pressed.connect(BuildRequested.emit)


func SetResearchDetails(restored: PackedStringArray, remaining: PackedStringArray) -> void:
	_restored = restored
	_remaining = remaining
	_researchProgress = tr("기술 복원  %d / %d") % [restored.size(), restored.size() + remaining.size()]
	if remaining.is_empty():
		_researchProgress += "   ·   " + tr("모두 복원 완료")


func RefreshList(functionalCount: int, guildCount: int) -> void:
	%Limits.text = tr("기능시설  %d / %d") % [functionalCount, FacilitySystem.FUNCTIONAL_LIMIT]
	if _guildLimit > 0:
		%Limits.text += "     ·     " + tr("길드 지부  %d / %d") % [guildCount, _guildLimit]
	_ApplyFilters()


func _OnFilterChanged(_index: int) -> void:
	%Scroll.scroll_vertical = 0
	_ApplyFilters()


func _ApplyFilters() -> void:
	var category: Variant = _categories.get_tab_metadata(_categories.current_tab)
	var count: int = 0
	for id: StringName in _entries:
		var matches: bool = category == null or _categoryById[id] == category
		if _filters.current_tab != ListFilter.ALL:
			matches = matches and _filterById.get(id, ListFilter.ALL) == _filters.current_tab
		_entries[id].visible = matches
		if matches:
			count += 1
	%ResultCount.text = tr("%d개 시설") % count
	_empty.visible = count == 0
	if _empty.visible:
		_empty.text = tr("선택한 조건에 맞는 시설이 없습니다.") if _filters.current_tab != ListFilter.ALL else tr("등록된 시설이 없습니다.")


func Refresh(check: BuildCheckResult, state: FacilityState, task: ConstructionTask) -> void:
	var row: Control = _entries[check.facilityId]
	var button: BasicButton = row.get_node("%Build")
	var cost: Label = row.get_node("%Cost")
	var status: Label = row.get_node("%Status")
	var built := state != null and state.IsBuilt()
	var unbuilt := state == null
	if task != null:
		_filterById[check.facilityId] = ListFilter.IN_PROGRESS
	elif built:
		_filterById[check.facilityId] = ListFilter.OWNED
	elif unbuilt and check.allowed:
		_filterById[check.facilityId] = ListFilter.BUILDABLE
	else:
		_filterById[check.facilityId] = ListFilter.ALL
	var interaction: StringName = _interactionById[check.facilityId]
	if interaction == FacilityCatalog.TRADE:
		var info: BasicButton = row.get_node("%Info")
		info.textKey = "자원 교환" if built else "교역소 정보"
	button.visible = unbuilt
	button.SetDisabled(not unbuilt or not check.allowed)
	cost.visible = unbuilt and (check.allowed or check.reason in [
		Reason.REQUIREMENT_NOT_MET, Reason.INSUFFICIENT_RESOURCES, Reason.FUNCTIONAL_LIMIT, Reason.GROUP_LIMIT
	])
	if cost.visible:
		cost.text = _FormatCost(check)

	var message := _StatusText(check, task.remainingTurns if task != null else 0, built)
	if built and interaction == FacilityCatalog.TRADE:
		message = tr("자원 교환 가능")
	elif built and interaction == FacilityCatalog.IMPERIAL_RESEARCH:
		message = _researchProgress
	elif built and interaction == FacilityCatalog.BLESSING:
		message = tr("다음 사이클부터 축복을 선택합니다.") if blessingText.is_empty() else tr("이번 사이클 축복 적용 중")
	var level := state.level if built else 0
	status.text = "Lv.%d   ·   %s" % [level, message] if level > 0 else message
	if built and task == null:
		status.text = tr("보유") + "   ·   " + status.text
	var color := Color("39542b") if check.allowed or check.reason in [
		Reason.MAX_LEVEL, Reason.NOT_UPGRADABLE
	] else Color("852e1c")
	if task != null:
		color = Color("285661")
	status.add_theme_color_override("font_color", color)
	if _selected != null and _selected.id == check.facilityId:
		%Feedback.text = message
		%Feedback.add_theme_color_override("font_color", color)
		_RefreshDetail(check, built, level, task, cost.visible)


func _RefreshDetail(
	check: BuildCheckResult, built: bool, level: int, task: ConstructionTask,
	showBuildCost: bool
) -> void:
	_upgrading = built
	var trading: bool = built and _selected.interactionId == FacilityCatalog.TRADE
	%Feedback.visible = not trading
	if trading:
		tradePanel.Refresh(_selected.id)
	else:
		tradePanel.hide()
	%Current.visible = built and not trading
	if built:
		%CurrentHeading.text = tr("현재  Lv.%d") % level if level > 0 else tr("현재 효과")
		%CurrentEffects.text = FormatEffects(_selected.GetEffectData(level))

	if built and _selected.interactionId == FacilityCatalog.BLESSING:
		%CurrentHeading.text = tr("이번 사이클의 축복")
		%CurrentEffects.text = blessingText if not blessingText.is_empty() else tr("아직 선택한 축복이 없습니다.")

	var target := task.targetLevel if task != null else check.targetLevel
	%Target.visible = target > 0 or (not built and not _selected.IsLevelBased())
	if %Target.visible:
		%TargetHeading.text = tr("완공 후  Lv.%d") % target if target > 0 else tr("완공 후")
		%TargetEffects.text = FormatEffects(_selected.GetEffectData(target))

		if _selected.interactionId == FacilityCatalog.BLESSING:
			%TargetEffects.text = tr("매 사이클 무작위 축복 %d개 중 1개 선택") % FacilityCatalog.BLESSING_COUNT

	if _selected.interactionId == FacilityCatalog.IMPERIAL_RESEARCH:
		%CurrentHeading.text = tr("복원한 기술")
		%CurrentEffects.text = "\n".join(_restored) if not _restored.is_empty() else tr("다음 사이클에 첫 기술을 복원합니다.")
		%Target.visible = not _remaining.is_empty()
		%TargetHeading.text = tr("미복원 기술")
		%TargetEffects.text = "\n".join(_remaining)

	%Price.visible = showBuildCost or (built and check.targetLevel > 0)
	if %Price.visible:
		%Price.text = tr("비용   %s") % _FormatCost(check)
	_confirm.visible = %Price.visible
	_confirm.textKey = "업그레이드" if built else "건설"
	_confirm.SetDisabled(not check.allowed)


func FormatEffects(data: FacilityLevelData) -> String:
	if data == null:
		return tr("효과 정보 없음")
	var lines := PackedStringArray()
	for effect in data.effects:
		var value: String
		match effect.type:
			Effect.STABILITY_MINIMUM, Effect.WALL_MAX_HP, Effect.WATCHTOWER_MAX_HP:
				value = str(effect.value)
			Effect.WALL_ARCHER_CAPACITY, Effect.WATCHTOWER_ARCHER_CAPACITY:
				value = tr("최대 %d명") % effect.value if effect.value > 0 else tr("배치 불가")
			_:
				value = "%+d" % effect.value
		lines.append("%s  %s" % [tr(EFFECT_NAMES[effect.type]), value])
	return "\n".join(lines) if not lines.is_empty() else tr("수치 효과 없음")


func _FormatCost(check: BuildCheckResult) -> String:
	var costs := {
		"금화": check.goldCost, "식량": check.foodCost, "목재": check.woodCost,
		"석재": check.stoneCost, "철광석": check.ironCost, "마법석": check.magicStoneCost,
	}
	var parts := PackedStringArray()
	for resourceName: String in costs:
		if costs[resourceName] > 0:
			parts.append("%s %d" % [tr(resourceName), costs[resourceName]])
	if parts.is_empty():
		parts.append(tr("비용 없음"))
	parts.append(tr("%d턴 소요") % check.constructionTurns)
	return "   ·   ".join(parts)


func _FormatMissing(item: BuildCheckResult.MissingRequirement) -> String:
	match item.kind:
		FacilityData.Requirement.Kind.FACILITY:
			if item.minimum == 0:
				return tr("%s 완공 필요") % tr(item.label)
			return tr("%s Lv.%d 필요") % [tr(item.label), item.minimum]
		FacilityData.Requirement.Kind.STORY_FLAG:
			return tr(item.label)
		FacilityData.Requirement.Kind.TECHNOLOGY:
			return tr("기술력 %d / %d") % [item.current, item.minimum]
		FacilityData.Requirement.Kind.DEVELOPMENT:
			return tr("발전수치 %d / %d") % [item.current, item.minimum]
		FacilityData.Requirement.Kind.DEFENSE_WINS:
			return tr("디펜스 승리 %d / %d회") % [item.current, item.minimum]
	return tr("선수조건 미충족")


func _StatusText(check: BuildCheckResult, remainingTurns: int, built: bool) -> String:
	match check.reason:
		Reason.REQUIREMENT_NOT_MET:
			var lines := PackedStringArray()
			for item in check.missing:
				lines.append(_FormatMissing(item))
			return "\n".join(lines)
		Reason.NONE:
			return tr("업그레이드 가능") if built else tr("건설 가능")
		Reason.MAX_LEVEL:
			return tr("최고 레벨")
		Reason.NOT_UPGRADABLE:
			return tr("업그레이드 대상이 아닙니다.")
		Reason.MISSING_LEVEL_DATA:
			return tr("레벨 정보가 없습니다.")
		Reason.ALREADY_EXISTS:
			return tr("건설 완료")
		Reason.UNDER_CONSTRUCTION:
			if built:
				return tr("업그레이드 중 · %d턴 남음") % remainingTurns
			return tr("건설 중 · %d턴 남음") % remainingTurns
		Reason.INSUFFICIENT_RESOURCES:
			return tr("자원이 부족합니다.")
		Reason.FUNCTIONAL_LIMIT:
			return tr("기능시설 건설 한도에 도달했습니다.")
		Reason.GROUP_LIMIT:
			return tr("같은 그룹의 시설을 더 지을 수 없습니다.")
		Reason.INVALID_PHASE:
			return tr("타이쿤에서만 건설할 수 있습니다.")
		_:
			return tr("업그레이드할 수 없습니다.") if built else tr("건설할 수 없는 시설입니다.")


func _OnTalk() -> void:
	if _selected != null:
		VisitRequested.emit(_selected.id)


func RefreshVisit(id: StringName, available: bool, hasNew: bool) -> void:
	if _selected == null or _selected.id != id:
		return
	%Talk.visible = available
	%Talk.textKey = "방문하기  ●" if hasNew else "방문하기"
