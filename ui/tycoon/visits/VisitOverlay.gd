extends ColorRect


func _ready() -> void:
	%Close.pressed.connect(hide)


func Open(title: String) -> void:
	for child in %Entries.get_children():
		%Entries.remove_child(child)
		child.queue_free()
	%Title.text = title
	%Page.scroll_vertical = 0
	show()
	%Close.get_node("Button").grab_focus()


func AddEntry(node: Control) -> void:
	%Entries.add_child(node)


func AddText(text: String, heading: bool = false) -> void:
	var label: Label = Label.new()
	label.theme_type_variation = &"ParchmentTitleLabel" if heading else &"ParchmentLabel"
	label.add_theme_font_size_override("font_size", 26 if heading else 22)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.text = text
	%Entries.add_child(label)


func ShowJournal(ids: Array[StringName], catalog: EventCatalog) -> void:
	Open(tr("정보 기록"))
	if ids.is_empty():
		AddText(tr("아직 수집한 정보가 없습니다."))
	for id in ids:
		AddText(tr(catalog.intelNames.get(id, String(id))), true)
		if catalog.intelDescriptions.has(id):
			AddText(tr(catalog.intelDescriptions[id]))


func ShowProduction(town: SettlementState, data: FacilityData, resourceName: String,
		stock: int, income: int, incomeType: FacilityEffectData.EffectType) -> void:
	var state: FacilityState = town.GetFacility(data.id)
	var facilityName: String = tr(data.displayName)
	Open(tr("%s 생산 현황     ·     %s Lv.%d") % [resourceName, facilityName, state.level])
	AddText(tr("보유 %s %d     ·     마을 전체 생산량 %+d / 턴") % [resourceName, stock, income])
	AddText(tr("현재 생산량 기준으로 다음 턴에 %s %d개를 보유하게 됩니다.") % [resourceName, stock + income])
	AddProductionLevels(town, data, resourceName, incomeType)


func AddProductionLevels(town: SettlementState, data: FacilityData, resourceName: String,
		incomeType: FacilityEffectData.EffectType) -> void:
	var state: FacilityState = town.GetFacility(data.id)
	var task: ConstructionTask = town.GetConstructionTask(data.id)
	var facilityName: String = tr(data.displayName)
	AddEntry(HSeparator.new())
	AddText(tr("%s 기본 생산량") % facilityName, true)
	for level in range(1, data.GetMaxLevel() + 1):
		var info: FacilityLevelData = data.GetLevelData(level)
		var amount: int = 0
		for effect: FacilityEffectData in info.effects:
			if effect.type == incomeType:
				amount += effect.value
		var line: String = tr("Lv.%d     %s %+d / 턴") % [level, resourceName, amount]
		if level == state.level:
			line += tr("     ·     현재 단계")
		elif task != null and level == task.targetLevel:
			line += tr("     ·     강화 중, 완공까지 %d턴") % task.remainingTurns
		elif level > state.level:
			line += tr("     ·     강화 소요 %d턴") % info.constructionTurns
		AddText(line)
