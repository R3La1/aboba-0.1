extends CharacterBody3D

# Shared combat/controller. Only the authoritative host calls simulation.
const MAX_HP := 100.0
const MAX_STAMINA := 100.0
const ATTACK := 0
const PARRY := 1
const DASH := 2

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
@onready var arm: SpringArm3D = $CameraRig/Pitch/SpringArm3D

var team_id: int = 0
var local_control := false
var hp := MAX_HP
var stamina := MAX_STAMINA
var blocking := false
var parry_left := 0.0
var dash_left := 0.0
var invulnerable_left := 0.0
var stun_left := 0.0
var attack_left := 0.0
var recovery_left := 0.0
var parry_cd := 0.0
var dash_cd := 0.0
var stamina_delay := 0.0
var pending_hit := -1
var current_attack := 0
var dash_direction := Vector3.ZERO
var input_axis := Vector2.ZERO
var input_yaw := 0.0
var input_sprint := false
var input_block := false
var input_lock := false
var lock_target: Node3D
var lock_marker: Label3D
var target_position := Vector3.ZERO
var target_yaw := 0.0
var remote_initialized := false
var weapon: Node3D
var body_material: StandardMaterial3D

func configure(kind: int, is_local: bool) -> void:
	team_id = kind
	local_control = is_local
	camera.current = is_local
	arm.set_physics_process(is_local)
	body_material = StandardMaterial3D.new()
	body_material.albedo_color = Color("#6787aa") if kind == 0 else Color("#b34b35")
	body_material.metallic = 0.35
	for part_name in ["Torso", "Helmet", "Cloth"]:
		var part := model.get_node(part_name) as MeshInstance3D
		part.material_override = body_material
	weapon = Node3D.new()
	weapon.name = "Weapon"
	model.add_child(weapon)
	weapon.position = Vector3(0.39, 1.05, 0)
	_part(weapon, Vector3(0, 0.05, -0.07), Vector3(0.1, 0.25, 0.1), Color("#483222"))
	# Both fighters carry the same katana; color marks each duelist.
	var blade_length := 1.07
	_part(weapon, Vector3(0, 0.18 + blade_length / 2.0, -0.07), Vector3(0.065, blade_length, 0.035), Color("#e3edf3"))
	_part(weapon, Vector3(0, 0.18, -0.07), Vector3(0.20, 0.065, 0.10), Color("#b59a51"))
	weapon.rotation.x = deg_to_rad(-22)
	# Kabuto-style silhouette, colored armor and face guard (placeholder models).
	_part(model,Vector3(0,1.77,0),Vector3(0.54,0.07,0.54),Color("#202b30"))
	_part(model,Vector3(-0.19,1.48,0.10),Vector3(0.11,0.28,0.31),body_material.albedo_color)
	_part(model,Vector3(0.19,1.48,0.10),Vector3(0.11,0.28,0.31),body_material.albedo_color)
	_part(model,Vector3(0,1.84,-0.23),Vector3(0.12,0.15,0.07),Color("#cba657"))
	lock_marker = Label3D.new()
	lock_marker.text = "◆"
	lock_marker.font_size = 55
	lock_marker.pixel_size = 0.004
	lock_marker.modulate = Color("#ffde83")
	lock_marker.outline_size = 8
	lock_marker.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lock_marker.no_depth_test = true
	add_child(lock_marker)
	lock_marker.position = Vector3(0,2.1,0)
	lock_marker.hide()


func _part(parent: Node3D, at: Vector3, size: Vector3, shade: Color) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	var mat := StandardMaterial3D.new()
	mat.albedo_color = shade
	mat.roughness = 0.7
	mesh.material = mat
	var item := MeshInstance3D.new()
	item.mesh = mesh
	parent.add_child(item)
	item.position = at
	return item

func rotate_camera(relative: Vector2) -> void:
	if is_instance_valid(lock_target):
		return
	camera_yaw.rotate_y(-relative.x * mouse_sensitivity)
	camera_pitch.rotation.x = clampf(camera_pitch.rotation.x - relative.y * mouse_sensitivity, deg_to_rad(-65.0), deg_to_rad(30.0))

