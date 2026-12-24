@tool
class_name TycoonResourceButton
extends Button

@export var displayName: String = ""
@export_multiline var description: String = ""
@export var symbol: Texture2D:
	set(value):
		symbol = value
		if is_node_ready():
			$Pair/Symbol.texture = value

@export_group("SettlementState")
@export var stockKey: StringName
@export_group("TurnContext")
@export var incomeKey: StringName
@export var consumptionKey: StringName

@onready var _value: Label = $Pair/Value
@onready var _delta: Label = $Delta
var _change: int = 0


func _ready() -> void:
	$Pair/Symbol.texture = symbol


func SetAmounts(amount: String, change: int) -> void:
	_change = change
	_value.text = amount
	SetDelta(_delta, change)


func GetHintText() -> String:
	var trend := tr("턴마다 변동이 없습니다.")
	if _change > 0:
		trend = tr("턴마다 %d씩 증가합니다.") % _change
	elif _change < 0:
		trend = tr("턴마다 %d씩 감소합니다.") % absi(_change)
	return "%s\n%s\n%s" % [tr(displayName), tr(description), trend]


func Roll(tween: Tween, expanded: bool) -> void:
	var height := _delta.position.y
	if expanded:
		height += _delta.get_combined_minimum_size().y + 4.0
	tween.tween_property(self, "custom_minimum_size:y", height, 0.18)


static func SetDelta(label: Label, change: int) -> void:
	label.text = "%+d" % change if change != 0 else "0"
	var color := Color("50311c")
	if change != 0:
		color = Color("26572f") if change > 0 else Color("942b18")
	label.add_theme_color_override("font_color", color)
