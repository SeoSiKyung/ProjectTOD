extends VBoxContainer

const DefenseMapEditor = preload("res://editor/defense/DefenseMapEditor.gd")
const DefenseMapData = preload("res://editor/defense/DefenseMapData.gd")
const DefenseMapFile = preload("res://editor/defense/DefenseMapFile.gd")
const DefensePlaytestController = preload("res://editor/defense/DefensePlaytestController.gd")

enum Action { NONE, NEW, OPEN, SAVE, SAVE_AS, QUIT }

@onready var _editor: DefenseMapEditor = $DefenseMapEditor
@onready var _play: BasicButton = $Header/Row/Play
@onready var _playtest: DefensePlaytestController = $Playtest
@onready var _fileButton: BasicButton = $Header/Row/File
@onready var _nameLabel: Label = $Header/Row/ProjectName
@onready var _menu: PopupMenu = $FileMenu
@onready var _folder: FileDialog = $Folder
@onready var _unsaved: ConfirmationDialog = $Unsaved
@onready var _overwrite: ConfirmationDialog = $Overwrite
@onready var _message: AcceptDialog = $Message

var _file: DefenseMapFile
var _currentFolder: String = ""
var _savedContents: String
var _dirty: bool = false
var _pending: Action = Action.NONE
var _saving: bool = false
var _overwriteFolder: String = ""
var _previousAutoQuit: bool


func _ready() -> void:
	_file = DefenseMapFile.new(_editor.GetMapSize(), _editor.commandPostPlacement)
	_editor.MapChanged.connect(_UpdateStatus)
	_play.pressed.connect(_Play)
	_playtest.Started.connect(_OnPlayStarted)
	_playtest.Stopped.connect(_OnPlayStopped)
	_SetCurrentFolder("")
	_fileButton.pressed.connect(_ShowMenu)
	_menu.add_item("새로 만들기", Action.NEW, KEY_MASK_CTRL | KEY_N)
	_menu.add_item("열기", Action.OPEN, KEY_MASK_CTRL | KEY_O)
	_menu.add_separator()
	_menu.add_item("저장", Action.SAVE, KEY_MASK_CTRL | KEY_S)
	_menu.add_item("다른 이름으로 저장", Action.SAVE_AS, KEY_MASK_CTRL | KEY_MASK_SHIFT | KEY_S)
	_menu.id_pressed.connect(_Request)
	_folder.current_dir = OS.get_system_dir(OS.SYSTEM_DIR_DOCUMENTS)
	_folder.cancel_button_text = "취소"
	_folder.dir_selected.connect(_OnFolderSelected)
	_folder.canceled.connect(_Cancel)
	_unsaved.add_button("저장 안 함", true, "discard")
	_unsaved.custom_action.connect(_Discard)
	_unsaved.confirmed.connect(_Save)
	_unsaved.canceled.connect(_Cancel)
	_overwrite.confirmed.connect(_ConfirmOverwrite)
	_overwrite.canceled.connect(_Cancel)
	_previousAutoQuit = get_tree().auto_accept_quit
	get_tree().auto_accept_quit = false
	get_window().close_requested.connect(_Request.bind(Action.QUIT))


func _exit_tree() -> void:
	get_tree().auto_accept_quit = _previousAutoQuit


func _Play() -> void:
	if _DialogVisible() or _playtest.IsActive():
		return
	_editor.FinishEditing()
	_playtest.Start(_editor.GetMapData(), _editor.GetMapSize())


func _OnPlayStarted() -> void:
	hide()
	_editor.process_mode = Node.PROCESS_MODE_DISABLED
	set_process_shortcut_input(false)


func _OnPlayStopped(message: String) -> void:
	if not visible:
		_editor.process_mode = Node.PROCESS_MODE_INHERIT
		set_process_shortcut_input(true)
		show()
	if not message.is_empty():
		_ShowMessage(message)


func _ShowMenu() -> void:
	var rect: Rect2 = _fileButton.get_global_rect()
	_menu.popup(Rect2i(Vector2i(rect.position.x, rect.end.y + 6), Vector2i(360, 0)))


