extends VBoxContainer

enum Action { NEW, OPEN, SAVE, SAVE_AS, QUIT, CREATE_PROJECT, OPEN_PROJECT, SETTINGS, CLOSE_PROJECT, IMPORT_MAP, RENAME, REMOVE, TOGGLE_CONTENTS }

const ScenarioFile = preload("res://editor/ScenarioFile.gd")
const DefenseEditor = preload("res://editor/defense/DefenseEditor.gd")
const DatabaseEditor = preload("res://editor/database/DatabaseEditor.gd")
const RECENT_SCENARIO_LIMIT: int = 10

@onready var _column: VBoxContainer = $Workspace/Sidebar/Column
@onready var _form: ConfirmationDialog = $Form
@onready var _title: LineEdit = $Form/Fields/Name
@onready var _tycoon: CheckBox = $Form/Fields/Tycoon

var _project: ScenarioFile
var _formAction: Action
var _folderAction: Action
var _parentFolder: String
var _importFolder: String

@export var initialContent: PackedScene

@onready var _play: Button = $Header/Row/Play
@onready var _nameLabel: Label = $Header/Row/ProjectName
@onready var _menuBar: EditorMenuBar = $MenuBar
@onready var _folder: FileDialog = $Folder
@onready var _unsaved: ConfirmationDialog = $Unsaved
@onready var _overwrite: ConfirmationDialog = $Overwrite
@onready var _message: AcceptDialog = $Message
@onready var _sidebar: Container = $Workspace/Sidebar
@onready var _list: ItemList = $Workspace/Sidebar/Column/List
@onready var _databaseEditor: DatabaseEditor = get_node("Home/DatabaseWindow/%DatabaseEditor")
@onready var _recentSection: VBoxContainer = $Start/Actions/Recent
@onready var _recentList: ItemList = $Start/Actions/Recent/List

var _content: Control
var _activeScene: PackedScene
# 이번 실행에서 열거나 저장한 폴더만 기억한다. 비활성 편집 화면은 보관하지 않는다.
var _folders: Dictionary[String, PackedScene] = {}
var _activeRow: int = 0
var _removeRow: int = -1
var _currentFolder: String = ""
var _dirty: bool = false
var _pending: Callable
var _saveDatabaseOnConfirm: bool
var _overwriteFolder: String = ""
var _previousAutoQuit: bool
var _recentScenarios: Array[Dictionary] = []


func _ready() -> void:
	resized.connect(queue_redraw)
	theme_changed.connect(queue_redraw)
	_menuBar.fileMenu.id_pressed.connect(_RequestFromMenu)
	_menuBar.fileMenu.about_to_popup.connect(_BuildFileMenu)
	_menuBar.editMenu.id_pressed.connect(_RequestFromMenu)
	_menuBar.editMenu.about_to_popup.connect(_BuildEditMenu)
	_menuBar.settingsMenu.add_separator()
	_menuBar.settingsMenu.add_item("시나리오 설정…", Action.SETTINGS)
	_menuBar.settingsMenu.id_pressed.connect(_OnSettingsItem)
	$Start/Actions/CreateScenario.pressed.connect(_Request.bind(Action.CREATE_PROJECT))
	$Start/Actions/OpenScenario.pressed.connect(_Request.bind(Action.OPEN_PROJECT))
	_recentList.item_clicked.connect(_RecentScenarioClicked)
	_recentList.item_activated.connect(_OpenRecentScenario.call_deferred)
	_LoadRecentScenarios()
	_Activate(initialContent, "")
	$Home.DefenseRequested.connect(OpenWorkspace)
	$Header/Row/Home.pressed.connect(_ShowHome)
	if _content is DefenseEditor:
		_ShowStart()
	else:
		OpenWorkspace()
	_form.confirmed.connect(_ApplyForm)
	$Remove.confirmed.connect(_RemoveMap)
	_title.text_changed.connect(_NameChanged)
	_list.item_selected.connect(_SelectItem)
	$Workspace/Sidebar/Column/New.pressed.connect(_Request.bind(Action.NEW))
	$Workspace/Sidebar/Column/Open.pressed.connect(_Request.bind(Action.OPEN))
	_play.pressed.connect(_Play)
	_folder.current_dir = OS.get_system_dir(OS.SYSTEM_DIR_DOCUMENTS)
	_folder.cancel_button_text = "EDITOR_FILE_CANCEL"
	_folder.dir_selected.connect(_OnFolderSelected)
	_folder.canceled.connect(_Cancel)
	_unsaved.add_button("저장 안 함", true, "discard")
	_unsaved.custom_action.connect(_Discard)
	_unsaved.confirmed.connect(_SaveConfirmed)
	_unsaved.canceled.connect(_Cancel)
	_overwrite.confirmed.connect(_ConfirmOverwrite)
	_overwrite.canceled.connect(_Cancel)
	_previousAutoQuit = get_tree().auto_accept_quit
	get_tree().auto_accept_quit = false
	get_window().close_requested.connect(_Request.bind(Action.QUIT))


