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
	var blue = game.players[1]
	var red = game.players[2]
	_check(blue.team_id == 0 and red.team_id == 1 and not blue.model.has_node("Secondary") and not red.model.has_node("Secondary"), "Two differently colored samurai, katana only")
	_check(blue.camera.current and not red.camera.current, "Only local third-person camera is active")
	_check(blue.is_on_floor(), "Player collides with floor")
	var start: Vector3 = blue.position
	Input.action_press("move_forward")
	await _frames(22)
	Input.action_release("move_forward")
	_check(blue.position.z < start.z-0.8, "WASD movement")
	# Stop automatic match updates to test deterministic combat and camera.
	game.set_physics_process(false)
	blue.position = Vector3(0,0.02,0)
	blue.model.rotation.y = 0
	red.position = Vector3(0,0.02,-1.7)
	red.model.rotation.y = PI
	blue.hp = 100; red.hp = 100
	blue.stamina = 100; red.stamina = 100
	await _frames(4)
	game._resolve_hit(blue,0)
	_check(is_equal_approx(red.hp,79), "Katana attack deals 21 damage")
	red.blocking = true
	red.hp = 100; red.stamina = 100
	var result: String = red.receive_hit(blue,20)
	_check(result=="Блок" and is_equal_approx(red.hp,94) and red.stamina<100, "Katana block absorbs 70 percent; spends stamina")
	red.blocking = false
	blue.blocking = true
	blue.hp=100; blue.stamina=100
	result=blue.receive_hit(red,20)
	_check(result=="Блок" and is_equal_approx(blue.hp,94), "Equal block for both samurai")
	blue.blocking=false
	blue.parry_left=0.2
	red.stamina=100
	result=blue.receive_hit(red,20)
	_check(result=="Парирование!" and is_equal_approx(blue.hp,94) and red.stamina==76 and red.stun_left>0, "Parry negates damage and drains attacker stamina")
	blue.parry_left=0; blue.stamina=100
	blue.set_controls(Vector2(1,0),0,false,false)
	blue.stun_left=0; blue.attack_left=0; blue.recovery_left=0
	_check(blue.begin_action(2) and blue.stamina==78 and blue.invulnerable_left>0, "Directional dash spends stamina and gives invulnerability")
	result=blue.receive_hit(red,20)
	_check(result=="Уклонение" and is_equal_approx(blue.hp,94), "Dash invulnerability prevents damage")
	blue.dash_left=0; blue.invulnerable_left=0
	_check(not blue.begin_action(3), "Feint without an active attack is rejected")
	_check(not blue.begin_action(4), "Unknown action is rejected")
	# The attack must be telegraphed, cancellable before the strike, and apply
	# damage exactly once at contact. Neither simulated fighter is a bot here.
	blue.position = Vector3(0,0.02,0)
	red.position = Vector3(0,0.02,-1.7)
	blue.velocity = Vector3.ZERO
	red.velocity = Vector3.ZERO
	blue.set_controls(Vector2.ZERO,0,false,false)
	red.set_controls(Vector2.ZERO,PI,false,false)
	blue.recovery_left=0; blue.stun_left=0; blue.stamina=100
	red.recovery_left=0; red.stun_left=0; red.stamina=100; red.hp=100
	_check(blue.begin_action(0), "Attack begins in windup")
	var ready_grip: Vector3 = blue.weapon.position
	for i in range(20):
		await physics_frame
		blue.simulate(1.0/60.0)
		blue.animate_combat(1.0/60.0)
	_check(blue.pending_hit == -1 and red.hp==100 and blue.can_feint(), "No premature hit during visible windup")
	_check(blue.weapon.position.distance_to(ready_grip)>0.20 and blue.phase_marker.text=="ЗАМАХ", "Weapon and arm pose telegraph the attack")
	_check(blue.begin_action(3) and blue.attack_left==0 and blue.feint_left>0, "F cancels an uncommitted swing")
	_check(is_equal_approx(blue.stamina,80), "Feint consumes stamina without refund")
	for i in range(40):
		await physics_frame
		blue.simulate(1.0/60.0)
		blue.animate_combat(1.0/60.0)
	_check(blue.pending_hit==-1 and red.hp==100 and blue.recovery_left==0, "Cancelled attack cannot damage or remain stuck")
	blue.stamina=100
	_check(blue.begin_action(0), "Can attack again after feint")
	var previous := 0.0
	for i in range(31):
		await physics_frame
		blue.simulate(1.0/60.0)
		blue.animate_combat(1.0/60.0)
		previous=blue.attack_left
	_check(previous>0 and previous<blue.SWING_TIME and not blue.begin_action(3), "Feint is rejected once strike is committed")
	_check(blue.phase_marker.text=="УДАР", "Strike phase is visibly distinct")
	for i in range(10):
		await physics_frame
		blue.simulate(1.0/60.0)
	_check(blue.pending_hit==0 and blue.recovery_left>0, "Strike queues one hit and enters recovery")
	game._resolve_hit(blue,blue.pending_hit)
	blue.pending_hit=-1
	_check(is_equal_approx(red.hp,79), "Committed strike deals existing damage once")
	for i in range(30):
		await physics_frame
		blue.simulate(1.0/60.0)
	_check(blue.pending_hit==-1 and blue.recovery_left==0, "No repeat hit during recovery")
	blue.stamina=100; blue.hp=100
	_check(blue.begin_action(0), "Attack can start after recovery")
	result=blue.receive_hit(red,21.0,0.0,0.12)
	_check(result=="Атака прервана!" and blue.attack_left==0 and blue.pending_hit==-1 and blue.stun_left>0, "Opponent hit interrupts the attack before contact")
	for i in range(40):
		await physics_frame
		blue.simulate(1.0/60.0)
	_check(blue.pending_hit==-1, "Interrupted attack never releases a delayed hit")
	blue.hp=100; blue.stamina=100; blue.stun_left=0; blue.recovery_left=0
	blue.feint_left=0; blue.current_attack=-1
	# Camera-fade checks.
	blue.position=Vector3(9,0,-2.0)
	blue.camera_yaw.rotation.y=0
	blue.camera_pitch.rotation.x=0
	for i in range(30):
		await physics_frame
		game._fade_obstacles(1.0/60.0,blue)
	_check(blue.arm.get_hit_length() > 4.0, "Camera does not retract against a column")
	_check(float(game.occluder_alpha["Column6"]) < 0.4,"Occluding column becomes transparent")
	blue.position=Vector3(0,0,11.0)
	for i in range(30):
		await physics_frame
		game._fade_obstacles(1.0/60.0,blue)
	_check(blue.arm.get_hit_length() > 4.0,"Camera does not retract against wall")
	_check(float(game.occluder_alpha["SouthWall"]) < 0.4,"Occluding wall becomes transparent")
	_check(float(game.occluder_alpha["Column6"])>0.95,"Column restores opacity")
	blue.position=Vector3(0,0,0)
	for i in range(30):
		await physics_frame
		game._fade_obstacles(1.0/60.0,blue)
	_check(float(game.occluder_alpha["SouthWall"])>0.95,"Wall restores opacity")
	# Lock-on: target is to the right, and camera should track it.
	red.position=Vector3(5,0,0)
	red.hp=100
	blue.camera_yaw.rotation.y=0
	game.toggle_lock()
	_check(blue.lock_target==red and red.lock_marker.visible,"Lock-on selects and marks the opponent")
	for i in range(45):
		await physics_frame
		blue.update_camera_lock(1.0/60.0)
	var expected: float = -PI/2
	_check(absf(angle_difference(blue.camera_yaw.rotation.y,expected))<0.08,"Lock-on rotates third-person camera toward opponent")
	var aim: Vector3=red.global_position+Vector3(0,1.28,0)
	var camera_forward: Vector3=-blue.camera.global_transform.basis.z
	_check(camera_forward.dot((aim-blue.camera.global_position).normalized())>0.98,"Camera gaze tracks target")
	# Opponent moves to the other side.
	red.position=Vector3(-3,0,-4)
	for i in range(45):
		await physics_frame
		blue.update_camera_lock(1.0/60.0)
	aim=red.global_position+Vector3(0,1.28,0)
	camera_forward=-blue.camera.global_transform.basis.z
	_check(camera_forward.dot((aim-blue.camera.global_position).normalized())>0.98,"Lock-on tracks moving target")
	var yaw: float=blue.get_aim_yaw()
	var old_yaw: float=blue.camera_yaw.rotation.y
	blue.rotate_camera(Vector2(100,50))
	_check(is_equal_approx(old_yaw,blue.camera_yaw.rotation.y),"Mouse cannot accidentally break lock")
	blue.velocity=Vector3.ZERO
	blue.position=Vector3.ZERO
	blue.model.rotation.y=yaw
	var old_pos: Vector3=blue.position
	blue.set_controls(Vector2(1,0),yaw,false,false,true)
	for i in range(20):
		await physics_frame
		blue.simulate(1.0/60.0)
	_check(blue.position.distance_to(old_pos)>0.5 and absf(angle_difference(blue.model.rotation.y,yaw))<0.1,"Locked strafing keeps fighter facing opponent")
	game.toggle_lock()
	_check(not is_instance_valid(blue.lock_target) and not red.lock_marker.visible,"Lock-on toggles off and clears marker")
	blue.rotate_camera(Vector2(100,0))
	_check(absf(angle_difference(old_yaw,blue.camera_yaw.rotation.y))>0.05,"Free camera returns on unlock")
	game.toggle_lock()
	red.hp=0
	blue.update_camera_lock(1.0/60.0)
	_check(not is_instance_valid(blue.lock_target),"Lock releases when target defeated")
	game._check_winner()
	_check(game.round_over and game.winner=="Синий самурай","Health zero declares duel winner")
	game._rematch()
	await _frames(5)
	_check(not game.round_over and game.players[1].hp==100 and game.players[2].hp==100,"Rematch creates fresh fighters")
	print("Samurai duel smoke test: ",failures," failures")
	quit(0 if failures==0 else 1)
