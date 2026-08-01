@tool
extends Node3D

# ============ 地形参数 ============
@export var clipmap_levels: int = 5          # 层级数量（含中心完整网格）
@export var base_spacing: float = 0.5        # 最精细层的顶点间距
@export var grid_size: int = 128             # 每层网格的单元格数（顶点数 = cells+1）
@export var height_scale: float = 50.0       # 高度缩放系数
@export var skirt_depth: float = 10.0        # 裙边深度（填补层级缝隙）

# ============ 噪声参数 ============
@export var noise_seed: int = 0
@export var noise_frequency: float = 0.03
@export var noise_octaves: int = 4
@export var noise_lacunarity: float = 2.0
@export var noise_gain: float = 0.5

# ============ 材质 ============
@export var terrain_material: Material        # 所有层共享的材质

# ============ 内部变量 ============
var noise: FastNoiseLite
var layers: Array = []                        # 存储每层的数据


func _ready():
	# 初始化全局噪声
	noise = FastNoiseLite.new()
	noise.seed = noise_seed
	noise.frequency = noise_frequency
	noise.noise_type = FastNoiseLite.TYPE_PERLIN
	noise.fractal_octaves = noise_octaves
	noise.fractal_lacunarity = noise_lacunarity
	noise.fractal_gain = noise_gain

	# 为每一层创建几何体
	for lvl in range(clipmap_levels):
		var spacing = base_spacing * pow(2, lvl)

		if lvl == 0:
			# 第 0 层：完整的正方形网格（最精细，居中）
			var mi = create_full_grid_mesh_instance(grid_size, spacing)
			add_child(mi)
			layers.append({
				"type": "full",
				"instance": mi,
				"spacing": spacing
			})
			# 可选：为第 0 层生成碰撞体（跟随移动）
			generate_collision_for_level0(mi)
		else:
			# 其它层：由 4 个条带组成的环形网格（去除中心避免重叠）
			var container = Node3D.new()
			container.name = "Layer_%d" % lvl
			add_child(container)
			var strips = create_ring_strip_mesh_instances(grid_size, spacing)
			for strip in strips:
				container.add_child(strip)
			layers.append({
				"type": "ring",
				"container": container,
				"strips": strips,
				"spacing": spacing
			})


# 创建完整网格的 MeshInstance3D（用于第 0 层）
func create_full_grid_mesh_instance(cells: int, spacing: float) -> MeshInstance3D:
	var mi = MeshInstance3D.new()
	mi.name = "FullGrid_L0"
	mi.mesh = build_full_grid_mesh(cells, spacing)
	if terrain_material:
		mi.material_override = terrain_material
	return mi


# 构建完整正方形网格（模板，高度后续更新）
func build_full_grid_mesh(cells: int, spacing: float) -> ArrayMesh:
	var st = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	# 生成顶点（局部坐标以网格中心为零点）
	for v in range(cells + 1):
		for u in range(cells + 1):
			var lx = (u - cells * 0.5) * spacing
			var lz = (v - cells * 0.5) * spacing
			st.set_uv(Vector2(u / float(cells), v / float(cells)))
			st.add_vertex(Vector3(lx, 0.0, lz))

	# 生成三角形索引
	for v in range(cells):
		for u in range(cells):
			var i = v * (cells + 1) + u
			st.add_index(i)
			st.add_index(i + cells + 1)
			st.add_index(i + 1)
			st.add_index(i + 1)
			st.add_index(i + cells + 1)
			st.add_index(i + cells + 2)

	st.generate_normals()
	var mesh = ArrayMesh.new()
	st.commit(mesh)
	return mesh


# 创建环形条带的网格实例（用于非 0 层）
func create_ring_strip_mesh_instances(cells: int, spacing: float) -> Array[MeshInstance3D]:
	var strips: Array[MeshInstance3D] = []
	# 四个条带定义：上、下、左、右（互不重叠，正好围成环形）
	var defs = [
		{ "name": "Top",    "u_min": 0, "u_max": cells, "v_min": cells, "v_max": cells },
		{ "name": "Bottom", "u_min": 0, "u_max": cells, "v_min": 0, "v_max": 0 },
		{ "name": "Left",   "u_min": 0, "u_max": 0, "v_min": 1, "v_max": cells - 1 },
		{ "name": "Right",  "u_min": cells, "u_max": cells, "v_min": 1, "v_max": cells - 1 }
	]
	for def in defs:
		var mi = MeshInstance3D.new()
		mi.name = def["name"]
		mi.mesh = build_strip_mesh(def["u_min"], def["u_max"], def["v_min"], def["v_max"], cells, spacing)
		if terrain_material:
			mi.material_override = terrain_material
		strips.append(mi)
	return strips


# 构建单个条带网格
func build_strip_mesh(u_min: int, u_max: int, v_min: int, v_max: int, cells: int, spacing: float) -> ArrayMesh:
	var st = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var width = u_max - u_min + 1
	var height = v_max - v_min + 1

	for v in range(v_min, v_max + 1):
		for u in range(u_min, u_max + 1):
			var lx = (u - cells * 0.5) * spacing
			var lz = (v - cells * 0.5) * spacing
			st.set_uv(Vector2(float(u) / cells, float(v) / cells))
			st.add_vertex(Vector3(lx, 0.0, lz))

	for y in range(height - 1):
		for x in range(width - 1):
			var i = y * width + x
			st.add_index(i)
			st.add_index(i + width)
			st.add_index(i + 1)
			st.add_index(i + 1)
			st.add_index(i + width)
			st.add_index(i + width + 1)

	st.generate_normals()
	var mesh = ArrayMesh.new()
	st.commit(mesh)
	return mesh


