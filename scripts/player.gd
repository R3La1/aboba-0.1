extends CharacterBody3D

# Shared combat/controller. Only the authoritative host calls simulation.
const MAX_HP := 100.0
const MAX_STAMINA := 100.0
const ATTACK := 0
const PARRY := 1
const DASH := 2
const SPECIAL := 3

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

var character_class: int = 0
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
var target_position := Vector3.ZERO
var target_yaw := 0.0
var remote_initialized := false
var weapon: Node3D
var secondary: Node3D
var body_material: StandardMaterial3D

func configure(kind: int, is_local: bool) -> void:
	character_class = kind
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
	var blade_length := 0.9 if kind == 0 else 1.07
	_part(weapon, Vector3(0, 0.18 + blade_length / 2.0, -0.07), Vector3(0.085, blade_length, 0.055), Color("#dce8f1"))
	_part(weapon, Vector3(0, 0.18, -0.07), Vector3(0.29, 0.075, 0.10), Color("#b59a51"))
	secondary = Node3D.new()
	secondary.name = "Secondary"
	model.add_child(secondary)
	secondary.position = Vector3(-0.43, 1.08, -0.14)
	if kind == 0:
		_part(secondary, Vector3.ZERO, Vector3(0.48, 0.68, 0.14), Color("#526b87"))
		_part(secondary, Vector3(0, 0, -0.09), Vector3(0.08, 0.62, 0.04), Color("#c3a76a"))
		_part(secondary, Vector3(0, 0, -0.09), Vector3(0.42, 0.08, 0.04), Color("#c3a76a"))
	else:
		var points := [Vector3(0,-0.43,0), Vector3(-0.05,-0.30,-0.16), Vector3(-0.08,0,-0.24), Vector3(-0.05,0.30,-0.16), Vector3(0,0.43,0)]
		for i in range(points.size()-1):
			_beam(secondary,points[i],points[i+1],0.045,Color("#925a34"))
		_beam(secondary,points[0],points[-1],0.013,Color("#d6c9a7"))
		secondary.rotation.z = deg_to_rad(20)
	weapon.rotation.x = deg_to_rad(-22)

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

func _beam(parent: Node3D, a: Vector3, b: Vector3, width: float, shade: Color) -> void:
	var item := _part(parent, (a+b)/2.0, Vector3(width,a.distance_to(b),width),shade)
	item.quaternion = Quaternion(Vector3.UP, (b-a).normalized())

func rotate_camera(relative: Vector2) -> void:
	camera_yaw.rotate_y(-relative.x * mouse_sensitivity)
	camera_pitch.rotation.x = clampf(camera_pitch.rotation.x - relative.y * mouse_sensitivity, deg_to_rad(-65.0), deg_to_rad(30.0))

func set_controls(axis: Vector2, yaw: float, running: bool, guard: bool) -> void:
	input_axis = axis.limit_length(1.0)
	input_yaw = wrapf(yaw, -PI, PI)
	input_sprint = running
	input_block = guard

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
			model.rotation.y = atan2(-dash_direction.x, -dash_direction.z)
		PARRY:
			if parry_cd > 0.0 or not spend(12.0):
				return false
			model.rotation.y = input_yaw
			parry_left = 0.23
			parry_cd = 0.75
			recovery_left = 0.30
			blocking = false
		ATTACK, SPECIAL:
			var cost: float = 16.0 if action == ATTACK else (23.0 if character_class == 0 else 20.0)
			if not spend(cost):
				return false
			model.rotation.y = input_yaw
			current_attack = action
			attack_left = 0.24 if action == ATTACK else (0.32 if character_class == 0 else 0.50)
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
			recovery_left = 0.38 if current_attack == ATTACK else 0.55
	blocking = input_block and stamina > 1.0 and stun_left == 0.0 and attack_left == 0.0 and recovery_left == 0.0 and dash_left == 0.0 and parry_left == 0.0
	if blocking:
		stamina = maxf(0.0, stamina - 6.0*delta)
		stamina_delay = 0.6
	var direction := movement_direction()
	var speed := walk_speed if character_class == 0 else walk_speed * 1.08
	if input_sprint and direction.length_squared() > 0.001 and stamina > 1.0 and not blocking and attack_left == 0.0 and recovery_left == 0.0:
		speed = sprint_speed
		stamina = maxf(0.0, stamina - 11.0*delta)
		stamina_delay = 0.45
	if blocking:
		speed *= 0.48
		model.rotation.y = lerp_angle(model.rotation.y, input_yaw, minf(turn_speed*delta,1.0))
	elif attack_left > 0.0 or recovery_left > 0.0 or stun_left > 0.0:
		speed *= 0.28 if stun_left == 0.0 else 0.0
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
		var reduction := 0.80 if character_class == 0 else 0.70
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
	var guard_angle := 0.0
	if blocking or parry_left > 0.0:
		angle = -1.2
		guard_angle = -0.65
	elif attack_left > 0.0:
		angle = 0.9
	elif recovery_left > 0.0:
		angle = -1.8
	weapon.rotation.x = lerpf(weapon.rotation.x, angle, minf(delta*20,1.0))
	secondary.rotation.x = lerpf(secondary.rotation.x,guard_angle,minf(delta*16,1.0))
	var shade := Color("#6787aa") if character_class == 0 else Color("#b34b35")
	if invulnerable_left > 0.0:
		shade = shade.lightened(0.55)
	elif parry_left > 0.0:
		shade = Color("#ffda7c")
	body_material.albedo_color = shade
