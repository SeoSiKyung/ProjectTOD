extends ColorRect

const DialoguePanel = preload("res://ui/tycoon/DialoguePanel.gd")
const FacilityDirectory = preload("res://ui/tycoon/visits/FacilityDirectory.gd")
const VisitInterior = preload("res://ui/tycoon/visits/VisitInterior.gd")
const VisitOverlay = preload("res://ui/tycoon/visits/VisitOverlay.gd")

@onready var _directory: FacilityDirectory = %Directory
@onready var _dialogue: DialoguePanel = %Dialogue
@onready var _overlay: VisitOverlay = %Overlay

var _manager: TycoonSceneManager
var _catalog: EventCatalog
var _rooms: Dictionary[StringName, VisitInterior] = {}
var _room: VisitInterior
var _npc: EventCatalog.Resident


func _ready() -> void:
	%Back.pressed.connect(_ReturnToList)
	%Journal.pressed.connect(_ShowJournal)
	_directory.FacilitySelected.connect(_Enter)
	_dialogue.ConversationEnded.connect(_LeaveConversation)
	_overlay.visibility_changed.connect(_UpdateFocus)
	for label: BasicButton in [%Journal, %Back]:
		label.get_node("ParchmentFrame/Paper").modulate = Color("493c32")
		for state: String in ["font_color", "font_hover_color", "font_focus_color", "font_pressed_color", "font_hover_pressed_color"]:
			label.get_node("Button").add_theme_color_override(state, Color("ffedbb"))


func _unhandled_input(event: InputEvent) -> void:
	if visible and event.is_action_pressed("ui_cancel"):
		_Back()
		get_viewport().set_input_as_handled()


func Initialize(manager: TycoonSceneManager, catalog: EventCatalog) -> void:
	_manager = manager
	_catalog = catalog
	_dialogue.Initialize(manager, catalog)
	for room: VisitInterior in %Interiors.get_children():
		var id: StringName = room.GetFacilityId()
		if id == &"" or _rooms.has(id):
			push_error("FacilityVisitPanel: 실내 시설 ID 누락 또는 중복. %s" % room.get_path())
			continue
		_rooms[id] = room
		room.Initialize(manager, _overlay)
		room.TalkRequested.connect(_StartConversation)
		room.HintChanged.connect(_dialogue.SetHint)


func Open(facilityId: StringName = &"") -> void:
	_overlay.hide()
	if facilityId != &"":
		var people: Array[EventCatalog.Resident] = _manager.GetResidents(facilityId)
		if not people.is_empty():
			_Enter(people[0])
			show()
			return
	_ShowDirectory()
	show()


func _ShowDirectory() -> void:
	if _room != null:
		_room.hide()
		_room = null
	_npc = null
	_dialogue.hide()
	%Location.hide()
	%Backdrop.texture = _directory.GetArtwork()
	%Shade.show()
	%Back.textKey = "마을로"
	_directory.Refresh(_manager.GetResidents(), _manager.HasNewDialogue)
	_directory.show()


func _Enter(npc: EventCatalog.Resident) -> void:
	if _room != null:
		_room.hide()
	_npc = npc
	_directory.hide()
	%Location.show()
	%Location.text = tr(npc.facility.displayName)
	%Back.textKey = "시설 목록"
	_room = _rooms.get(npc.facility.id)
	%Shade.visible = _room == null
	if _room == null:
		# 전용 실내가 없는 시설은 카드 그림 위에서 바로 대화를 시작한다.
		%Backdrop.texture = _directory.GetArtwork(npc.facility.id)
		_StartConversation()
		return
	_dialogue.Greet(npc, _manager.HasNewDialogue(npc.facility.id))
	_room.Enter(npc.displayName)


func _StartConversation() -> void:
	if _room != null:
		_room.SetInteractive(false)
	_dialogue.StartConversation(_npc)


func _LeaveConversation(npc: EventCatalog.Resident) -> void:
	if _room == null:
		_ShowDirectory()
	else:
		_Enter(npc)


func _ShowJournal() -> void:
	_overlay.ShowJournal(_manager.GetStory().collectedIntel, _catalog)


func _UpdateFocus() -> void:
	# 덮인 실내에 마우스가 머물러도 업무 창 뒤의 그림을 강조하지 않는다.
	%Interiors.mouse_behavior_recursive = Control.MOUSE_BEHAVIOR_DISABLED if _overlay.visible else Control.MOUSE_BEHAVIOR_INHERITED
	for control: Control in [%Interiors, _dialogue, _directory, %Journal, %Back]:
		control.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_DISABLED if _overlay.visible else Control.FOCUS_BEHAVIOR_INHERITED


func _ReturnToList() -> void:
	if _directory.visible:
		hide()
	else:
		_ShowDirectory()


func _Back() -> void:
	if _overlay.visible:
		_overlay.hide()
	elif _directory.visible:
		hide()
	elif _room != null and _room.IsInteractive():
		_ShowDirectory()
	else:
		_dialogue.Back()
