extends ColorRect

const BUTTON: PackedScene = preload("res://ui/common/buttons/BasicButton.tscn")
const VISITS := preload("res://assets/picture/ui/tycoon/Visits.png")
const TILES := {&"tavern": 0, &"command_post": 1, &"lumber_camp": 2, &"church": 3, &"imperial_lab": 4}
const VILLAGE := 5

var _manager: TycoonSceneManager
var _catalog: EventCatalog
var _npc: EventCatalog.Resident
var _topic: EventData


func Setup(manager: TycoonSceneManager, catalog: EventCatalog) -> void:
	_manager = manager
	_catalog = catalog
	%Back.pressed.connect(_ReturnToList)
	%Close.pressed.connect(_CloseOverlay)
	%Journal.pressed.connect(_ShowJournal)
	_LinkAction(%Host, _ShowTopics)
	_LinkAction(%Book, _ShowLedger)
	_LinkAction(%Captain, _ShowTopics)
	_LinkAction(%MapBoard, _ShowDefenseReport)
	for label: BasicButton in [%Journal, %Back]:
		label.get_node("ParchmentFrame/Paper").modulate = Color("493c32")
		for state: String in ["font_color", "font_hover_color", "font_focus_color", "font_pressed_color", "font_hover_pressed_color"]:
			label.get_node("Button").add_theme_color_override(state, Color("ffedbb"))


func _LinkAction(area: Button, action: Callable) -> void:
	area.pressed.connect(action)
	area.mouse_entered.connect(_Hover.bind(area))
	area.mouse_exited.connect(_Hover.bind(null))
	area.focus_entered.connect(_Hover.bind(area))
	area.focus_exited.connect(_Hover.bind(null))


func _Hover(area: Button) -> void:
	if not %Room.visible or _npc == null:
		return
	if area == %Book:
		%ActionHint.text = tr("용병 명부   ·   용병 영입")
	elif area == %MapBoard:
		%ActionHint.text = tr("작전 지도   ·   방어 현황")
	elif area == %Host or area == %Captain:
		%ActionHint.text = tr("%s   ·   대화하기") % tr(_npc.displayName)
	elif %MapBoard.visible:
		%ActionHint.text = tr("작전 지도나 순찰대장을 선택하세요")
	else:
		%ActionHint.text = tr("명부나 주점 주인을 선택하세요")


func Open(facilityId: StringName = &"") -> void:
	_CloseOverlay()
	_ShowDirectory()
	if facilityId != &"":
		var people := _manager.GetResidents(facilityId)
		if not people.is_empty():
			_Enter(people[0])
	show()


func _Clear(container: Container) -> void:
	for child in container.get_children():
		container.remove_child(child)
		child.queue_free()


func _Button(parent: Container, label: String, action: Callable) -> BasicButton:
	var button: BasicButton = BUTTON.instantiate()
	button.textKey = label
	button.custom_minimum_size = Vector2(175, 72)
	button.maxFontSize = 25
	button.minFontSize = 23
	button.pressed.connect(action)
	parent.add_child(button)
	return button


func _Artwork(tile: int) -> AtlasTexture:
	var art := AtlasTexture.new()
	art.atlas = VISITS
	var size := VISITS.get_size() / Vector2(3, 2)
	var origin := Vector2(tile % 3, floori(tile / 3.0)) * size
	art.region = Rect2(origin + Vector2.ONE * 3, size - Vector2.ONE * 6)
	art.filter_clip = true
	return art


func _ShowDirectory() -> void:
	_npc = null
	_topic = null
	%Backdrop.texture = _Artwork(VILLAGE)
	%Shade.show()
	%Room.hide()
	%Directory.show()
	%Location.hide()
	%Choices.hide()
	%Box.hide()
	%Speaker.hide()
	%Line.hide()
	%Back.textKey = "마을로"
	_Clear(%Cards)
	var shown: Array[StringName] = []
	var people := _manager.GetResidents()
	for npc in people:
		var id := npc.facility.id
		if shown.has(id):
			continue
		shown.append(id)
		_AddCard(npc, 408 if people.size() <= 4 else 310)
	%Notice.text = tr("◆   새로운 이야기가 있는 시설") if _manager.HasNewDialogue() else ""
	if shown.is_empty():
		%Notice.text = tr("방문 가능한 시설이 없습니다.")


