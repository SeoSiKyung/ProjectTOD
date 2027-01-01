class_name EditorMenuBar
extends PanelContainer

const DARK_MODE: int = 0

@export var showFileMenu: bool = true
@export var showEditMenu: bool = true

@onready var fileMenu: PopupMenu = $Menus/File
@onready var editMenu: PopupMenu = $Menus/Edit
@onready var settingsMenu: PopupMenu = $Menus/Settings
@onready var _menus: MenuBar = $Menus
@onready var _editorTheme: EditorTheme = theme as EditorTheme


func _ready() -> void:
	_menus.set_menu_title(0, "파일")
	_menus.set_menu_title(1, "편집")
	_menus.set_menu_title(2, "설정")
	_menus.set_menu_hidden(0, not showFileMenu)
	_menus.set_menu_hidden(1, not showEditMenu)

	settingsMenu.add_check_item("다크 모드", DARK_MODE)
	settingsMenu.id_pressed.connect(_OnSettingSelected)
	_editorTheme.ModeChanged.connect(_SyncDarkMode)
	_SyncDarkMode(_editorTheme.GetMode())


func _OnSettingSelected(id: int) -> void:
	if id == DARK_MODE:
		var mode: EditorTheme.Mode = EditorTheme.Mode.LIGHT if _editorTheme.GetMode() == EditorTheme.Mode.DARK else EditorTheme.Mode.DARK
		_editorTheme.SetMode(mode)


func _SyncDarkMode(mode: EditorTheme.Mode) -> void:
	settingsMenu.set_item_checked(settingsMenu.get_item_index(DARK_MODE), mode == EditorTheme.Mode.DARK)
