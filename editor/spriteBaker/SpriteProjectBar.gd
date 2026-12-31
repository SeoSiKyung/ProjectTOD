extends HBoxContainer

const Baker = preload("res://editor/spriteBaker/SpriteBaker.gd")
const Project = preload("res://editor/spriteBaker/SpriteBakerProject.gd")

enum Action { NONE, NEW, OPEN, QUIT }

var path: String
var _editor: Baker
var _file: Project = Project.new()
var _saved: Dictionary
var _pending: Action = Action.NONE
var _waiting: Dictionary
var _opening: String
var _missing: Array[Dictionary]
var _changedLinks: bool
var _changedPending: bool
var _elapsed: float
var _ownsQuit: bool
var _previousQuit: bool
var _afterJob: Action = Action.NONE
var _digest: String
var _conflictPath: String
var _conflictDigest: String


func Initialize(editor: Baker) -> void:
	_editor = editor
	$New.pressed.connect(Request.bind(Action.NEW))
	$Open.pressed.connect(Request.bind(Action.OPEN))
	$Save.pressed.connect(Save.bind(false))
	$SaveAs.pressed.connect(Save.bind(true))
	$Files.file_selected.connect(_Selected)
	$Files.canceled.connect(_Cancel)
	$Confirm.add_button("저장 안 함", true, "discard")
	$Confirm.custom_action.connect(_Discard)
	$Confirm.confirmed.connect(Save.bind(false))
	$Confirm.canceled.connect(_Cancel)
	$Conflict.add_button("다시 열기", true, "reload")
	$Conflict.add_button("다른 이름으로 저장", true, "copy")
	$Conflict.custom_action.connect(_ResolveConflict)
	$Conflict.confirmed.connect(_Overwrite)
	$Conflict.canceled.connect(_Cancel)
	$Missing.confirmed.connect(_Locate)
	$Missing.canceled.connect(_Cancel)
	$Missing/Body/List.item_selected.connect(_Describe)
	$Missing/Body/List.item_activated.connect(_Locate.unbind(1))
	$Missing/Locate.file_selected.connect(Relink)
	_MarkSaved()
	_AcquireQuit.call_deferred()


func _AcquireQuit() -> void:
	if is_inside_tree() and get_tree().current_scene == _editor and not _ownsQuit:
		_previousQuit = get_tree().auto_accept_quit
		get_tree().auto_accept_quit = false
		_ownsQuit = true


func _exit_tree() -> void:
	if _ownsQuit:
		get_tree().auto_accept_quit = _previousQuit


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST and _ownsQuit:
		Request(Action.QUIT)


func _shortcut_input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed or event.echo or not event.ctrl_pressed:
		return
	if event.keycode in [KEY_N, KEY_O, KEY_S]:
		var focus: Control = get_viewport().gui_get_focus_owner()
		if focus is LineEdit and focus.get_parent() is SpinBox:
			focus.get_parent().apply()
	match event.keycode:
		KEY_N: Request(Action.NEW)
		KEY_O: Request(Action.OPEN)
		KEY_S: Save(event.shift_pressed)
		_: return
	get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	var busy: bool = _editor.ProjectBusy()
	for button: Button in [$Save, $SaveAs]:
		button.disabled = busy
	if busy:
		return
	if _afterJob != Action.NONE:
		var action: Action = _afterJob
		_afterJob = Action.NONE
		Request(action)
		return
	_elapsed += delta
	if _elapsed >= 0.3:
		_elapsed = 0
		_Title()


func _Snapshot() -> Dictionary:
	var state: Dictionary = _editor.CaptureProject()
	state.erase("seconds")
	state.erase("playing")
	state.erase("selection")
	return state


func Dirty() -> bool:
	return _changedLinks or _Snapshot() != _saved


func _MarkSaved() -> void:
	_changedLinks = false
	_saved = _Snapshot()
	_Title()


func _Title() -> void:
	var dirty: bool = Dirty()
	var title: String = "새 프로젝트" if path.is_empty() else path.get_file()
	$Title.text = ("* " if dirty else "") + title
	$Title.tooltip_text = path
	$State.text = "변경사항 있음" if dirty else ("저장됨" if not path.is_empty() else "")


func _Cancel() -> void:
	if not _missing.is_empty():
		_editor._status.text = "프로젝트 열기를 취소했습니다."
	_pending = Action.NONE
	_waiting = {}
	_missing.clear()


func Request(action: Action) -> void:
	if _editor.ProjectBusy():
		if _afterJob == Action.NONE or action == Action.QUIT:
			_afterJob = action
		_editor.CancelJobs()
		return
	if $Files.visible or $Confirm.visible or $Missing.visible or $Conflict.visible or _editor.is_queued_for_deletion():
		return
	_pending = action
	if Dirty():
		_Title()
		$Confirm.dialog_text = "%s의 변경사항을 저장할까요?" % ("새 프로젝트" if path.is_empty() else path.get_file())
		$Confirm.popup_centered()
	else:
		_Continue()


func _Discard(_action: StringName) -> void:
	$Confirm.hide()
	_Continue()


func _Continue() -> void:
	var action: Action = _pending
	_pending = Action.NONE
	match action:
		Action.NEW: _Replace({}, "", false)
		Action.OPEN:
			$Files.file_mode = FileDialog.FILE_MODE_OPEN_FILE
			$Files.title = "프로젝트 열기"
			$Files.popup_centered_clamped()
		Action.QUIT: get_tree().quit()