func _AddCard(npc: EventCatalog.Resident, width: int) -> void:
	var id := npc.facility.id
	var card := Button.new()
	card.custom_minimum_size = Vector2(width, 490)
	card.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	card.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var frame := StyleBoxFlat.new()
	frame.bg_color = Color("362d24")
	frame.border_color = Color("ad9267")
	frame.set_border_width_all(3)
	frame.set_corner_radius_all(4)
	frame.shadow_size = 12
	card.add_theme_stylebox_override("normal", frame)
	var lit := frame.duplicate() as StyleBoxFlat
	lit.bg_color = Color("56442e")
	lit.border_color = Color("ffe2a0")
	lit.shadow_color = Color("c8975177")
	for state in ["hover", "focus", "pressed", "hover_pressed"]:
		card.add_theme_stylebox_override(state, lit)
	%Cards.add_child(card)
	var art := TextureRect.new()
	art.texture = _Artwork(TILES.get(id, VILLAGE))
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	art.position = Vector2(8, 8)
	art.size = Vector2(width - 16, 400)
	card.add_child(art)
	var caption := Label.new()
	caption.mouse_filter = Control.MOUSE_FILTER_IGNORE
	caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	caption.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	caption.size = Vector2(width, 76)
	caption.position.y = 408
	caption.text = tr(npc.facility.displayName) + ("  ◆" if _manager.HasNewDialogue(id) else "")
	caption.add_theme_font_size_override("font_size", 31)
	caption.add_theme_color_override("font_color", Color("ffdf9a"))
	card.add_child(caption)
	card.pressed.connect(_Enter.bind(npc))


func _Enter(npc: EventCatalog.Resident) -> void:
	_npc = npc
	_topic = null
	%Directory.hide()
	%Location.show()
	%Location.text = tr(npc.facility.displayName)
	%Back.textKey = "시설 목록"
	var tavern := npc.facility.interactionId == FacilityCatalog.RECRUITMENT
	var commandPost := npc.facility.id == &"command_post"
	%Host.visible = tavern
	%Book.visible = tavern
	%Captain.visible = commandPost
	%MapBoard.visible = commandPost
	if tavern or commandPost:
		%Backdrop.texture = %Captain.artwork if commandPost else %Host.artwork
		%Shade.hide()
		%Room.show()
		_Page(npc.greeting)
		if _manager.HasNewDialogue(npc.facility.id):
			%Speaker.text += "  ◆"
		_Hover(null)
		%Choices.hide()
	else:
		%Backdrop.texture = _Artwork(TILES.get(npc.facility.id, VILLAGE))
		%Shade.show()
		_ShowTopics()


func _Page(text: String) -> void:
	%ActionHint.text = ""
	_Clear(%Options)
	%Choices.show()
	%Choices.scroll_vertical = 0
	%Box.show()
	%Speaker.show()
	%Line.show()
	%Speaker.text = tr(_npc.displayName)
	%Line.text = tr(text)


func _ShowTopics() -> void:
	_topic = null
	%Room.hide()
	_Page(_npc.greeting)
	for topic in _manager.GetDialogueTopics(_npc.id):
		var mark := "◆  " if topic.oneShot else ""
		_Button(%Options, mark + tr(topic.displayName), _ShowTopic.bind(topic))
	for other in _manager.GetResidents(_npc.facility.id):
		if other.id != _npc.id:
			_Button(%Options, tr("%s와 대화") % tr(other.displayName), _Switch.bind(other))
	_Button(%Options, tr("대화를 마친다"), _LeaveConversation)


func _Switch(other: EventCatalog.Resident) -> void:
	_npc = other
	_ShowTopics()


func _ShowTopic(topic: EventData) -> void:
	_topic = topic
	_Page(topic.description)
	for choice in topic.choices:
		_Button(%Options, tr(choice.displayText), _Choose.bind(topic.id, choice.id))
	_Button(%Options, tr("다른 이야기를 한다"), _ShowTopics)


func _Choose(topicId: StringName, choiceId: StringName) -> void:
	if _topic == null or _topic.id != topicId:
		return
	var previous := _manager.GetStory().collectedIntel.duplicate()
	var choice := _manager.ChooseDialogue(_npc.id, topicId, choiceId)
	if choice == null:
		_ShowTopics()
		return
	var reply := tr(choice.resultText)
	for id in choice.result.intelToAdd:
		if not previous.has(id):
			reply += "\n" + tr("정보 획득  ·  %s") % tr(_catalog.intelNames[id])
	_Page(reply)
	_Button(%Options, tr("계속 대화한다"), _ShowTopics)
	_Button(%Options, tr("대화를 마친다"), _LeaveConversation)


func _LeaveConversation() -> void:
	if %Host.visible or %Captain.visible:
		_Enter(_npc)
	else:
		_ShowDirectory()


func _OpenOverlay(title: String) -> void:
	_Clear(%Entries)
	%Title.text = title
	%Page.scroll_vertical = 0
	%Overlay.show()
	for control: Control in [%Room, %Choices, %Directory, %Journal, %Back]:
		control.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_DISABLED
	%Close.get_node("Button").grab_focus()


func _CloseOverlay() -> void:
	%Overlay.hide()
	for control: Control in [%Room, %Choices, %Directory, %Journal, %Back]:
		control.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_INHERITED


func _Text(parent: Container, text: String, heading: bool = false) -> void:
	var label := Label.new()
	label.theme_type_variation = &"ParchmentTitleLabel" if heading else &"ParchmentLabel"
	label.add_theme_font_size_override("font_size", 26 if heading else 22)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.text = text
	parent.add_child(label)


