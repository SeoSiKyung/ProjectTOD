extends ConfirmationDialog

signal IllustrationConfirmed(illustrationId: int)

const DatabaseIllustrations = preload("res://editor/database/DatabaseIllustrations.gd")
const IllustrationBrowser = preload("res://editor/database/IllustrationBrowser.gd")

@onready var _browser: IllustrationBrowser = %Browser
@onready var _empty: Label = %Empty


func _ready() -> void:
	confirmed.connect(_ConfirmIllustration)


func Open(registry: DatabaseIllustrations, selectedId: int) -> void:
	var hasEntries: bool = registry.GetCount() > 0
	_browser.visible = hasEntries
	_empty.visible = not hasEntries
	_browser.ShowEntries(registry, selectedId, true)
	get_ok_button().disabled = not hasEntries
	popup_centered_clamped()


func _ConfirmIllustration() -> void:
	IllustrationConfirmed.emit(_browser.GetSelectedId())
