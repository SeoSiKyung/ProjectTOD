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


static func LoadDefenseSpawnData() -> Dictionary[int, Array]:
	var tablePath: String = _GetTablePath("defense", "DefenseSpawnTable")
	var rows: Array[Dictionary] = CSVLoader.Load(tablePath)

	var spawnDataByCycle: Dictionary[int, Array] = { }

	for row: Dictionary in rows:
		var cycle: int = _ReadInt(row, "cycle", 1, "DefenseSpawnTable")
		if cycle == INVALID_INT:
			continue

		var cycleContext: String = "cycle: " + str(cycle)

		var spawnTimeMs: int = _ReadInt(row, "spawnTimeMs", 0, "DefenseSpawnTable", cycleContext)
		if spawnTimeMs == INVALID_INT:
			continue

		var spawnPointKey: int = _ReadInt(
			row,
			"spawnPointKey",
			0,
			"DefenseSpawnTable",
			cycleContext,
		)
		if spawnPointKey == INVALID_INT:
			continue

		var characterKey: int = _ReadInt(row, "characterKey", 0, "DefenseSpawnTable", cycleContext)
		if characterKey == INVALID_INT:
			continue

		var count: int = _ReadInt(
			row,
			"count",
			1,
			"DefenseSpawnTable",
			"cycle: %d, key: %d" % [cycle, characterKey],
		)
		if count == INVALID_INT:
			continue

		var spawnData: DefenseSpawnData = DefenseSpawnData.new(
			spawnTimeMs,
			spawnPointKey,
			characterKey,
			count,
		)

		if not spawnDataByCycle.has(cycle):
			var spawnDataList: Array[DefenseSpawnData] = []
			spawnDataByCycle[cycle] = spawnDataList

		var spawnDataList: Array[DefenseSpawnData] = spawnDataByCycle[cycle]
		spawnDataList.append(spawnData)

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
	return a.spawnTimeMs < b.spawnTimeMs


static func _GetTablePath(category: String, tableName: String) -> String:
	return GAME_DATA_PATH.path_join(category).path_join(tableName + ".csv")

#endregion
