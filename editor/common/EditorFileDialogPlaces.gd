extends RefCounted

const SETTINGS_SECTION: String = "file_dialog"

static var _loaded: bool
static var _savedFavorites: PackedStringArray
static var _savedRecents: PackedStringArray

var _dialog: FileDialog
var _favorites: ItemList
var _recents: ItemList
var _favoriteToggle: Button
var _favoriteOrder: Array[Button] = []
var _removeFavorite: Button
var _removeRecent: Button


func Initialize(dialog: FileDialog, toolbar: HBoxContainer) -> void:
	_dialog = dialog
	_LoadPlaces()
	_dialog.visibility_changed.connect(_SavePlaces.call_deferred)

	# Godot 4.7 FileDialog의 왼쪽 분할 영역에는 즐겨찾기와 최근 폴더 목록이 있다.
	var content: VBoxContainer = dialog.get_vbox()
	var body: HSplitContainer = content.get_child(1) as HSplitContainer
	if body == null or not body.get_child(0) is VSplitContainer:
		return
	var places: VSplitContainer = body.get_child(0)
	var favoriteBox: VBoxContainer = places.get_child(0) as VBoxContainer
	var recentBox: VBoxContainer = places.get_child(1) as VBoxContainer
	if favoriteBox == null or recentBox == null:
		return
	var favoriteHeader: HBoxContainer = favoriteBox.get_child(0) as HBoxContainer
	var recentTitle: Label = recentBox.get_child(0) as Label
	_favorites = favoriteBox.get_child(1) as ItemList
	_recents = recentBox.get_child(1) as ItemList
	if favoriteHeader == null or recentTitle == null or _favorites == null or _recents == null:
		return

	for child: Node in favoriteHeader.get_children():
		if child is Button:
			_favoriteOrder.append(child)
			child.pressed.connect(_SavePlaces)
	_removeFavorite = _AddRemoveButton(favoriteHeader, "EDITOR_FILE_REMOVE_FAVORITE", true)

	var recentHeader: HBoxContainer = HBoxContainer.new()
	recentBox.add_child(recentHeader)
	recentBox.move_child(recentHeader, 0)
	recentTitle.reparent(recentHeader, false)
	recentTitle.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_removeRecent = _AddRemoveButton(recentHeader, "EDITOR_FILE_REMOVE_RECENT", false)
	_ConnectFavoriteToggle.call_deferred(toolbar)


func UpdateSelection() -> void:
	if _removeFavorite != null:
		_removeFavorite.disabled = _favorites.get_selected_items().is_empty()
	if _removeRecent != null:
		_removeRecent.disabled = _recents.get_selected_items().is_empty()


func UpdateTheme() -> void:
	var icon: Texture2D = _dialog.get_theme_icon("close", "Window")
	for button: Button in [_removeFavorite, _removeRecent]:
		if button != null:
			button.icon = icon


func _AddRemoveButton(header: HBoxContainer, label: String, isFavorite: bool) -> Button:
	var button: Button = Button.new()
	button.name = "RemoveFavorite" if isFavorite else "RemoveRecent"
	button.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	button.vertical_icon_alignment = VERTICAL_ALIGNMENT_CENTER
	button.accessibility_name = label
	button.tooltip_text = label
	button.disabled = true
	button.pressed.connect(_RemovePlace.bind(isFavorite))
	header.add_child(button)
	return button


func _ConnectFavoriteToggle(toolbar: HBoxContainer) -> void:
	var favoriteIcon: Texture2D = _dialog.get_theme_icon("favorite", "FileDialog")
	for button: Button in toolbar.find_children("*", "Button", true, false):
		if button.icon == favoriteIcon:
			_favoriteToggle = button
			_favoriteToggle.pressed.connect(_SavePlaces)
			return


func _RemovePlace(isFavorite: bool) -> void:
	var list: ItemList = _favorites if isFavorite else _recents
	var selected: PackedInt32Array = list.get_selected_items()
	if selected.is_empty():
		return
	var paths: PackedStringArray = FileDialog.get_favorite_list() if isFavorite else FileDialog.get_recent_list()
	var index: int = paths.find(list.get_item_metadata(selected[0]))
	if index < 0:
		return
	paths.remove_at(index)
	list.remove_item(selected[0])
	list.deselect_all()
	if isFavorite:
		FileDialog.set_favorite_list(paths)
		if _favoriteToggle != null:
			_favoriteToggle.set_pressed_no_signal(paths.has(_dialog.current_dir.trim_suffix("/") + "/"))
		for button: Button in _favoriteOrder:
			button.disabled = true
	else:
		FileDialog.set_recent_list(paths)
	UpdateSelection()
	_SavePlaces()


static func _LoadPlaces() -> void:
	if _loaded:
		return
	_loaded = true
	var settings: ConfigFile = ConfigFile.new()
	if settings.load(EditorTheme.SETTINGS_PATH) == OK:
		var favorites: Variant = settings.get_value(SETTINGS_SECTION, "favorites", FileDialog.get_favorite_list())
		var recents: Variant = settings.get_value(SETTINGS_SECTION, "recents", FileDialog.get_recent_list())
		if favorites is PackedStringArray:
			FileDialog.set_favorite_list(favorites)
		if recents is PackedStringArray:
			FileDialog.set_recent_list(recents)
	_savedFavorites = FileDialog.get_favorite_list()
	_savedRecents = FileDialog.get_recent_list()


static func _SavePlaces() -> void:
	var favorites: PackedStringArray = FileDialog.get_favorite_list()
	var recents: PackedStringArray = FileDialog.get_recent_list()
	if favorites == _savedFavorites and recents == _savedRecents:
		return
	var settings: ConfigFile = ConfigFile.new()
	settings.load(EditorTheme.SETTINGS_PATH)
	settings.set_value(SETTINGS_SECTION, "favorites", favorites)
	settings.set_value(SETTINGS_SECTION, "recents", recents)
	var result: Error = settings.save(EditorTheme.SETTINGS_PATH)
	if result != OK:
		push_warning("파일 선택창 목록 저장 실패: %s" % error_string(result))
		return
	_savedFavorites = favorites
	_savedRecents = recents