func _draw() -> void:
	var canvas: StyleBox = get_theme_stylebox("panel", "EditorCanvas")
	draw_rect(Rect2(Vector2.ZERO, size), canvas.get("bg_color"))


func _exit_tree() -> void:
	get_tree().auto_accept_quit = _previousAutoQuit


func GetActiveContent() -> Control:
	return _content


func OpenWorkspace() -> void:
	if _DialogVisible() or _content.IsPlaying():
		return
	var leavingStart: bool = $Start.visible
	$Start.hide()
	$Home.ClosePreview()
	$Header.show()
	$Workspace.show()
	$Workspace.process_mode = Node.PROCESS_MODE_INHERIT
	set_process_shortcut_input(true)
	if leavingStart:
		_BuildMenu()


func _ShowStart() -> void:
	$Home.ClosePreview()
	$Header.hide()
	$Workspace.hide()
	$Workspace.process_mode = Node.PROCESS_MODE_DISABLED
	$Start.show()
	_BuildMenu()


func _ShowHome() -> void:
	if _DialogVisible() or _content.IsPlaying():
		return
	_content.FinishEditing()
	# 편집본과 시나리오를 유지하고 숨은 화면의 입력만 중단한다.
	$Workspace.process_mode = Node.PROCESS_MODE_DISABLED
	$Workspace.hide()
	$Header.hide()
	var title: String = _nameLabel.text
	if _project == null and _currentFolder.is_empty():
		title = ("* " if _dirty else "") + "디펜스 사이클"
	$Home.ShowDefense(title, null if _Empty() else _content.GetMapEditor())


func _ToggleList() -> void:
	if $Workspace.visible:
		_sidebar.visible = not _sidebar.visible
	else:
		OpenWorkspace()
		_sidebar.show()
	if _sidebar.visible:
		_list.ensure_current_is_visible()

func _SelectItem(index: int) -> void:
	if index == _activeRow:
		return
	if _project != null:
		if _activeRow >= 0:
			_list.select(_activeRow)
		else:
			_list.deselect_all()
		if not _DialogVisible() and not _content.IsPlaying():
			_content.FinishEditing()
			_ConfirmChange(_SwitchMap.bind(index), true)
		return
	var folder: String = _list.get_item_metadata(index)
	# 저장 확인을 취소하거나 로딩에 실패하면 선택도 원래 항목에 남는다.
	_list.select(_activeRow)
	RequestContent(_folders[folder], folder)


func RequestContent(scene: PackedScene, folder: String) -> void:
	if _project != null or _DialogVisible() or _content.IsPlaying():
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
	$Header/Row/Home.visible = _content is DefenseEditor
	_content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_content.tools.reparent($Header/Row/Tools, false)
	_content.process_mode = Node.PROCESS_MODE_INHERIT
	_content.show()
	$Header/Row/ContentType.text = _content.CONTENT_NAME
	_message.title = _content.CONTENT_NAME
	_content.Changed.connect(_UpdateStatus)
	_content.Imported.connect(_SetCurrentFolder.bind(""))
	_content.MessageRequested.connect(_ShowMessage)
	_content.PlayStarted.connect(_OnPlayStarted)
	_content.PlayStopped.connect(_OnPlayStopped)
	_SetCurrentFolder(folder)
	_BuildMenu()


