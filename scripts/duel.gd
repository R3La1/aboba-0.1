extends Node3D
# The host owns combat, movement, health and stamina. Clients send input only.
const PLAYER = preload("res://scenes/player.tscn")
const PORT := 7000
const PRACTICE := 1
const HOST := 2
const CLIENT := 3

var mode := 0
var players: Dictionary = {}
var local_id := 1
var host_class := 0
var round_over := false
var match_active := false
var snapshot_clock := 0.0
var input_clock := 0.0
var remote_input_age := 0.0
var bot_clock := 0.0
var feedback := ""
var feedback_left := 0.0
var winner := ""
var client_id := 0
var column_materials: Dictionary = {}
var column_alpha: Dictionary = {}
var pending_tracers: Array[Node3D] = []
var lobby_camera: Camera3D
var menu: PanelContainer
var class_picker: OptionButton
var ip_field: LineEdit
var menu_status: Label
var hud: Control
var my_health: ProgressBar
var my_stamina: ProgressBar
var enemy_health: ProgressBar
var enemy_stamina: ProgressBar
var my_name: Label
var enemy_name: Label
var status: Label
var result: Label
var net_test := ""
var net_test_phase := 0
var net_test_spawn := Vector3.ZERO

func _ready() -> void:
	_bind("move_forward",KEY_W)
	_bind("move_backward",KEY_S)
	_bind("move_left",KEY_A)
	_bind("move_right",KEY_D)
	_bind("sprint",KEY_SHIFT)
	_bind("parry",KEY_Q)
	_bind("dash",KEY_SPACE)
	_bind("special",KEY_E)
	_bind("restart",KEY_R)
	_bind("menu",KEY_M)
	_bind_mouse("attack",MOUSE_BUTTON_LEFT)
	_bind_mouse("block",MOUSE_BUTTON_RIGHT)
	_prepare_columns()
	_build_ui()
	lobby_camera = Camera3D.new()
	add_child(lobby_camera)
	lobby_camera.position = Vector3(15,13,16)
	lobby_camera.look_at(Vector3.ZERO)
	lobby_camera.current = true
	multiplayer.connected_to_server.connect(_connected)
	multiplayer.connection_failed.connect(func(): _leave("Не удалось подключиться. Проверь IP и сеть."))
	multiplayer.server_disconnected.connect(func(): _leave("Хост отключился."))
	multiplayer.peer_disconnected.connect(_peer_left)
	# Optional automated loopback integration test.
	var args := OS.get_cmdline_user_args()
	if "--net-test-host" in args:
		net_test = "host"
		_host()
	elif "--net-test-client" in args:
		net_test = "client"
		_join("127.0.0.1")

func _bind(action: StringName,key: Key) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)
	var ev := InputEventKey.new()
	ev.physical_keycode = key
	if not InputMap.action_has_event(action,ev):
		InputMap.action_add_event(action,ev)

func _bind_mouse(action: StringName,button: MouseButton) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)
	var ev := InputEventMouseButton.new()
	ev.button_index = button
	if not InputMap.action_has_event(action,ev):
		InputMap.action_add_event(action,ev)

func _panel(shade: Color) -> StyleBoxFlat:
	var p := StyleBoxFlat.new()
	p.bg_color = shade
	p.set_corner_radius_all(10)
	p.set_content_margin_all(12)
	return p

func _label(text: String, size: int = 18) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size",size)
	l.add_theme_color_override("font_shadow_color",Color(0,0,0,0.7))
	l.add_theme_constant_override("shadow_offset_x",1)
	l.add_theme_constant_override("shadow_offset_y",2)
	return l

func _button(parent: Control, text: String, fn: Callable) -> void:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(0,45)
	b.pressed.connect(fn)
	parent.add_child(b)