# Lock-on belongs to the local camera; authoritative facing is sent with input.
func set_lock_target(target: Node3D) -> void:
	if is_instance_valid(lock_target) and is_instance_valid(lock_target.lock_marker):
		lock_target.lock_marker.hide()
	lock_target = target
	if is_instance_valid(lock_target):
		lock_target.lock_marker.show()
	else:
		camera.rotation = Vector3.ZERO
		camera.h_offset = 0.0

func update_camera_lock(delta: float) -> void:
	if not is_instance_valid(lock_target):
		return
	if lock_target.hp <= 0.0:
		set_lock_target(null)
		return
	var diff: Vector3 = lock_target.global_position - global_position
	diff.y = 0.0
	if diff.length_squared() > 0.12:
		var target_yaw_angle := atan2(-diff.x,-diff.z)
		camera_yaw.rotation.y = lerp_angle(camera_yaw.rotation.y,target_yaw_angle,minf(delta*13.0,1.0))
	camera_pitch.rotation.x = lerpf(camera_pitch.rotation.x, deg_to_rad(-25.0), minf(delta*10.0,1.0))
	var aim: Vector3 = lock_target.global_position+Vector3(0,1.28,0)
	if camera.global_position.distance_to(aim) > 0.1:
		camera.look_at(aim,Vector3.UP)
	# A slight shoulder offset keeps the opponent visible past the player model.
	camera.h_offset = lerpf(camera.h_offset,0.48,minf(delta*10.0,1.0))

func get_aim_yaw() -> float:
	if is_instance_valid(lock_target):
		var diff: Vector3 = lock_target.global_position - global_position
		diff.y = 0.0
		if diff.length_squared() > 0.12:
			return atan2(-diff.x,-diff.z)
	return camera_yaw.rotation.y

func set_controls(axis: Vector2, yaw: float, running: bool, guard: bool, locked: bool = false) -> void:
	input_axis = axis.limit_length(1.0)
	input_yaw = wrapf(yaw, -PI, PI)
	input_sprint = running
	input_block = guard
	input_lock = locked

func movement_direction() -> Vector3:
	return Basis(Vector3.UP, input_yaw) * Vector3(input_axis.x, 0, input_axis.y)

func spend(cost: float) -> bool:
	if stamina < cost:
		return false
	stamina -= cost
	stamina_delay = 0.8
	return true

func begin_action(action: int) -> bool:
	if hp <= 0.0 or stun_left > 0.0 or dash_left > 0.0 or attack_left > 0.0 or recovery_left > 0.0:
		return false
	match action:
		DASH:
			if dash_cd > 0.0 or not spend(22.0):
				return false
			dash_direction = movement_direction()
			if dash_direction.length_squared() < 0.01:
				dash_direction = Basis(Vector3.UP, input_yaw) * Vector3.FORWARD
			dash_left = 0.27
			invulnerable_left = 0.22
			dash_cd = 0.75
			blocking = false
			model.rotation.y = input_yaw if input_lock else atan2(-dash_direction.x, -dash_direction.z)
		PARRY:
			if parry_cd > 0.0 or not spend(12.0):
				return false
			model.rotation.y = input_yaw
			parry_left = 0.23
			parry_cd = 0.75
			recovery_left = 0.30
			blocking = false
		ATTACK:
			if not spend(16.0):
				return false
			model.rotation.y = input_yaw
			current_attack = action
			attack_left = 0.24
			blocking = false
		_:
			return false
	return true