func _Play() -> void:
	if _Empty() or _DialogVisible() or _content.IsPlaying():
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
	_BuildFileMenu()
	_BuildEditMenu()
	var settings: PopupMenu = _menuBar.settingsMenu
	settings.set_item_disabled(settings.get_item_index(Action.SETTINGS), _project == null)


func _BuildFileMenu() -> void:
	var menu: PopupMenu = _menuBar.fileMenu
	menu.clear()
	menu.add_item("새 시나리오…", Action.CREATE_PROJECT)
	menu.add_item("시나리오 열기…", Action.OPEN_PROJECT)
	if _project != null:
		menu.add_item("시나리오 닫기", Action.CLOSE_PROJECT)
		menu.add_separator()
		menu.add_item(_content.CONTENT_NAME + " 추가…", Action.NEW, KEY_MASK_CTRL | KEY_N)
		menu.add_item("기존 맵 가져오기…", Action.IMPORT_MAP, KEY_MASK_CTRL | KEY_O)
		menu.add_item("모두 저장", Action.SAVE, KEY_MASK_CTRL | KEY_S)
		if not _Empty():
			_content.AddFileActions(menu)
	else:
		menu.add_separator()
		menu.add_item("새로 만들기", Action.NEW, KEY_MASK_CTRL | KEY_N)
		_content.AddCreateActions(menu)
		menu.add_item("열기", Action.OPEN, KEY_MASK_CTRL | KEY_O)
		if not $Start.visible:
			menu.add_separator()
			menu.add_item("저장", Action.SAVE, KEY_MASK_CTRL | KEY_S)
			menu.add_item("다른 이름으로 저장", Action.SAVE_AS, KEY_MASK_CTRL | KEY_MASK_SHIFT | KEY_S)
			_content.AddFileActions(menu)
	menu.add_separator()
	menu.add_item("종료", Action.QUIT)


func _BuildEditMenu() -> void:
	var menu: PopupMenu = _menuBar.editMenu
	var hasMap: bool = _project != null and not _Empty()
	menu.clear()
	menu.add_check_item("콘텐츠 목록", Action.TOGGLE_CONTENTS)
	menu.set_item_checked(0, $Workspace.visible and _sidebar.visible)
	menu.set_item_disabled(0, $Start.visible)
	menu.add_separator()
	menu.add_item("맵 이름 변경…", Action.RENAME)
	menu.set_item_disabled(menu.get_item_index(Action.RENAME), not hasMap)
	menu.add_item("목록에서 제거…", Action.REMOVE)
	menu.set_item_disabled(menu.get_item_index(Action.REMOVE), not hasMap)


func _RequestFromMenu(action: int) -> void:
	if action not in [Action.QUIT, Action.TOGGLE_CONTENTS, Action.CREATE_PROJECT, Action.OPEN_PROJECT] and not $Workspace.visible:
		OpenWorkspace()
	_Request(action)


func _OnSettingsItem(id: int) -> void:
	if id == Action.SETTINGS and _project != null:
		_Request(id)


func _DialogVisible() -> bool:
	return $Remove.visible or _form.visible or _content.IsBusy() or _folder.visible or _unsaved.visible or _overwrite.visible or _message.visible


func _shortcut_input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed or event.echo or _DialogVisible():
		return
	if not event.ctrl_pressed or event.alt_pressed or event.meta_pressed:
		return
	if _menuBar.fileMenu.activate_item_by_event(event):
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
		Action.TOGGLE_CONTENTS:
			_ToggleList()
		Action.CREATE_PROJECT, Action.OPEN_PROJECT:
			_ConfirmChange(_PickProject.bind(action), false, true)
		Action.SETTINGS:
			_ShowForm(Action.SETTINGS, _project.data.name)
		Action.CLOSE_PROJECT:
			_ConfirmChange(_CloseProject, false, true)
		Action.RENAME:
			_ShowForm(Action.RENAME, _project.data.contents[_activeRow].name)
		Action.REMOVE:
			_ConfirmChange(_ConfirmRemoval, true)
		Action.IMPORT_MAP:
			_ConfirmChange(_PickImport, true)
		Action.SAVE:
			_Save()
		Action.SAVE_AS:
			_ChooseFolder(true)
		Action.NEW:
			if _project != null:
				_ConfirmChange(_ShowForm.bind(Action.NEW, ""), true)
			else:
				_ConfirmChange(_CreateNew)
		Action.OPEN:
			if _project != null:
				_ConfirmChange(_PickImport, true)
			else:
				_ConfirmChange(_ChooseFolder.bind(false))
		Action.QUIT:
			_ConfirmChange(get_tree().quit, false, true)
		_:
			if _content.ReplacesContent(action):
				_ConfirmChange(_content.RunAction.bind(action))
			else:
				_content.RunAction(action)


