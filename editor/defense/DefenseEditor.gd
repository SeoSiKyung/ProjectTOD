extends VBoxContainer

signal Changed
signal Imported
signal MessageRequested(message: String)
signal PlayStarted
signal PlayStopped(message: String)

const DefenseMapEditor = preload("res://editor/defense/DefenseMapEditor.gd")
const DefenseMapData = preload("res://editor/defense/DefenseMapData.gd")
const DefenseMapFile = preload("res://editor/defense/DefenseMapFile.gd")
const DefensePlaytestController = preload("res://editor/defense/DefensePlaytestController.gd")

enum Action { IMPORT = 100, BACKGROUND, MASK, REPORT }

const CONTENT_NAME: String = "디펜스 맵"
const OPEN_TITLE: String = "map.json이 있는 맵 폴더 열기"
const SAVE_TITLE: String = "저장할 맵 폴더 선택 또는 생성"

@onready var tools: HBoxContainer = $Tools
@onready var _editor: DefenseMapEditor = $DefenseMapEditor
@onready var _playtest: DefensePlaytestController = $Playtest
@onready var _imagePicker: FileDialog = $ImagePicker
@onready var _bake: BasicButton = $Tools/Bake
@onready var _busy: CanvasLayer = $Busy
@onready var _report: AcceptDialog = $BakeReport
@onready var _details: RichTextLabel = $BakeReport/Details

var errorMessage: String = ""
var _savedContents: String
var _file: DefenseMapFile
var _imageAction: Action
var _backgroundPath: String
var _worker := Thread.new()


func _ready() -> void:
	_file = DefenseMapFile.new(_editor.GetMapSize(), _editor.commandPostPlacement)
	_editor.MapChanged.connect(_Changed)
	_bake.pressed.connect(_Bake)
	tools.get_node("Navigation").pressed.connect(_ToggleNavigation)
	_playtest.Started.connect(_OnPlayStarted)
	_playtest.PlacementFailed.connect(_editor.navigationView.SetPlacementError)
	_playtest.Stopped.connect(_OnPlayStopped)
	_imagePicker.file_selected.connect(_OnImageSelected)
	_imagePicker.cancel_button_text = "취소"
	_RememberSaved()


func _exit_tree() -> void:
	if _worker.is_started():
		_worker.wait_to_finish()


func FinishEditing() -> void:
	_editor.FinishEditing()


func IsBusy() -> bool:
	return _worker.is_started() or _report.visible or _imagePicker.visible or _editor.IsDialogVisible()


func IsPlaying() -> bool:
	return _playtest.IsActive()


func StartPlaytest() -> void:
	_editor.navigationView.SetPlacementError(Vector2.INF, "")
	_playtest.Start(_editor.GetMapData(), _editor.GetMapSize())


func StopPlaytest() -> void:
	_playtest.Stop()


func _OnPlayStarted() -> void:
	_editor.process_mode = Node.PROCESS_MODE_DISABLED
	PlayStarted.emit()


func _OnPlayStopped(message: String) -> void:
	_editor.process_mode = Node.PROCESS_MODE_INHERIT
	PlayStopped.emit(message)


func CreateNew() -> void:
	_editor.SetMapData(DefenseMapData.new())
	_RememberSaved()


func LoadContent(folder: String) -> bool:
	var data: DefenseMapData = _file.Read(folder)
	errorMessage = _file.errorMessage
	if data == null:
		return false
	_editor.SetMapData(data)
	_RememberSaved()
	return true


func OverwriteTarget(folder: String) -> String:
	if not FileAccess.file_exists(folder.path_join(DefenseMapFile.FILE_NAME)):
		return ""
	return "map.json" if _editor.GetMapData().terrain == null else "map.json과 맵 이미지 및 관련 베이킹 파일"


func SaveContent(folder: String) -> bool:
	var saved: bool = _file.Write(folder, _editor.GetMapData())
	errorMessage = _file.errorMessage
	if saved:
		_RememberSaved()
	return saved


