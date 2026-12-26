extends SceneTree

var failures := 0

func _initialize() -> void:
	_run.call_deferred()

func _frames(count: int) -> void:
	for i in range(count):
		await physics_frame

func _check(value: bool, description: String) -> void:
	if value:
		print("PASS: ", description)
	else:
		failures += 1
		push_error("FAIL: "+description)

func _run() -> void:
	var game = load("res://scenes/arena.tscn").instantiate()
	root.add_child(game)
	await _frames(3)
	game._practice()
	await _frames(30)
	var knight = game.players[1]
	var samurai = game.players[2]
	_check(knight.character_class == 0 and samurai.character_class == 1, "Knight and samurai spawned")
	_check(knight.camera.current and not samurai.camera.current, "Only local third-person camera is active")
	_check(knight.is_on_floor(), "Player collides with floor")
	var start: Vector3 = knight.position
	Input.action_press("move_forward")
	await _frames(23)
	Input.action_release("move_forward")
	_check(knight.position.z < start.z-0.8, "WASD movement")
	# Freeze the round to make direct deterministic combat and camera checks.
	game.round_over = true
	knight.position = Vector3(0,0.02,0)
	knight.model.rotation.y = 0
	samurai.position = Vector3(0,0.02,-1.7)
	samurai.model.rotation.y = PI
	knight.hp = 100
	samurai.hp = 100
	knight.stamina = 100
	samurai.stamina = 100
	await _frames(4)
	game._resolve_hit(knight,0)
	_check(is_equal_approx(samurai.hp,76), "Knight melee attack deals damage")
	samurai.blocking = true
	samurai.hp = 100
	samurai.stamina = 100
	var result: String = samurai.receive_hit(knight,20)
	_check(result=="Блок" and is_equal_approx(samurai.hp,94) and samurai.stamina<100, "Samurai block absorbs 70 percent; spends stamina")
	samurai.blocking = false
	knight.blocking = true
	knight.hp=100
	knight.stamina=100
	result=knight.receive_hit(samurai,20)
	_check(result=="Блок" and is_equal_approx(knight.hp,96), "Knight shield absorbs 80 percent")
	knight.blocking=false
	knight.parry_left=0.2
	samurai.stamina=100
	result=knight.receive_hit(samurai,20)
	_check(result=="Парирование!" and is_equal_approx(knight.hp,96) and samurai.stamina==76 and samurai.stun_left>0, "Parry negates damage and drains attacker stamina")
	knight.parry_left=0
	knight.stamina=100
	knight.set_controls(Vector2(1,0),0,false,false)
	knight.stun_left=0; knight.attack_left=0; knight.recovery_left=0
	_check(knight.begin_action(2) and knight.stamina==78 and knight.invulnerable_left>0, "Directional dash consumes stamina and enables invulnerability")
	result=knight.receive_hit(samurai,20)
	_check(result=="Уклонение" and is_equal_approx(knight.hp,96), "Invulnerability prevents damage")
	knight.dash_left=0; knight.invulnerable_left=0
	knight.position=Vector3(0,0,3)
	samurai.position=Vector3(0,0,-3)
	samurai.model.rotation.y=PI
	knight.hp=100
	await _frames(5)
	game._resolve_hit(samurai,3)
	_check(is_equal_approx(knight.hp,82), "Bow hits aligned opponent from range")
	# Side effects from a shield bash.
	knight.position=Vector3(0,0,0)
	samurai.position=Vector3(0,0,-1.7)
	knight.model.rotation.y=0
	samurai.hp=100
	await _frames(5)
	game._resolve_hit(knight,3)
	_check(samurai.hp==86 and samurai.stun_left>=0.48,"Shield bash damages and stuns")
	# Column at (9,0); camera points backward along +Z from a position north of it.
	knight.position=Vector3(9,0,-2.0)
	knight.camera_yaw.rotation.y=0
	knight.camera_pitch.rotation.x=0
	await _frames(30)
	_check(knight.arm.get_hit_length() > 4.0, "Camera does not retract against a column")
	_check(float(game.column_alpha["Column6"]) < 0.4,"Occluding column becomes transparent")
	knight.position=Vector3(0,0,6)
	await _frames(30)
	_check(float(game.column_alpha["Column6"]) > 0.95,"Column restores opacity when no longer occluding")
	samurai.hp=0
	game.round_over=false
	game._check_winner()
	_check(game.round_over and game.winner=="Рыцарь","Health zero declares duel winner")
	game._rematch()
	await _frames(5)
	_check(not game.round_over and game.players[1].hp==100 and game.players[2].hp==100,"Rematch creates fresh fighters")
	print("Duel smoke test: ",failures," failures")
	quit(0 if failures==0 else 1)
