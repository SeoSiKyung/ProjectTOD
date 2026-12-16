extends RefCounted

class Entry:
	var id: String
	var name: String
	var path: String

	func _init(key: String, title: String) -> void:
		id = key
		name = title
		path = "defense/" + id


var name: String
var includeTycoon: bool = false
var contents: Array[Entry] = []


func NameTaken(title: String, except: int = -1) -> bool:
	for i: int in contents.size():
		if i != except and contents[i].name.nocasecmp_to(title) == 0:
			return true
	return false


func Encode() -> String:
	var rows: Array[Dictionary] = []
	for item: Entry in contents:
		rows.append({"id": item.id, "type": "defense", "name": item.name, "path": item.path})
	return JSON.stringify({"formatVersion": 1, "name": name, "includeTycoon": includeTycoon,
			"contents": rows}, "\t", false) + "\n"