func _CreateNew() -> void:
	_content.CreateNew()
	_SetCurrentFolder("")


func _ConfirmChange(next: Callable, switchingMap: bool = false, leavingScenario: bool = false) -> void:
	_pending = next
	_saveDatabaseOnConfirm = leavingScenario
	if leavingScenario:
		_databaseEditor.FinishEditing()
	var databaseDirty: bool = leavingScenario and _databaseEditor.HasChanges()
	if databaseDirty or _MapDirty() or (not switchingMap and _project != null and _project.HasChanges()):
		_unsaved.dialog_text = "현재 맵의 변경사항을 저장하시겠습니까?" if switchingMap else "미저장 변경사항을 저장하시겠습니까?"
		_unsaved.popup_centered(Vector2i(540, 180))
	else:
		_Continue()


func _Cancel() -> void:
	_pending = Callable()
	_saveDatabaseOnConfirm = false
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
	_folderAction = Action.SAVE if saving else Action.OPEN
	_folder.title = _content.SAVE_TITLE if saving else _content.OPEN_TITLE
	if not _currentFolder.is_empty():
		_folder.current_dir = _currentFolder.get_base_dir()
	_folder.popup_centered()
	_folder.ok_button_text = "EDITOR_FILE_SAVE_IN_THIS_FOLDER" if saving else "EDITOR_FILE_OPEN_THIS_FOLDER"


func _OnFolderSelected(path: String) -> void:
	var folder: String = path.simplify_path()
	if _folderAction == Action.IMPORT_MAP:
		_importFolder = folder
		_ShowForm(Action.IMPORT_MAP, folder.get_file())
		return
	if _folderAction == Action.CREATE_PROJECT:
		_parentFolder = folder
		_ShowForm(Action.CREATE_PROJECT, "")
		return
	if _folderAction == Action.OPEN_PROJECT:
		_OpenProject(folder)
		return
	if _folderAction == Action.SAVE:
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


func _SaveConfirmed() -> void:
	_Save(_saveDatabaseOnConfirm)


func _Save(saveDatabase: bool = true) -> void:
	if _project != null:
		_SaveProject(saveDatabase)
	elif _currentFolder.is_empty():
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
	_dirty = _MapDirty()
	if _project != null:
		_dirty = _dirty or _project.HasChanges()
		_column.get_node("Title").text = ("* " if _project.HasChanges() else "") + _project.data.name
		_column.get_node("Title").tooltip_text = _project.folder
		_column.get_node("Type").text = "타이쿤 포함" if _project.data.includeTycoon else "타이쿤 미포함"
		var titleText: String = _project.data.name
		if not _Empty():
			titleText = _project.data.contents[_activeRow].name
			_list.set_item_text(_activeRow, ("* " if _MapDirty() else "") + titleText)
		_nameLabel.text = ("* " if _dirty else "") + titleText
		_nameLabel.tooltip_text = _project.folder if _Empty() else _currentFolder
		return
	var title: String = "제목 없음" if _currentFolder.is_empty() else _currentFolder.get_file()
	_nameLabel.text = ("* " if _dirty else "") + title
	_nameLabel.tooltip_text = _currentFolder
	_list.set_item_text(_activeRow, _nameLabel.text)


func _Empty() -> bool:
	return _project != null and _activeRow < 0


func _MapDirty() -> bool:
	return not _Empty() and _content.HasUnsavedChanges()


