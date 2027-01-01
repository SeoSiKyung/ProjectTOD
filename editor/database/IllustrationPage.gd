extends PanelContainer

const DatabaseIllustrations = preload("res://editor/database/DatabaseIllustrations.gd")
const IllustrationBrowser = preload("res://editor/database/IllustrationBrowser.gd")

@onready var _register: Button = %Register
@onready var _filePicker: FileDialog = %FilePicker
@onready var _browser: IllustrationBrowser = %Browser
@onready var _error: Label = %Error

var _registry: DatabaseIllustrations


func _ready() -> void:
	_register.pressed.connect(_OpenFilePicker)
	_filePicker.file_selected.connect(_RegisterFile)


func Initialize(registry: DatabaseIllustrations) -> void:
	_registry = registry


func Refresh(hasDatabase: bool) -> void:
	_register.disabled = not hasDatabase
	_error.hide()
	_browser.ShowEntries(_registry, -1)


func _OpenFilePicker() -> void:
	_error.hide()
	_filePicker.popup_centered_clamped()


func _RegisterFile(path: String) -> void:
	var id: int = _registry.Register(path)
	_error.visible = id < 0
	if id >= 0:
		_browser.ShowEntries(_registry, id)
	else:
		_error.text = _registry.errorMessage
