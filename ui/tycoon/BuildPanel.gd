class_name BuildPanel
extends Control

signal BuildRequested(facilityId: StringName)

const ROW: PackedScene = preload("res://ui/tycoon/BuildRow.tscn")
const Reason = BuildCheckResult.Reason
const CATEGORIES = {
	FacilityData.Category.PRODUCTION: "생산",
	FacilityData.Category.DEVELOPMENT: "발전",
	FacilityData.Category.DEFENSE: "방어",
	FacilityData.Category.FUNCTIONAL: "기능",
}

@onready var _rows: VBoxContainer = %Rows
@onready var _close: BasicButton = %Close
@onready var _empty: Label = %Empty

var _entries: Dictionary[StringName, Control] = {}


func _ready() -> void:
	_close.pressed.connect(hide)


func AddFacility(data: FacilityData) -> void:
	if _entries.has(data.id):
		return
	var row := ROW.instantiate() as Control
	_rows.add_child(row)
	_entries[data.id] = row
	_empty.hide()

	var title: Label = row.get_node("%Title")
	var description: Label = row.get_node("%Description")
	var button: BasicButton = row.get_node("%Build")
	title.text = "%s  ·  %s" % [tr(data.displayName), tr(CATEGORIES.get(data.category, "시설"))]
	description.text = tr(data.description)
	description.visible = not description.text.is_empty()
	button.actionKey = data.id
	button.action_pressed.connect(BuildRequested.emit)


func Refresh(check: BuildCheckResult, remainingTurns: int) -> void:
	var row: Control = _entries[check.facilityId]
	var button: BasicButton = row.get_node("%Build")
	var cost: Label = row.get_node("%Cost")
	var status: Label = row.get_node("%Status")
	button.SetDisabled(not check.allowed)
	cost.visible = check.allowed or check.reason in [
		Reason.REQUIREMENT_NOT_MET, Reason.INSUFFICIENT_RESOURCES, Reason.FUNCTIONAL_LIMIT, Reason.GROUP_LIMIT
	]
	if cost.visible:
		cost.text = _FormatCost(check)

	status.text = _StatusText(check, remainingTurns)
	status.add_theme_color_override("font_color",
		Color("39542b") if check.allowed or check.reason == Reason.ALREADY_EXISTS else Color("852e1c")
	)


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


func _StatusText(check: BuildCheckResult, remainingTurns: int) -> String:
	match check.reason:
		Reason.REQUIREMENT_NOT_MET:
			var lines := PackedStringArray()
			for item in check.missing:
				lines.append(_FormatMissing(item))
			return "\n".join(lines)
		Reason.NONE:
			return tr("건설 가능")
		Reason.ALREADY_EXISTS:
			return tr("건설 완료")
		Reason.UNDER_CONSTRUCTION:
			return tr("공사 중 · %d턴 남음") % remainingTurns
		Reason.INSUFFICIENT_RESOURCES:
			return tr("자원이 부족합니다.")
		Reason.FUNCTIONAL_LIMIT:
			return tr("기능시설 건설 한도에 도달했습니다.")
		Reason.GROUP_LIMIT:
			return tr("같은 그룹의 시설을 더 지을 수 없습니다.")
		Reason.INVALID_PHASE:
			return tr("타이쿤에서만 건설할 수 있습니다.")
		_:
			return tr("건설할 수 없는 시설입니다.")