func _build_ui() -> void:
	var canvas := CanvasLayer.new()
	add_child(canvas)
	var root := Control.new()
	canvas.add_child(root)
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	menu = PanelContainer.new()
	root.add_child(menu)
	menu.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	menu.offset_left = -300
	menu.offset_right = 300
	menu.offset_top = -270
	menu.offset_bottom = 270
	menu.add_theme_stylebox_override("panel",_panel(Color(0.055,0.08,0.11,0.96)))
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation",10)
	menu.add_child(box)
	var title := _label("ABOBA  /  ДУЭЛЬ",32)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)
	var sub := _label("Рыцарь против самурая  •  v0.2",18)
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(sub)
	box.add_child(_label("Выбери класс для тренировки или хоста",16))
	class_picker = OptionButton.new()
	class_picker.add_item("Рыцарь — меч и щит",0)
	class_picker.add_item("Самурай — катана и лук",1)
	box.add_child(class_picker)
	_button(box,"Тренировка с противником",_practice)
	_button(box,"Создать дуэль (хост)",_host)
	box.add_child(_label("IP компьютера хоста в общей сети",16))
	ip_field = LineEdit.new()
	ip_field.placeholder_text = "Например, 192.168.1.10"
	ip_field.text = "127.0.0.1"
	box.add_child(ip_field)
	_button(box,"Подключиться к другу",func(): _join(ip_field.text.strip_edges()))
	menu_status = _label("Для PvP: один создаёт, второй подключается.",15)
	menu_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	menu_status.custom_minimum_size = Vector2(540,45)
	box.add_child(menu_status)
	hud = Control.new()
	root.add_child(hud)
	hud.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var left := PanelContainer.new()
	hud.add_child(left)
	left.offset_left = 22
	left.offset_top = 18
	left.offset_right = 370
	left.offset_bottom = 135
	left.add_theme_stylebox_override("panel",_panel(Color(0.05,0.08,0.11,0.84)))
	left.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var a := VBoxContainer.new()
	left.add_child(a)
	a.mouse_filter = Control.MOUSE_FILTER_IGNORE
	my_name = _label("Вы",20); a.add_child(my_name)
	my_health = _bar(a,Color("#d35454"),"Здоровье")
	my_stamina = _bar(a,Color("#65bf8c"),"Выносливость")
	var right := PanelContainer.new()
	hud.add_child(right)
	right.anchor_left = 1.0; right.anchor_right = 1.0
	right.offset_left = -370; right.offset_right = -22
	right.offset_top = 18; right.offset_bottom = 135
	right.add_theme_stylebox_override("panel",_panel(Color(0.05,0.08,0.11,0.84)))
	right.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var b := VBoxContainer.new()
	right.add_child(b)
	b.mouse_filter = Control.MOUSE_FILTER_IGNORE
	enemy_name = _label("Соперник",20); b.add_child(enemy_name)
	enemy_health = _bar(b,Color("#d35454"),"Здоровье")
	enemy_stamina = _bar(b,Color("#65bf8c"),"Выносливость")
	status = _label("",19)
	hud.add_child(status)
	status.anchor_right = 1
	status.offset_top = 150; status.offset_bottom = 190
	status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var controls := _label("WASD — движение  |  ЛКМ — атака  |  ПКМ — блок  |  Q — парирование  |  Space — рывок  |  E — спецатака\nShift — бег  |  R — реванш  |  Esc — курсор  |  M — меню",16)
	hud.add_child(controls)
	controls.anchor_right = 1; controls.anchor_top = 1; controls.anchor_bottom = 1
	controls.offset_top = -70; controls.offset_bottom = -18
	controls.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	result = _label("",38)
	hud.add_child(result)
	result.anchor_right = 1; result.anchor_top = 0.5; result.anchor_bottom = 0.5
	result.offset_top = -65; result.offset_bottom = 65
	result.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	result.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	hud.hide()

func _bar(parent: VBoxContainer,col: Color,label: String) -> ProgressBar:
	var l := _label(label,13)
	parent.add_child(l)
	var bar := ProgressBar.new()
	bar.max_value = 100
	bar.value = 100
	bar.show_percentage = true
	bar.custom_minimum_size = Vector2(305,16)
	var fill := StyleBoxFlat.new()
	fill.bg_color = col
	fill.set_corner_radius_all(3)
	bar.add_theme_stylebox_override("fill",fill)
	bar.add_theme_stylebox_override("background",_panel(Color(0.14,0.18,0.21,1)))
	parent.add_child(bar)
	return bar

func _practice() -> void:
	_close_peer()
	mode = PRACTICE
	local_id = 1
	host_class = class_picker.selected
	_spawn_match(1,2,host_class)

