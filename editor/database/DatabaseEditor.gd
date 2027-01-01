extends Control

@onready var _tabs: VBoxContainer = %Tabs
@onready var _pageTitle: Label = %PageTitle


func _ready() -> void:
	for child: Node in _tabs.get_children():
		var tab: Button = child as Button
		if tab == null:
			continue

		tab.pressed.connect(_ShowTab.bind(tab))
		if tab.button_pressed:
			_ShowTab(tab)


func _ShowTab(tab: Button) -> void:
	_pageTitle.text = tab.text
