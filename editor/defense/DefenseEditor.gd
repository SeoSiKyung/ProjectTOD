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

const Terrain = DefenseMapData.DefenseTerrain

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
var _savedFolder: String
var _savedFiles: Dictionary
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


func GetMapEditor() -> DefenseMapEditor:
	return _editor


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
	_RememberSaved(folder)
	return true


# 프로젝트 안에서 실제로 접근하는 고정 파일과 중간 폴더 모두 검사한다.
func CheckProjectFolder(folder: String) -> bool:
	errorMessage = "맵 폴더가 없거나 외부 링크가 포함되어 있습니다.\n" + folder
	var dir := DirAccess.open(folder)
	if dir == null or not dir.file_exists(DefenseMapFile.FILE_NAME):
		errorMessage = "map.json이 있는 맵 폴더가 필요합니다.\n" + folder
		return false
	for name: String in [DefenseMapFile.FILE_NAME, Terrain.BACKGROUND, Terrain.MASK, "baked"]:
		if dir.is_link(name):
			return false
	if dir.dir_exists("baked"):
		var baked := DirAccess.open(folder.path_join("baked"))
		if baked == null or baked.is_link(Terrain.RESOURCE.get_file()) or baked.is_link(Terrain.META.get_file()):
			return false
	errorMessage = ""
	return true


func PrepareProjectMap(source: String, target: String) -> bool:
	var files: Array[String] = [DefenseMapFile.FILE_NAME]
	if not source.is_empty():
		if not CheckProjectFolder(source):
			return false
		var data: DefenseMapData = _file.Read(source)
		if data == null:
			errorMessage = _file.errorMessage
			return false
		if data.terrain != null:
			files.append_array([Terrain.BACKGROUND, Terrain.MASK])
			if data.terrain.navigation != null:
				files.append_array([Terrain.RESOURCE, Terrain.META])
	if DirAccess.make_dir_absolute(target) != OK:
		errorMessage = "새 맵 폴더를 생성할 수 없습니다.\n" + target
		return false
	if source.is_empty():
		if not _file.Write(target, DefenseMapData.new()):
			errorMessage = _file.errorMessage
			return false
	else:
		if Terrain.RESOURCE in files and DirAccess.make_dir_absolute(target.path_join("baked")) != OK:
			errorMessage = "베이킹 폴더를 생성할 수 없습니다."
			return false
		for name: String in files:
			var original: String = source.path_join(name)
			var copy: String = target.path_join(name)
			if DirAccess.copy_absolute(original, copy) != OK or FileAccess.get_sha256(original) != FileAccess.get_sha256(copy):
				errorMessage = "맵 파일을 복사할 수 없습니다. " + name
				return false
	var verified: DefenseMapData = _file.Read(target)
	if verified == null or (Terrain.RESOURCE in files and (verified.terrain == null or verified.terrain.navigation == null)):
		errorMessage = "복사한 맵을 검증할 수 없습니다. " + _file.errorMessage
		return false
	_editor.SetMapData(verified)
	_RememberSaved(target)
	return true


func OverwriteTarget(folder: String) -> String:
	if not FileAccess.file_exists(folder.path_join(DefenseMapFile.FILE_NAME)):
		return ""
	return "map.json" if _editor.GetMapData().terrain == null else "map.json과 맵 이미지 및 관련 베이킹 파일"


func SaveContent(folder: String) -> bool:
	var data: DefenseMapData = _editor.GetMapData()
	var same: bool = folder == _savedFolder
	if OS.get_name() == "Windows":
		same = folder.nocasecmp_to(_savedFolder) == 0
	if same and _savedFiles.is_empty():
		errorMessage = "맵 파일 상태를 확인할 수 없습니다. 다른 폴더에 저장하세요."
		return false
	if not same and data.terrain != null and data.terrain.navigation != null:
		for name: String in [Terrain.RESOURCE, Terrain.META]:
			if FileAccess.file_exists(folder.path_join(name)):
				errorMessage = "기존 베이킹 파일을 보호하려면 빈 폴더에 저장하세요.\n" + folder.path_join(name)
				return false
	var saved: bool = _file.Write(folder, data, _savedFiles if same else {})
	errorMessage = _file.errorMessage
	if saved:
		_RememberSaved(folder)
	return saved


func HasUnsavedChanges() -> bool:
	var data: DefenseMapData = _editor.GetMapData()
	return _savedContents != DefenseMapFile.EditState(data) or (data.terrain != null and data.terrain.bakePending)


func _RememberSaved(folder: String = "") -> void:
	_savedFolder = folder
	_savedFiles = {} if folder.is_empty() else DefenseMapFile.FileState(folder, _editor.GetMapData().terrain != null)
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
		_savedFolder = ""
		_savedFiles = {}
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
