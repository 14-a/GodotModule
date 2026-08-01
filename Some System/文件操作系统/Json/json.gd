extends Node


# Called when the node enters the scene tree for the first time.
func _ready() -> void:
	var Data = read_json_file("res://Json/Data.json")
	if  Data is Dictionary:
		print(Data.get("test"))
		
	Data = get_line_by_index("res://txt/Data.txt",0)
	print(Data)
	
	insert_line_into_file("res://txt/Data.txt", 1 , "111")
	Data = get_line_by_index("res://txt/Data.txt",1)
	print(Data)
	pass # Replace with function body.


# Called every frame. 'delta' is the elapsed time since the previous frame.
func _process(delta: float) -> void:
	pass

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

func get_line_by_index(file_path: String, line_index: int) -> String:
	var file = FileAccess.open(file_path, FileAccess.READ)
	if file == null:
		return "文件打开失败"
	
	# 读取全部内容并按换行符分割
	var content = file.get_as_text()
	file.close()
	
	# 按换行符切割（Godot 4 会自动兼容 Windows 和 Linux 换行符）
	var lines = content.split("\n")
	
	# 检查索引是否越界
	if line_index < 0 or line_index >= lines.size():
		return "行数超出范围（共 %d 行）" % lines.size()
	
	# 注意：如果文件来自 Windows，split 后行尾可能带 \r，使用 rstrip 清理
	return lines[line_index].rstrip("\r")

func get_line_streaming(file_path: String, line_index: int) -> String:
	var file = FileAccess.open(file_path, FileAccess.READ)
	if file == null:
		return "文件打开失败"
	
	var current_index = 0
	# 循环直到找到目标行或读到文件末尾
	while not file.eof_reached():
		var line = file.get_line()  # 该方法会自动去除行尾的 \n 和 \r
		if current_index == line_index:
			file.close()
			return line
		current_index += 1
	
	file.close()
	return "行数超出范围（总行数少于 %d）" % (line_index + 1)

func insert_line_into_file(file_path: String, insert_at_line: int, new_content: String):
	var file = FileAccess.open(file_path, FileAccess.READ)
	if not file:
		return # 处理错误
	# 读取所有行到内存
	var lines = []
	while not file.eof_reached():
		lines.append(file.get_line())
	file.close()
	# 在内存的指定位置插入新内容
	lines.insert(insert_at_line, new_content)
	# 重新打开文件进行覆盖写入 (WRITE模式会清空原文件)
	file = FileAccess.open(file_path, FileAccess.WRITE)
	for line in lines:
		file.store_line(line)
	file.close()
