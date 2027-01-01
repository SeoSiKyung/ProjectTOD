extends FileDialog

const ADDRESS_BAR = preload("res://editor/common/EditorFileAddressBar.tscn")
const EditorFileDialogPlaces = preload("res://editor/common/EditorFileDialogPlaces.gd")
const ACTIVE_ICON_COLORS: Array[StringName] = [
	&"icon_normal_color", &"icon_hover_color", &"icon_focus_color",
	&"icon_pressed_color", &"icon_hover_pressed_color",
]

var _nativePath: LineEdit
var _breadcrumbs: PanelContainer
var _ancestors: MenuButton
var _scroll: ScrollContainer
var _segments: HBoxContainer
var _fill: Control
var _editPath: Control
var _pathInput: LineEdit
var _pathError: Label
var _displayedPath: String
var _places: EditorFileDialogPlaces
var _back: Button
var _forward: Button
var _up: Button


func _ready() -> void:
	var content: VBoxContainer = get_vbox()
	var toolbar: HBoxContainer = content.get_child(0) as HBoxContainer
	if toolbar != null and access == ACCESS_FILESYSTEM:
		_places = EditorFileDialogPlaces.new()
		_places.Initialize(self, toolbar)
		_back = toolbar.get_child(0) as Button
		_forward = toolbar.get_child(1) as Button
		_up = toolbar.get_child(2) as Button
		# Godot 4.7의 get_line_edit()는 파일 이름 입력란을 반환한다.
		for child: Node in toolbar.get_children():
			if child is LineEdit:
				_nativePath = child
				_InstallAddressBar(toolbar)
				break
	theme_changed.connect(_ApplyToolbarColors.call_deferred)
	visibility_changed.connect(_VisibilityChanged)
	_ApplyToolbarColors.call_deferred()
	_VisibilityChanged()


func _process(_delta: float) -> void:
	if _pathInput != null and current_dir != _displayedPath:
		_RefreshBreadcrumbs()
	if _places != null:
		_places.UpdateSelection()


func _input(event: InputEvent) -> void:
	if not visible or _pathInput == null or not event is InputEventKey or not event.pressed or event.echo:
		return
	if _pathInput.visible and event.is_action_pressed("ui_cancel"):
		_ClosePathInput()
		set_input_as_handled()
	elif event.is_action_pressed("ui_filedialog_focus_path") or (event.alt_pressed and event.keycode == KEY_D):
		_OpenPathInput()
		set_input_as_handled()


func _InstallAddressBar(toolbar: HBoxContainer) -> void:
	var address: Control = ADDRESS_BAR.instantiate()
	toolbar.add_child(address)
	toolbar.move_child(address, _nativePath.get_index())
	_nativePath.hide()
	_breadcrumbs = address.get_node("%Breadcrumbs")
	_ancestors = address.get_node("%Ancestors")
	_ancestors.get_popup().index_pressed.connect(_SelectAncestor.call_deferred)
	_scroll = address.get_node("%Scroll")
	_scroll.get_h_scroll_bar().changed.connect(_ShowPathTail.call_deferred)
	_segments = address.get_node("%Segments")
	_fill = address.get_node("%Fill")
	_editPath = address.get_node("%EditPath")
	_pathInput = address.get_node("%PathInput")
	_pathInput.structured_text_bidi_override = TextServer.STRUCTURED_TEXT_FILE
	_fill.gui_input.connect(_OnAddressSpaceClicked)
	_editPath.gui_input.connect(_OnAddressSpaceClicked)
	_pathInput.text_submitted.connect(_Navigate)
	_pathInput.focus_exited.connect(_ClosePathInput)
	_pathError = Label.new()
	_pathError.theme_type_variation = &"EditorError"
	_pathError.text = "EDITOR_FILE_INVALID_PATH"
	_pathError.hide()
	get_vbox().add_child(_pathError)
	get_vbox().move_child(_pathError, 1)
	_pathInput.text_changed.connect(func(_value: String) -> void: _pathError.hide())


func _VisibilityChanged() -> void:
	set_process(visible and (_pathInput != null or _places != null))
	if _pathInput == null:
		return
	_ClosePathInput()
	if visible:
		_RefreshBreadcrumbs()


