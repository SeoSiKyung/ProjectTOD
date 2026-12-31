class_name GameDataLoader
extends RefCounted

const GAME_DATA_PATH: String = "res://data/gameData"
const ASSET_BASE_PATH: String = "res://assets"
const INVALID_INT: int = -100


#region Load

static func LoadFacilityCatalog() -> FacilityCatalog:
	var catalog := FacilityCatalog.new()
	var table := "FacilityTable"
	var rows := CSVLoader.Load(_GetTablePath("tycoon", table))
	if rows.is_empty():
		push_error("FacilityTable: 시설 정의가 없습니다.")
		return null

	for row in rows:
		var id := StringName(row.get("facilityId", ""))
		var category: String = row.get("category", "")
		if id == &"" or catalog.GetFacilityData(id) != null:
			push_error("FacilityTable: 누락 또는 중복된 시설 ID: %s" % id)
			return null
		if not FacilityData.Category.has(category) or row.get("displayName", "") == "":
			push_error("FacilityTable: 분류 또는 이름 오류: %s" % id)
			return null
		if not row.has_all(["maxCount", "groupMaxCount"]):
			push_error("FacilityTable: maxCount, groupMaxCount 열이 필요합니다.")
			return null

		var data := FacilityData.new()
		data.id = id
		data.displayName = row.displayName
		data.category = FacilityData.Category[category]
		data.description = row.get("description", "")
		data.interactionId = StringName(row.get("interactionId", ""))
		data.groupId = StringName(row.get("groupId", ""))
		data.maxCount = _ReadInt(row, "maxCount", 1, table, String(id))
		data.groupMaxCount = _ReadInt(row, "groupMaxCount", 0, table, String(id))
		if data.maxCount == INVALID_INT or data.groupMaxCount == INVALID_INT:
			return null
		var iconPath: String = row.get("iconPath", "")
		if not iconPath.is_empty():
			data.icon = load(iconPath) as Texture2D
			if data.icon == null:
				push_error("FacilityTable: 아이콘 경로 오류: %s" % id)
				return null
		catalog.facilities.append(data)

	if not _LoadFacilityLevels(catalog) or not _LoadFacilityEffects(catalog):
		return null
	if not _LoadFacilityRequirements(catalog):
		return null
	for facility: FacilityData in catalog.facilities:
		if facility.interactionId == FacilityCatalog.TRADE and catalog.tradeRates.is_empty():
			if not _LoadTradeRates(catalog):
				return null
		if facility.interactionId == FacilityCatalog.BLESSING and catalog.blessings.is_empty():
			if not _LoadNamedEffects("BlessingTable", "blessingId", catalog.blessings):
				return null
			if catalog.blessings.size() < FacilityCatalog.BLESSING_COUNT:
				push_error("BlessingTable: 선택지를 구성할 축복이 부족합니다.")
				return null
		if facility.interactionId == FacilityCatalog.IMPERIAL_RESEARCH and catalog.imperialTechs.is_empty():
			if not _LoadNamedEffects("ImperialTechTable", "techId", catalog.imperialTechs):
				return null
	return catalog


static func _LoadNamedEffects(
	table: String, key: String, entries: Dictionary[StringName, FacilityCatalog.NamedEffect]
) -> bool:
	var rows: Array[Dictionary] = []
	var path: String = _GetTablePath("tycoon", table)
	if not CSVLoader.ReadRows(path, rows, [key, "displayName", "effectType", "value"]):
		return false
	if rows.is_empty():
		push_error("%s: 등록된 효과가 없습니다." % table)
		return false
	var allowed: Array[String] = ["GOLD_INCOME", "FOOD_DELTA", "WOOD_INCOME", "STONE_INCOME",
		"IRON_INCOME", "MAGIC_STONE_INCOME", "TECHNOLOGY"]
	if table == "ImperialTechTable":
		allowed.append("MAX_POPULATION")
	for row: Dictionary in rows:
		var id: StringName = StringName(row[key])
		if id == &"" or entries.has(id) or row.displayName.is_empty():
			push_error("%s: ID 중복 또는 이름 누락. %s" % [table, id])
			return false
		if row.effectType not in allowed:
			push_error("%s: 지원하지 않는 효과. %s / %s" % [table, id, row.effectType])
			return false
		var entry: FacilityCatalog.NamedEffect = FacilityCatalog.NamedEffect.new()
		entry.displayName = row.displayName
		entry.effect = FacilityEffectData.new()
		entry.effect.type = FacilityEffectData.EffectType[row.effectType]
		entry.effect.value = _ReadInt(row, "value", 1, table, id)
		if entry.effect.value == INVALID_INT:
			return false
		entries[id] = entry
	return true


static func LoadTavernOffers(
	catalog: FacilityCatalog, events: EventCatalog, mercenaries: Dictionary[int, MercenaryData]
) -> bool:
	const TABLE := "TavernTable"
	var rows: Array[Dictionary] = []
	if not CSVLoader.ReadRows(_GetTablePath("tycoon", TABLE), rows, [
		"mercenaryKey", "goldCost", "minCycle", "earlyIntelId", "description"
	]):
		return false
	var offers: Dictionary[int, FacilityCatalog.TavernOffer] = {}
	for row: Dictionary in rows:
		var key := _ReadInt(row, "mercenaryKey", 0, TABLE)
		var offer := FacilityCatalog.TavernOffer.new()
		offer.mercenary = mercenaries.get(key)
		offer.goldCost = _ReadInt(row, "goldCost", 0, TABLE, row.mercenaryKey)
		offer.minCycle = _ReadInt(row, "minCycle", 1, TABLE, row.mercenaryKey)
		offer.earlyIntelId = StringName(row.earlyIntelId)
		offer.description = row.description
		if (offer.mercenary == null or offer.mercenary.isHero or offers.has(key)
				or offer.goldCost == INVALID_INT or offer.minCycle == INVALID_INT
				or offer.description.is_empty()
				or (offer.earlyIntelId != &"" and not events.intelNames.has(offer.earlyIntelId))):
			push_error("TavernTable: 용병, 비용 또는 등장 조건 오류. %s" % row.mercenaryKey)
			return false
		offers[key] = offer
	catalog.tavernOffers = offers
	return true


