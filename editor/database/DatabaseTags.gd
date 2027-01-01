extends RefCounted

signal Changed

const DatabaseFile = preload("res://editor/database/DatabaseFile.gd")

var errorMessage: String
var _database: DatabaseFile


func Initialize(database: DatabaseFile) -> void:
	_database = database
	Changed.emit()


func GetCount() -> int:
	return _database.GetTagCount() if _database != null else 0


func GetName(id: int) -> String:
	return _database.GetTagName(id)


func Register(value: String) -> bool:
	var tagName: String = value.strip_edges()
	if _database == null:
		errorMessage = "먼저 데이터베이스를 열거나 만드세요."
		return false
	if tagName.is_empty():
		errorMessage = "태그 이름을 입력하세요."
		return false

	if not _database.RegisterTag(tagName):
		errorMessage = _database.errorMessage
		return false
	Changed.emit()
	return true
