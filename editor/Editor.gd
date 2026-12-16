extends VBoxContainer

const DefenseMapEditor = preload("res://editor/defense/DefenseMapEditor.gd")
const DefenseMapData = preload("res://editor/defense/DefenseMapData.gd")
const DefenseMapFile = preload("res://editor/defense/DefenseMapFile.gd")
const DefensePlaytestController = preload("res://editor/defense/DefensePlaytestController.gd")

enum Action { NONE, NEW, OPEN, SAVE, SAVE_AS, QUIT, IMPORT, BACKGROUND, MASK, REPORT }

@onready var _editor: DefenseMapEditor = $DefenseMapEditor
@onready var _play: BasicButton = $Header/Row/Play
@onready var _playtest: DefensePlaytestController = $Playtest
@onready var _fileButton: BasicButton = $Header/Row/File
@onready var _nameLabel: Label = $Header/Row/ProjectName
@onready var _menu: PopupMenu = $FileMenu
@onready var _folder: FileDialog = $Folder
@onready var _imagePicker: FileDialog = $ImagePicker
@onready var _bake: BasicButton = $Header/Row/Bake
@onready var _busy: CanvasLayer = $Busy
@onready var _report: AcceptDialog = $BakeReport
@onready var _details: RichTextLabel = $BakeReport/Details
@onready var _unsaved: ConfirmationDialog = $Unsaved
@onready var _overwrite: ConfirmationDialog = $Overwrite
@onready var _message: AcceptDialog = $Message

var _file: DefenseMapFile
var _imageAction: Action
var _backgroundPath: String
var _worker := Thread.new()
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
	_bake.pressed.connect(_Bake)
	$Header/Row/Navigation.pressed.connect(_ToggleNavigation)
	_playtest.Started.connect(_OnPlayStarted)
	_playtest.PlacementFailed.connect(_editor.navigationView.SetPlacementError)
	_playtest.Stopped.connect(_OnPlayStopped)
	_SetCurrentFolder("")
	_fileButton.pressed.connect(_ShowMenu)
	_menu.add_item("새로 만들기", Action.NEW, KEY_MASK_CTRL | KEY_N)
	_menu.add_item("외부 이미지로 새 맵 만들기…", Action.IMPORT)
	_menu.add_item("열기", Action.OPEN, KEY_MASK_CTRL | KEY_O)
	_menu.add_separator()
	_menu.add_item("저장", Action.SAVE, KEY_MASK_CTRL | KEY_S)
	_menu.add_item("다른 이름으로 저장", Action.SAVE_AS, KEY_MASK_CTRL | KEY_MASK_SHIFT | KEY_S)
	_menu.add_separator()
	_menu.add_item("배경 교체…", Action.BACKGROUND)
	_menu.add_item("Navigation 마스크 교체…", Action.MASK)
	_menu.add_item("베이킹 결과 확인", Action.REPORT)
	_imagePicker.file_selected.connect(_OnImageSelected)
	_imagePicker.cancel_button_text = "취소"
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
	if _worker.is_started():
		_worker.wait_to_finish()
	get_tree().auto_accept_quit = _previousAutoQuit


func _Play() -> void:
	if _DialogVisible() or _playtest.IsActive():
		return
	_editor.FinishEditing()
	_editor.navigationView.SetPlacementError(Vector2.INF, "")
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


func _ToggleNavigation() -> void:
	if not _DialogVisible() and not _playtest.IsActive():
		_editor.FinishEditing()
		_editor.navigationView.Toggle()
		$Header/Row/Navigation.textKey = "지형 닫기" if _editor.navigationView.visible else "지형 보기"


func _Bake() -> void:
	if _DialogVisible() or _playtest.IsActive():
		return
	_editor.FinishEditing()
	var terrain: DefenseMapData.DefenseTerrain = _editor.GetMapData().terrain
	if terrain == null:
		return
	if _worker.start(terrain.Bake) != OK:
		_ShowMessage("베이킹 작업을 시작할 수 없습니다.")
		return
	_busy.show()
	_editor.process_mode = Node.PROCESS_MODE_DISABLED
	while _worker.is_alive():
		await get_tree().process_frame
	var success: bool = _worker.wait_to_finish() == true
	_editor.process_mode = Node.PROCESS_MODE_INHERIT
	_busy.hide()
	_editor.RefreshTerrain()
	_UpdateStatus()
	if success:
		_ShowReport()
	else:
		_ShowMessage("베이킹 실패\n" + terrain.bakeError + "\n지형 보기에서 검사 항목을 선택하세요.")