static func _LoadTradeRates(catalog: FacilityCatalog) -> bool:
	var rows: Array[Dictionary] = []
	var path: String = _GetTablePath("tycoon", "TradeRateTable")
	if not CSVLoader.ReadRows(path, rows, ["resourceId", "displayName", "sellValue", "buyValue"]):
		return false
	for row: Dictionary in rows:
		var id: StringName = StringName(row.resourceId)
		if id not in [&"gold", &"food", &"wood", &"stone", &"iron", &"magicStone"]:
			push_error("TradeRateTable: 교환할 수 없는 자원입니다. %s" % id)
			return false
		if catalog.tradeRates.has(id) or row.displayName.is_empty():
			push_error("TradeRateTable: 중복 자원 또는 이름 누락. %s" % id)
			return false
		var rate: FacilityCatalog.TradeRate = FacilityCatalog.TradeRate.new()
		rate.displayName = row.displayName
		rate.sellValue = _ReadInt(row, "sellValue", 1, "TradeRateTable", id)
		rate.buyValue = _ReadInt(row, "buyValue", 1, "TradeRateTable", id)
		if rate.sellValue <= 0 or rate.buyValue < rate.sellValue:
			push_error("TradeRateTable: 매입가는 양수이며 판매가 이하여야 합니다. %s" % id)
			return false
		catalog.tradeRates[id] = rate
	if catalog.tradeRates.size() < 2:
		push_error("TradeRateTable: 교역에 필요한 자원이 부족합니다.")
		return false
	return true


static func _LoadFacilityLevels(catalog: FacilityCatalog) -> bool:
	var table := "FacilityLevelTable"
	var fields := ["constructionTurns", "goldCost", "foodCost", "woodCost", "stoneCost", "ironCost", "magicStoneCost"]
	var rows := CSVLoader.Load(_GetTablePath("tycoon", table))
	for row in rows:
		var id := StringName(row.get("facilityId", ""))
		var data := catalog.GetFacilityData(id)
		if data == null or not row.has("level") or not row.has_all(fields):
			push_error("FacilityLevelTable: 시설 ID 또는 필수 열 오류: %s" % id)
			return false
		var level := _ReadInt(row, "level", 0, table, String(id))
		if level == INVALID_INT:
			return false
		var entry := FacilityLevelData.new()
		for field: String in fields:
			var value := _ReadInt(row, field, 0, table, String(id))
			if value == INVALID_INT:
				return false
			entry.set(field, value)

		# 행 순서와 관계없이 레벨 번호로 연결한다.
		if data.IsLevelBased():
			if level < 1 or level > rows.size() or data.GetLevelData(level) != null:
				push_error("FacilityLevelTable: 중복 또는 잘못된 레벨: %s Lv.%d" % [id, level])
				return false
			if level > data.levels.size():
				data.levels.resize(level)
			data.levels[level - 1] = entry
		elif level == 0 and data.baseData == null:
			data.baseData = entry
		else:
			push_error("FacilityLevelTable: 비레벨 시설은 0레벨 한 행만 허용합니다: %s" % id)
			return false

	for data in catalog.facilities:
		if data.IsLevelBased() and (data.levels.is_empty() or data.levels.has(null)):
			push_error("FacilityLevelTable: 누락된 레벨이 있습니다: %s" % data.id)
			return false
		if data.IsPlayerBuildable() and data.GetBuildData() == null:
			push_error("FacilityLevelTable: 건설 비용이 없습니다: %s" % data.id)
			return false
	return true


static func _LoadFacilityEffects(catalog: FacilityCatalog) -> bool:
	var path := _GetTablePath("tycoon", "FacilityEffectTable")
	if not FileAccess.file_exists(path):
		push_error("FacilityEffectTable: 파일을 찾을 수 없습니다.")
		return false
	for row in CSVLoader.Load(path):
		var id := StringName(row.get("facilityId", ""))
		var data := catalog.GetFacilityData(id)
		var kind: String = row.get("effectType", "")
		var amount: String = row.get("value", "")
		if data == null or not row.has("level") or not amount.is_valid_int() or not FacilityEffectData.EffectType.has(kind):
			push_error("FacilityEffectTable: 시설, 효과 또는 수치 오류: %s / %s" % [id, kind])
			return false
		var level := _ReadInt(row, "level", 0, "FacilityEffectTable", String(id))
		var entry := data.GetEffectData(level)
		if entry == null or (not data.IsLevelBased() and level != 0):
			push_error("FacilityEffectTable: 미등록 시설 레벨: %s Lv.%d" % [id, level])
			return false
		var effect := FacilityEffectData.new()
		effect.type = FacilityEffectData.EffectType[kind]
		effect.value = amount.to_int()
		entry.effects.append(effect)
	return true



static func _LoadFacilityRequirements(catalog: FacilityCatalog) -> bool:
	var path := _GetTablePath("tycoon", "FacilityRequirementTable")
	var rows: Array[Dictionary] = []
	if not CSVLoader.ReadRows(path, rows, ["facilityId", "requirementType", "targetId", "minimum", "label"]):
		return false

	for row in rows:
		var data := catalog.GetFacilityData(StringName(row.facilityId))
		var kind: String = row.requirementType
		if data == null or not data.IsPlayerBuildable() or not FacilityData.Requirement.Kind.has(kind):
			push_error("FacilityRequirementTable: 시설 또는 조건 유형 오류: %s / %s" % [row.facilityId, kind])
			return false

		var rule := FacilityData.Requirement.new()
		rule.kind = FacilityData.Requirement.Kind[kind]
		rule.targetId = StringName(row.targetId)
		rule.label = row.label
		rule.minimum = _ReadInt(row, "minimum", 0, "FacilityRequirementTable", String(data.id))
		if rule.minimum == INVALID_INT:
			return false
		if not _ValidRequirement(catalog, data, rule):
			push_error("FacilityRequirementTable: 잘못된 조건: %s / %s / %s" % [data.id, kind, rule.targetId])
			return false
		data.requirements.append(rule)
	return true


static func _ValidRequirement(
	catalog: FacilityCatalog, data: FacilityData, rule: FacilityData.Requirement
) -> bool:
	for existing in data.requirements:
		if existing.kind == rule.kind and existing.targetId == rule.targetId:
			return false
	match rule.kind:
		FacilityData.Requirement.Kind.FACILITY:
			var target := catalog.GetFacilityData(rule.targetId)
			if target == null or target == data:
				return false
			rule.label = target.displayName
			if target.IsLevelBased():
				return target.GetLevelData(rule.minimum) != null
			return rule.minimum == 0
		FacilityData.Requirement.Kind.STORY_FLAG:
			return rule.targetId != &"" and rule.minimum == 1 and not rule.label.is_empty()
		_:
			return rule.targetId == &"" and rule.minimum > 0