func _PickProject(action: Action) -> void:
	_folderAction = action
	var create: bool = action == Action.CREATE_PROJECT
	if create:
		_folder.current_dir = _DefaultScenarioParentFolder()
	_folder.title = "EDITOR_FILE_NEW_SCENARIO_FOLDER" if create else "EDITOR_FILE_OPEN_SCENARIO_FOLDER"
	_folder.popup_centered()
	_folder.ok_button_text = "EDITOR_FILE_SELECT_PARENT" if create else "EDITOR_FILE_OPEN_SCENARIO"


func _DefaultScenarioParentFolder() -> String:
	if OS.has_feature("editor"):
		return ProjectSettings.globalize_path("res://")
	return OS.get_executable_path().get_base_dir()


func _LoadRecentScenarios() -> void:
	var settings: ConfigFile = ConfigFile.new()
	if settings.load(EditorTheme.SETTINGS_PATH) != OK:
		return
	var records: Variant = settings.get_value("scenarios", "recent", [])
	if not records is Array:
		return
	for record: Variant in records:
		if record is Dictionary and ScenarioFile.ValidName(record.get("name")) \
				and record.get("folder") is String and record.folder.is_absolute_path():
			_recentScenarios.append({ "name": record.name, "folder": record.folder })
			if _recentScenarios.size() == RECENT_SCENARIO_LIMIT:
				break
	_RefreshRecentScenarios()


func _RememberScenario(project: ScenarioFile) -> void:
	var folder: String = project.folder.replace("\\", "/").simplify_path()
	for index: int in _recentScenarios.size():
		var existing: String = _recentScenarios[index].folder
		var sameFolder: bool = existing.nocasecmp_to(folder) == 0 if OS.get_name() == "Windows" else existing == folder
		if sameFolder:
			_recentScenarios.remove_at(index)
			break
	_recentScenarios.push_front({ "name": project.data.name, "folder": folder })
	if _recentScenarios.size() > RECENT_SCENARIO_LIMIT:
		_recentScenarios.pop_back()
	_RefreshRecentScenarios()

	var settings: ConfigFile = ConfigFile.new()
	settings.load(EditorTheme.SETTINGS_PATH)
	settings.set_value("scenarios", "recent", _recentScenarios)
	var result: Error = settings.save(EditorTheme.SETTINGS_PATH)
	if result != OK:
		push_warning("최근 시나리오 목록 저장 실패: %s" % error_string(result))


func _RefreshRecentScenarios() -> void:
	_recentList.clear()
	for record: Dictionary in _recentScenarios:
		var row: int = _recentList.add_item(record.name)
		_recentList.set_item_metadata(row, record.folder)
		_recentList.set_item_tooltip(row, record.folder)
	_recentSection.visible = _recentList.item_count > 0


func _RecentScenarioClicked(index: int, _position: Vector2, button: int) -> void:
	if button == MOUSE_BUTTON_LEFT:
		_OpenRecentScenario.call_deferred(index)


func _OpenRecentScenario(index: int) -> void:
	if not $Start.visible or _DialogVisible() or index < 0 or index >= _recentList.item_count:
		return
	var folder: String = _recentList.get_item_metadata(index)
	_content.FinishEditing()
	_ConfirmChange(_OpenProject.bind(folder), false, true)


func _ShowForm(action: Action, value: String) -> void:
	_formAction = action
	_form.title = "새 시나리오" if action == Action.CREATE_PROJECT else "시나리오 설정"
	_form.ok_button_text = "만들기" if action == Action.CREATE_PROJECT else "적용"
	_tycoon.visible = action in [Action.CREATE_PROJECT, Action.SETTINGS]
	if not _tycoon.visible:
		_form.title = {Action.NEW: _content.CONTENT_NAME + " 추가", Action.RENAME: "맵 이름 변경", Action.IMPORT_MAP: "기존 맵 가져오기"}[action]
		_form.ok_button_text = "적용" if action == Action.RENAME else "추가"
	_tycoon.button_pressed = action == Action.SETTINGS and _project.data.includeTycoon
	_title.text = value
	_NameChanged(value)
	_form.reset_size()
	_form.popup_centered()
	_title.grab_focus()
	_title.select_all()


