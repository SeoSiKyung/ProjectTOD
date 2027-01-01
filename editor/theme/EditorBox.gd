@tool
extends StyleBox

const SHAPE: StyleBoxFlat = preload("res://editor/theme/EditorBoxShape.tres")

@export var bg_color: Color = Color.WHITE
@export var border_color: Color = Color.GRAY
@export var draw_center: bool = true
@export var draw_border: bool = true
@export var expand_margin_top: float = 0.0


func _get_draw_rect(rect: Rect2) -> Rect2:
	return rect.grow_individual(0.0, expand_margin_top, 0.0, 0.0)


func _draw(canvasItem: RID, rect: Rect2) -> void:
	var width: float = SHAPE.border_width_left
	if not draw_border:
		RenderingServer.canvas_item_add_rect(canvasItem, rect.grow(width * 2.0), bg_color)
		return

	var bounds: Rect2 = _get_draw_rect(rect)
	var toPixels: Transform2D = _GetPixelTransform(canvasItem)
	if is_zero_approx(toPixels.determinant()):
		return

	# 스크롤 영역의 잘림 경계 안쪽에서 모든 변을 같은 화면 픽셀 두께로 그린다.
	var start: Vector2 = (toPixels * bounds.position).ceil()
	var end: Vector2 = (toPixels * bounds.end).floor()
	if expand_margin_top > 0.0:
		# 내장 창 본문의 텍스처 바깥에 그려야 부모 뷰포트에서 선이 보간되지 않는다.
		var halfPixel: Vector2 = Vector2(0.5, 0.5)
		start.x = ceilf((toPixels * rect.position).x - halfPixel.x) - width
		end = (toPixels * rect.end - halfPixel).ceil() + Vector2.ONE * width

	var size: Vector2 = end - start
	if size.x <= 0.0 or size.y <= 0.0:
		return

	var stroke: Vector2 = Vector2.ONE * width
	stroke = stroke.min(size * 0.5)
	var outer: Rect2 = Rect2(start, size)
	var inner: Rect2 = Rect2(start + stroke, size - stroke * 2.0)
	var toLocal: Transform2D = toPixels.affine_inverse()
	if draw_center:
		RenderingServer.canvas_item_add_rect(canvasItem, toLocal * outer, border_color)
		RenderingServer.canvas_item_add_rect(canvasItem, toLocal * inner, bg_color)
		return

	RenderingServer.canvas_item_add_rect(canvasItem, toLocal * Rect2(outer.position, Vector2(outer.size.x, stroke.y)), border_color)
	RenderingServer.canvas_item_add_rect(canvasItem, toLocal * Rect2(Vector2(outer.position.x, inner.end.y), Vector2(outer.size.x, stroke.y)), border_color)
	RenderingServer.canvas_item_add_rect(canvasItem, toLocal * Rect2(Vector2(outer.position.x, inner.position.y), Vector2(stroke.x, inner.size.y)), border_color)
	RenderingServer.canvas_item_add_rect(canvasItem, toLocal * Rect2(Vector2(inner.end.x, inner.position.y), Vector2(stroke.x, inner.size.y)), border_color)


func _GetPixelTransform(canvasItem: RID) -> Transform2D:
	var item: CanvasItem = get_current_item_drawn()
	if item == null:
		# 내장 창 제목 표시줄은 Control 없이 상위 뷰포트에 직접 그린다.
		var tree: SceneTree = Engine.get_main_loop() as SceneTree
		return tree.root.get_stretch_transform() if tree != null else Transform2D.IDENTITY

	var viewport: Viewport = item.get_viewport()
	if not viewport.size_changed.is_connected(item.queue_redraw):
		viewport.size_changed.connect(item.queue_redraw)

	var scaleTransform: Transform2D = viewport.get_stretch_transform()
	var window: Window = viewport as Window
	if window != null and window.is_embedded():
		var oversampling: float = viewport.oversampling_override
		if oversampling > 0.0:
			scaleTransform = Transform2D(0.0, Vector2.ONE * oversampling, 0.0, Vector2.ZERO)

	if item.get_canvas_item() != canvasItem:
		return scaleTransform
	return scaleTransform * item.get_global_transform_with_canvas()
