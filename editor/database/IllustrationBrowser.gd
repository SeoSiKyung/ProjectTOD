extends HBoxContainer

const DatabaseIllustrations = preload("res://editor/database/DatabaseIllustrations.gd")

@onready var _items: ItemList = %Items
@onready var _preview: TextureRect = %Preview
@onready var _emptyPreview: Label = %EmptyPreview

var _registry: DatabaseIllustrations


func _ready() -> void:
	_items.item_selected.connect(_PreviewItem)


func ShowEntries(registry: DatabaseIllustrations, selectedId: int, showUnlink: bool = false) -> void:
	_registry = registry
	_items.clear()
	var selectedRow: int = 0
	if showUnlink:
		var unlinkRow: int = _items.add_item("연결 없음")
		_items.set_item_metadata(unlinkRow, -1)

	for id: int in registry.GetCount():
		var row: int = _items.add_item(registry.GetName(id))
		_items.set_item_metadata(row, id)
		if id == selectedId:
			selectedRow = row

	if _items.item_count > 0:
		_items.select(selectedRow)
		_items.ensure_current_is_visible()

	_emptyPreview.text = "등록된 일러스트 없음" if registry.GetCount() == 0 else "미리 보기 없음"
	_ShowPreview(GetSelectedId())


func GetSelectedId() -> int:
	var rows: PackedInt32Array = _items.get_selected_items()
	return -1 if rows.is_empty() else _items.get_item_metadata(rows[0])


func _PreviewItem(row: int) -> void:
	_ShowPreview(_items.get_item_metadata(row))


func _ShowPreview(id: int) -> void:
	_preview.texture = _registry.GetTexture(id) if id >= 0 else null
	_preview.tooltip_text = _registry.GetName(id) if id >= 0 else ""
	_emptyPreview.visible = id < 0