func HasUnsavedChanges() -> bool:
	var data: DefenseMapData = _editor.GetMapData()
	return _savedContents != DefenseMapFile.EditState(data) or (data.terrain != null and data.terrain.bakePending)


func _RememberSaved() -> void:
	_savedContents = DefenseMapFile.EditState(_editor.GetMapData())
	_UpdateTools()


func _UpdateTools() -> void:
	_bake.visible = _editor.GetMapData().terrain != null
	tools.get_node("Controls").text = "" if _bake.visible else "우클릭·가운데 드래그 이동   ·   휠 확대 / 축소"


func _Changed() -> void:
	Changed.emit()


func AddCreateActions(menu: PopupMenu) -> void:
	menu.add_item("외부 이미지로 새 맵 만들기…", Action.IMPORT)


func AddFileActions(menu: PopupMenu) -> void:
	menu.add_separator()
	menu.add_item("배경 교체…", Action.BACKGROUND)
	menu.add_item("Navigation 마스크 교체…", Action.MASK)
	menu.add_item("베이킹 결과 확인", Action.REPORT)
	for action: Action in [Action.BACKGROUND, Action.MASK, Action.REPORT]:
		menu.set_item_disabled(menu.get_item_index(action), _editor.GetMapData().terrain == null)


func ReplacesContent(action: int) -> bool:
	return action == Action.IMPORT


func RunAction(action: int) -> void:
	match action:
		Action.IMPORT, Action.BACKGROUND, Action.MASK:
			_ChooseImage(action as Action)
		Action.REPORT:
			_ShowReport()


func _ToggleNavigation() -> void:
	if not IsBusy() and not _playtest.IsActive():
		_editor.FinishEditing()
		_editor.navigationView.Toggle()
		tools.get_node("Navigation").textKey = "지형 닫기" if _editor.navigationView.visible else "지형 보기"


func _Bake() -> void:
	if IsBusy() or _playtest.IsActive():
		return
	_editor.FinishEditing()
	var terrain: DefenseMapData.DefenseTerrain = _editor.GetMapData().terrain
	if terrain == null:
		return
	if _worker.start(terrain.Bake) != OK:
		MessageRequested.emit("베이킹 작업을 시작할 수 없습니다.")
		return
	_busy.show()
	_editor.process_mode = Node.PROCESS_MODE_DISABLED
	while _worker.is_alive():
		await get_tree().process_frame
	var success: bool = _worker.wait_to_finish() == true
	_editor.process_mode = Node.PROCESS_MODE_INHERIT
	_busy.hide()
	_editor.RefreshTerrain()
	_Changed()
	if success:
		_ShowReport()
	else:
		MessageRequested.emit("베이킹 실패\n" + terrain.bakeError + "\n지형 보기에서 검사 항목을 선택하세요.")


func _ShowReport() -> void:
	var terrain: DefenseMapData.DefenseTerrain = _editor.GetMapData().terrain
	_details.text = terrain.Report()
	if terrain.bakePending:
		_details.text += "\n\n프로젝트를 저장하면 베이킹 결과도 함께 보관됩니다."
	_details.scroll_to_line(0)
	_report.popup_centered(Vector2i(820, 330))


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
			MessageRequested.emit(error)
			return
		var grid := DefenseDeploymentFlowController.BuildGrid(Rect2(Vector2.ZERO, data.terrain.texture.get_size()))
		data.commandPostCell = data.commandPostCell.min(grid.gridSize - Vector2i.ONE)
		_editor.SetMapData(data)
		_savedContents = ""
		_UpdateTools()
		Imported.emit()
		return
	else:
		var error: String = _editor.GetMapData().terrain.Replace(path, _imageAction == Action.MASK)
		if not error.is_empty():
			MessageRequested.emit(error)
			return
		_editor.RefreshTerrain()
	_UpdateTools()
	_Changed()
