extends Control

var _queuedPointerEvents: Array[InputEventMouse] = []
var _replayingPointer: bool = false


func _input(event: InputEvent) -> void:
	var pointer: InputEventMouse = event as InputEventMouse
	if _replayingPointer or pointer == null:
		return

	var viewport: Viewport = get_viewport()
	if not _queuedPointerEvents.is_empty():
		_queuedPointerEvents.append(pointer)
		viewport.set_input_as_handled()
		return

	if not is_visible_in_tree() or not has_focus() or not get("editable"):
		return

	var click: InputEventMouseButton = pointer as InputEventMouseButton
	if click == null or not click.pressed:
		return
	if click.button_index != MOUSE_BUTTON_LEFT and click.button_index != MOUSE_BUTTON_RIGHT:
		return

	if OS.get_name() == "Windows" and DisplayServer.has_feature(DisplayServer.FEATURE_IME):
		viewport.set_input_as_handled()
		_queuedPointerEvents.append(click)
		_FinishWindowsInput(viewport)
	elif call("has_ime_text"):
		_CommitIme("")


func _FinishWindowsInput(viewport: Viewport) -> void:
	var oldText: String = get("text")
	var nativeComposition: String = DisplayServer.ime_get_text()
	if not nativeComposition.is_empty():
		get_window().set_ime_active(false)

	# 클릭 뒤에 전달되는 Windows의 확정 문자를 기존 입력란에서 먼저 받는다.
	await get_tree().process_frame
	await get_tree().process_frame
	if has_focus() and is_visible_in_tree():
		if oldText == get("text"):
			_CommitIme(nativeComposition)
		elif call("has_ime_text"):
			call("cancel_ime")

	var pendingEvents: Array[InputEventMouse] = _queuedPointerEvents
	_queuedPointerEvents = []
	_replayingPointer = true
	for pointer: InputEventMouse in pendingEvents:
		viewport.push_input(pointer, true)
	_replayingPointer = false


func _CommitIme(nativeComposition: String) -> void:
	var oldText: String = get("text")
	if call("has_ime_text"):
		call("apply_ime")
	elif not nativeComposition.is_empty():
		call("insert_text_at_caret", nativeComposition)

	var newText: String = get("text")
	if oldText != newText:
		if is_class("LineEdit"):
			emit_signal("text_changed", newText)
		else:
			emit_signal("text_changed")