static func LoadTycoonEvents(facilities: FacilityCatalog) -> EventCatalog:
	var catalog: EventCatalog = EventCatalog.new()
	if not _LoadEvents(catalog, facilities) or not _LoadEventChoices(catalog):
		return null
	if _LoadGuildInvitations(catalog, facilities) == null:
		return null
	if not _LoadDialogues(catalog, facilities):
		push_error("주민 대화 데이터 및 참조를 확인하세요.")
		return null
	return catalog


static func _LoadDialogues(catalog: EventCatalog, facilities: FacilityCatalog) -> bool:
	var rows: Array[Dictionary] = []
	if not CSVLoader.ReadRows(_GetTablePath("tycoon", "IntelTable"), rows, ["intelId", "displayName", "description"]):
		return false
	for row: Dictionary in rows:
		var id := StringName(row.intelId)
		if id == &"" or catalog.intelNames.has(id) or row.displayName.is_empty() or row.description.is_empty():
			push_error("IntelTable: 정보 ID 또는 문구 오류. %s" % id)
			return false
		catalog.intelNames[id] = row.displayName
		catalog.intelDescriptions[id] = row.description

	rows.clear()
	if not CSVLoader.ReadRows(_GetTablePath("tycoon", "NpcTable"), rows, [
		"npcId", "facilityId", "displayName", "greeting"
	]):
		return false
	for row: Dictionary in rows:
		var npc := EventCatalog.Resident.new()
		npc.id = StringName(row.npcId)
		npc.facility = facilities.GetFacilityData(StringName(row.facilityId))
		npc.displayName = row.displayName
		npc.greeting = row.greeting
		if (npc.id == &"" or catalog.residents.has(npc.id) or npc.facility == null
				or npc.displayName.is_empty() or npc.greeting.is_empty()):
			push_error("NpcTable: 주민 ID, 시설 또는 문구 오류. %s" % npc.id)
			return false
		catalog.residents[npc.id] = npc

	rows.clear()
	if not CSVLoader.ReadRows(_GetTablePath("tycoon", "DialogueTable"), rows, [
		"dialogueId", "npcId", "displayName", "description", "oneShot",
		"requiredStoryFlags", "excludedStoryFlags", "requiredIntelIds"
	]):
		return false
	for row: Dictionary in rows:
		var npc: EventCatalog.Resident = catalog.residents.get(StringName(row.npcId))
		var topic := EventData.new()
		topic.id = StringName(row.dialogueId)
		topic.displayName = row.displayName
		topic.description = row.description
		var once: Variant = _ReadBool(row, "oneShot", "DialogueTable", row.dialogueId)
		if (npc == null or topic.id == &"" or catalog.GetEventData(topic.id) != null
				or once == null or topic.displayName.is_empty() or topic.description.is_empty()):
			push_error("DialogueTable: 대화 ID, 주민 또는 필수 항목 오류. %s" % topic.id)
			return false
		topic.oneShot = once
		var condition := EventConditionData.new()
		condition.requiredFacilityIds.append(npc.facility.id)
		for field: String in ["requiredStoryFlags", "excludedStoryFlags", "requiredIntelIds"]:
			if not _ReadEventIds(row[field], condition.get(field)):
				push_error("DialogueTable: 조건 목록 오류. %s / %s" % [topic.id, field])
				return false
		for flag in condition.requiredStoryFlags:
			if condition.excludedStoryFlags.has(flag):
				push_error("DialogueTable: 필수 및 제외 조건 중복. %s" % topic.id)
				return false
		topic.condition = condition
		npc.topics.append(topic)
		catalog.dialogues[topic.id] = topic

	rows.clear()
	if not CSVLoader.ReadRows(_GetTablePath("tycoon", "DialogueChoiceTable"), rows, [
		"dialogueId", "choiceId", "displayText", "resultText", "setStoryFlags", "intelToAdd"
	]):
		return false
	for row: Dictionary in rows:
		var topic: EventData = catalog.dialogues.get(StringName(row.dialogueId))
		var choice := EventChoiceData.new()
		choice.id = StringName(row.choiceId)
		choice.displayText = row.displayText
		choice.resultText = row.resultText
		choice.result = EventResultData.new()
		if (topic == null or choice.id == &"" or topic.GetChoiceData(choice.id) != null
				or choice.displayText.is_empty() or choice.resultText.is_empty()
				or not _ReadEventIds(row.setStoryFlags, choice.result.setStoryFlags)
				or not _ReadEventIds(row.intelToAdd, choice.result.intelToAdd)):
			push_error("DialogueChoiceTable: 대화 참조 또는 선택지 오류. %s / %s" % [row.dialogueId, choice.id])
			return false
		topic.choices.append(choice)

	for npc: EventCatalog.Resident in catalog.residents.values():
		if npc.topics.is_empty():
			push_error("NpcTable: 대화 누락. %s" % npc.id)
			return false
	for event: EventData in catalog.events + catalog.dialogues.values():
		if event.choices.is_empty():
			push_error("DialogueChoiceTable: 선택지 누락. %s" % event.id)
			return false
		var ids: Array[StringName] = []
		if event.condition != null:
			ids.append_array(event.condition.requiredIntelIds)
		for choice in event.choices:
			if choice.result != null:
				ids.append_array(choice.result.intelToAdd)
		for id in ids:
			if not catalog.intelNames.has(id):
				push_error("IntelTable: 미등록 정보. %s / %s" % [event.id, id])
				return false
	return true


