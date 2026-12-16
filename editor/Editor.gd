extends VBoxContainer

enum Action { NEW, OPEN, SAVE, SAVE_AS, QUIT }

@export var initialContent: PackedScene

@onready var _play: BasicButton = $Header/Row/Play
@onready var _fileButton: BasicButton = $Header/Row/File
@onready var _nameLabel: Label = $Header/Row/ProjectName
@onready var _menu: PopupMenu = $FileMenu
@onready var _folder: FileDialog = $Folder
@onready var _unsaved: ConfirmationDialog = $Unsaved
@onready var _overwrite: ConfirmationDialog = $Overwrite
@onready var _message: AcceptDialog = $Message
@onready var _sidebar: Container = $Workspace/Sidebar
@onready var _list: ItemList = $Workspace/Sidebar/Column/List
@onready var _toggle: BasicButton = $Header/Row/Contents

var _content: Control
var _activeScene: PackedScene
# 이번 실행에서 열거나 저장한 폴더만 기억한다. 비활성 편집 화면은 보관하지 않는다.
var _folders: Dictionary[String, PackedScene] = {}
var _activeRow: int = 0
var _currentFolder: String = ""
var _dirty: bool = false
var _pending: Callable
var _saving: bool = false
var _overwriteFolder: String = ""
var _previousAutoQuit: bool


func _ready() -> void:
	_Activate(initialContent, "")
	_toggle.pressed.connect(_ToggleList)
	_list.item_selected.connect(_SelectItem)
	$Workspace/Sidebar/Column/New.pressed.connect(_Request.bind(Action.NEW))
	$Workspace/Sidebar/Column/Open.pressed.connect(_Request.bind(Action.OPEN))
	_play.pressed.connect(_Play)
	_fileButton.pressed.connect(_ShowMenu)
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


func GetActiveContent() -> Control:
	return _content


func _ToggleList() -> void:
	if _DialogVisible() or _content.IsPlaying():
		return
	_content.FinishEditing()
	_sidebar.visible = not _sidebar.visible
	_toggle.textKey = "콘텐츠 ◂" if _sidebar.visible else "콘텐츠 ▸"
	if _sidebar.visible:
		_list.ensure_current_is_visible()


func _SelectItem(index: int) -> void:
	if index == _activeRow:
		return
	var folder: String = _list.get_item_metadata(index)
	# 저장 확인을 취소하거나 로딩에 실패하면 선택도 원래 항목에 남는다.
	_list.select(_activeRow)
	RequestContent(_folders[folder], folder)


func RequestContent(scene: PackedScene, folder: String) -> void:
	if _DialogVisible() or _content.IsPlaying():
		return
	if scene == _activeScene and not folder.is_empty() and folder == _currentFolder:
		return
	_content.FinishEditing()
	_ConfirmChange(_Activate.bind(scene, folder))


func _Activate(scene: PackedScene, folder: String) -> void:
	if scene == _activeScene:
		if folder.is_empty():
			_CreateNew()
		elif folder != _currentFolder:
			_Load(folder)
		return

	# 다른 종류의 화면은 초기화와 읽기가 성공해야 기존 화면을 교체한다.
	var next: Control = scene.instantiate()
	next.hide()
	next.process_mode = Node.PROCESS_MODE_DISABLED
	$Workspace/Active.add_child(next)
	if not folder.is_empty() and not next.LoadContent(folder):
		_ShowMessage(next.errorMessage)
		next.free()
		return
	if _content != null:
		_content.tools.reparent(_content, false)
		_content.free()
		if folder.is_empty():
			next.CreateNew()
	_activeScene = scene
	_content = next
	_content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_content.tools.reparent($Header/Row/Tools, false)
	_content.process_mode = Node.PROCESS_MODE_INHERIT
	_content.show()
	$Header/Row/ContentType.SetText(_content.CONTENT_NAME)
	_message.title = _content.CONTENT_NAME
	_content.Changed.connect(_UpdateStatus)
	_content.Imported.connect(_SetCurrentFolder.bind(""))
	_content.MessageRequested.connect(_ShowMessage)
	_content.PlayStarted.connect(_OnPlayStarted)
	_content.PlayStopped.connect(_OnPlayStopped)
	_SetCurrentFolder(folder)
	_BuildMenu()


func _Play() -> void:
	if _DialogVisible() or _content.IsPlaying():
		return
	_content.FinishEditing()
	_content.StartPlaytest()


func _OnPlayStarted() -> void:
	hide()
	set_process_shortcut_input(false)


func _OnPlayStopped(message: String) -> void:
	set_process_shortcut_input(true)
	show()
	if not message.is_empty():
		_ShowMessage(message)


func _BuildMenu() -> void:
	_menu.clear()
	_menu.add_item("새로 만들기", Action.NEW, KEY_MASK_CTRL | KEY_N)
	_content.AddCreateActions(_menu)
	_menu.add_item("열기", Action.OPEN, KEY_MASK_CTRL | KEY_O)
	_menu.add_separator()
	_menu.add_item("저장", Action.SAVE, KEY_MASK_CTRL | KEY_S)
	_menu.add_item("다른 이름으로 저장", Action.SAVE_AS, KEY_MASK_CTRL | KEY_MASK_SHIFT | KEY_S)
	_content.AddFileActions(_menu)


