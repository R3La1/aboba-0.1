extends CharacterBody3D

# Прототип контроллера. Параметры движения доступны в инспекторе.
@export var walk_speed: float = 4.7
@export var sprint_speed: float = 7.0
@export var acceleration: float = 18.0
@export var turn_speed: float = 13.0
@export var mouse_sensitivity: float = 0.0025
@export var gravity: float = 20.0

@onready var model: Node3D = $Visual
@onready var camera_yaw: Node3D = $CameraRig
@onready var camera_pitch: Node3D = $CameraRig/Pitch
@onready var camera: Camera3D = $CameraRig/Pitch/SpringArm3D/Camera3D

var spawn_position: Vector3
var input_enabled: bool = true

func _ready() -> void:
	spawn_position = global_position
	_bind("move_forward", KEY_W)
	_bind("move_backward", KEY_S)
	_bind("move_left", KEY_A)
	_bind("move_right", KEY_D)
	_bind("sprint", KEY_SHIFT)
	_bind("reset_player", KEY_R)
	if DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func _bind(action: StringName, key: Key) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)
	var event := InputEventKey.new()
	event.physical_keycode = key
	if not InputMap.action_has_event(action, event):
		InputMap.action_add_event(action, event)

func _unhandled_input(event: InputEvent) -> void:
	if not input_enabled:
		return
	if event.is_action_pressed("ui_cancel"):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	elif event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		rotate_camera(event.relative)

func rotate_camera(relative: Vector2) -> void:
	camera_yaw.rotate_y(-relative.x * mouse_sensitivity)
	camera_pitch.rotation.x = clampf(camera_pitch.rotation.x - relative.y * mouse_sensitivity, deg_to_rad(-65.0), deg_to_rad(30.0))

func _physics_process(delta: float) -> void:
	if not input_enabled:
		return
	# Вектор движения вычисляется относительно горизонтального направления камеры.
	var axis := Input.get_vector("move_left", "move_right", "move_forward", "move_backward")
	var direction := camera_yaw.global_transform.basis * Vector3(axis.x, 0.0, axis.y)
	direction.y = 0.0
	direction = direction.limit_length(1.0)
	var max_speed := sprint_speed if Input.is_action_pressed("sprint") else walk_speed
	var target := direction * max_speed
	velocity.x = move_toward(velocity.x, target.x, acceleration * delta)
	velocity.z = move_toward(velocity.z, target.z, acceleration * delta)
	if direction.length_squared() > 0.001:
		var target_angle := atan2(-direction.x, -direction.z)
		model.rotation.y = lerp_angle(model.rotation.y, target_angle, minf(turn_speed * delta, 1.0))
	if not is_on_floor():
		velocity.y -= gravity * delta
	else:
		velocity.y = -0.5
	move_and_slide()
	if Input.is_action_just_pressed("reset_player") or global_position.y < -10.0:
		reset_player()

func reset_player() -> void:
	global_position = spawn_position
	velocity = Vector3.ZERO
	camera_yaw.rotation.y = 0.0
	camera_pitch.rotation.x = deg_to_rad(-18.0)
	model.rotation.y = 0.0
