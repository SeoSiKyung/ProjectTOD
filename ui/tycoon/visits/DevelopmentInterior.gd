extends "res://ui/tycoon/visits/VisitInterior.gd"

const Kind = FacilityData.Requirement.Kind
const Reason = BuildCheckResult.Reason


func _ready() -> void:
	super()
	%Work.pressed.connect(_ShowReport)


func _ShowReport() -> void:
	var catalog: FacilityCatalog = GameDataManager.GetFacilityCatalog()
	var data: FacilityData = catalog.GetFacilityData(_facilityId)
	var town: SettlementState = _manager.GetSettlement()
	var stats: DerivedStats = _manager.GetCurrentStats()
	var level: int = town.GetFacility(_facilityId).level
	var task: ConstructionTask = town.GetConstructionTask(_facilityId)
	_overlay.Open(tr("%s     ·     Lv.%d") % [tr(data.displayName), level])
	if task != null:
		_overlay.AddText(tr("Lv.%d 강화 중     ·     완공까지 %d턴") % [task.targetLevel, task.remainingTurns])
	match _facilityId:
		&"residence":
			_overlay.AddText(tr("인구 %d / %d명     ·     다음 턴 예상 변화 %+d명     ·     발전 수치 %d") % [
				town.population, _manager.GetMaxPopulation(), _manager.PreviewNextTurn().populationChange, stats.development
			])
			_ShowLevels(data, level)
			_ShowRequirements(catalog, Kind.DEVELOPMENT)
		&"workshop":
			_overlay.AddText(tr("마을 기술력 %d") % stats.technology)
			_ShowLevels(data, level)
			_ShowRequirements(catalog, Kind.TECHNOLOGY)
		&"magic_tower":
			_overlay.AddText(tr("마을 기술력 %d") % stats.technology)
			_ShowRequirements(catalog, Kind.FACILITY)


func _ShowLevels(data: FacilityData, current: int) -> void:
	for level in range(1, data.GetMaxLevel() + 1):
		var parts: PackedStringArray = []
		for effect: FacilityEffectData in data.GetLevelData(level).effects:
			match effect.type:
				FacilityEffectData.EffectType.TECHNOLOGY:
					parts.append(tr("기술력 %+d") % effect.value)
				FacilityEffectData.EffectType.MAX_POPULATION:
					parts.append(tr("최대 인구 %+d명") % effect.value)
				FacilityEffectData.EffectType.DEVELOPMENT:
					parts.append(tr("발전 수치 %+d") % effect.value)
		var line: String = "Lv.%d     %s" % [level, "     ·     ".join(parts)]
		if level == current:
			line += tr("     ·     현재 단계")
		_overlay.AddText(line)


func _ShowRequirements(catalog: FacilityCatalog, kind: FacilityData.Requirement.Kind) -> void:
	_overlay.AddEntry(HSeparator.new())
	_overlay.AddText(tr("관련 시설 건설 조건"), true)
	for target: FacilityData in catalog.facilities:
		var related: bool = false
		var conditions: PackedStringArray = []
		for rule: FacilityData.Requirement in target.requirements:
			if rule.kind == kind and (kind != Kind.FACILITY or rule.targetId == _facilityId):
				related = true
			match rule.kind:
				Kind.FACILITY:
					conditions.append(tr("%s Lv.%d") % [tr(rule.label), rule.minimum])
				Kind.TECHNOLOGY:
					conditions.append(tr("기술력 %d") % rule.minimum)
				Kind.DEVELOPMENT:
					conditions.append(tr("발전 수치 %d") % rule.minimum)
				Kind.DEFENSE_WINS:
					conditions.append(tr("방어 성공 %d회") % rule.minimum)
				Kind.STORY_FLAG:
					conditions.append(tr(rule.label))
		if related:
			_overlay.AddText("%s     ·     %s     ·     %s" % [
				tr(target.displayName), " + ".join(conditions), _BuildStatus(_manager.CheckBuild(target.id))
			])


func _BuildStatus(check: BuildCheckResult) -> String:
	match check.reason:
		Reason.NONE:
			return tr("건설 가능")
		Reason.ALREADY_EXISTS:
			return tr("건설 완료")
		Reason.UNDER_CONSTRUCTION:
			return tr("건설 중")
		Reason.REQUIREMENT_NOT_MET:
			return tr("선수조건 미달")
		Reason.INSUFFICIENT_RESOURCES:
			return tr("자원 부족")
		Reason.FUNCTIONAL_LIMIT, Reason.GROUP_LIMIT:
			return tr("건설 한도 도달")
		_:
			return tr("건설 불가")