func _ShowReport() -> void:
	var terrain: DefenseMapData.DefenseTerrain = _editor.GetMapData().terrain
	_details.text = terrain.Report()
	if terrain.bakePending:
		_details.text += "\n\n프로젝트를 저장하면 베이킹 결과도 함께 보관됩니다."
	_details.scroll_to_line(0)
	_report.popup_centered(Vector2i(820, 330))


func _ShowMenu() -> void:
	for action: Action in [Action.BACKGROUND, Action.MASK, Action.REPORT]:
		_menu.set_item_disabled(_menu.get_item_index(action), _editor.GetMapData().terrain == null)
	var rect: Rect2 = _fileButton.get_global_rect()
	_menu.popup(Rect2i(Vector2i(rect.position.x, rect.end.y + 6), Vector2i(360, 0)))


func _DialogVisible() -> bool:
	return _busy.visible or _report.visible or _imagePicker.visible or _folder.visible \
		or _unsaved.visible or _overwrite.visible or _message.visible or _editor.IsDialogVisible()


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
		Action.REPORT:
			_ShowReport()
		Action.SAVE:
			_Save()
		Action.SAVE_AS:
			_ChooseFolder(true)
		Action.BACKGROUND, Action.MASK:
			_ChooseImage(action)
		Action.NEW, Action.OPEN, Action.QUIT, Action.IMPORT:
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
		Action.IMPORT:
			_ChooseImage(action)
		Action.NEW:
			_editor.SetMapData(DefenseMapData.new())
			_SetCurrentFolder("")
		Action.OPEN:
			_ChooseFolder(false)
		Action.QUIT:
			get_tree().quit()


func _ChooseImage(action: Action) -> void:
	_imageAction = action
	_backgroundPath = ""
	_ShowImagePicker(action == Action.MASK)


func _ShowImagePicker(mask: bool) -> void:
	_imagePicker.title = "Navigation 마스크 선택 · 흰색 통로 / 검정 장애물 / 빨강 Portal" if mask else "맵 배경 선택 · 가로와 세로는 128의 배수"
	_imagePicker.filters = PackedStringArray(["*.png ; PNG"] if mask else ["*.png,*.jpg,*.jpeg ; PNG, JPG"])
	_imagePicker.current_file = ""
	_imagePicker.popup_centered()


func _OnImageSelected(path: String) -> void:
	if _imageAction == Action.IMPORT:
		if _backgroundPath.is_empty():
			_backgroundPath = path
			_ShowImagePicker.call_deferred(true)
			return
		var data := DefenseMapData.new()
		data.terrain = DefenseMapData.DefenseTerrain.new()
		var error: String = data.terrain.Import(_backgroundPath, path)
		if not error.is_empty():
			_ShowMessage(error)
			return
		var grid := DefenseDeploymentFlowController.BuildGrid(Rect2(Vector2.ZERO, data.terrain.texture.get_size()))
		data.commandPostCell = data.commandPostCell.min(grid.gridSize - Vector2i.ONE)
		_editor.SetMapData(data)
		_currentFolder = ""
		_savedContents = ""
	else:
		var error: String = _editor.GetMapData().terrain.Replace(path, _imageAction == Action.MASK)
		if not error.is_empty():
			_ShowMessage(error)
			return
		_editor.RefreshTerrain()
	_UpdateStatus()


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
			var files: String = "map.json" if _editor.GetMapData().terrain == null else "map.json과 맵 이미지 및 관련 베이킹 파일"
			_overwrite.dialog_text = "선택한 폴더의 %s을 덮어쓰시겠습니까?\n" % files + folder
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
	_savedContents = DefenseMapFile.EditState(_editor.GetMapData())
	_UpdateStatus()


func _UpdateStatus() -> void:
	var data: DefenseMapData = _editor.GetMapData()
	_bake.visible = data.terrain != null
	$Header/Row/Controls.text = "" if _bake.visible else "우클릭·가운데 드래그 이동   ·   휠 확대 / 축소"
	_dirty = _savedContents != DefenseMapFile.EditState(data) or (data.terrain != null and data.terrain.bakePending)
	var title: String = "제목 없음" if _currentFolder.is_empty() else _currentFolder.get_file()
	_nameLabel.text = ("* " if _dirty else "") + title
	_nameLabel.tooltip_text = _currentFolder
