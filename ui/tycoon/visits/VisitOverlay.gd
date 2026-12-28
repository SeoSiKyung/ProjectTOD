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