func Save(asNew: bool) -> void:
	if _editor.ProjectBusy() or _editor.is_queued_for_deletion() or $Conflict.visible:
		return
	if asNew or path.is_empty():
		$Files.file_mode = FileDialog.FILE_MODE_SAVE_FILE
		$Files.title = "프로젝트 저장"
		$Files.current_file = "새 프로젝트.todbaker" if path.is_empty() else path.get_file()
		$Files.popup_centered_clamped()
	else:
		SaveTo(path)


func _Selected(filePath: String) -> void:
	if $Files.file_mode == FileDialog.FILE_MODE_OPEN_FILE:
		Open(filePath)
	else:
		SaveTo(filePath if filePath.get_extension().to_lower() == "todbaker" else filePath + ".todbaker")


func _ResolveConflict(choice: StringName) -> void:
	$Conflict.hide()
	if choice == &"reload":
		_Cancel()
		Open(_conflictPath)
	elif choice == &"copy":
		Save(true)


func _Overwrite() -> void:
	_SaveVersion(_conflictPath, _conflictDigest)


func SaveTo(filePath: String) -> bool:
	return _SaveVersion(filePath, _digest if filePath == path else "")


func _SaveVersion(filePath: String, expected: String) -> bool:
	if _editor.ProjectBusy() or _editor.is_queued_for_deletion():
		return false
	if not _file.Write(filePath, _editor.CaptureProject(), expected):
		if _file.conflict:
			_conflictPath = filePath
			_conflictDigest = FileAccess.get_sha256(filePath) if FileAccess.file_exists(filePath) else ""
			$Conflict.dialog_text = "파일이 변경·삭제되었거나 이미 존재합니다.\n다시 열면 현재 편집 내용이 사라집니다.\n" + filePath
			$Conflict.popup_centered()
			return false
		_Cancel()
		return _editor._Fail(_file.errorMessage)
	path = filePath
	_digest = _file.digest
	_MarkSaved()
	_editor._status.text = "프로젝트 저장 완료 · " + path
	_Continue()
	return true


func Open(filePath: String) -> void:
	if _editor.ProjectBusy() or _editor.is_queued_for_deletion():
		return
	_waiting = _file.Read(filePath)
	if _waiting.is_empty():
		_editor._Fail(_file.errorMessage)
		return
	_opening = filePath
	_changedPending = false
	_CheckFiles()


func _CheckFiles() -> void:
	_missing = Project.Missing(_waiting)
	if _missing.is_empty():
		$Missing.hide()
		_Replace(_waiting, _opening, _changedPending)
		_Cancel()
		return
	_editor._status.text = "원본 파일 재연결 대기 · %d개" % _missing.size()
	var list: ItemList = $Missing/Body/List
	list.clear()
	for missing: Dictionary in _missing:
		list.add_item("%s   ·   %s" % [missing.path.get_file(), missing.path.get_base_dir()])
	list.select(0)
	_Describe(0)
	if not $Missing.visible:
		$Missing.popup_centered_clamped()


func _Describe(index: int) -> void:
	$Missing/Body/Path.text = _missing[index].path
	$Missing/Body/Path.tooltip_text = _missing[index].path


func _Locate() -> void:
	var index: int = $Missing/Body/List.get_selected_items()[0]
	var row: Dictionary = _missing[index]
	var dialog: FileDialog = $Missing/Locate
	dialog.clear_filters()
	if row.uri.is_empty():
		dialog.add_filter("*.glb,*.gltf", "glTF 2.0")
	dialog.current_file = row.path.get_file()
	dialog.popup_centered_clamped()


func Relink(newPath: String) -> void:
	var index: int = $Missing/Body/List.get_selected_items()[0]
	var original: String = _missing[index].path
	for row: Dictionary in _missing:
		if row.path != original:
			continue
		if row.uri.is_empty():
			row.asset.path = newPath
			# 동반 파일을 찾지 못하면 다음 검사에서 별도로 재연결한다.
			row.asset.links.clear()
		else:
			row.asset.links[row.uri] = newPath
	_changedPending = true
	_CheckFiles()


func _Replace(state: Dictionary, nextPath: String, relinked: bool) -> void:
	if _editor.ProjectBusy() or _editor.is_queued_for_deletion():
		return
	# 기존 씬의 재생 상태와 리소스는 후보가 완전히 복원될 때까지 건드리지 않는다.
	var scene: PackedScene = load(_editor.scene_file_path)
	var candidate: Baker = scene.instantiate()
	var parent: Node = _editor.get_parent()
	parent.add_child(candidate)
	if not state.is_empty() and not candidate.RestoreProject(state):
		_editor._Fail("프로젝트 열기 실패 · " + candidate._status.text)
		candidate.queue_free()
		return
	var bar: HBoxContainer = candidate.get_node("ProjectBar")
	bar.path = nextPath
	bar._digest = _file.digest if not nextPath.is_empty() else ""
	bar._MarkSaved()
	bar._changedLinks = relinked
	bar._Title()
	if not nextPath.is_empty():
		candidate._status.text = "프로젝트 복원 완료 · " + nextPath
	if get_tree().current_scene == _editor:
		get_tree().current_scene = candidate
		bar._ownsQuit = _ownsQuit
		bar._previousQuit = _previousQuit
		_ownsQuit = false
	_editor.ClearResults()
	_editor.hide()
	_editor.queue_free()