func _host() -> void:
	_close_peer()
	var peer := ENetMultiplayerPeer.new()
	var error := peer.create_server(PORT,1)
	if error != OK:
		menu_status.text = "Не удалось создать хост: порт %d недоступен." % PORT
		print("HOST_ERROR ",error)
		return
	multiplayer.multiplayer_peer = peer
	mode = HOST
	local_id = 1
	host_class = class_picker.selected
	menu_status.text = "Хост ждёт друга. UDP %d. Друг выбирает подключение по IP." % PORT
	print("HOST_READY")

func _join(address: String) -> void:
	if address.is_empty():
		menu_status.text = "Введите IP хоста."
		return
	_close_peer()
	var peer := ENetMultiplayerPeer.new()
	var error := peer.create_client(address,PORT)
	if error != OK:
		menu_status.text = "Ошибка подключения."
		print("CLIENT_ERROR ",error)
		return
	multiplayer.multiplayer_peer = peer
	mode = CLIENT
	menu_status.text = "Подключение..."

func _connected() -> void:
	local_id = multiplayer.get_unique_id()
	ready_client.rpc_id(1)

@rpc("any_peer","call_remote","reliable")
func ready_client() -> void:
	if mode != HOST:
		return
	var sender := multiplayer.get_remote_sender_id()
	if sender <= 1 or (client_id != 0 and sender != client_id):
		return
	client_id = sender
	_spawn_match(1,client_id,host_class)
	start_match.rpc_id(client_id,1,client_id,host_class)
	print("HOST_MATCH ",client_id)

@rpc("authority","call_remote","reliable")
func start_match(first: int,second: int,kind: int) -> void:
	if mode != CLIENT:
		return
	_spawn_match(first,second,kind)
	print("CLIENT_MATCH ",local_id)

func _spawn_match(first: int,second: int,kind: int) -> void:
	_clear_players()
	round_over = false
	match_active = true
	bot_clock = 0.0
	winner = ""
	feedback = ""
	feedback_left = 0.0
	for entry in [[first,kind,Vector3(0,0.1,5.5)],[second,1-kind,Vector3(0,0.1,-5.5)]]:
		var id: int = entry[0]
		var p = PLAYER.instantiate()
		p.name = "Fighter_%d" % id
		add_child(p)
		p.position = entry[2]
		p.configure(entry[1],id==local_id)
		p.model.rotation.y = 0.0 if id == first else PI
		p.camera_yaw.rotation.y = p.model.rotation.y
		p.target_position = p.position
		players[id] = p
	menu.hide()
	hud.show()
	lobby_camera.current = false
	players[local_id].camera.make_current()
	if DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	result.text = ""
	_update_hud()

func _clear_players() -> void:
	for p in players.values():
		if is_instance_valid(p):
			remove_child(p)
			p.queue_free()
	players.clear()

func _close_peer() -> void:
	if multiplayer.multiplayer_peer is ENetMultiplayerPeer:
		multiplayer.multiplayer_peer.close()
		multiplayer.multiplayer_peer = null
	client_id = 0

func _leave(message: String = "") -> void:
	_clear_players()
	match_active = false
	round_over = false
	_close_peer()
	mode = 0
	local_id = 1
	lobby_camera.make_current()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	hud.hide()
	menu.show()
	menu_status.text = message if not message.is_empty() else "Выбери режим игры."

func _peer_left(id: int) -> void:
	if mode == HOST and id == client_id:
		_clear_players()
		match_active = false
		round_over = false
		client_id = 0
		lobby_camera.make_current()
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		hud.hide()
		menu.show()
		menu_status.text = "Друг отключился. Хост снова ждёт подключения."

func _unhandled_input(event: InputEvent) -> void:
	if not match_active or not players.has(local_id):
		return
	var p = players[local_id]
	if event.is_action_pressed("menu"):
		_leave()
		return
	if event.is_action_pressed("ui_cancel"):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		p.rotate_camera(event.relative)
		return
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		return
	if event.is_action_pressed("restart"):
		if round_over:
			if mode == CLIENT:
				ask_rematch.rpc_id(1)
			else:
				_rematch()
		return
	if round_over or Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		return
	var action := -1
	if event.is_action_pressed("attack"): action = 0
	elif event.is_action_pressed("parry"): action = 1
	elif event.is_action_pressed("dash"): action = 2
	elif event.is_action_pressed("special"): action = 3
	if action != -1 and not event.is_echo():
		var axis := _local_axis()
		var yaw: float = p.camera_yaw.rotation.y
		if mode == CLIENT:
			request_action.rpc_id(1,action,axis,yaw)
		else:
			p.set_controls(axis,yaw,false,false)
			p.begin_action(action)

