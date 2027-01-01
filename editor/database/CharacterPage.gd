extends HBoxContainer

const DatabaseFile = preload("res://editor/database/DatabaseFile.gd")
const DatabaseTags = preload("res://editor/database/DatabaseTags.gd")
const DatabaseIllustrations = preload("res://editor/database/DatabaseIllustrations.gd")
const TagPicker = preload("res://editor/database/TagPicker.gd")
const IllustrationPicker = preload("res://editor/database/IllustrationPicker.gd")

class CharacterDraft:
	var displayName: String = ""
	var illustrationId: int = -1
	var tagIds: Array[int] = []
	var summary: String = ""
	var details: String = ""

	func IsEmpty() -> bool:
		return displayName.is_empty() and illustrationId < 0 and tagIds.is_empty() \
				and summary.is_empty() and details.is_empty()

	func ToRecord(id: int) -> Dictionary:
		return {"id": id, "name": displayName, "summary": summary, "details": details,
				"tagIds": tagIds.duplicate(), "illustrationId": null if illustrationId < 0 else illustrationId}

	static func FromRecord(record: Dictionary) -> CharacterDraft:
		var draft: CharacterDraft = CharacterDraft.new()
		draft.displayName = record.name
		draft.illustrationId = -1 if record.get("illustrationId") == null else int(record.illustrationId)
		for id: Variant in record.tagIds:
			draft.tagIds.append(int(id))
		draft.tagIds.sort()
		draft.summary = record.summary
		draft.details = record.details
		return draft


@onready var _search: LineEdit = %Search
@onready var _slots: ItemList = %CharacterList
@onready var _formScroll: ScrollContainer = %FormScroll
@onready var _noResults: Label = %NoResults
@onready var _nameEdit: LineEdit = %CharacterName
@onready var _illustration: TextureRect = %Illustration
@onready var _noIllustration: Label = %NoIllustration
@onready var _selectIllustration: Button = %SelectIllustration
@onready var _illustrationPicker: IllustrationPicker = %IllustrationPicker
@onready var _tags: HFlowContainer = %Tags
@onready var _noLinkedTags: Label = %NoLinkedTags
@onready var _selectTags: Button = %SelectTags
@onready var _tagPicker: TagPicker = %TagPicker
@onready var _summary: TextEdit = %Summary
@onready var _details: TextEdit = %Details
@onready var _save: Button = %Save
@onready var _saveError: Label = %SaveError

var _drafts: Dictionary[int, CharacterDraft] = {}
var _saved: Dictionary[int, Dictionary] = {}
var _dirtySlots: Dictionary[int, bool] = {}
var _selectedId: int = -1
var _draft: CharacterDraft
var _database: DatabaseFile
var _tagRegistry: DatabaseTags
var _illustrationRegistry: DatabaseIllustrations


func _ready() -> void:
	_search.text_changed.connect(_FilterSlots)
	_slots.item_selected.connect(_SelectSlot)
	_nameEdit.text_changed.connect(_RenameSlot)
	_selectIllustration.pressed.connect(_OpenIllustrationPicker)
	_illustrationPicker.IllustrationConfirmed.connect(_SetIllustration)
	_selectTags.pressed.connect(_OpenTagPicker)
	_tagPicker.TagsConfirmed.connect(_SetTags)
	_summary.text_changed.connect(_UpdateDescription)
	_details.text_changed.connect(_UpdateDescription)
	_save.pressed.connect(SaveSelected)
	_FilterSlots("")


func Initialize(tagRegistry: DatabaseTags, illustrationRegistry: DatabaseIllustrations) -> void:
	_tagRegistry = tagRegistry
	_illustrationRegistry = illustrationRegistry


func SetDatabase(database: DatabaseFile) -> void:
	_database = database
	_selectTags.disabled = database == null
	_selectIllustration.disabled = database == null
	_nameEdit.editable = database != null
	_summary.editable = database != null
	_details.editable = database != null
	_saveError.hide()
	_drafts.clear()
	_saved.clear()
	_dirtySlots.clear()
	_selectedId = -1
	_draft = null
	_search.text = ""
	if database != null:
		var records: Dictionary[int, Dictionary] = database.GetCharacters()
		for id: int in records:
			var draft: CharacterDraft = CharacterDraft.FromRecord(records[id])
			_drafts[id] = draft
			_saved[id] = draft.ToRecord(id)
	_FilterSlots("")


func HasChanges() -> bool:
	return not _dirtySlots.is_empty()


func FinishEditing() -> void:
	if _draft == null:
		return
	if _nameEdit.has_ime_text():
		_nameEdit.apply_ime()
	for field: TextEdit in [_summary, _details]:
		if field.has_ime_text():
			field.apply_ime()
	_RenameSlot(_nameEdit.text)
	_UpdateDescription()


