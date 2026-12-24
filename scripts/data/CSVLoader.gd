class_name CSVLoader
extends RefCounted


static func Load(path: String) -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	ReadRows(path, rows)
	return rows


# 헤더만 있는 정상 테이블과 읽기 실패를 구분해야 할 때 사용한다.
static func ReadRows(path: String, rows: Array[Dictionary], required: Array[String] = []) -> bool:
	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	if file == null:
		push_error("CSV 파일을 열 수 없습니다: " + path)
		return false

	if file.get_length() == 0:
		push_error("CSV 파일이 비어있습니다: " + path)
		return false

	var headers: PackedStringArray = file.get_csv_line()
	if headers.size() == 0:
		return false

	# UTF-8 BOM 대응
	headers[0] = headers[0].trim_prefix("\uFEFF")

	for i in headers.size():
		headers[i] = headers[i].strip_edges()
	for field in required:
		if headers.count(field) != 1:
			push_error("%s: 누락 또는 중복된 열 %s" % [path, field])
			return false

	var valid := true
	while file.get_position() < file.get_length():
		var values: PackedStringArray = file.get_csv_line()
		if values.size() == 0 or (values.size() == 1 and values[0].strip_edges().is_empty()):
			continue

		if values.size() != headers.size():
			push_error(
				"CSV 컬럼 수가 맞지 않습니다: " + path + " / expected: "
				+ str(headers.size()) + " / actual: " + str(values.size())
			)
			valid = false
			continue

		var row: Dictionary = { }
		for i: int in range(headers.size()):
			row[headers[i]] = values[i].strip_edges()

		rows.append(row)

	return valid