func _local_axis() -> Vector2:
	return Input.get_vector("move_left","move_right","move_forward","move_backward")

func _physics_process(delta: float) -> void:
	if not match_active or not players.has(local_id):
		_fade_columns(delta,null)
		return
	var local = players[local_id]
	var axis := _local_axis()
	var enabled := Input.mouse_mode == Input.MOUSE_MODE_CAPTURED or DisplayServer.get_name()=="headless"
	var running := enabled and Input.is_action_pressed("sprint")
	var guard := enabled and Input.is_action_pressed("block")
	if not enabled or round_over:
		axis = Vector2.ZERO
		running = false
		guard = false
	var yaw: float = local.camera_yaw.rotation.y
	if mode == CLIENT:
		input_clock += delta
		if input_clock >= 0.04:
			input_clock = 0.0
			submit_input.rpc_id(1,axis,yaw,running,guard)
		for p in players.values():
			p.position = p.position.lerp(p.target_position,minf(delta*20.0,1.0))
			p.model.rotation.y = lerp_angle(p.model.rotation.y,p.target_yaw,minf(delta*22,1.0))
	else:
		local.set_controls(axis,yaw,running,guard)
		if mode == HOST:
			remote_input_age += delta
			if remote_input_age > 0.6 and players.has(client_id):
				players[client_id].set_controls(Vector2.ZERO,players[client_id].input_yaw,false,false)
		if not round_over:
			if mode == PRACTICE:
				_update_bot(delta)
			for p in players.values():
				p.simulate(delta)
			for p in players.values():
				if p.pending_hit >= 0:
					var action: int = p.pending_hit
					p.pending_hit = -1
					_resolve_hit(p,action)
			_check_winner()
		if mode == HOST:
			snapshot_clock += delta
			if snapshot_clock >= 0.04:
				snapshot_clock = 0.0
				_send_snapshot()
	_fade_columns(delta,local)
	if feedback_left > 0: feedback_left -= delta
	for p in players.values(): p.animate_combat(delta)
	_update_hud()

@rpc("any_peer","call_remote","unreliable_ordered")
func submit_input(axis: Vector2,yaw: float,running: bool,guard: bool) -> void:
	var id := multiplayer.get_remote_sender_id()
	if mode != HOST or not match_active or id != client_id or not players.has(id) or round_over:
		return
	if not axis.is_finite() or not is_finite(yaw):
		return
	remote_input_age = 0.0
	players[id].set_controls(axis,yaw,running,guard)

@rpc("any_peer","call_remote","reliable")
func request_action(action: int,axis: Vector2,yaw: float) -> void:
	var id := multiplayer.get_remote_sender_id()
	if mode != HOST or round_over or id != client_id or not players.has(id) or action < 0 or action > 3 or not axis.is_finite() or not is_finite(yaw):
		return
	var p = players[id]
	p.set_controls(axis,yaw,p.input_sprint,p.input_block)
	p.begin_action(action)

func _update_bot(delta: float) -> void:
	if not players.has(2):
		return
	var bot = players[2]
	var hero = players[1]
	var diff: Vector3 = hero.position-bot.position
	diff.y = 0
	var distance := diff.length()
	var yaw := atan2(-diff.x,-diff.z)
	bot_clock += delta
	var attack_range := 1.85
	var wants_guard: bool = distance < 2.8 and fmod(bot_clock,3.8) < 0.7
	var axis := Vector2(0,-1) if distance > attack_range else Vector2.ZERO
	bot.set_controls(axis,yaw,false,wants_guard)
	if fmod(bot_clock,1.4) < delta and distance < 2.35:
		bot.begin_action(0)
	elif bot.character_class == 1 and distance > 4 and fmod(bot_clock,4.0) < delta:
		bot.begin_action(3)

func _opponent(p: Node3D) -> Node3D:
	for other in players.values():
		if other != p:
			return other
	return null

