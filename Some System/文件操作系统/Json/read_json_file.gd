extends Node

func read_json_file(file_path: String) -> Variant:
	# 检查文件是否存在
	if not FileAccess.file_exists(file_path):
		printerr("错误：文件不存在 - ", file_path)
		return null

	# 打开并读取
	var file = FileAccess.open(file_path, FileAccess.READ)
	if file == null:
		printerr("错误：无法打开文件 - ", file_path)
		return null

	var json_string = file.get_as_text()
	file.close()

	# 解析 JSON
	var json = JSON.new()
	var parse_error = json.parse(json_string)
	if parse_error != OK:
		printerr("JSON 解析错误: ", json.get_error_message(),
				  " (第 ", json.get_error_line(), " 行)")
		return null
	return json.data