func _DialogVisible() -> bool:
	return _folder.visible or _unsaved.visible or _overwrite.visible or _message.visible or _editor.IsDialogVisible()


func _shortcut_input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed or event.echo or _DialogVisible():
		return
	if not event.ctrl_pressed or event.alt_pressed or event.meta_pressed:
		return
	if _menu.activate_item_by_event(event):
		get_viewport().set_input_as_handled()


func _Request(action: Action) -> void:
	if _playtest.IsActive():
		if action == Action.QUIT:
			_playtest.Stop()
		return
	if _DialogVisible():
		return
	_editor.FinishEditing()
	match action:
		Action.SAVE:
			_Save()
		Action.SAVE_AS:
			_ChooseFolder(true)
		Action.NEW, Action.OPEN, Action.QUIT:
			_pending = action
			if _dirty:
				_unsaved.popup_centered(Vector2i(540, 180))
			else:
				_Continue()


func _Cancel() -> void:
	_pending = Action.NONE
	_overwriteFolder = ""


func _Discard(_action: StringName) -> void:
	_unsaved.hide()
	# 열기 취소나 실패에 대비해 새 데이터가 준비될 때까지 현재 맵을 유지한다.
	_Continue()


func _Continue() -> void:
	var action: Action = _pending
	_Cancel()
	match action:
		Action.NEW:
			_editor.SetMapData(DefenseMapData.new())
			_SetCurrentFolder("")
		Action.OPEN:
			_ChooseFolder(false)
		Action.QUIT:
			get_tree().quit()


func _ChooseFolder(saving: bool) -> void:
	_saving = saving
	_folder.title = "저장할 맵 폴더 선택 또는 생성" if saving else "map.json이 있는 맵 폴더 열기"
	if not _currentFolder.is_empty():
		_folder.current_dir = _currentFolder.get_base_dir()
	_folder.popup_centered()
	_folder.get_ok_button().text = "이 폴더에 저장" if saving else "이 폴더 열기"


func _OnFolderSelected(path: String) -> void:
	var folder: String = path.simplify_path()
	if _saving:
		if FileAccess.file_exists(folder.path_join(DefenseMapFile.FILE_NAME)):
			_overwriteFolder = folder
			_overwrite.dialog_text = "선택한 폴더의 map.json을 덮어쓰시겠습니까?\n" + folder
			_overwrite.popup_centered(Vector2i(560, 180))
		else:
			_Write(folder)
		return
	var data: DefenseMapData = _file.Read(folder)
	if data == null:
		_ShowMessage(_file.errorMessage)
		return
	_editor.SetMapData(data)
	_SetCurrentFolder(folder)


func _Save() -> void:
	if _currentFolder.is_empty():
		_ChooseFolder(true)
	else:
		_Write(_currentFolder)


func _ConfirmOverwrite() -> void:
	_Write(_overwriteFolder)


func _Write(folder: String) -> void:
	if not _file.Write(folder, _editor.GetMapData()):
		_Cancel()
		_ShowMessage(_file.errorMessage)
		return
	_SetCurrentFolder(folder)
	if not _file.errorMessage.is_empty():
		_Cancel()
		_ShowMessage(_file.errorMessage)
		return
	_Continue()


func _ShowMessage(message: String) -> void:
	_message.dialog_text = message
	_message.popup_centered(Vector2i(540, 160))


func _SetCurrentFolder(folder: String) -> void:
	_currentFolder = folder
	_savedContents = DefenseMapFile.Encode(_editor.GetMapData())
	_UpdateStatus()


func _UpdateStatus() -> void:
	_dirty = _savedContents != DefenseMapFile.Encode(_editor.GetMapData())
	var title: String = "제목 없음" if _currentFolder.is_empty() else _currentFolder.get_file()
	_nameLabel.text = ("* " if _dirty else "") + title
	_nameLabel.tooltip_text = _currentFolder