func _RefreshBreadcrumbs() -> void:
	_displayedPath = current_dir
	_breadcrumbs.tooltip_text = _DisplayPath()
	_ancestors.get_popup().clear()
	for child: Node in _segments.get_children():
		if child != _fill:
			_segments.remove_child(child)
			child.queue_free()

	var normalized: String = current_dir.replace("\\", "/")
	var parts: PackedStringArray = normalized.split("/", false)
	var path: String = "/"
	var first: int = 0
	if normalized.begins_with("//") and parts.size() >= 2:
		path = "//%s/%s" % [parts[0], parts[1]]
		first = 2
	elif not parts.is_empty() and parts[0].ends_with(":"):
		path = parts[0] + "/"
		first = 1

	# 드라이브 선택기가 보이는 일반 Windows 경로는 폴더 이름부터 표시한다.
	if first != 1 or first == parts.size():
		_AddCrumb(path, path)
	for index: int in range(first, parts.size()):
		path = path.path_join(parts[index])
		_AddCrumb(parts[index], path)
	_segments.move_child(_fill, -1)
	_ShowPathTail.call_deferred()


func _ShowPathTail() -> void:
	var row: HBoxContainer = _scroll.get_parent()
	var available: float = row.size.x - _editPath.get_combined_minimum_size().x - row.get_theme_constant("separation")
	_ancestors.visible = _segments.get_combined_minimum_size().x > available
	var bar: HScrollBar = _scroll.get_h_scroll_bar()
	_scroll.scroll_horizontal = ceili(bar.max_value - bar.page)


func _AddCrumb(title: String, path: String) -> void:
	if _segments.get_child_count() > 1:
		var separator: Label = Label.new()
		separator.text = "›"
		separator.theme_type_variation = &"EditorMuted"
		_segments.add_child(separator)
	var crumb: LinkButton = LinkButton.new()
	crumb.text = title
	crumb.tooltip_text = path
	crumb.theme_type_variation = &"EditorPathSegment"
	crumb.underline = LinkButton.UNDERLINE_MODE_ON_HOVER
	crumb.pressed.connect(_Navigate.bind(path))
	_segments.add_child(crumb)
	var menu: PopupMenu = _ancestors.get_popup()
	menu.add_item(title)
	menu.set_item_metadata(menu.item_count - 1, path)


func _SelectAncestor(index: int) -> void:
	_Navigate(_ancestors.get_popup().get_item_metadata(index))


func _OnAddressSpaceClicked(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		_OpenPathInput()
		set_input_as_handled()


func _OpenPathInput() -> void:
	if not _pathInput.visible:
		_pathInput.text = _DisplayPath()
		_breadcrumbs.hide()
		_pathInput.show()
	_pathInput.grab_focus()
	_pathInput.select_all()


func _ClosePathInput() -> void:
	_pathInput.hide()
	_breadcrumbs.show()
	_pathError.hide()


func _DisplayPath() -> String:
	return current_dir.replace("/", "\\") if OS.get_name() == "Windows" else current_dir


func _Navigate(value: String) -> void:
	var path: String = value.strip_edges().trim_prefix("\"").trim_suffix("\"").replace("\\", "/")
	if path.is_empty():
		_pathError.show()
		return
	if OS.get_name() == "Windows" and path.length() == 2 and path.ends_with(":"):
		path += "/"
	if path.is_relative_path():
		path = current_dir.path_join(path)
	if not DirAccess.dir_exists_absolute(path):
		_pathError.show()
		return
	# 기본 FileDialog의 이동 기록과 파일 선택 초기화 동작을 사용한다.
	_nativePath.text_submitted.emit(path)
	_ClosePathInput()
	_RefreshBreadcrumbs()


func _ApplyToolbarColors() -> void:
	if _places != null:
		_places.UpdateTheme()
	var active: Color = get_theme_color("toolbar_icon_color", "FileDialog")
	var inactive: Color = get_theme_color("toolbar_icon_disabled_color", "FileDialog")
	for button: Button in get_vbox().find_children("*", "Button", true, false):
		if button.icon == null:
			continue
		var iconColor: Color = active
		var disabledColor: Color = inactive
		if button == _back or button == _forward:
			button.theme_type_variation = &"EditorFileHistoryButton"
			iconColor = get_theme_color("history_icon_color", "FileDialog")
			disabledColor = get_theme_color("history_icon_disabled_color", "FileDialog")
		elif button == _up:
			button.theme_type_variation = &"EditorFileUpButton"
			iconColor = get_theme_color("up_icon_color", "FileDialog")
		button.begin_bulk_theme_override()
		for key: StringName in ACTIVE_ICON_COLORS:
			button.add_theme_color_override(key, iconColor)
		button.add_theme_color_override("icon_disabled_color", disabledColor)
		button.end_bulk_theme_override()
