extends SceneTree

var failures: int = 0

func _initialize() -> void:
	_run.call_deferred()

func _frames(count: int) -> void:
	for i in range(count):
		await physics_frame

func _check(condition: bool, description: String) -> void:
	if condition:
		print("PASS: ", description)
	else:
		failures += 1
		push_error("FAIL: " + description)

func _run() -> void:
	var scene := load("res://scenes/arena.tscn") as PackedScene
	var arena := scene.instantiate()
	root.add_child(arena)
	var hero = arena.get_node("Player")
	await _frames(30)
	_check(hero.is_on_floor(), "Player stands on arena floor")
	_check(hero.camera.current, "Third-person camera is active")
	var original: Vector3 = hero.global_position
	Input.action_press("move_forward")
	await _frames(30)
	Input.action_release("move_forward")
	_check(hero.global_position.z < original.z - 1.3, "W moves toward camera forward")
	await _frames(20)
	hero.rotate_camera(Vector2(-PI / 2.0 / hero.mouse_sensitivity, 0))
	var turned: Vector3 = hero.global_position
	Input.action_press("move_forward")
	await _frames(30)
	Input.action_release("move_forward")
	_check(hero.global_position.x < turned.x - 1.3 and absf(hero.global_position.z - turned.z) < 0.1, "Movement follows rotated camera")
	hero.rotate_camera(Vector2(0, 100000))
	_check(hero.camera_pitch.rotation.x >= deg_to_rad(-65.0) - 0.001, "Camera pitch clamp")
	hero.reset_player()
	await _frames(20)
	Input.action_press("move_forward")
	await _frames(30)
	var walking: float = hero.velocity.length()
	Input.action_press("sprint")
	await _frames(30)
	var sprinting: float = hero.velocity.length()
	_check(sprinting > walking + 1.0, "Shift increases movement speed")
	Input.action_release("move_forward")
	Input.action_release("sprint")
	hero.reset_player()
	await _frames(20)
	hero.global_position = Vector3(12.1, 0.04, 5)
	hero.velocity = Vector3.ZERO
	Input.action_press("move_right")
	await _frames(55)
	Input.action_release("move_right")
	_check(hero.global_position.x < 12.5, "Arena wall prevents leaving play area")
	hero.reset_player()
	await _frames(15)
	_check(hero.global_position.distance_to(Vector3(0, 0, 7)) < 0.25, "Reset returns player to spawn")
	hero.global_position = Vector3(0, 0.04, 12.0)
	hero.velocity = Vector3.ZERO
	await _frames(20)
	var arm: SpringArm3D = hero.get_node("CameraRig/Pitch/SpringArm3D")
	_check(arm.get_hit_length() < arm.spring_length, "Spring arm retracts near wall")
	print("Smoke test complete: ", failures, " failures")
	quit(0 if failures == 0 else 1)