static func _LoadEvents(catalog: EventCatalog, facilities: FacilityCatalog) -> bool:
	const TABLE: String = "EventTable"
	var rows: Array[Dictionary] = []
	if not CSVLoader.ReadRows(_GetTablePath("tycoon", TABLE), rows, [
		"eventId", "displayName", "description", "triggerChance", "oneShot", "priority", "cooldownTurns", "minCycle", "maxCycle",
		"minTurn", "maxStability", "requiredFacilityIds", "requiredStoryFlags", "excludedStoryFlags", "requiredIntelIds"
	]):
		return false
	for row: Dictionary in rows:
		var event: EventData = EventData.new()
		event.id = StringName(row.eventId)
		event.displayName = row.displayName
		event.description = row.description
		if event.id == &"" or catalog.GetEventData(event.id) != null or event.displayName.is_empty() or event.description.is_empty():
			push_error("EventTable: ID 중복 또는 필수 항목 누락. %s" % event.id)
			return false
		var oneShot: Variant = _ReadBool(row, "oneShot", TABLE, row.eventId)
		event.triggerChance = _ReadInt(row, "triggerChance", 0, TABLE, row.eventId)
		if oneShot == null or event.triggerChance < 0 or event.triggerChance > Math.RATIO_SCALE:
			push_error("EventTable: 발생 확률 또는 일회성 설정 오류. %s" % event.id)
			return false
		event.oneShot = oneShot
		event.priority = _ReadInt(row, "priority", 0, TABLE, row.eventId)
		event.cooldownTurns = _ReadInt(row, "cooldownTurns", 0, TABLE, row.eventId)
		if event.priority == INVALID_INT or event.cooldownTurns == INVALID_INT:
			return false
		if event.oneShot and event.cooldownTurns > 0:
			push_error("EventTable: 일회성 사건에는 대기 턴을 지정할 수 없습니다. %s" % event.id)
			return false
		var condition: EventConditionData = EventConditionData.new()
		for field: String in ["minCycle", "maxCycle", "minTurn", "maxStability"]:
			var value: int = _ReadInt(row, field, 0, TABLE, row.eventId)
			if value == INVALID_INT:
				return false
			condition.set(field, value)
		if condition.maxStability > 100 or (condition.maxCycle > 0 and condition.minCycle > condition.maxCycle):
			push_error("EventTable: 안정도 또는 사이클 범위 오류. %s" % event.id)
			return false
		for field: String in ["requiredFacilityIds", "requiredStoryFlags", "excludedStoryFlags", "requiredIntelIds"]:
			if not _ReadEventIds(row[field], condition.get(field)):
				push_error("EventTable: 빈 ID 또는 중복 ID. %s / %s" % [event.id, field])
				return false
		for id: StringName in condition.requiredFacilityIds:
			if facilities.GetFacilityData(id) == null:
				push_error("EventTable: 미등록 시설. %s / %s" % [event.id, id])
				return false
		for flag: StringName in condition.requiredStoryFlags:
			if condition.excludedStoryFlags.has(flag):
				push_error("EventTable: 필수 플래그와 제외 플래그 중복. %s / %s" % [event.id, flag])
				return false
		event.condition = condition
		catalog.events.append(event)
	return true


static func _ReadEventIds(text: String, ids: Array[StringName]) -> bool:
	if text.is_empty():
		return true
	for part: String in text.split("|"):
		var id: StringName = StringName(part.strip_edges())
		if id == &"" or ids.has(id):
			return false
		ids.append(id)
	return true


static func _LoadEventChoices(catalog: EventCatalog) -> bool:
	var changes: Array[String] = ["goldChange", "foodChange", "woodChange", "stoneChange",
		"ironChange", "magicStoneChange", "stabilityChange"]
	var lists: Array[String] = ["setStoryFlags", "clearStoryFlags", "intelToAdd", "regionsToUnlock"]
	var required: Array[String] = ["eventId", "choiceId", "displayText", "resultText"]
	required.append_array(changes)
	required.append_array(lists)
	var rows: Array[Dictionary] = []
	if not CSVLoader.ReadRows(_GetTablePath("tycoon", "EventChoiceTable"), rows, required):
		return false
	for row: Dictionary in rows:
		var event: EventData = catalog.GetEventData(StringName(row.eventId))
		var choice: EventChoiceData = EventChoiceData.new()
		choice.id = StringName(row.choiceId)
		choice.displayText = row.displayText
		choice.resultText = row.resultText
		if (event == null or choice.id == &"" or event.GetChoiceData(choice.id) != null
				or choice.displayText.is_empty() or choice.resultText.is_empty()):
			push_error("EventChoiceTable: 이벤트 참조, 선택지 ID 또는 문구 오류. %s / %s" % [row.eventId, choice.id])
			return false
		var result: EventResultData = EventResultData.new()
		for field: String in changes:
			var amount: String = row[field]
			if not amount.is_valid_int():
				push_error("EventChoiceTable: 정수 필요. %s / %s / %s" % [event.id, choice.id, field])
				return false
			result.set(field, amount.to_int())
		for field: String in lists:
			if not _ReadEventIds(row[field], result.get(field)):
				push_error("EventChoiceTable: 빈 ID 또는 중복 ID. %s / %s / %s" % [event.id, choice.id, field])
				return false
		for flag: StringName in result.setStoryFlags:
			if result.clearStoryFlags.has(flag):
				push_error("EventChoiceTable: 설정과 해제 플래그 중복. %s / %s / %s" % [event.id, choice.id, flag])
				return false
		choice.result = result
		event.choices.append(choice)
	for event: EventData in catalog.events:
		if event.choices.is_empty():
			push_error("EventChoiceTable: 선택지 누락. %s" % event.id)
			return false
	return true


static func _LoadGuildInvitations(catalog: EventCatalog, facilities: FacilityCatalog) -> EventCatalog:
	var rows: Array[Dictionary] = []
	var path: String = _GetTablePath("tycoon", "GuildInvitationTable")
	if not CSVLoader.ReadRows(path, rows, [
		"eventId", "branchId", "requiredFacilityIds", "title", "description",
		"inviteResult", "aidResult", "aidResource", "aidAmount", "priority"
	]):
		return null
	var branches: Array[StringName] = []
	for row: Dictionary in rows:
		var id: StringName = StringName(row.eventId)
		var branch: FacilityData = facilities.GetFacilityData(StringName(row.branchId))
		if id == &"" or catalog.GetEventData(id) != null or branch == null or branches.has(branch.id):
			push_error("GuildInvitationTable: 이벤트 또는 지부 ID 오류. %s / %s" % [id, row.branchId])
			return null
		var event: EventData = _GuildInvitation(row, branch, facilities)
		if event == null:
			push_error("GuildInvitationTable: 초청 이벤트 데이터 오류. %s" % id)
			return null
		branches.append(branch.id)
		catalog.events.append(event)
	for facility: FacilityData in facilities.facilities:
		if facility.groupId == FacilityCatalog.GUILD_GROUP and not branches.has(facility.id):
			push_error("GuildInvitationTable: 초청 이벤트 누락. %s" % facility.id)
			return null
	return catalog