func _NameChanged(value: String) -> void:
	_form.get_ok_button().disabled = not ScenarioFile.ValidName(value.strip_edges())
	var hint: String = "타이쿤 설정은 기존 맵에 영향을 주지 않습니다."
	if _formAction == Action.CREATE_PROJECT:
		hint = "새 폴더를 만듭니다.\n" + _parentFolder.path_join(value.strip_edges())
	elif not _tycoon.visible:
		hint = "표시 이름을 입력하세요. 맵 폴더 이름은 고정됩니다."
		if _formAction == Action.IMPORT_MAP:
			hint = "원본을 유지하고 시나리오에 복사합니다.\n" + _importFolder
		var except: int = _activeRow if _formAction == Action.RENAME else -1
		if _project.data.NameTaken(value.strip_edges(), except):
			hint = "이미 사용 중인 맵 이름입니다."
			_form.get_ok_button().disabled = true
	$Form/Fields/Hint.text = hint


func _ApplyForm() -> void:
	var title: String = _title.text.strip_edges()
	if not ScenarioFile.ValidName(title) or _form.get_ok_button().disabled:
		return
	if _formAction == Action.CREATE_PROJECT:
		var next := ScenarioFile.new()
		if not next.Create(_parentFolder, title, _tycoon.button_pressed):
			$Form/Fields/Hint.text = next.errorMessage
			return
		_SetProject(next)
		_ShowProject(-1)
	elif _formAction == Action.RENAME:
		_project.data.contents[_activeRow].name = title
		_UpdateStatus()
	elif _formAction in [Action.NEW, Action.IMPORT_MAP]:
		var entry := _project.NewEntry(title)
		if entry == null:
			$Form/Fields/Hint.text = _project.errorMessage
			return
		var source: String = _importFolder if _formAction == Action.IMPORT_MAP else ""
		if not _content.PrepareProjectMap(source, _project.folder.path_join(entry.path)):
			$Form/Fields/Hint.text = _content.errorMessage
			return
		_project.data.contents.append(entry)
		_ShowProject(_project.data.contents.size() - 1)
	else:
		_project.data.name = title
		_project.data.includeTycoon = _tycoon.button_pressed
		_UpdateStatus()
	_form.hide()
	if _formAction == Action.CREATE_PROJECT and not $Workspace.visible:
		OpenWorkspace()


func _OpenProject(folder: String) -> void:
	var next := ScenarioFile.new()
	if not next.Open(folder):
		_ShowMessage("%s\n%s" % [next.errorMessage, folder])
		return
	_SetProject(next)
	if not $Workspace.visible:
		OpenWorkspace()
	_OpenAvailable(0)


func _SetProject(project: ScenarioFile) -> void:
	_project = project
	_databaseEditor.SetScenarioFolder(project.folder if project != null else "")
	if project != null:
		_RememberScenario(project)


func _ShowProject(index: int) -> void:
	_activeRow = index
	var active: bool = not _Empty()
	if not active:
		$Workspace/Empty/Paper/Guide.text = "아직 맵이 없습니다.\n콘텐츠 목록에서 맵을 추가하거나 가져오세요." \
				if _project.data.contents.is_empty() else "열린 맵이 없습니다.\n목록에서 맵을 선택해 다시 열거나 제거하세요."
	_currentFolder = ""
	_list.clear()
	$Workspace/Active.visible = active
	$Workspace/Empty.visible = not active
	_content.process_mode = Node.PROCESS_MODE_INHERIT if active else Node.PROCESS_MODE_DISABLED
	_content.tools.visible = active
	_play.visible = active
	$Header/Row/ContentType.visible = active
	_column.get_node("New").text = "+ 맵 추가" if _project != null else "새로 만들기"
	_column.get_node("Open").text = "기존 맵 가져오기" if _project != null else "폴더 열기"
	_column.get_node("Hint").text = "Ctrl+S로 모두 저장" if _project != null else "목록은 에디터를 닫으면 초기화됩니다."
	_sidebar.show()
	_BuildMenu()
	if _project != null:
		for entry in _project.data.contents:
			var row: int = _list.add_item(entry.name)
			_list.set_item_tooltip(row, entry.name + "\n" + entry.path)
		if active:
			_currentFolder = _project.folder.path_join(_project.data.contents[index].path)
			_list.select(index)
			_list.ensure_current_is_visible()
		_UpdateStatus()


