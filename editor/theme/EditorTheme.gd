@tool
class_name EditorTheme
extends Theme

signal ModeChanged(mode: Mode)

enum Mode { DARK, LIGHT }

const SETTINGS_PATH: String = "user://editor_settings.cfg"
const DARK: Theme = preload("res://editor/theme/EditorDark.tres")
const LIGHT: Theme = preload("res://editor/theme/EditorLight.tres")

var _mode: Mode = Mode.LIGHT


func _init() -> void:
	if not Engine.is_editor_hint():
		var settings: ConfigFile = ConfigFile.new()
		if settings.load(SETTINGS_PATH) == OK and settings.get_value("appearance", "theme", "light") == "dark":
			_mode = Mode.DARK
	_ApplyTheme()


func GetMode() -> Mode:
	return _mode


func SetMode(mode: Mode) -> void:
	if _mode == mode:
		return

	_mode = mode
	_ApplyTheme()
	ModeChanged.emit(_mode)

	var settings: ConfigFile = ConfigFile.new()
	settings.load(SETTINGS_PATH)
	settings.set_value("appearance", "theme", "light" if _mode == Mode.LIGHT else "dark")
	var result: Error = settings.save(SETTINGS_PATH)
	if result != OK:
		push_warning("에디터 테마 설정 저장 실패: %s" % error_string(result))


func _ApplyTheme() -> void:
	var palette: Theme = LIGHT if _mode == Mode.LIGHT else DARK
	default_font = palette.default_font
	default_font_size = palette.default_font_size
	merge_with(palette)