# 每帧更新层级位置和高度
func _process(_delta):
	var cam = get_viewport().get_camera_3d()
	if not cam:
		return
	var cam_pos = cam.global_position

	for level_idx in range(layers.size()):
		var layer = layers[level_idx]
		var spacing: float = layer["spacing"]

		# 吸附网格中心到该层间距的整数倍（避免滑动时重采样）
		var snap_x = floor(cam_pos.x / spacing + 0.5) * spacing
		var snap_z = floor(cam_pos.z / spacing + 0.5) * spacing

		if layer["type"] == "full":
			# 完整网格（第 0 层）
			var mi: MeshInstance3D = layer["instance"]
			mi.global_position = Vector3(snap_x, 0.0, snap_z)
			update_full_grid_heights(mi, spacing, level_idx)
		else:
			# 环形层（条带）
			var container: Node3D = layer["container"]
			container.global_position = Vector3(snap_x, 0.0, snap_z)
			for strip in layer["strips"]:
				update_strip_heights(strip, spacing, level_idx)


# 更新完整网格的顶点高度
func update_full_grid_heights(mi: MeshInstance3D, spacing: float, level: int):
	var mesh: ArrayMesh = mi.mesh
	var origin = mi.global_position
	var st = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	for v in range(grid_size + 1):
		for u in range(grid_size + 1):
			var lx = (u - grid_size * 0.5) * spacing
			var lz = (v - grid_size * 0.5) * spacing
			var world_x = origin.x + lx
			var world_z = origin.z + lz
			var height = noise.get_noise_2d(world_x, world_z) * height_scale
			st.set_uv(Vector2(u / float(grid_size), v / float(grid_size)))
			st.add_vertex(Vector3(lx, height, lz))

	# 索引与构建时相同
	for v in range(grid_size):
		for u in range(grid_size):
			var i = v * (grid_size + 1) + u
			st.add_index(i)
			st.add_index(i + grid_size + 1)
			st.add_index(i + 1)
			st.add_index(i + 1)
			st.add_index(i + grid_size + 1)
			st.add_index(i + grid_size + 2)

	st.generate_normals()
	mesh.clear_surfaces()
	st.commit(mesh)


# 更新条带网格的顶点高度（含裙边处理）
func update_strip_heights(mi: MeshInstance3D, spacing: float, level: int):
	var mesh: ArrayMesh = mi.mesh
	# 条带位于容器下，其全局原点就是容器的 global_position
	var container_origin = mi.get_parent().global_position
	var st = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var cells = grid_size
	var u_min
	var u_max 
	var v_min
	var v_max
	match mi.name:
		"Top":    u_min = 0; u_max = cells; v_min = cells; v_max = cells
		"Bottom": u_min = 0; u_max = cells; v_min = 0; v_max = 0
		"Left":   u_min = 0; u_max = 0; v_min = 1; v_max = cells - 1
		"Right":  u_min = cells; u_max = cells; v_min = 1; v_max = cells - 1
		_:
			return

	for v in range(v_min, v_max + 1):
		for u in range(u_min, u_max + 1):
			var lx = (u - cells * 0.5) * spacing
			var lz = (v - cells * 0.5) * spacing
			var world_x = container_origin.x + lx
			var world_z = container_origin.z + lz
			var height = noise.get_noise_2d(world_x, world_z) * height_scale

			# 非第 0 层的边缘顶点向下延伸裙边，填补层级间缝隙
			if level > 0 and (u == u_min or u == u_max or v == v_min or v == v_max):
				height -= skirt_depth

			st.set_uv(Vector2(float(u) / cells, float(v) / cells))
			st.add_vertex(Vector3(lx, height, lz))

	# 索引
	var width = u_max - u_min + 1
	var height = v_max - v_min + 1
	for y in range(height - 1):
		for x in range(width - 1):
			var i = y * width + x
			st.add_index(i)
			st.add_index(i + width)
			st.add_index(i + 1)
			st.add_index(i + 1)
			st.add_index(i + width)
			st.add_index(i + width + 1)

	st.generate_normals()
	mesh.clear_surfaces()
	st.commit(mesh)


# 为第 0 层生成可跟随移动的碰撞体（可选）
func generate_collision_for_level0(mi: MeshInstance3D):
	var static_body = StaticBody3D.new()
	static_body.name = "TerrainCollision_L0"
	mi.add_child(static_body)  # 作为子节点自动跟随移动

	var collision_shape = CollisionShape3D.new()
	var shape = HeightMapShape3D.new()

	# 从噪声采样高度图（与网格完全一致）
	var map_data = []
	var spacing = base_spacing  # 第 0 层的间距
	# 注意：此时网格原点尚未设置，但碰撞体在网格局部空间，采样使用相对坐标 (0,0) 中心
	# 生成后的碰撞体将随 mi 移动，因此使用局部坐标采样即可
	for v in range(grid_size + 1):
		for u in range(grid_size + 1):
			var lx = (u - grid_size * 0.5) * spacing
			var lz = (v - grid_size * 0.5) * spacing
			var h = noise.get_noise_2d(lx, lz) * height_scale
			map_data.append(h)

	shape.map_data = map_data
	shape.map_width = grid_size + 1
	shape.map_depth = grid_size + 1
	collision_shape.shape = shape
	static_body.add_child(collision_shape)