func _ShowMenu() -> void:
	if _DialogVisible() or _content.IsPlaying():
		return
	_BuildMenu()
	var rect: Rect2 = _fileButton.get_global_rect()
	_menu.popup(Rect2i(Vector2i(rect.position.x, rect.end.y + 6), Vector2i(360, 0)))


func _DialogVisible() -> bool:
	return _content.IsBusy() or _folder.visible or _unsaved.visible or _overwrite.visible or _message.visible


func _shortcut_input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed or event.echo or _DialogVisible():
		return
	if not event.ctrl_pressed or event.alt_pressed or event.meta_pressed:
		return
	if _menu.activate_item_by_event(event):
		get_viewport().set_input_as_handled()


func _Request(action: int) -> void:
	if _content.IsPlaying():
		if action == Action.QUIT:
			_content.StopPlaytest()
		return
	if _DialogVisible():
		return
	_content.FinishEditing()
	match action:
		Action.SAVE:
			_Save()
		Action.SAVE_AS:
			_ChooseFolder(true)
		Action.NEW:
			_ConfirmChange(_CreateNew)
		Action.OPEN:
			_ConfirmChange(_ChooseFolder.bind(false))
		Action.QUIT:
			_ConfirmChange(get_tree().quit)
		_:
			if _content.ReplacesContent(action):
				_ConfirmChange(_content.RunAction.bind(action))
			else:
				_content.RunAction(action)


func _CreateNew() -> void:
	_content.CreateNew()
	_SetCurrentFolder("")


func _ConfirmChange(next: Callable) -> void:
	_pending = next
	if _content.HasUnsavedChanges():
		_unsaved.popup_centered(Vector2i(540, 180))
	else:
		_Continue()


func _Cancel() -> void:
	_pending = Callable()
	_overwriteFolder = ""


func _Discard(_action: StringName) -> void:
	_unsaved.hide()
	_Continue()


func _Continue() -> void:
	var next: Callable = _pending
	_Cancel()
	if next.is_valid():
		next.call()


func _ChooseFolder(saving: bool) -> void:
	_saving = saving
	_folder.title = _content.SAVE_TITLE if saving else _content.OPEN_TITLE
	if not _currentFolder.is_empty():
		_folder.current_dir = _currentFolder.get_base_dir()
	_folder.popup_centered()
	_folder.get_ok_button().text = "이 폴더에 저장" if saving else "이 폴더 열기"


func _OnFolderSelected(path: String) -> void:
	var folder: String = path.simplify_path()
	if _saving:
		var files: String = _content.OverwriteTarget(folder)
		if not files.is_empty():
			_overwriteFolder = folder
			_overwrite.dialog_text = "선택한 폴더의 %s을 덮어쓰시겠습니까?\n" % files + folder
			_overwrite.popup_centered(Vector2i(560, 180))
		else:
			_Write(folder)
		return
	_Load(folder)


func _Load(folder: String) -> void:
	if not _content.LoadContent(folder):
		_ShowMessage(_content.errorMessage)
		return
	_SetCurrentFolder(folder)


func _Save() -> void:
	if _currentFolder.is_empty():
		_ChooseFolder(true)
	else:
		_Write(_currentFolder)


func _ConfirmOverwrite() -> void:
	_Write(_overwriteFolder)


func _Write(folder: String) -> void:
	if not _content.SaveContent(folder):
		_Cancel()
		_ShowMessage(_content.errorMessage)
		return
	_SetCurrentFolder(folder)
	if not _content.errorMessage.is_empty():
		_Cancel()
		_ShowMessage(_content.errorMessage)
		return
	_Continue()


func _ShowMessage(message: String) -> void:
	_message.dialog_text = message
	_message.popup_centered(Vector2i(540, 160))


func _SetCurrentFolder(folder: String) -> void:
	_currentFolder = folder
	if not folder.is_empty():
		_folders[folder] = _activeScene
	_list.clear()
	if folder.is_empty():
		_activeRow = _list.add_item("제목 없음")
	for path: String in _folders:
		var index: int = _list.add_item(path.get_file())
		_list.set_item_metadata(index, path)
		_list.set_item_tooltip(index, path)
		if path == folder:
			_activeRow = index
	_list.select(_activeRow)
	_list.ensure_current_is_visible()
	_UpdateStatus()


func _UpdateStatus() -> void:
	_dirty = _content.HasUnsavedChanges()
	var title: String = "제목 없음" if _currentFolder.is_empty() else _currentFolder.get_file()
	_nameLabel.text = ("* " if _dirty else "") + title
	_nameLabel.tooltip_text = _currentFolder
	_list.set_item_text(_activeRow, _nameLabel.text)