static func _GuildInvitation(row: Dictionary, branch: FacilityData, facilities: FacilityCatalog) -> EventData:
	if branch.groupId != FacilityCatalog.GUILD_GROUP or branch.category != FacilityData.Category.FUNCTIONAL:
		return null
	for field: String in ["title", "description", "inviteResult", "aidResult"]:
		if row[field].is_empty():
			return null
	# 건설 조건과 초청 결과가 같은 플래그를 가리키도록 기존 선수조건에서 가져온다.
	var rule: FacilityData.Requirement
	for requirement: FacilityData.Requirement in branch.requirements:
		if requirement.kind == FacilityData.Requirement.Kind.STORY_FLAG:
			if rule != null:
				return null
			rule = requirement
	if rule == null:
		return null
	var event: EventData = EventData.new()
	event.id = StringName(row.eventId)
	event.displayName = row.title
	event.description = row.description
	event.priority = _ReadInt(row, "priority", 0, "GuildInvitationTable", row.eventId)
	if event.priority == INVALID_INT:
		return null
	event.triggerChance = Math.RATIO_SCALE
	event.oneShot = true
	event.condition = EventConditionData.new()
	event.condition.availableFacilityId = branch.id
	var names: PackedStringArray = []
	for key: String in row.requiredFacilityIds.split("|"):
		var source: FacilityData = facilities.GetFacilityData(StringName(key.strip_edges()))
		if source == null or source.groupId == branch.groupId or event.condition.requiredFacilityIds.has(source.id):
			return null
		event.condition.requiredFacilityIds.append(source.id)
		names.append(source.displayName)
	if names.is_empty():
		return null

	var aid: EventChoiceData = EventChoiceData.new()
	aid.id = &"aid"
	aid.result = EventResultData.new()
	var amount: int = _ReadInt(row, "aidAmount", 1, "GuildInvitationTable", row.eventId)
	if amount == INVALID_INT:
		return null
	var resourceName: String
	match row.aidResource:
		"gold":
			aid.result.goldChange = amount
			resourceName = "금화"
		"stone":
			aid.result.stoneChange = amount
			resourceName = "석재"
		"iron":
			aid.result.ironChange = amount
			resourceName = "철광석"
		_:
			return null
	var reward: String = "%s +%d" % [resourceName, amount]
	aid.displayText = "%s 받기  ·  이번 회차 지부 포기" % reward
	aid.resultText = "%s\n%s" % [row.aidResult, reward]
	rule.declinedFlag = StringName("%s_declined" % branch.id)
	aid.result.setStoryFlags.append(rule.declinedFlag)
	event.condition.excludedStoryFlags.append(rule.targetId)
	event.condition.excludedStoryFlags.append(rule.declinedFlag)
	rule.label = "%s 완공 후 초청 수락 필요" % " · ".join(names)

	var invite: EventChoiceData = EventChoiceData.new()
	invite.id = &"invite"
	invite.result = EventResultData.new()
	invite.result.setStoryFlags.append(rule.targetId)
	invite.displayText = "%s 건설 해금" % branch.displayName
	invite.resultText = "%s\n기능 탭에서 %s 건설이 해금됐습니다. 건설 비용은 별도입니다." % [row.inviteResult, branch.displayName]
	event.choices.append(invite)
	event.choices.append(aid)
	return event


static func LoadTycoonInitialData(catalog: FacilityCatalog) -> TycoonInitialData:
	var table := "TycoonInitialTable"
	var rows := CSVLoader.Load(_GetTablePath("tycoon", table))
	if rows.size() != 1:
		push_error("TycoonInitialTable: 초기 마을 데이터가 한 행 필요합니다.")
		return null

	var data := TycoonInitialData.new()
	for field: String in ["gold", "food", "wood", "stone", "iron", "magicStone", "population", "stability"]:
		if not rows[0].has(field):
			push_error("TycoonInitialTable: 누락된 열 " + field)
			return null
		var value := _ReadInt(rows[0], field, 0, table)
		if value == INVALID_INT:
			return null
		if field == "stability" and value > StabilitySystem.MAX_STABILITY:
			push_error("TycoonInitialTable: 안정도 상한을 초과했습니다.")
			return null
		data.amounts[StringName(field)] = value

	var facilities := "TycoonInitialFacilityTable"
	var path := _GetTablePath("tycoon", facilities)
	if not FileAccess.file_exists(path):
		push_error("초기 시설 파일을 찾을 수 없습니다: " + path)
		return null
	for row: Dictionary in CSVLoader.Load(path):
		var id := StringName(row.get("facilityId", ""))
		var facility := catalog.GetFacilityData(id)
		if id == &"" or facility == null or data.facilityLevels.has(id):
			push_error("TycoonInitialFacilityTable: 미등록 또는 중복 시설 " + String(id))
			return null
		if not row.has("level"):
			push_error("TycoonInitialFacilityTable: level 열이 필요합니다.")
			return null
		var level := _ReadInt(row, "level", 0, facilities, String(id))
		if level == INVALID_INT:
			return null
		if (facility.IsLevelBased() and facility.GetLevelData(level) == null
				or not facility.IsLevelBased() and level != 0):
			push_error("TycoonInitialFacilityTable: 잘못된 시설 레벨 %s Lv.%d" % [id, level])
			return null
		data.facilityLevels[id] = level

	data.amounts.make_read_only()
	data.facilityLevels.make_read_only()
	return data


