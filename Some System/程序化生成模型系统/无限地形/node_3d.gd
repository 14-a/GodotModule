@tool
extends Node3D

# 共享噪声（从管理器传入或在本地重建）
var noise: FastNoiseLite

# 玩家引用
@export var player: Node3D

# 地形尺寸参数
@export var height_scale: float = 10.0

# Clipmap 层数（不含内层，层数 = 0 表示仅中心层）
@export var num_levels: int = 5

# 每层网格的顶点数（边长，例如 127，实际网格单元为 n-1）
@export var grid_size: int = 127  # 推荐奇数，使中心顶点对齐

# 最内层网格在世界空间中的边长（单位），外层翻倍
@export var base_level_size: float = 64.0

# 材质（可多层共用）
@export var terrain_material: Material

# 裙边高度偏移（用于填补裂缝，设为负值使裙边低于地表）
@export var skirt_depth: float = -2.0

# 预生成的网格层节点
var clipmap_levels: Array[MeshInstance3D] = []
var level_meshes: Array[ArrayMesh] = []

# 各层在跟随玩家时累积的偏移（用于 toroidal shift）
var level_offsets: Array[Vector2] = []

# 玩家上一帧位置（用于判断网格更新）
var last_player_pos: Vector2 = Vector2.ZERO

func _ready():
	# 假设 manager 是父节点或通过获取
	var manager = get_parent()
	if manager.has_method("get_noise"):
		noise = manager.get_noise()
	else:
		# 自己创建一个默认噪声
		noise = FastNoiseLite.new()
		noise.seed = 0
		noise.frequency = 0.03
		noise.noise_type = FastNoiseLite.TYPE_PERLIN
		noise.fractal_octaves = 4
		noise.fractal_lacunarity = 2.0
		noise.fractal_gain = 0.5

	if not player:
		var players = get_tree().get_nodes_in_group("Player")
		if players.size() > 0:
			player = players[0]

	# 初始化各层网格
	for level in range(num_levels + 1):  # level 0 为中心精细层
		create_level(level)
		level_offsets.append(Vector2.ZERO)

# 创建一层 clipmap 网格（中心在原点，后续通过位置偏移跟随玩家）
func create_level(level: int):
	var mesh_instance = MeshInstance3D.new()
	mesh_instance.name = "ClipmapLevel_%d" % level
	add_child(mesh_instance)
	clipmap_levels.append(mesh_instance)

	# 构建该层的静态网格拓扑（位置偏移在 update_level 中处理）
	var level_mesh = build_grid_mesh(level)
	mesh_instance.mesh = level_mesh
	level_meshes.append(level_mesh)

	if terrain_material:
		mesh_instance.material_override = terrain_material

# 构建一层网格（顶点局部坐标范围为 [0, grid_size-1] ，世界偏移在 update 中施加）
func build_grid_mesh(level: int) -> ArrayMesh:
	var st = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	# 先计算该层的世界空间单位长度 = base * 2^level
	var unit = base_level_size / (grid_size - 1) * pow(2, level)
	# 该层覆盖的总世界边长
	var total_size = (grid_size - 1) * unit

	# 生成顶点（局部空间坐标，以0,0为起点）
	for z in range(grid_size):
		for x in range(grid_size):
			# 局部坐标（0 ~ total_size）
			var lx = x * unit
			var lz = z * unit
			# UV 可以按世界坐标平铺，这里简单存储局部相对坐标用于后续计算
			st.set_uv(Vector2(lx, lz))
			# 顶点 Y 先置零，后面动态更新
			st.add_vertex(Vector3(lx, 0.0, lz))

	# 索引（标准网格三角形）
	for z in range(grid_size - 1):
		for x in range(grid_size - 1):
			var i = z * grid_size + x
			# 三角形 1
			st.add_index(i + 1)
			st.add_index(i + grid_size)
			st.add_index(i)
			# 三角形 2
			st.add_index(i + grid_size + 1)
			st.add_index(i + grid_size)
			st.add_index(i + 1)

	# 额外添加裙边（可选）：在网格边缘额外生成一圈向下延伸的顶点，防止裂缝
	# 这里简化：只生成基本网格，裂缝通过顶点对齐缓解

	st.generate_normals()
	var mesh = ArrayMesh.new()
	st.commit(mesh)
	return mesh

# 每帧更新所有层
func _process(_delta):
	if not player or not noise:
		return

	var player_world_pos = Vector2(player.global_position.x, player.global_position.z)
	last_player_pos = player_world_pos

	# 更新每一层
	for level in range(num_levels + 1):
		update_level(level, player_world_pos)

# 更新某一层的顶点高度和网格位置
func update_level(level: int, player_pos: Vector2):
	var unit = base_level_size / (grid_size - 1) * pow(2, level)
	var total_size = (grid_size - 1) * unit
	var half_size = total_size * 0.5

	# 我们希望网格中心对齐玩家，使用模运算实现环形平移
	# 网格的偏移（网格左下角的世界坐标） = snap_to_grid(player_pos - half_size, unit) 并加上累积偏移？
	# 典型做法：网格位置固定在玩家附近，但通过平移顶点实现环形更新。
	# 这里采用简单方法：每帧根据玩家位置直接重算所有顶点高度，不实施复杂的平移。
	# 对于演示，直接重建顶点数组即可（grid_size 不大，性能可接受）

	# 获取当前层的 Mesh 并更新顶点
	var mesh = level_meshes[level] as ArrayMesh
	var arrays = mesh.surface_get_arrays(0)  # 假设只有1个surface
	var vertices = arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array
	var old_uvs = arrays[Mesh.ARRAY_TEX_UV] as PackedVector2Array

	# 计算该层左下角世界坐标（使网格中心尽可能接近玩家）
	var snapped_center = (player_pos / unit).round() * unit  # 将玩家位置对齐到 unit 的整数倍
	var origin_x = snapped_center.x - half_size
	var origin_z = snapped_center.y - half_size

	# 更新顶点位置和高度
	for i in range(vertices.size()):
		var uv = old_uvs[i]  # uv 储存了局部坐标 (lx, lz)
		var world_x = origin_x + uv.x
		var world_z = origin_z + uv.y
		var height = noise.get_noise_2d(world_x, world_z) * height_scale
		# 如果是边缘顶点，且层级 > 0，可能需要处理裂缝，简单下降一点裙边
		# 判断是否在边缘（x或z接近0或total_size）
		var edge = (uv.x < unit * 0.1) or (uv.x > total_size - unit * 0.1) or (uv.y < unit * 0.1) or (uv.y > total_size - unit * 0.1)
		if level > 0 and edge:
			height += skirt_depth  # 边缘下沉，遮盖裂缝
		vertices[i] = Vector3(world_x, height, world_z)

	# 更新网格
	mesh.clear_surfaces()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)

	# 同时设置该 MeshInstance3D 的全局位置为原点，因为顶点已经是世界坐标
	clipmap_levels[level].global_position = Vector3.ZERO