func _CloseProject() -> void:
	_SetProject(null)
	_column.get_node("Title").text = "콘텐츠"
	_column.get_node("Title").tooltip_text = ""
	_column.get_node("Type").text = "이번에 연 항목"
	_ShowProject(-1)
	_CreateNew()
	_ShowStart()


func _PickImport() -> void:
	_folderAction = Action.IMPORT_MAP
	_folder.title = "EDITOR_FILE_IMPORT_MAP_FOLDER"
	_folder.popup_centered()
	_folder.ok_button_text = "EDITOR_FILE_COPY_MAP"


func _ReadMap(index: int) -> String:
	var entry := _project.data.contents[index]
	if not _project.CheckPath(entry):
		return _project.errorMessage
	var folder: String = _project.folder.path_join(entry.path)
	if not _content.CheckProjectFolder(folder) or not _content.LoadContent(folder):
		return _content.errorMessage
	return ""


# 목록 자체가 유효하면 첫 맵이나 제거 후 이웃 맵의 손상이 관리를 막지 않게 한다.
func _OpenAvailable(preferred: int) -> void:
	var count: int = _project.data.contents.size()
	var firstError: String = ""
	var selected: int = -1
	for offset: int in count:
		var index: int = (preferred + offset) % count
		var error: String = _ReadMap(index)
		if error.is_empty():
			selected = index
			break
		if offset == 0:
			firstError = error
	_ShowProject(selected)
	if not firstError.is_empty():
		_ConfirmRemoval(preferred, firstError)


func _SwitchMap(index: int) -> void:
	var error: String = _ReadMap(index)
	if error.is_empty():
		_ShowProject(index)
	else:
		_ConfirmRemoval(index, error)


func _ConfirmRemoval(index: int = -1, error: String = "") -> void:
	_removeRow = _activeRow if index < 0 else index
	var entry := _project.data.contents[_removeRow]
	var reason: String = "" if error.is_empty() else "맵을 열 수 없습니다. " + error + "\n\n"
	$Remove.dialog_text = reason + "‘%s’을 목록에서 제거하시겠습니까?\n맵 폴더와 파일은 유지됩니다.\n%s" % [
			entry.name, entry.path]
	$Remove.popup_centered(Vector2i(610, 235))


func _RemoveMap() -> void:
	var removed: int = _removeRow
	_removeRow = -1
	_project.data.contents.remove_at(removed)
	if _activeRow == removed or _activeRow < 0:
		_OpenAvailable(maxi(0, mini(removed, _project.data.contents.size() - 1)))
	else:
		# 읽기에 실패한 다른 항목만 제거한다. 현재 편집본은 다시 읽지 않는다.
		_ShowProject(_activeRow - 1 if removed < _activeRow else _activeRow)


func _SaveProject(saveDatabase: bool) -> void:
	var writingMap: bool = _MapDirty()
	if writingMap:
		var error: String = ""
		if not _project.CheckPath(_project.data.contents[_activeRow]):
			error = _project.errorMessage
		elif not _content.CheckProjectFolder(_currentFolder) or not _content.SaveContent(_currentFolder) or not _content.errorMessage.is_empty():
			error = _content.errorMessage
		if not error.is_empty():
			_Cancel()
			_UpdateStatus()
			_ShowMessage("맵 저장을 확인하세요. 시나리오 저장을 중단했습니다.\n" + error)
			return
	if _project.HasChanges() and (not _project.Save() or not _project.errorMessage.is_empty()):
		_Cancel()
		_UpdateStatus()
		_ShowMessage(("맵은 저장했습니다.\n" if writingMap else "") + _project.errorMessage)
		return
	if saveDatabase:
		var error: String = _databaseEditor.SaveChanges()
		if not error.is_empty():
			_Cancel()
			_UpdateStatus()
			_ShowMessage("데이터베이스 저장에 실패했습니다.\n" + error)
			return
	_UpdateStatus()
	_Continue()
