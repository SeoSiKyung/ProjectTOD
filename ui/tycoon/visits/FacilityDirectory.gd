extends Control

signal FacilitySelected(npc: EventCatalog.Resident)

const CARD: PackedScene = preload("res://ui/tycoon/visits/FacilityCard.tscn")
const VILLAGE: int = 5

@export var _atlas: Texture2D
@export var _artwork: Dictionary[StringName, AtlasTexture] = {}
@export var _tiles: Dictionary[StringName, int] = {}



func GetArtwork(id: StringName = &"") -> AtlasTexture:
	if _artwork.has(id):
		return _artwork[id]
	var tile: int = _tiles.get(id, VILLAGE)
	var art: AtlasTexture = AtlasTexture.new()
	art.atlas = _atlas
	var size: Vector2 = _atlas.get_size() / Vector2(3, 2)
	var origin: Vector2 = Vector2(tile % 3, floori(tile / 3.0)) * size
	art.region = Rect2(origin + Vector2.ONE * 3, size - Vector2.ONE * 6)
	art.filter_clip = true
	return art


func Refresh(people: Array[EventCatalog.Resident], hasNew: Callable) -> void:
	for child in %Cards.get_children():
		%Cards.remove_child(child)
		child.queue_free()
	var shown: Dictionary[StringName, EventCatalog.Resident] = {}
	for npc in people:
		if not shown.has(npc.facility.id):
			shown[npc.facility.id] = npc
	var anyNew: bool = false
	for npc: EventCatalog.Resident in shown.values():
		var marked: bool = hasNew.call(npc.facility.id)
		anyNew = anyNew or marked
		_AddCard(npc, 408 if shown.size() <= 4 else 310, marked)
	%Notice.text = tr("◆   새로운 이야기가 있는 시설") if anyNew else ""
	if shown.is_empty():
		%Notice.text = tr("방문 가능한 시설이 없습니다.")


func _AddCard(npc: EventCatalog.Resident, width: int, marked: bool) -> void:
	var id: StringName = npc.facility.id
	var card: Button = CARD.instantiate()
	card.custom_minimum_size.x = width
	card.get_node("Art").texture = GetArtwork(id)
	card.get_node("Caption").text = tr(npc.facility.displayName) + ("  ◆" if marked else "")
	card.pressed.connect(FacilitySelected.emit.bind(npc))
	%Cards.add_child(card)