static func LoadCharacterData() -> Dictionary[int, CharacterData]:
	var tablePath: String = _GetTablePath("character", "CharacterTable")
	var rows: Array[Dictionary] = CSVLoader.Load(tablePath)

	var characterDataByKey: Dictionary[int, CharacterData] = { }

	for row: Dictionary in rows:
		var characterKeyText: String = row["characterKey"].strip_edges()
		if characterKeyText.is_empty():
			continue

		var characterKey: int = _ReadInt(row, "characterKey", 0, "CharacterTable")
		if characterKey == INVALID_INT:
			continue

		if characterDataByKey.has(characterKey):
			push_error("CharacterTable에 중복 characterKey가 있습니다. key: " + str(characterKey))
			continue

		var context: String = "key: " + str(characterKey)

		var characterName: String = row["characterName"]
		if characterName.is_empty():
			push_error("CharacterTable characterName이 비어있습니다. " + context)
			continue

		var characterTypeName: String = row["characterType"].strip_edges()
		var characterType: CharacterType.Type
		match characterTypeName:
			"ALLY":
				characterType = CharacterType.ALLY
			"COMMAND_POST":
				characterType = CharacterType.COMMAND_POST
			"TOWER":
				characterType = CharacterType.TOWER
			"MACHINE":
				characterType = CharacterType.MACHINE
			"TRAP":
				characterType = CharacterType.TRAP
			"ENEMY":
				characterType = CharacterType.ENEMY
			_:
				push_error("CharacterTable characterType이 올바르지 않습니다. " + context)
				continue

		var targetPolicyName: String = row["targetPolicyId"].strip_edges()
		if characterType == CharacterType.ENEMY:
			if targetPolicyName.is_empty():
				push_error("GameDataLoader: ENEMY의 targetPolicyId가 누락되었습니다. " + context)
				continue
			if not CharacterData.TargetPolicyId.has(targetPolicyName):
				push_error(
					"GameDataLoader: 지원하지 않는 targetPolicyId입니다. "
					+ context + ", targetPolicyId: " + targetPolicyName
				)
				continue
		else:
			if not targetPolicyName.is_empty():
				push_error("GameDataLoader: ENEMY가 아닌 캐릭터에 targetPolicyId가 설정되었습니다. " + context)
				continue

		var triggerName: String = row["triggerId"].strip_edges()
		if characterType == CharacterType.TRAP:
			if triggerName.is_empty():
				push_error("GameDataLoader: TRAP의 triggerId가 누락되었습니다. " + context)
				continue
			if not CharacterData.TriggerId.has(triggerName):
				push_error(
					"GameDataLoader: 지원하지 않는 triggerId입니다. "
					+ context + ", triggerId: " + triggerName
				)
				continue
		else:
			if not triggerName.is_empty():
				push_error("GameDataLoader: TRAP이 아닌 캐릭터에 triggerId가 설정되었습니다. " + context)
				continue

		var resourceName: String = "Unit_" + str(characterKey)

		var iconPath: String = (
			ASSET_BASE_PATH
			.path_join("picture")
			.path_join("units")
			.path_join(characterTypeName)
			.path_join(resourceName + ".png")
		)
		var parchmentIconPath: String = (
			ASSET_BASE_PATH
			.path_join("picture")
			.path_join("ui")
			.path_join("parchment")
			.path_join(characterTypeName)
			.path_join(resourceName + ".png")
		)

		var maxHp: int = _ReadInt(row, "maxHp", 1, "CharacterTable", context)
		if maxHp == INVALID_INT:
			continue

		var maxMp: int = _ReadInt(row, "maxMp", 0, "CharacterTable", context)
		if maxMp == INVALID_INT:
			continue

		var hpRegen: int = _ReadInt(row, "hpRegen", 0, "CharacterTable", context)
		if hpRegen == INVALID_INT:
			continue

		var mpRegen: int = _ReadInt(row, "mpRegen", 0, "CharacterTable", context)
		if mpRegen == INVALID_INT:
			continue

		var atk: int = _ReadInt(row, "atk", 0, "CharacterTable", context)
		if atk == INVALID_INT:
			continue

		var magicAtk: int = _ReadInt(row, "magicAtk", 0, "CharacterTable", context)
		if magicAtk == INVALID_INT:
			continue

		var def: int = _ReadInt(row, "def", 0, "CharacterTable", context)
		if def == INVALID_INT:
			continue

		var magicDef: int = _ReadInt(row, "magicDef", 0, "CharacterTable", context)
		if magicDef == INVALID_INT:
			continue

		var moveSpeed: int = _ReadInt(row, "moveSpeed", 0, "CharacterTable", context)
		if moveSpeed == INVALID_INT:
			continue

		var attackIntervalFrames: int = _ReadInt(
			row,
			"attackIntervalFrames",
			0,
			"CharacterTable",
			context,
		)
		if attackIntervalFrames == INVALID_INT:
			continue

		var atkRange: int = _ReadInt(row, "atkRange", 0, "CharacterTable", context)
		if atkRange == INVALID_INT:
			continue

		var acquisitionRange: int = _ReadInt(row, "acquisitionRange", 0, "CharacterTable", context)
		if acquisitionRange == INVALID_INT:
			continue

		var stats: CharacterStats = CharacterStats.new(
			maxHp,
			maxMp,
			hpRegen,
			mpRegen,
			atk,
			magicAtk,
			def,
			magicDef,
			moveSpeed,
			attackIntervalFrames,
			atkRange,
			acquisitionRange,
		)

		var characterData: CharacterData = CharacterData.new(
			characterKey,
			characterName,
			characterType,
			iconPath,
			parchmentIconPath,
			stats,
			CharacterData.TargetPolicyId.get(targetPolicyName),
			CharacterData.TriggerId.get(triggerName),
		)
		characterDataByKey[characterKey] = characterData

	characterDataByKey.make_read_only()
	return characterDataByKey