func SaveSelected() -> void:
	FinishEditing()
	if _database == null or not _dirtySlots.has(_selectedId):
		return

	var record: Dictionary = _draft.ToRecord(_selectedId)
	if not _database.SaveCharacters([record]):
		_saveError.text = _database.errorMessage
		_saveError.show()
		return
	_saveError.hide()
	_saved[_selectedId] = record
	_UpdateDirtySlot()


func SaveAllChanges() -> String:
	FinishEditing()
	if _database == null or not HasChanges():
		return ""
	var records: Array[Dictionary] = []
	for id: int in _dirtySlots:
		records.append(_drafts[id].ToRecord(id))
	if not _database.SaveCharacters(records):
		return _database.errorMessage
	for record: Dictionary in records:
		_saved[record.id] = record
	_dirtySlots.clear()
	_save.disabled = true
	_saveError.hide()
	_FilterSlots(_search.text)
	return ""


func _FilterSlots(query: String) -> void:
	var needle: String = query.strip_edges()
	var selectedRow: int = 0
	_slots.clear()
	for slot: int in DatabaseFile.CHARACTER_SLOTS:
		var entry: CharacterDraft = _drafts.get(slot)
		var displayName: String = "" if entry == null else entry.displayName
		if not needle.is_empty() and not displayName.containsn(needle):
			continue

		var row: int = _slots.add_item(_FormatSlot(slot, displayName))
		_slots.set_item_metadata(row, slot)
		if slot == _selectedId:
			selectedRow = row

	_noResults.visible = _slots.item_count == 0
	_formScroll.visible = not _noResults.visible
	if _noResults.visible:
		_selectedId = -1
		_draft = null
		_save.disabled = true
		_saveError.hide()
		return

	_slots.select(selectedRow)
	_slots.ensure_current_is_visible()
	_SelectSlot(selectedRow)


func _SelectSlot(row: int) -> void:
	var slot: int = _slots.get_item_metadata(row)
	if slot == _selectedId:
		return

	_selectedId = slot
	if not _drafts.has(slot):
		_drafts[slot] = CharacterDraft.new()
	_draft = _drafts[slot]
	_save.disabled = not _dirtySlots.has(slot)
	_saveError.hide()
	_nameEdit.text = _draft.displayName
	for field: TextEdit in [_summary, _details]:
		field.set_block_signals(true)
	_summary.text = _draft.summary
	_details.text = _draft.details
	for field: TextEdit in [_summary, _details]:
		field.set_block_signals(false)
	_ShowIllustration()
	_ShowTags()


func _RenameSlot(value: String) -> void:
	if _database == null or _draft == null or _draft.displayName == value:
		return

	_draft.displayName = value
	_UpdateDirtySlot()


func _FormatSlot(slot: int, displayName: String) -> String:
	var title: String = ("%03d. %s" % [slot, displayName]).strip_edges()
	return title + " *" if _dirtySlots.has(slot) else title


func _UpdateDirtySlot() -> void:
	var modified: bool = _draft.ToRecord(_selectedId) != _saved[_selectedId] \
			if _saved.has(_selectedId) else not _draft.IsEmpty()
	if modified:
		_dirtySlots[_selectedId] = true
	else:
		_dirtySlots.erase(_selectedId)
		_saveError.hide()
	_save.disabled = not modified
	var rows: PackedInt32Array = _slots.get_selected_items()
	if not rows.is_empty():
		_slots.set_item_text(rows[0], _FormatSlot(_selectedId, _draft.displayName))


func _OpenIllustrationPicker() -> void:
	_illustrationPicker.Open(_illustrationRegistry, _draft.illustrationId)


func _SetIllustration(illustrationId: int) -> void:
	_draft.illustrationId = illustrationId
	_ShowIllustration()
	_UpdateDirtySlot()


func _ShowIllustration() -> void:
	var id: int = _draft.illustrationId
	_illustration.texture = _illustrationRegistry.GetTexture(id) if id >= 0 else null
	_illustration.tooltip_text = _illustrationRegistry.GetName(id) if id >= 0 else ""
	_noIllustration.visible = _illustration.texture == null


func _ShowTags() -> void:
	for chip: Node in _tags.get_children():
		_tags.remove_child(chip)
		chip.queue_free()
	for id: int in _draft.tagIds:
		var tagName: String = _tagRegistry.GetName(id)
		var chip: Label = Label.new()
		chip.text = tagName
		chip.theme_type_variation = &"EditorTag"
		_tags.add_child(chip)
	_noLinkedTags.visible = _draft.tagIds.is_empty()
	_tags.visible = not _noLinkedTags.visible


func _OpenTagPicker() -> void:
	_tagPicker.Open(_tagRegistry, _draft.tagIds)


func _SetTags(tagIds: Array[int]) -> void:
	_draft.tagIds = tagIds.duplicate()
	_draft.tagIds.sort()
	_ShowTags()
	_UpdateDirtySlot()


func _UpdateDescription() -> void:
	if _database != null and _draft != null:
		_draft.summary = _summary.text
		_draft.details = _details.text
		_UpdateDirtySlot()
