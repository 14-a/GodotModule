# npc.gd
extends CharacterBody3D

enum State { IDLE, PATROL, CHASE, TALK }

@export var npc_data : NPCData
@onready var nav_agent : NavigationAgent3D = $NavigationAgent3D
@onready var anim_tree : AnimationTree = $AnimationTree
@onready var interaction_area : Area3D = $InteractionArea
@onready var dialogue_bubble : Node3D = $DialogueBubble

var current_state : State = State.IDLE
var patrol_index : int = 0
var patrol_wait_timer : float = 0.0
var player : CharacterBody3D = null
var can_interact : bool = false
var _patrol_path : Path3D

func _ready():
	
	if npc_data and not npc_data.patrol_path_node.is_empty():
		_patrol_path = get_node(npc_data.patrol_path_node)
	
	# 初始化动画树状态机
	if anim_tree:
		anim_tree.active = true
	# 如果配置了巡逻路径，直接开始巡逻；否则待机
	if _patrol_path and _patrol_path.curve.point_count > 0:
		current_state = State.PATROL
	# 连接交互区域信号
	if interaction_area:
		interaction_area.body_entered.connect(_on_body_entered)
		interaction_area.body_exited.connect(_on_body_exited)

func _physics_process(delta):
	match current_state:
		State.IDLE:
			_idle_state(delta)
		State.PATROL:
			_patrol_state(delta)
		State.CHASE:
			_chase_state(delta)
		State.TALK:
			_talk_state(delta)

func _idle_state(_delta):
	# 停止移动
	velocity = Vector3.ZERO
	_update_animation_parameters(0.0)

	# 检测玩家是否进入侦测范围
	if _is_player_in_range(npc_data.detection_range):
		change_state(State.CHASE)

func _patrol_state(delta):
	if !_patrol_path:
		change_state(State.IDLE)
		return

	# 到达目标路径点后等待
	if nav_agent.is_navigation_finished():
		patrol_wait_timer += delta
		velocity = Vector3.ZERO
		_update_animation_parameters(0.0)
		if patrol_wait_timer >= npc_data.patrol_wait_time:
			patrol_wait_timer = 0.0
			_move_to_next_patrol_point()
	else:
		# 沿导航路径移动
		var next_pos = nav_agent.get_next_path_position()
		var direction = (next_pos - global_position).normalized()
		velocity = direction * npc_data.move_speed
		_rotate_towards(direction, delta)
		_update_animation_parameters(npc_data.move_speed)

	# 巡逻时检测玩家
	if _is_player_in_range(npc_data.detection_range):
		change_state(State.CHASE)

func _chase_state(delta):
	if !player:
		change_state(State.IDLE)
		return

	var distance = global_position.distance_to(player.global_position)
	# 超出侦测范围两倍时放弃追逐
	if distance > npc_data.detection_range * 2.0:
		change_state(State.IDLE)
		return

	# 更新导航目标为玩家位置
	nav_agent.target_position = player.global_position
	if !nav_agent.is_navigation_finished():
		var next_pos = nav_agent.get_next_path_position()
		var direction = (next_pos - global_position).normalized()
		velocity = direction * npc_data.chase_speed
		_rotate_towards(direction, delta)
		_update_animation_parameters(npc_data.chase_speed)
	else:
		velocity = Vector3.ZERO
		_update_animation_parameters(0.0)

func _talk_state(_delta):
	# 对话状态：面对玩家，停止移动，等待对话结束
	if player:
		var dir = (player.global_position - global_position).normalized()
		dir.y = 0
		_rotate_towards(dir, _delta)
	velocity = Vector3.ZERO
	_update_animation_parameters(0.0)

func _update_animation_parameters(speed: float):
	# 根据速度设置动画树参数（需在 AnimationTree 中定义 "speed" 参数）
	if anim_tree:
		anim_tree.set("parameters/conditions/moving", speed > 0.1)
		anim_tree.set("parameters/speed/scale", speed)

func _rotate_towards(direction: Vector3, delta: float):
	if direction.length() > 0.1:
		var target_angle = atan2(direction.x, direction.z)
		var current_angle = rotation.y
		rotation.y = lerp_angle(current_angle, target_angle, npc_data.rotation_speed * delta)

func _move_to_next_patrol_point():
	var points = _patrol_path.curve.get_baked_points()
	if points.is_empty():
		return
	patrol_index = (patrol_index + 1) % points.size()
	nav_agent.target_position = _patrol_path.global_transform * points[patrol_index]

func _is_player_in_range(range_: float) -> bool:
	if player:
		return global_position.distance_to(player.global_position) <= range_
	return false

func change_state(new_state: State):
	current_state = new_state
	if new_state == State.PATROL and _patrol_path:
		_move_to_next_patrol_point()
	elif new_state == State.CHASE and player:
		nav_agent.target_position = player.global_position

# --- 交互区域信号 ---
func _on_body_entered(body):
	if body.is_in_group("player"):
		player = body
		can_interact = true
		_show_interaction_prompt(true)

func _on_body_exited(body):
	if body == player:
		player = null
		can_interact = false
		_show_interaction_prompt(false)

func _show_interaction_prompt(show_it: bool):
	# 显示或隐藏头顶按键提示
	if dialogue_bubble:
		dialogue_bubble.visible = show_it

# --- 供外部调用的公共方法 ---
func talk():
	if not npc_data.is_talkable or not can_interact:
		return
	change_state(State.TALK)
	# 此处触发你的对话系统，例如显示对话框
	print(npc_data.npc_name + ": " + npc_data.dialogue_lines[0])
	# 简单示例：1.5 秒后回到待机
	await get_tree().create_timer(1.5).timeout
	change_state(State.IDLE)