static func LoadMercenaryData() -> Dictionary[int, MercenaryData]:
	var tablePath: String = _GetTablePath("mercenary", "MercenaryTable")
	var rows: Array[Dictionary] = CSVLoader.Load(tablePath)

	var mercenaryDataByKey: Dictionary[int, MercenaryData] = { }
	var usedCharacterKeys: Dictionary[int, bool] = { }

	for row: Dictionary in rows:
		var mercenaryKey: int = _ReadInt(row, "mercenaryKey", 0, "MercenaryTable")
		if mercenaryKey == INVALID_INT:
			continue

		if mercenaryDataByKey.has(mercenaryKey):
			push_error("MercenaryTable에 중복 mercenaryKey가 있습니다. key: " + str(mercenaryKey))
			continue

		var context: String = "key: " + str(mercenaryKey)

		var characterKey: int = _ReadInt(row, "characterKey", 10000, "MercenaryTable", context)
		if characterKey == INVALID_INT:
			continue

		if usedCharacterKeys.has(characterKey):
			push_error(
				"MercenaryTable에 중복 characterKey가 있습니다. " + context
				+ ", characterKey: " + str(characterKey)
			)
			continue

		var name: String = row["name"].strip_edges()
		if name.is_empty():
			push_error("MercenaryTable name이 비어있습니다. " + context)
			continue

		var isHeroValue: Variant = _ReadBool(row, "isHero", "MercenaryTable", context)
		if isHeroValue == null:
			continue

		var isHero: bool = isHeroValue

		var resourceName: String = "Unit_" + str(characterKey)
		var iconPath: String = (
			ASSET_BASE_PATH
			.path_join("picture")
			.path_join("mercenaries")
			.path_join(resourceName + ".png")
		)
		var parchmentIconPath: String = (
			ASSET_BASE_PATH
			.path_join("picture")
			.path_join("ui")
			.path_join("parchment")
			.path_join("MERCENARY")
			.path_join(resourceName + ".png")
		)

		var mercenaryData: MercenaryData = MercenaryData.new(
			mercenaryKey,
			characterKey,
			name,
			isHero,
			iconPath,
			parchmentIconPath,
		)

		mercenaryDataByKey[mercenaryKey] = mercenaryData
		usedCharacterKeys[characterKey] = true

	mercenaryDataByKey.make_read_only()
	return mercenaryDataByKey


static func LoadMercenaryBuffData() -> Dictionary[int, Array]:
	var tablePath: String = _GetTablePath("mercenary", "MercenaryBuffTable")
	var rows: Array[Dictionary] = CSVLoader.Load(tablePath)

	var mercenaryBuffDataByKey: Dictionary[int, Array] = { }
	var usedStatTypesByMercenaryKey: Dictionary[int, Dictionary] = { }

	for row: Dictionary in rows:
		var mercenaryKey: int = _ReadInt(row, "mercenaryKey", 0, "MercenaryBuffTable")
		if mercenaryKey == INVALID_INT:
			continue

		var context: String = "key: " + str(mercenaryKey)

		var statTypeText: String = row["statType"].strip_edges()
		if statTypeText.is_empty():
			push_error("MercenaryBuffTable statType이 비어있습니다. " + context)
			continue

		if not CharacterStats.Type.has(statTypeText):
			push_error("MercenaryBuffTable statType이 올바르지 않습니다. " + context)
			continue

		var statType: CharacterStats.Type = CharacterStats.Type[statTypeText]
		if not CharacterStats.IsValidType(statType):
			push_error("MercenaryBuffTable statType이 올바르지 않습니다. " + context)
			continue

		if not usedStatTypesByMercenaryKey.has(mercenaryKey):
			usedStatTypesByMercenaryKey[mercenaryKey] = { }

		var usedStatTypes: Dictionary = usedStatTypesByMercenaryKey[mercenaryKey]
		if usedStatTypes.has(statType):
			push_error(
				"MercenaryBuffTable에 같은 용병의 중복 statType이 있습니다. "
				+ context + ", statType: " + statTypeText
			)
			continue

		usedStatTypes[statType] = true

		var flatValue: int = _ReadInt(row, "flatValue", 0, "MercenaryBuffTable", context)
		if flatValue == INVALID_INT:
			continue

		var ratioValue: int = _ReadInt(row, "ratioValue", 0, "MercenaryBuffTable", context)
		if ratioValue == INVALID_INT:
			continue

		var mercenaryBuffData: MercenaryBuffData = MercenaryBuffData.new(
			mercenaryKey,
			statType,
			flatValue,
			ratioValue,
		)

		if not mercenaryBuffDataByKey.has(mercenaryKey):
			var buffDataList: Array[MercenaryBuffData] = []
			mercenaryBuffDataByKey[mercenaryKey] = buffDataList

		var buffDataList: Array[MercenaryBuffData] = mercenaryBuffDataByKey[mercenaryKey]
		buffDataList.append(mercenaryBuffData)

	for mercenaryKey: int in mercenaryBuffDataByKey:
		mercenaryBuffDataByKey[mercenaryKey].make_read_only()

	mercenaryBuffDataByKey.make_read_only()
	return mercenaryBuffDataByKey


static func LoadDefenseActiveData() -> Dictionary[int, DefenseActiveData]:
	const TABLE: String = "DefenseActiveTable"
	var rows: Array[Dictionary] = CSVLoader.Load(_GetTablePath("defense", TABLE))
	var byKey: Dictionary[int, DefenseActiveData] = { }
	for row: Dictionary in rows:
		if not row.has_all([
			"activeKey", "activeName", "kind", "speed", "delayMs", "radius",
			"atk", "magicAtk", "stunMs", "cooldownMs", "defaultUnlocked",
		]):
			push_error(TABLE + " 필수 열이 누락되었습니다.")
			break

		var key: int = _ReadInt(row, "activeKey", 0, TABLE)
		if key == INVALID_INT:
			continue
		var context: String = "activeKey: " + str(key)
		if byKey.has(key):
			push_error(TABLE + " 중복 " + context)
			continue
		if row["activeName"].is_empty() or not DefenseActiveData.Kind.has(row["kind"]):
			push_error(TABLE + " 이름 또는 종류가 올바르지 않습니다. " + context)
			continue

		var data: DefenseActiveData = DefenseActiveData.new()
		data.activeKey = key
		data.activeName = row["activeName"]
		data.iconPath = ASSET_BASE_PATH.path_join("picture/defense/Active_%d.svg" % key)
		data.kind = DefenseActiveData.Kind[row["kind"]]
		data.speed = _ReadInt(row, "speed", 0, TABLE, context)
		data.delayMs = _ReadInt(row, "delayMs", 0, TABLE, context)
		data.radius = _ReadInt(row, "radius", 1, TABLE, context)
		data.atk = _ReadInt(row, "atk", 0, TABLE, context)
		data.magicAtk = _ReadInt(row, "magicAtk", 0, TABLE, context)
		data.stunMs = _ReadInt(row, "stunMs", 0, TABLE, context)
		data.cooldownMs = _ReadInt(row, "cooldownMs", 1, TABLE, context)
		var unlocked: Variant = _ReadBool(row, "defaultUnlocked", TABLE, context)
		if unlocked == null or INVALID_INT in [
			data.speed, data.delayMs, data.radius, data.atk, data.magicAtk, data.stunMs, data.cooldownMs,
		]:
			continue
		data.defaultUnlocked = unlocked
		if (data.kind == DefenseActiveData.Kind.LIGHTNING) != (data.speed == 0):
			push_error(TABLE + " 번개는 속도 0, 투사체는 양수가 필요합니다. " + context)
			continue
		if data.atk + data.magicAtk + data.stunMs == 0:
			push_error(TABLE + " 피해 또는 기절 효과가 필요합니다. " + context)
			continue
		byKey[key] = data

	byKey.make_read_only()
	return byKey