func simulate(delta: float) -> void:
	if hp <= 0.0:
		velocity = Vector3.ZERO
		return
	dash_cd = maxf(0.0, dash_cd-delta)
	parry_cd = maxf(0.0, parry_cd-delta)
	parry_left = maxf(0.0, parry_left-delta)
	invulnerable_left = maxf(0.0, invulnerable_left-delta)
	stun_left = maxf(0.0, stun_left-delta)
	recovery_left = maxf(0.0, recovery_left-delta)
	stamina_delay = maxf(0.0, stamina_delay-delta)
	if attack_left > 0.0:
		attack_left = maxf(0.0, attack_left-delta)
		if attack_left == 0.0:
			pending_hit = current_attack
			recovery_left = 0.38
	blocking = input_block and stamina > 1.0 and stun_left == 0.0 and attack_left == 0.0 and recovery_left == 0.0 and dash_left == 0.0 and parry_left == 0.0
	if blocking:
		stamina = maxf(0.0, stamina - 6.0*delta)
		stamina_delay = 0.6
	var direction := movement_direction()
	var speed := walk_speed * 1.08
	if input_sprint and direction.length_squared() > 0.001 and stamina > 1.0 and not blocking and attack_left == 0.0 and recovery_left == 0.0:
		speed = sprint_speed
		stamina = maxf(0.0, stamina - 11.0*delta)
		stamina_delay = 0.45
	if blocking:
		speed *= 0.48
		model.rotation.y = lerp_angle(model.rotation.y, input_yaw, minf(turn_speed*delta,1.0))
	elif attack_left > 0.0 or recovery_left > 0.0 or stun_left > 0.0:
		speed *= 0.28 if stun_left == 0.0 else 0.0
	elif input_lock:
		model.rotation.y = lerp_angle(model.rotation.y,input_yaw,minf(turn_speed*delta,1.0))
	elif direction.length_squared() > 0.001:
		model.rotation.y = lerp_angle(model.rotation.y, atan2(-direction.x,-direction.z), minf(turn_speed*delta,1.0))
	if dash_left > 0.0:
		dash_left = maxf(0.0, dash_left-delta)
		velocity.x = dash_direction.x * 11.5
		velocity.z = dash_direction.z * 11.5
	else:
		velocity.x = move_toward(velocity.x,direction.x*speed,acceleration*delta)
		velocity.z = move_toward(velocity.z,direction.z*speed,acceleration*delta)
	if stamina_delay == 0.0 and not blocking:
		stamina = minf(MAX_STAMINA,stamina+17.0*delta)
	if is_on_floor():
		velocity.y = -0.5
	else:
		velocity.y -= gravity*delta
	move_and_slide()

func receive_hit(attacker: Node3D, damage: float, guard_damage: float = 0.0, impact: float = 0.0) -> String:
	if hp <= 0.0:
		return "Побеждён"
	if invulnerable_left > 0.0:
		return "Уклонение"
	var to_attacker: Vector3 = attacker.global_position - global_position
	to_attacker.y = 0
	var forward := Basis(Vector3.UP, model.rotation.y) * Vector3.FORWARD
	var frontal := to_attacker.length_squared() < 0.01 or forward.dot(to_attacker.normalized()) > 0.15
	if parry_left > 0.0 and frontal:
		parry_left = 0.0
		attacker.stamina = maxf(0.0, attacker.stamina - 24.0)
		attacker.stamina_delay = 1.0
		attacker.stun_left = 0.5
		return "Парирование!"
	if blocking and frontal:
		var reduction := 0.70
		var required := damage*0.52+guard_damage
		stamina_delay = 1.0
		if stamina >= required:
			stamina -= required
			hp = maxf(0.0, hp - damage*(1.0-reduction))
			return "Блок"
		stamina = 0.0
		blocking = false
		stun_left = 0.8
		hp = maxf(0.0,hp-damage*0.66)
		return "Пробитие блока!"
	hp = maxf(0.0, hp-damage)
	stun_left = maxf(stun_left, impact)
	return "Попадание"

func animate_combat(delta: float) -> void:
	if not is_instance_valid(weapon):
		return
	var angle := -0.35
	if blocking or parry_left > 0.0:
		angle = -1.2
	elif attack_left > 0.0:
		angle = 0.9
	elif recovery_left > 0.0:
		angle = -1.8
	weapon.rotation.x = lerpf(weapon.rotation.x, angle, minf(delta*20,1.0))
	var shade := Color("#6787aa") if team_id == 0 else Color("#b34b35")
	if invulnerable_left > 0.0:
		shade = shade.lightened(0.55)
	elif parry_left > 0.0:
		shade = Color("#ffda7c")
	body_material.albedo_color = shade
