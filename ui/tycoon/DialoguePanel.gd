extends Control

signal ConversationEnded(npc: EventCatalog.Resident)

const BUTTON: PackedScene = preload("res://ui/tycoon/visits/VisitButton.tscn")

var _manager: TycoonSceneManager
var _catalog: EventCatalog
var _npc: EventCatalog.Resident
var _topic: EventData


func Initialize(manager: TycoonSceneManager, catalog: EventCatalog) -> void:
	_manager = manager
	_catalog = catalog


func Greet(npc: EventCatalog.Resident, hasNew: bool) -> void:
	_npc = npc
	_topic = null
	_Page(npc.greeting)
	if hasNew:
		%Speaker.text += "  ◆"
	%Choices.hide()


func SetHint(text: String) -> void:
	%ActionHint.text = text


func StartConversation(other: EventCatalog.Resident) -> void:
	_npc = other
	_ShowTopics()


func Back() -> void:
	if _topic != null:
		_ShowTopics()
	else:
		_EndConversation()


func _EndConversation() -> void:
	ConversationEnded.emit(_npc)


func _AddChoice(label: String, action: Callable) -> void:
	var button: BasicButton = BUTTON.instantiate()
	button.textKey = label
	button.pressed.connect(action)
	%Options.add_child(button)


func _Page(text: String) -> void:
	%ActionHint.text = ""
	for child in %Options.get_children():
		%Options.remove_child(child)
		child.queue_free()
	show()
	%Choices.show()
	%Choices.scroll_vertical = 0
	%Speaker.text = tr(_npc.displayName)
	%Line.text = tr(text)


func _ShowTopics() -> void:
	_topic = null
	_Page(_npc.greeting)
	for topic in _manager.GetDialogueTopics(_npc.id):
		var mark: String = "◆  " if topic.oneShot else ""
		_AddChoice(mark + tr(topic.displayName), _ShowTopic.bind(topic))
	for other in _manager.GetResidents(_npc.facility.id):
		if other.id != _npc.id:
			_AddChoice(tr("%s와 대화") % tr(other.displayName), StartConversation.bind(other))
	_AddChoice(tr("대화를 마친다"), _EndConversation)


func _ShowTopic(topic: EventData) -> void:
	_topic = topic
	_Page(topic.description)
	for choice in topic.choices:
		_AddChoice(tr(choice.displayText), _Choose.bind(topic.id, choice.id))
	_AddChoice(tr("다른 이야기를 한다"), _ShowTopics)


func _Choose(topicId: StringName, choiceId: StringName) -> void:
	if _topic == null or _topic.id != topicId:
		return
	var previous: Array[StringName] = _manager.GetStory().collectedIntel.duplicate()
	var choice: EventChoiceData = _manager.ChooseDialogue(_npc.id, topicId, choiceId)
	if choice == null:
		_ShowTopics()
		return
	var reply: String = tr(choice.resultText)
	for id in choice.result.intelToAdd:
		if not previous.has(id):
			reply += "\n" + tr("정보 획득  ·  %s") % tr(_catalog.intelNames[id])
	_Page(reply)
	_AddChoice(tr("계속 대화한다"), _ShowTopics)
	_AddChoice(tr("대화를 마친다"), _EndConversation)