static func LoadDefenseSpawnData() -> Dictionary[int, Array]:
	var tablePath: String = _GetTablePath("defense", "DefenseSpawnTable")
	var rows: Array[Dictionary] = []
	if not CSVLoader.ReadRows(tablePath, rows, [
		"cycle", "wave", "spawnTimeMs", "spawnPointKey", "characterKey", "count",
	]):
		# 잘못된 행을 제외하고 읽은 일부 웨이브만으로 전투가 시작되지 않도록 한다.
		rows.clear()

	var spawnDataByCycle: Dictionary[int, Array] = { }
	var invalidCycles: Dictionary[int, bool] = {}

	for row: Dictionary in rows:
		var cycle: int = _ReadInt(row, "cycle", 1, "DefenseSpawnTable")
		if cycle == INVALID_INT:
			spawnDataByCycle.clear()
			break

		var cycleContext: String = "cycle: " + str(cycle)
		var wave: int = _ReadInt(row, "wave", 1, "DefenseSpawnTable", cycleContext)
		var spawnTimeMs: int = _ReadInt(row, "spawnTimeMs", 0, "DefenseSpawnTable", cycleContext)
		var spawnPointKey: int = _ReadInt(row, "spawnPointKey", 0, "DefenseSpawnTable", cycleContext)
		var characterKey: int = _ReadInt(row, "characterKey", 0, "DefenseSpawnTable", cycleContext)
		var count: int = _ReadInt(row, "count", 1, "DefenseSpawnTable", cycleContext)
		if INVALID_INT in [wave, spawnTimeMs, spawnPointKey, characterKey, count]:
			# 잘못된 행만 빠진 채로 전투가 시작되면 예정된 적을 전부 처치하지 않아도 승리한다.
			invalidCycles[cycle] = true
			continue

		var spawnData: DefenseSpawnData = DefenseSpawnData.new(
			spawnTimeMs,
			spawnPointKey,
			characterKey,
			count,
			wave,
		)

		if not spawnDataByCycle.has(cycle):
			var spawnDataList: Array[DefenseSpawnData] = []
			spawnDataByCycle[cycle] = spawnDataList

		var spawnDataList: Array[DefenseSpawnData] = spawnDataByCycle[cycle]
		spawnDataList.append(spawnData)

	for cycle: int in invalidCycles:
		spawnDataByCycle.erase(cycle)

	for cycle: int in spawnDataByCycle:
		var spawnDataList: Array[DefenseSpawnData] = spawnDataByCycle[cycle]
		spawnDataList.sort_custom(_CompareDefenseSpawnTime)
		spawnDataList.make_read_only()

	spawnDataByCycle.make_read_only()

	return spawnDataByCycle

#endregion


#region Validate

static func ValidateMercenaryBuffDataReferences(
	mercenaryBuffDataByKey: Dictionary[int, Array],
	mercenaryDataByKey: Dictionary[int, MercenaryData],
) -> bool:
	var isValid: bool = true

	for mercenaryKey: int in mercenaryBuffDataByKey:
		if mercenaryDataByKey.has(mercenaryKey):
			continue

		push_error("MercenaryBuffTable에 존재하지 않는 mercenaryKey가 있습니다. key: " + str(mercenaryKey))
		isValid = false

	return isValid


static func ValidateDefenseSpawnDataReferences(
	spawnDataByCycle: Dictionary[int, Array],
	characterDataByKey: Dictionary[int, CharacterData],
) -> bool:
	var isValid: bool = true

	for cycle: int in spawnDataByCycle:
		var spawnDataList: Array[DefenseSpawnData] = spawnDataByCycle[cycle]
		for spawnData: DefenseSpawnData in spawnDataList:
			var characterData: CharacterData = characterDataByKey.get(spawnData.characterKey)
			if characterData == null:
				push_error(
					"DefenseSpawnTable에 존재하지 않는 characterKey가 있습니다. cycle: "
					+ str(cycle) + ", key: " + str(spawnData.characterKey)
				)
				isValid = false
				continue

			if characterData.characterType != CharacterType.ENEMY:
				push_error(
					"DefenseSpawnTable에는 ENEMY 타입만 등록할 수 있습니다. cycle: "
					+ str(cycle) + ", key: " + str(spawnData.characterKey)
				)
				isValid = false

	return isValid

#endregion


#region Utility

static func _ReadInt(
	row: Dictionary,
	fieldName: String,
	minValue: int,
	tableName: String,
	context: String = "",
) -> int:
	var text: String = row[fieldName]

	if not text.is_valid_int():
		var message: String = "%s %s는 정수여야 합니다." % [tableName, fieldName]
		if not context.is_empty():
			message += " " + context

		push_error(message)
		return INVALID_INT

	var value: int = text.to_int()
	if value < minValue:
		var message: String = "%s %s는 %d 이상이어야 합니다." % [tableName, fieldName, minValue]
		if not context.is_empty():
			message += " " + context

		push_error(message)
		return INVALID_INT

	return value


static func _ReadBool(
	row: Dictionary,
	fieldName: String,
	tableName: String,
	context: String = "",
) -> Variant:
	var text: String = row[fieldName].strip_edges()
	match text:
		"1":
			return true
		"0":
			return false
		_:
			var message: String = ("%s %s는 1/0이어야 합니다." % [tableName, fieldName])

			if not context.is_empty():
				message += " " + context

			push_error(message)
			return null


static func _CompareDefenseSpawnTime(a: DefenseSpawnData, b: DefenseSpawnData) -> bool:
	if a.spawnTimeMs == b.spawnTimeMs:
		return a.wave < b.wave
	return a.spawnTimeMs < b.spawnTimeMs


static func _GetTablePath(category: String, tableName: String) -> String:
	return GAME_DATA_PATH.path_join(category).path_join(tableName + ".csv")

#endregion