func _resolve_hit(p: Node3D, action: int) -> void:
	var target = _opponent(p)
	if target == null or target.hp <= 0.0:
		return
	var forward := Basis(Vector3.UP,p.model.rotation.y)*Vector3.FORWARD
	var origin := p.global_position+Vector3(0,1.15,0)
	var to_target: Vector3 = target.global_position-p.global_position
	to_target.y = 0
	var distance: float = to_target.length()
	var facing := forward.dot(to_target.normalized()) if distance > 0.01 else 1.0
	var damage := 24.0 if p.character_class == 0 else 21.0
	var guard_damage := 0.0
	var impact := 0.12
	var limit := 2.25 if p.character_class == 0 else 2.45
	if action == 3 and p.character_class == 1:
		var end := origin+forward*18.0
		var hit := _ray(origin,end,[p.get_rid()],7)
		var endpoint: Vector3 = hit.get("position",end)
		_tracer(origin,endpoint)
		if mode == HOST:
			show_tracer.rpc(origin,endpoint)
		if hit.get("collider") == target:
			_set_feedback(target.receive_hit(p,18.0,0.0,0.10))
		else:
			_set_feedback("Стрела мимо")
		return
	if action == 3:
		damage = 14.0
		guard_damage = 18.0
		impact = 0.48
		limit = 2.0
	if distance <= limit and facing >= 0.3:
		var hit := _ray(origin,target.global_position+Vector3(0,1.15,0),[p.get_rid()],7)
		if hit.is_empty() or hit.get("collider") == target:
			_set_feedback(target.receive_hit(p,damage,guard_damage,impact))
			return
	_set_feedback("Промах")

func _ray(a: Vector3,b: Vector3,exclude: Array[RID],mask: int) -> Dictionary:
	var query := PhysicsRayQueryParameters3D.create(a,b,mask,exclude)
	query.hit_from_inside = true
	return get_world_3d().direct_space_state.intersect_ray(query)

func _tracer(a: Vector3,b: Vector3) -> void:
	if a.distance_to(b) < 0.01:
		return
	var mesh := CylinderMesh.new()
	mesh.top_radius = 0.024; mesh.bottom_radius = 0.024
	mesh.height = a.distance_to(b)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color("#ffc66b")
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mesh.material = mat
	var item := MeshInstance3D.new()
	item.mesh = mesh
	add_child(item)
	item.global_position = (a+b)/2.0
	item.quaternion = Quaternion(Vector3.UP,(b-a).normalized())
	get_tree().create_timer(0.16).timeout.connect(item.queue_free)

@rpc("authority","call_remote","unreliable")
func show_tracer(a: Vector3,b: Vector3) -> void:
	_tracer(a,b)

func _set_feedback(message: String) -> void:
	feedback = message
	feedback_left = 1.0

func _check_winner() -> void:
	for p in players.values():
		if p.hp <= 0.0:
			round_over = true
			winner = _class_name(_opponent(p).character_class)
			return

func _class_name(kind: int) -> String:
	return "Рыцарь" if kind == 0 else "Самурай"

func _rematch() -> void:
	if mode == PRACTICE:
		_spawn_match(1,2,host_class)
	elif mode == HOST and client_id > 1:
		_spawn_match(1,client_id,host_class)
		start_match.rpc_id(client_id,1,client_id,host_class)

@rpc("any_peer","call_remote","reliable")
func ask_rematch() -> void:
	if mode == HOST and round_over and multiplayer.get_remote_sender_id() == client_id:
		_rematch()

func _send_snapshot() -> void:
	var state: Array = []
	for id in players:
		var p = players[id]
		state.append([id,p.position,p.model.rotation.y,p.hp,p.stamina,p.blocking,p.parry_left,p.invulnerable_left,p.attack_left,p.recovery_left,p.current_attack])
	receive_snapshot.rpc_id(client_id,state,round_over,winner,feedback if feedback_left > 0.0 else "")