func _ShowJournal() -> void:
	_OpenOverlay(tr("정보 기록"))
	var ids := _manager.GetStory().collectedIntel
	if ids.is_empty():
		_Text(%Entries, tr("아직 수집한 정보가 없습니다."))
	for id in ids:
		_Text(%Entries, tr(_catalog.intelNames.get(id, String(id))), true)
		if _catalog.intelDescriptions.has(id):
			_Text(%Entries, tr(_catalog.intelDescriptions[id]))


func _ShowDefenseReport() -> void:
	var stats := _manager.GetCurrentStats()
	var town := _manager.GetSettlement()
	var campaign := _manager.GetCampaign()
	_OpenOverlay(tr("방어 현황     ·     %d사이클  %d / %d턴") % [
		campaign.cycle, campaign.currentTurn, campaign.cycleTurnLimit
	])
	_Text(%Entries, tr("인구 %d명     ·     영입 용병 %d명     ·     방어 성공 %d회") % [
		town.population, campaign.recruitedMercenaryKeys.size(), campaign.defenseWins
	])
	_DefenseEntry(&"defense_wall", tr("방어벽"),
		tr("최대 체력 %d     ·     궁병 수용 %d명") % [stats.wallMaxHp, stats.wallArcherCapacity],
		tr("적의 진입을 늦춥니다. 강화하면 궁병을 배치할 수 있습니다."))
	_DefenseEntry(&"barracks", tr("병영"),
		tr("방패병·창병·궁병 공격력 +%d") % stats.basicTroopAttackBonus,
		tr("방패병·창병·궁병의 공격력을 높입니다."))
	_DefenseEntry(&"watchtower", tr("망루"),
		tr("최대 체력 %d     ·     궁병 수용 %d명") % [stats.watchtowerMaxHp, stats.watchtowerArcherCapacity],
		tr("궁병을 배치할 수 있는 방어 거점입니다."))


func _DefenseEntry(id: StringName, title: String, effect: String, description: String) -> void:
	var town := _manager.GetSettlement()
	var state := town.GetFacility(id)
	var built := state != null and state.IsBuilt()
	var task := town.GetConstructionTask(id)
	var status := tr("Lv.%d") % state.level if built else tr("미건설")
	if task != null:
		status = tr("Lv.%d → %d 강화 중") % [state.level, task.targetLevel] if built else tr("건설 중")
		status += tr("   ·   완공까지 %d턴") % task.remainingTurns
	%Entries.add_child(HSeparator.new())
	_Text(%Entries, "%s     %s" % [title, status], true)
	_Text(%Entries, effect if built else description)


func _ShowLedger() -> void:
	var gold := _manager.GetSettlement().gold
	_OpenOverlay(tr("용병 명부     ·     보유 금화 %d") % gold)
	var offers := _manager.GetTavernOffers(_npc.facility.id)
	if offers.is_empty():
		_Text(%Entries, tr("지금은 머무는 용병이 없습니다."))
	for offer in offers:
		var key := offer.mercenary.mercenaryKey
		var hired := _manager.GetCampaign().recruitedMercenaryKeys.has(key)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 22)
		%Entries.add_child(row)
		var portrait := TextureRect.new()
		portrait.texture = load(offer.mercenary.parchmentIconPath)
		portrait.custom_minimum_size = Vector2(150, 160)
		portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		row.add_child(portrait)
		var info := VBoxContainer.new()
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		info.alignment = BoxContainer.ALIGNMENT_CENTER
		info.add_theme_constant_override("separation", 10)
		row.add_child(info)
		_Text(info, tr(offer.mercenary.name), true)
		_Text(info, tr(offer.description))
		var price := tr("영입  ·  %d금화") % offer.goldCost
		if gold < offer.goldCost:
			price = tr("금화 부족  ·  %d") % offer.goldCost
		var button := _Button(row, tr("영입 완료") if hired else price, _Recruit.bind(key))
		button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		button.custom_minimum_size.x = 232
		button.SetDisabled(hired or gold < offer.goldCost)
		%Entries.add_child(HSeparator.new())


func _Recruit(key: int) -> void:
	var hired := _manager.RequestRecruitment(_npc.facility.id, key)
	_ShowLedger()
	if not hired:
		_Text(%Entries, tr("영입 조건이나 보유 금화를 확인하세요."))


func _ReturnToList() -> void:
	if _npc == null:
		hide()
	else:
		_ShowDirectory()


func _Back() -> void:
	if %Overlay.visible:
		_CloseOverlay()
	elif _npc == null:
		hide()
	elif _topic != null:
		_ShowTopics()
	elif %Choices.visible:
		_LeaveConversation()
	else:
		_ShowDirectory()


func _unhandled_input(event: InputEvent) -> void:
	if visible and event.is_action_pressed("ui_cancel"):
		_Back()
		get_viewport().set_input_as_handled()
