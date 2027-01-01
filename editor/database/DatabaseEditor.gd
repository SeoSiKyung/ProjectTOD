extends Control

const DatabaseFile = preload("res://editor/database/DatabaseFile.gd")
const DatabaseTags = preload("res://editor/database/DatabaseTags.gd")
const DatabaseIllustrations = preload("res://editor/database/DatabaseIllustrations.gd")
const CharacterPage = preload("res://editor/database/CharacterPage.gd")
const TagPage = preload("res://editor/database/TagPage.gd")
const IllustrationPage = preload("res://editor/database/IllustrationPage.gd")

@onready var _tabs: VBoxContainer = %Tabs
@onready var _pageTitle: Label = %PageTitle
@onready var _placeholder: PanelContainer = %Placeholder
@onready var _otherPages: ScrollContainer = %OtherPages
@onready var _characterTab: Button = _tabs.get_node("Character")
@onready var _tagTab: Button = _tabs.get_node("Tag")
@onready var _illustrationTab: Button = _tabs.get_node("Illustration")
@onready var _characterPage: CharacterPage = %CharacterPage
@onready var _tagPage: TagPage = %TagPage
@onready var _illustrationPage: IllustrationPage = %IllustrationPage
@onready var _databaseError: Label = %DatabaseError

var _tagRegistry: DatabaseTags = DatabaseTags.new()
var _illustrationRegistry: DatabaseIllustrations = DatabaseIllustrations.new()


func _ready() -> void:
	_characterPage.Initialize(_tagRegistry, _illustrationRegistry)
	_tagPage.Initialize(_tagRegistry)
	_illustrationPage.Initialize(_illustrationRegistry)
	for child: Node in _tabs.get_children():
		var tab: Button = child as Button
		if tab == null:
			continue

		tab.pressed.connect(_ShowTab.bind(tab))
		if tab.button_pressed:
			_ShowTab(tab)

	SetScenarioFolder("")


func SetScenarioFolder(folder: String) -> void:
	_databaseError.hide()
	if folder.is_empty():
		_SetDatabase(null)
		return

	var database: DatabaseFile = DatabaseFile.new()
	if not database.OpenScenario(folder):
		_SetDatabase(null)
		_databaseError.text = database.errorMessage
		_databaseError.show()
		return
	_SetDatabase(database)


func FinishEditing() -> void:
	_characterPage.FinishEditing()


func HasChanges() -> bool:
	return _characterPage.HasChanges()


func SaveChanges() -> String:
	return _characterPage.SaveAllChanges()


func _SetDatabase(database: DatabaseFile) -> void:
	_tagRegistry.Initialize(database)
	_illustrationRegistry.Initialize(database)
	_characterPage.SetDatabase(database)
	_tagPage.SetDatabaseAvailable(database != null)
	_illustrationPage.Refresh(database != null)


func _ShowTab(tab: Button) -> void:
	_characterPage.visible = tab == _characterTab
	_otherPages.visible = not _characterPage.visible
	_tagPage.visible = tab == _tagTab
	_illustrationPage.visible = tab == _illustrationTab
	_placeholder.visible = not _characterPage.visible and not _tagPage.visible and not _illustrationPage.visible
	_pageTitle.text = tab.text