@rpc("authority","call_remote","unreliable_ordered")
func receive_snapshot(state: Array,finished: bool,won_by: String,message: String) -> void:
	if mode != CLIENT or not match_active:
		return
	for entry in state:
		if not players.has(entry[0]):
			continue
		var p = players[entry[0]]
		p.target_position = entry[1]
		p.target_yaw = entry[2]
		if not p.remote_initialized:
			p.position = p.target_position
			p.remote_initialized = true
		p.hp = entry[3]; p.stamina = entry[4]
		p.blocking = entry[5]; p.parry_left = entry[6]
		p.invulnerable_left = entry[7]; p.attack_left = entry[8]
		p.recovery_left = entry[9]; p.current_attack = entry[10]
	round_over = finished
	winner = won_by
	feedback = message
	feedback_left = 0.1 if not message.is_empty() else 0.0
	if net_test == "client" and players.has(local_id):
		var me = players[local_id]
		if net_test_phase == 0:
			print("CLIENT_SNAPSHOT_OK")
			net_test_spawn = me.target_position
			net_test_phase = 1
			Input.action_press("move_forward")
		elif net_test_phase == 1 and me.target_position.distance_to(net_test_spawn) > 0.8:
			print("CLIENT_MOVEMENT_OK")
			request_action.rpc_id(1,2,Vector2(0,-1),me.camera_yaw.rotation.y)
			net_test_phase = 2
		elif net_test_phase == 2 and me.stamina < 95.0:
			print("CLIENT_ACTION_OK")
			net_test_phase = 3
		elif net_test_phase == 3:
			var host = players[1]
			if me.target_position.distance_to(host.target_position) < 2.0:
				Input.action_release("move_forward")
				request_action.rpc_id(1,0,Vector2.ZERO,me.camera_yaw.rotation.y)
				net_test_phase = 4
		elif net_test_phase == 4 and players[1].hp < 100.0:
			print("CLIENT_COMBAT_OK")
			net_test = ""

func _update_hud() -> void:
	if not players.has(local_id):
		return
	var p = players[local_id]
	var opponent = _opponent(p)
	my_name.text = "ВЫ — "+_class_name(p.character_class)
	my_health.value = p.hp
	my_stamina.value = p.stamina
	if opponent:
		enemy_name.text = _class_name(opponent.character_class)+" — СОПЕРНИК"
		enemy_health.value = opponent.hp
		enemy_stamina.value = opponent.stamina
	var ability := "E: удар щитом" if p.character_class == 0 else "E: выстрел из лука"
	status.text = ability + ("    |    "+feedback if feedback_left > 0.0 else "")
	result.text = "ПОБЕДИЛ: "+winner+"\nR — реванш" if round_over else ""

# Columns stay physically solid to players, but camera collision only sees layer 1 (walls).
# Occlusion is detected on the separate column layer 4; the original materials are duplicated.
func _prepare_columns() -> void:
	var geometry := $Geometry
	for child in geometry.get_children():
		if child is StaticBody3D and child.name.begins_with("Column"):
			var key := String(child.name)
			var meshes: Array[MeshInstance3D] = []
			for part in child.get_children():
				if part is MeshInstance3D:
					meshes.append(part)
			for part in geometry.get_children():
				if part is MeshInstance3D and String(part.name).begins_with(key):
					meshes.append(part)
			var materials: Array[StandardMaterial3D] = []
			for mesh in meshes:
				var original := mesh.get_active_material(0) as StandardMaterial3D
				if original:
					var copy := original.duplicate() as StandardMaterial3D
					mesh.material_override = copy
					materials.append(copy)
			column_materials[key] = materials
			column_alpha[key] = 1.0

func _fade_columns(delta: float,p) -> void:
	var occluded: Dictionary = {}
	if is_instance_valid(p):
		var start: Vector3 = p.camera_yaw.global_position
		var end: Vector3 = p.camera.global_position
		if start.distance_to(end) > 0.1:
			var excluded: Array[RID] = []
			for i in range(6):
				var hit := _ray(start,end,excluded,4)
				if hit.is_empty(): break
				var collider = hit.get("collider")
				if not is_instance_valid(collider): break
				occluded[String(collider.name)] = true
				excluded.append(collider.get_rid())
	for key in column_alpha:
		var target := 0.22 if occluded.has(key) else 1.0
		var alpha: float = move_toward(column_alpha[key],target,delta*5.0)
		column_alpha[key] = alpha
		for mat in column_materials[key]:
			mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA if alpha < 0.995 else BaseMaterial3D.TRANSPARENCY_DISABLED
			var color: Color = mat.albedo_color
			color.a = alpha
			mat.albedo_color = color
