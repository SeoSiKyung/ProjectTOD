extends "res://ui/tycoon/visits/VisitInterior.gd"

const Effect = FacilityEffectData.EffectType


func _ready() -> void:
	super()
	%Work.pressed.connect(_ShowReport)


func _ShowReport() -> void:
	var data: FacilityData = GameDataManager.GetFacilityCatalog().GetFacilityData(_facilityId)
	var town: SettlementState = _manager.GetSettlement()
	var level: int = town.GetFacility(_facilityId).level
	var task: ConstructionTask = town.GetConstructionTask(_facilityId)
	_overlay.Open(tr("%s     ·     Lv.%d") % [tr(data.displayName), level])
	_overlay.AddText(tr(data.description))
	if task != null:
		_overlay.AddText(tr("Lv.%d 강화 중     ·     완공까지 %d턴") % [task.targetLevel, task.remainingTurns])
	_overlay.AddEntry(HSeparator.new())
	_overlay.AddText(tr("레벨별 기본 성능"), true)
	for index in range(1, data.GetMaxLevel() + 1):
		var info: FacilityLevelData = data.GetLevelData(index)
		var line: String = "Lv.%d     %s" % [index, _FormatEffects(info)]
		if index == level:
			line += tr("     ·     현재 단계")
		elif index > level and (task == null or index != task.targetLevel):
			line += tr("     ·     강화 소요 %d턴") % info.constructionTurns
		_overlay.AddText(line)


func _FormatEffects(info: FacilityLevelData) -> String:
	var parts: PackedStringArray = []
	for effect: FacilityEffectData in info.effects:
		match effect.type:
			Effect.WALL_MAX_HP, Effect.WATCHTOWER_MAX_HP:
				parts.append(tr("최대 체력 %d") % effect.value)
			Effect.WALL_ARCHER_CAPACITY, Effect.WATCHTOWER_ARCHER_CAPACITY:
				parts.append(tr("궁병 수용 %d명") % effect.value if effect.value > 0 else tr("궁병 배치 불가"))
			Effect.BASIC_TROOP_ATTACK_BONUS:
				parts.append(tr("방패병·창병·궁병 공격력 %+d") % effect.value)
	return "     ·     ".join(parts)

