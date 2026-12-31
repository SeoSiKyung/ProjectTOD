extends VBoxContainer

signal Closed

const Overlay = preload("res://editor/spriteBaker/SpriteAnchorOverlay.gd")
const SpriteBakeController = preload("res://editor/spriteBaker/SpriteBakeController.gd")

@onready var _direction: OptionButton = $Bar/Direction
@onready var _zoom: OptionButton = $Bar/Zoom
@onready var _grid: GridContainer = $Scroll/Center/Grid
@onready var _slider: HSlider = $Playback/Frame
@onready var _warnings: OptionButton = $Playback/Warnings

var _markers: Array[Overlay] = []
var _toggle: CheckButton = CheckButton.new()
var _result: SpriteBakeController.Result
var _images: Array[TextureRect] = []
var _labels: Array[Label] = []
var _elapsed: float = 0.0


func _ready() -> void:
	_toggle.text = "Anchor"
	_toggle.button_pressed = true
	$Bar.add_child(_toggle)
	_toggle.toggled.connect(_ShowMarkers)
	set_process(false)
	$Bar/Back.pressed.connect(_Close)
	_direction.item_selected.connect(_BuildGrid)
	for scalePercent: int in [25, 50, 100, 200, 300, 400, 800]:
		_zoom.add_item("1:1 (100%)" if scalePercent == 100 else "%d%%" % scalePercent, scalePercent)
	_zoom.select(2)
	_zoom.item_selected.connect(_Resize)
	$Scroll.resized.connect(_Resize)
	get_viewport().size_changed.connect(_Resize)
	_slider.value_changed.connect(_Scrub)
	$Playback/Play.pressed.connect(_Toggle)
	_warnings.item_selected.connect(_ShowWarning)


func _ShowMarkers(active: bool) -> void:
	for marker: Overlay in _markers:
		marker.visible = active


func Open(result: SpriteBakeController.Result) -> void:
	_result = result
	_toggle.disabled = result.anchors.is_empty()
	$Bar/Name.text = "%s   ·   %d × %d" % [result.name, result.images[0].get_width(), result.images[0].get_height()]
	_direction.clear()
	_direction.add_item("모든 방향")
	for angle: float in result.angles:
		_direction.add_item("%.2f°" % angle)
	_direction.select(1)
	_warnings.clear()
	_warnings.add_item("경계 접촉 또는 빈 화면  %d장" % result.edges.size())
	for index: int in result.edges:
		var count: int = result.times.size()
		_warnings.add_item("%.2f°   ·   %d번 프레임" % [result.angles[floori(float(index) / count)], index % count + 1])
	_warnings.disabled = result.edges.is_empty()
	_slider.max_value = result.times.size() - 1
	_slider.set_value_no_signal(0)
	_elapsed = 0.0
	$Playback/Play.disabled = result.times.size() == 1
	show()
	_BuildGrid(1)


func _Close() -> void:
	_Pause()
	hide()
	_ClearGrid()
	_result = null
	Closed.emit()


func _ClearGrid() -> void:
	_images.clear()
	_markers.clear()
	_labels.clear()
	for child: Node in _grid.get_children():
		_grid.remove_child(child)
		child.free()


func _BuildGrid(selection: int) -> void:
	_ClearGrid()
	for index: int in _result.angles.size():
		if selection != 0 and index != selection - 1:
			continue
		var cell: VBoxContainer = VBoxContainer.new()
		var label: Label = Label.new()
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		var checks: ColorRect = ColorRect.new()
		checks.material = %Checks.material
		checks.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		var image: TextureRect = TextureRect.new()
		image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		image.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		_grid.add_child(cell)
		cell.add_child(label)
		cell.add_child(checks)
		checks.add_child(image)
		image.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_images.append(image)
		var overlay: Overlay = Overlay.new()
		image.add_child(overlay)
		overlay.colors = _result.colors
		overlay.visible = _toggle.button_pressed
		_markers.append(overlay)
		_labels.append(label)
	_Resize()
	_Display(int(_slider.value))


func _Resize(_index: int = 0) -> void:
	if _result == null or _images.is_empty():
		return
	# canvas_items 확대율을 제거해 100%에서 출력 픽셀과 화면 픽셀을 일치시킨다.
	var pixels: Vector2 = Vector2(_result.images[0].get_size()) * (_zoom.get_selected_id() / 100.0)
	var extent: Vector2 = pixels / get_viewport().get_final_transform().get_scale().abs()
	for image: TextureRect in _images:
		var checks: Control = image.get_parent() as Control
		checks.custom_minimum_size = extent
	var width: float = maxf(extent.x, 138.0) + _grid.get_theme_constant("h_separation")
	_grid.columns = clampi(floori(($Scroll.size.x - 24.0) / width), 1, _images.size())


func _Display(frame: int) -> void:
	_slider.set_value_no_signal(frame)
	var count: int = _result.times.size()
	$Playback/Time.text = "%d / %d   ·   %.3f s" % [frame + 1, count, _result.times[frame]]
	for cell: int in _images.size():
		var direction: int = cell if _direction.selected == 0 else _direction.selected - 1
		var index: int = direction * count + frame
		for key: String in _result.anchors:
			var xy: Array = _result.anchors[key][direction][frame]
			_markers[cell].points[key] = Vector2(xy[0], xy[1])
		_markers[cell].queue_redraw()
		var image: Image = _result.images[index]
		var texture: ImageTexture = _images[cell].texture as ImageTexture
		if texture == null:
			_images[cell].texture = ImageTexture.create_from_image(image)
		else:
			texture.update(image)
		_labels[cell].text = "%.2f°" % _result.angles[direction]
		var warning: int = _result.edges.bsearch(index)
		if warning < _result.edges.size() and _result.edges[warning] == index:
			_labels[cell].text += "  ⚠"


func _ShowWarning(item: int) -> void:
	if item == 0:
		return
	var index: int = _result.edges[item - 1]
	var count: int = _result.times.size()
	_direction.select(1 + floori(float(index) / count))
	_BuildGrid(_direction.selected)
	_Scrub(index % count)


func _Scrub(value: float) -> void:
	_Pause()
	_elapsed = _result.times[int(value)] - _result.times[0]
	_Display(int(value))


func _Pause() -> void:
	set_process(false)
	$Playback/Play.text = "2D 재생"


func _Toggle() -> void:
	if is_processing():
		_Pause()
		return
	if _elapsed >= _result.duration:
		_elapsed = 0.0
		_Display(0)
	$Playback/Play.text = "일시정지"
	set_process(true)


func _process(delta: float) -> void:
	_elapsed += delta
	if _result.loop:
		_elapsed = fmod(_elapsed, _result.duration)
	elif _elapsed >= _result.duration:
		_Display(_result.times.size() - 1)
		_Pause()
		return
	var intervals: int = _result.times.size() if _result.loop else _result.times.size() - 1
	var frame: int = floori(_elapsed * intervals / _result.duration)
	if frame != int(_slider.value):
		_Display(frame)
