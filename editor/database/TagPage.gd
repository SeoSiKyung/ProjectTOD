extends PanelContainer

const DatabaseTags = preload("res://editor/database/DatabaseTags.gd")

@onready var _nameEdit: LineEdit = %TagName
@onready var _register: Button = %Register
@onready var _list: ItemList = %TagList
@onready var _status: Label = %Status

var _registry: DatabaseTags
var _hasDatabase: bool


func _ready() -> void:
	_nameEdit.text_changed.connect(_UpdateInput)
	_nameEdit.text_submitted.connect(_RegisterTag)
	_register.pressed.connect(_RegisterTag.bind(""))


func Initialize(registry: DatabaseTags) -> void:
	_registry = registry
	_registry.Changed.connect(_RefreshList)
	_RefreshList()


func SetDatabaseAvailable(hasDatabase: bool) -> void:
	_hasDatabase = hasDatabase
	_nameEdit.clear()
	_nameEdit.editable = hasDatabase
	_UpdateInput("")


func _UpdateInput(value: String) -> void:
	_register.disabled = not _hasDatabase or value.strip_edges().is_empty()
	_status.hide()


func _RegisterTag(_submitted: String) -> void:
	if _nameEdit.has_ime_text():
		_nameEdit.apply_ime()

	if _nameEdit.text.strip_edges().is_empty():
		return
	if not _registry.Register(_nameEdit.text):
		_status.text = _registry.errorMessage
		_status.show()
		return

	_nameEdit.clear()
	_UpdateInput("")
	_nameEdit.grab_focus()
	_list.ensure_current_is_visible()


func _RefreshList() -> void:
	_list.clear()
	for id: int in _registry.GetCount():
		_list.add_item(_registry.GetName(id))

	if _list.item_count > 0:
		_list.select(_list.item_count - 1)
	%NoTags.visible = _list.item_count == 0
