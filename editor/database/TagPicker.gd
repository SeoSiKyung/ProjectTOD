extends ConfirmationDialog

signal TagsConfirmed(tagIds: Array[int])

const DatabaseTags = preload("res://editor/database/DatabaseTags.gd")

@onready var _scroll: ScrollContainer = %Scroll
@onready var _choices: VBoxContainer = %Choices
@onready var _noTags: Label = %NoTags

var _checks: Dictionary[int, CheckBox] = {}


func _ready() -> void:
	confirmed.connect(_ConfirmTags)


func Open(registry: DatabaseTags, selectedIds: Array[int]) -> void:
	for check: CheckBox in _checks.values():
		_choices.remove_child(check)
		check.queue_free()
	_checks.clear()

	for id: int in registry.GetCount():
		var check: CheckBox = CheckBox.new()
		check.text = registry.GetName(id)
		check.tooltip_text = check.text
		check.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		check.button_pressed = id in selectedIds
		_choices.add_child(check)
		_checks[id] = check

	_noTags.visible = _checks.is_empty()
	_scroll.visible = not _noTags.visible
	get_ok_button().disabled = _checks.is_empty()
	_scroll.scroll_vertical = 0
	popup_centered()


func _ConfirmTags() -> void:
	var selectedIds: Array[int] = []
	for id: int in _checks:
		if _checks[id].button_pressed:
			selectedIds.append(id)

	TagsConfirmed.emit(selectedIds)
