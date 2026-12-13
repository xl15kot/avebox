extends KinematicBody
# First-person movement controller.
#
# The feel is deliberately fast and technical: Quake-style acceleration, a
# three-charge dash, slide with jump boost, air slam with area damage, coyote
# time, wall-slide and wall-jump. Weapons, the physgun and the phone live in
# helper nodes so this script stays focused on locomotion, health and networking.

const WEAPONS := preload("res://scripts/game/WeaponDB.gd")
const WEAPON_SYSTEM := preload("res://scripts/player/WeaponSystem.gd")
const PHONE_SYSTEM := preload("res://scripts/player/PhoneSystem.gd")
const PROJECTILE := preload("res://scripts/game/Projectile.gd")
const PLAYER_MODEL := "res://assets/models/player.glb"
const PLAYER_VIEWBODY := "res://assets/models/player_viewbody.glb"

signal damaged(amount, hp)
signal died

# Movement tuning (matches the original game's feel).
export var move_speed := 10.0
export var ground_accel := 110.0
export var ground_friction := 30.0
export var air_accel := 120.0
export var air_speed_cap := 1.8
export var jump_velocity := 9.8
export var gravity := 26.0
export var max_fall := 80.0
export var auto_bhop := true
export var max_bhop_speed := 120.0

export var dash_speed := 20.0
export var dash_time := 0.15
export var max_dashes := 3
export var dash_refill_air := 2.2
export var dash_refill_ground := 0.9

export var slide_speed := 17.0
export var slide_friction := 3.0
export var slide_boost := 6.0

export var slam_speed := 55.0
export var slam_damage := 45.0
export var slam_radius := 4.0

export var wall_slide_speed := 4.0
export var wall_jump_push := 15.0
export var wall_jump_up := 9.0

export var slam_jump_boost := 5.5
export var slam_jump_window := 0.18
export var dash_jump_boost := 2.2
export var wall_jump_refill_dash := true

export var mouse_sensitivity := 0.0055
export var pitch_min_deg := -89.0
export var pitch_max_deg := 89.0
export var fov_base := 100.0
export var fov_speed_kick := 0.32
export var fov_max := 145.0
export var head_height := 1.45
export var bob_scale := 0.35
export var shake_scale := 0.4

# --- Viewmodel (hands) ---
# Independent FOV for the first-person hands. The world camera's fov (speed-kick
# and aim zoom) does not affect the hands: the viewmodel is scaled along the
# camera's forward axis so its apparent field of view stays equal to
# viewmodel_fov. The full body is never shown in first person; only the
# viewbody is.
export var viewmodel_fov := 75.0
export var viewmodel_fov_min := 40.0
export var viewmodel_fov_max := 130.0
export var viewmodel_fov_zoom := 1.0   # extra multiplier while aiming (1.0 = none)
export var viewmodel_distance := 0.205618
export var viewmodel_hide_full_body := true

export var max_health := 100.0
export var fall_damage_threshold := 20.0
export var fall_damage_scale := 2.0
export var third_person := false

# Networking.
export var is_remote := false
export var peer_id := 0
export var nickname := ""

# Pickup.
const PICKUP_RANGE := 3.2
const PICKUP_DROP_DIST := 5.0
const HOLD_DAMP := 8.0
const HOLD_MAX_MASS := 30.0
const HOLD_MAX_DIM := 1.6
const VOID_KILL_Y := -40.0
const NOCLIP_SPEED_MULT := 4.0
const FLY_SPEED_MULT := 2.5
const NET_SEND_INTERVAL := 0.05
const NET_LERP := 16.0
const CORPSE_MAX := 6

onready var camera_pivot: Spatial = $CameraPivot
onready var camera: Camera = $CameraPivot/Camera
onready var camera_tp: Camera = $CameraPivot/Camera2
onready var model: Spatial = $Model

var health := 100.0
var dead := false
var velocity := Vector3.ZERO

var weapons: Node = null
var phone: Node = null

var _pitch := 0.0
var _dashes := 3
var _dash_timer := 0.0
var _dash_dir := Vector3.ZERO
var _dash_refill_timer := 0.0
var _dash_jump_window := 0.0
var _coyote := 0.0
var _jump_buf := 0.0
var _on_wall := false
var _wall_normal := Vector3.ZERO
var _sliding := false
var _slamming := false
var _slam_store_t := 0.0
var _slam_store_power := 0.0
var _tech_t := 0.0
var _shake := 0.0
var _bob := 0.0
var _cam_base := Vector3.ZERO
var _run_fwd := 0.0
var _respawn_timer := 0.0
var _spawn_point := Vector3.ZERO
var _corpses: Array = []

var _god := false
var _noclip := false
var _fly := false
var _tp_local := Vector3.ZERO
var _fov_current := 100.0
var _zoom := 1.0

var _held: RigidBody = null
var _look_prop: RigidBody = null
var _hold_dist := 2.0
var _look_tick := 0

var _phone_cursor := Vector2(0.5, 0.5)
var phone_cursor := Vector2(0.5, 0.5)
const PHONE_SENS := 0.0016

var _body_inst: Spatial = null
var _model_full: Spatial = null
var _model_view: Spatial = null
var _anim: AnimationPlayer = null
var _anim_view: AnimationPlayer = null
var _anim_clip := ""
var _idle_variant := "Idle_loop"
var show_body := true
var skin_id := "player"
var _skin_bytes := PoolByteArray()
var _air_time := 0.0
var _move_tier := 0
var _remote_grounded := true
var _name_tag: Label3D = null

# Viewmodel authored transform (restored every frame before dynamic offsets).
var _vm_base_translation := Vector3.ZERO
var _vm_base_rotation := Vector3.ZERO
var _vm_base_scale := Vector3.ONE
var _vm_base_valid := false
var _vm_is_real_viewmodel := true

var _net_pos := Vector3.ZERO
var _net_yaw := 0.0
var _net_pitch := 0.0
var _net_vel := Vector3.ZERO
var _net_flags := 0
var _net_valid := false
var _net_nick := ""
var _net_hp := 100.0
var _net_prev_dead := false
var _net_send_t := 0.0


func _ready() -> void:
	collision_layer = 2
	collision_mask = 1 | 4
	if is_remote:
		_setup_remote()
		return

	third_person = bool(Settings.data.get("third_person", false))
	health = max_health
	_dashes = max_dashes
	_spawn_point = global_transform.origin
	_cam_base = camera.translation
	_tp_local = camera_tp.translation
	_setup_body()
	_setup_systems()
	set_base_fov(float(Settings.data.get("fov", fov_base)))
	set_viewmodel_fov(float(Settings.data.get("viewmodel_fov", viewmodel_fov)))
	ensure_active_camera()
	Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)
	Log.game("player ready: %s, hp=%.0f" % [display_name(), health])


func _setup_body() -> void:
	if model == null:
		return
	model.visible = true
	_model_full = model.get_node_or_null("player") as Spatial
	_model_view = model.get_node_or_null("player_viewbody") as Spatial
	if _model_full == null and ResourceLoader.exists(PLAYER_MODEL):
		var packed = load(PLAYER_MODEL)
		if packed is PackedScene:
			_model_full = (packed as PackedScene).instance()
			_model_full.name = "player"
			model.add_child(_model_full)
	if _model_view == null and ResourceLoader.exists(PLAYER_VIEWBODY):
		var vpacked = load(PLAYER_VIEWBODY)
		if vpacked is PackedScene:
			_model_view = (vpacked as PackedScene).instance()
			_model_view.name = "player_viewbody"
			_model_view.translation = Vector3(0, 0, -viewmodel_distance)
			model.add_child(_model_view)
	if _model_full == null and _model_view == null:
		# Fallback marker so third person is never invisible.
		var mi := MeshInstance.new()
		var cap := CapsuleMesh.new()
		cap.radius = 0.36
		cap.height = 1.5
		mi.mesh = cap
		mi.translation = Vector3(0, 0.78, 0)
		var m := SpatialMaterial.new()
		m.albedo_color = Color(0.55, 0.57, 0.62)
		mi.material_override = m
		model.add_child(mi)
		_model_full = mi
	if _model_full != null:
		_tune_model_materials(_model_full)
	_anim = _find_anim(_model_full) if _model_full != null else null
	if _model_view != null:
		_tune_model_materials(_model_view)
		_anim_view = _find_anim(_model_view)
	if _anim == null:
		_anim = _anim_view
	if _model_view != null:
		_vm_base_translation = _model_view.translation
		_vm_base_rotation = _model_view.rotation
		_vm_base_scale = _model_view.scale
		_vm_base_valid = true
		_vm_is_real_viewmodel = _looks_like_viewmodel(_model_view)
	_apply_body_model()


# Compatibility stubs (character switching removed).
func prepare_skin(id: String, bytes = PoolByteArray()) -> void:
	skin_id = "player"
	_skin_bytes = PoolByteArray()


func set_skin(id: String, bytes = PoolByteArray()) -> void:
	prepare_skin(id, bytes)


func _clear_skin_models() -> void:
	for n in [_model_full, _model_view]:
		if n != null and is_instance_valid(n):
			if n.get_parent() != null:
				n.get_parent().remove_child(n)
			n.queue_free()
	_model_full = null
	_model_view = null
	_anim = null
	_anim_view = null
	_anim_clip = ""
	_vm_base_valid = false


func _looks_like_viewmodel(n: Node) -> bool:
	# Heuristic: a viewmodel has few bones (arms + weapon). A full-body model
	# has a dense rig. If the viewbody asset is actually a full body, treat it as
	# NOT a viewmodel and hide it in first person to avoid legs in the camera.
	var skel := _find_skeleton(n)
	if skel == null:
		return true
	return skel.get_bone_count() < 30


func _find_skeleton(n: Node) -> Skeleton:
	if n is Skeleton:
		return n as Skeleton
	for c in n.get_children():
		var s := _find_skeleton(c)
		if s != null:
			return s
	return null


func _apply_body_model() -> void:
	var third := third_person or is_remote
	# Full body: third person / remote only. In first person it is hidden so the
	# player never sees their own legs/chest in the camera.
	if _model_full != null:
		if third:
			_model_full.visible = not dead
		else:
			_model_full.visible = false if viewmodel_hide_full_body else (not dead)
	# Viewmodel (hands): first person only, and only if it is a real viewmodel.
	if _model_view != null:
		var show_hands := (not third) and show_body and not dead and _vm_is_real_viewmodel
		_model_view.visible = show_hands


func _find_anim(n: Node) -> AnimationPlayer:
	if n is AnimationPlayer:
		return n as AnimationPlayer
	for c in n.get_children():
		var a := _find_anim(c)
		if a != null:
			return a
	return null


func _tune_model_materials(n: Node) -> void:
	if n is MeshInstance and n.mesh != null:
		var mi := n as MeshInstance
		for i in range(mi.mesh.get_surface_count()):
			var mat: Material = mi.get_surface_material(i)
			if mat == null:
				mat = mi.mesh.surface_get_material(i)
			if mat is SpatialMaterial:
				var sm := mat as SpatialMaterial
				# Imported GLB materials keep back-face culling disabled; the
				# first-person body then shows its interior. Cull back faces so
				# the cat body reads as a solid model.
				sm.params_cull_mode = SpatialMaterial.CULL_BACK
				sm.roughness = clamp(sm.roughness, 0.5, 0.95)
				sm.metallic = clamp(sm.metallic, 0.0, 0.25)
	for c in n.get_children():
		_tune_model_materials(c)


func _setup_systems() -> void:
	weapons = WEAPON_SYSTEM.new()
	add_child(weapons)
	weapons.setup(self)

	phone = PHONE_SYSTEM.new()
	add_child(phone)
	phone.setup(self)


func _process(delta: float) -> void:
	if is_remote:
		_update_remote(delta)
	if phone != null:
		phone.tick(delta)
	phone_cursor = _phone_cursor


func _physics_process(delta: float) -> void:
	if not is_remote:
		# Ground hysteresis: stairs, slopes and the first frames after a jump
		# can report "airborne" for a single tick. Keep the locomotion state
		# stable so Idle never flashes the fall clip and runs are not cut.
		if is_on_floor():
			_air_time = 0.0
		else:
			_air_time += delta
	if dead:
		_release_carry()
		if weapons != null:
			weapons.physics_release(false)
		_respawn_timer -= delta
		if _respawn_timer <= 0.0 and not is_remote:
			respawn()
		_tick_visuals(delta)
		return

	_update_carry(delta)
	_update_look_prop()

	if Settings.ui_open:
		_look_prop = null
		if weapons != null:
			weapons.physics_release(false)
		_release_carry()
		velocity = Vector3.ZERO
		_tick_visuals(delta)
		return

	if global_transform.origin.y < VOID_KILL_Y:
		if _god:
			respawn()
		else:
			health = 0.0
			_die()
		return

	if _noclip:
		_process_noclip(delta)
		_tick_visuals(delta)
		return

	_jump_buf = max(_jump_buf - delta, 0.0)
	_slam_store_t = max(_slam_store_t - delta, 0.0)
	_dash_jump_window = max(_dash_jump_window - delta, 0.0)
	_tech_t = max(_tech_t - delta, 0.0)
	_refill_dashes(delta)
	_detect_wall()
	_process_combat(delta)

	var wish := _wish_dir()
	if _fly:
		_fly_move(wish, delta)
		_tick_visuals(delta)
		return

	var on_floor := is_on_floor()
	if Input.is_action_just_pressed("crouch"):
		if on_floor:
			if horizontal_speed() > 3.0:
				_start_slide()
		elif not _slamming:
			_start_slam()

	if Input.is_action_just_pressed("dash") and _dashes > 0 and _dash_timer <= 0.0:
		_start_dash(wish)

	if _dash_timer > 0.0:
		_dash_timer -= delta
		velocity.x = _dash_dir.x * dash_speed
		velocity.z = _dash_dir.z * dash_speed
	elif _slamming:
		velocity.x = move_toward(velocity.x, 0.0, 60.0 * delta)
		velocity.z = move_toward(velocity.z, 0.0, 60.0 * delta)
		velocity.y = -slam_speed
	elif _sliding and on_floor:
		_apply_friction(delta, slide_friction)
		_accelerate(wish, slide_speed, 25.0, delta)
	elif on_floor:
		if wish.length() > 0.1:
			var accel := ground_accel
			var target := max(move_speed, horizontal_speed())
			if _tech_t > 0.0:
				accel = ground_accel
				target = max(move_speed * 1.2, horizontal_speed())
			else:
				target = max(move_speed * 1.25, horizontal_speed())
			_accelerate(wish, target, accel, delta)
		else:
			_apply_friction(delta, ground_friction)
	else:
		var air_wish: float = max(move_speed * air_speed_cap, horizontal_speed() * 0.5)
		air_wish = clamp(air_wish, move_speed * 0.35, 60.0)
		_accelerate(wish, air_wish, air_accel, delta)

	if Input.is_action_just_pressed("jump") or (auto_bhop and Input.is_action_pressed("jump")):
		_jump_buf = 0.12
	if _jump_buf > 0.0:
		if _coyote > 0.0:
			_do_jump()
			_jump_buf = 0.0
		elif _on_wall and not on_floor:
			_do_wall_jump()
			_jump_buf = 0.0

	if _dash_timer <= 0.0 and not _slamming and not on_floor:
		velocity.y -= gravity * delta
		if _on_wall and velocity.y < 0.0:
			velocity.y = max(velocity.y, -wall_slide_speed)

	velocity.y = clamp(velocity.y, -max_fall, 80.0)
	velocity = move_and_slide(velocity, Vector3.UP)

	if is_on_floor():
		_coyote = 0.12
		var impact := -velocity.y if velocity.y < 0.0 else 0.0
		var was_slam := _slamming and impact > 10.0
		if _slamming:
			_land_slam(impact)
		if impact > fall_damage_threshold and not was_slam:
			take_damage((impact - fall_damage_threshold) * fall_damage_scale)
		if velocity.y < 0.0:
			velocity.y = -0.1
		if _sliding and (horizontal_speed() < 3.0 or not Input.is_action_pressed("crouch")):
			_sliding = false
	else:
		_coyote = max(_coyote - delta, 0.0)
		_sliding = false

	_tick_visuals(delta)


func _tick_visuals(delta: float) -> void:
	if weapons != null:
		weapons.tick(delta)
	_update_camera(delta)
	_update_viewmodel(delta)
	_update_anim()
	_net_send(delta)


# ---------------------------------------------------------------- input

func _input(event: InputEvent) -> void:
	if is_remote or dead:
		return
	if Settings.ui_open:
		return

	if event is InputEventMouseButton and event.pressed \
			and Input.get_mouse_mode() != Input.MOUSE_MODE_CAPTURED:
		Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)

	if phone != null and phone.ui != null and phone.ui.is_typing() \
			and phone.ui.app == "chat" and weapons != null and weapons.is_aiming():
		if event is InputEventKey:
			if event.pressed and not event.echo and event.scancode == KEY_ESCAPE:
				phone.ui.app = "home"
			else:
				phone.ui.handle_key(event)
			get_tree().set_input_as_handled()
			return

	if event.is_action_pressed("toggle_view"):
		toggle_third_person()
		get_tree().set_input_as_handled()
		return
	if event.is_action_pressed("pickup"):
		toggle_carry()
		get_tree().set_input_as_handled()
		return

	if event is InputEventKey and event.pressed and not event.echo:
		match int(event.scancode):
			KEY_R:
				if weapons != null:
					if weapons.is_physgun():
						weapons.physics_freeze()
					else:
						weapons.reload()
				get_tree().set_input_as_handled()
			KEY_F:
				if weapons != null:
					weapons._start_inspect()
				get_tree().set_input_as_handled()
			KEY_G:
				_delete_look_prop()
				get_tree().set_input_as_handled()
			KEY_C:
				_duplicate_look_prop()
				get_tree().set_input_as_handled()
			KEY_N:
				if weapons != null:
					weapons.toggle_snap()
				get_tree().set_input_as_handled()

	elif event is InputEventMouseMotion and Input.get_mouse_mode() == Input.MOUSE_MODE_CAPTURED:
		if weapons != null and weapons.is_phone() and Input.is_action_pressed("aim"):
			_phone_cursor.x = clamp(_phone_cursor.x + event.relative.x * PHONE_SENS, 0.0, 1.0)
			_phone_cursor.y = clamp(_phone_cursor.y + event.relative.y * PHONE_SENS, 0.0, 1.0)
		else:
			rotate_y(-event.relative.x * mouse_sensitivity)
			_pitch = clamp(_pitch - event.relative.y * mouse_sensitivity,
					deg2rad(pitch_min_deg), deg2rad(pitch_max_deg))
			camera_pivot.rotation.x = _pitch
			if weapons != null:
				weapons.physics_rotate(event.relative)

	elif event is InputEventMouseButton and event.pressed:
		if weapons != null and weapons.held_physics_prop() != null \
				and (event.button_index == BUTTON_WHEEL_UP or event.button_index == BUTTON_WHEEL_DOWN):
			weapons.physics_wheel(event.button_index == BUTTON_WHEEL_DOWN)
			get_tree().set_input_as_handled()
			return
		if event.button_index == BUTTON_WHEEL_UP:
			if weapons != null:
				weapons.cycle(1)
		elif event.button_index == BUTTON_WHEEL_DOWN:
			if weapons != null:
				weapons.cycle(-1)


func _process_combat(_delta: float) -> void:
	if weapons == null:
		return

	for slot in range(1, 6):
		if Input.is_action_just_pressed("weapon_%d" % slot):
			weapons.switch_slot(slot)

	var w: Dictionary = weapons.current()
	var physgun := bool(w.get("physgun", false))
	if physgun:
		weapons.physics_set_rotating(Input.is_action_pressed("aim"))
		if Input.is_action_pressed("fire"):
			if weapons.held_physics_prop() == null:
				weapons.physics_grab()
		else:
			weapons.physics_release()
		if Input.is_action_just_pressed("melee"):
			weapons.physics_freeze()
		return

	if bool(w.get("phone", false)):
		if Input.is_action_just_pressed("fire"):
			weapons.try_fire()
		return

	if bool(w.get("melee", false)):
		if Input.is_action_just_pressed("aim"):
			weapons.try_fire()
		return

	if Input.is_action_just_pressed("melee"):
		weapons.bash()
		return

	if bool(w.get("auto", false)):
		if Input.is_action_pressed("fire"):
			weapons.try_fire()
	else:
		if Input.is_action_just_pressed("fire"):
			weapons.try_fire()


# ---------------------------------------------------------------- movement helpers

func _wish_dir() -> Vector3:
	var iv := Vector3(
		Input.get_action_strength("move_right") - Input.get_action_strength("move_left"),
		0.0,
		Input.get_action_strength("move_back") - Input.get_action_strength("move_forward"))
	if iv.length() < 0.001:
		return Vector3.ZERO
	return global_transform.basis.xform(iv).normalized()


func moving_forward() -> bool:
	return Input.is_action_pressed("move_forward")


func flat_forward() -> Vector3:
	var f := -global_transform.basis.z
	f.y = 0.0
	return f.normalized()


func horizontal_speed() -> float:
	return Vector2(velocity.x, velocity.z).length()


func _accelerate(wish: Vector3, max_spd: float, accel: float, delta: float) -> void:
	if wish.length_squared() < 0.0001:
		return
	var cur := velocity.dot(wish)
	var add := max_spd - cur
	if add <= 0.0:
		return
	var gain := min(accel * max_spd * delta, add)
	velocity += wish * gain
	if max_bhop_speed > 0.0 and horizontal_speed() > max_bhop_speed:
		var flat := Vector2(velocity.x, velocity.z)
		if flat.length() > 0.001:
			flat = flat.normalized() * max_bhop_speed
			velocity.x = flat.x
			velocity.z = flat.y


func _apply_friction(delta: float, amount: float) -> void:
	var spd := horizontal_speed()
	if spd < 0.05:
		velocity.x = 0.0
		velocity.z = 0.0
		return
	var ns := max(spd - amount * delta, 0.0)
	velocity.x *= ns / spd
	velocity.z *= ns / spd


func _start_dash(wish: Vector3) -> void:
	_dash_dir = wish.normalized() if wish.length_squared() > 0.0001 else flat_forward()
	_dash_timer = dash_time
	_dashes -= 1
	_dash_refill_timer = dash_refill_ground if is_on_floor() else dash_refill_air
	_dash_jump_window = dash_time + 0.08
	_sliding = false
	_slamming = false
	if not is_on_floor():
		velocity.y = max(velocity.y, 0.0)
	_shake = max(_shake, 0.07)
	_tech_t = max(_tech_t, 0.45)


func _start_slide() -> void:
	_sliding = true
	var d := flat_forward()
	if horizontal_speed() < slide_speed:
		velocity.x = d.x * slide_speed
		velocity.z = d.z * slide_speed
	_shake = max(_shake, 0.02)
	_tech_t = max(_tech_t, 0.5)


func _start_slam() -> void:
	_slamming = true
	_sliding = false
	velocity.x *= 0.3
	velocity.z *= 0.3
	_shake = max(_shake, 0.05)


func _land_slam(impact: float) -> void:
	_slamming = false
	_shake = max(_shake, 0.4)
	_slam_store_power = clamp(impact / max(slam_speed, 0.01), 0.0, 1.0) * slam_jump_boost
	_slam_store_t = slam_jump_window
	_tech_t = max(_tech_t, 0.4)
	_slam_damage()


func _slam_damage() -> void:
	if slam_damage <= 0.0 or slam_radius <= 0.0:
		return
	var shape := SphereShape.new()
	shape.radius = slam_radius
	var q := PhysicsShapeQueryParameters.new()
	q.set_shape(shape)
	q.transform = Transform(Basis(), global_transform.origin)
	q.collision_mask = collision_mask
	q.exclude = [get_rid()]
	var hits := get_world().direct_space_state.intersect_shape(q, 32)
	var once: Array = []
	for h in hits:
		var obj = h.get("collider")
		if obj == null or once.has(obj):
			continue
		once.append(obj)
		hit_object(obj, slam_damage)


func _do_jump() -> void:
	var boost := 0.0
	if _sliding:
		var d := flat_forward()
		velocity.x += d.x * slide_boost
		velocity.z += d.z * slide_boost
		_sliding = false
	if _slam_store_t > 0.0:
		boost += _slam_store_power
		_slam_store_t = 0.0
	if _dash_jump_window > 0.0:
		boost += dash_jump_boost
		_dash_jump_window = 0.0
	velocity.y = jump_velocity + boost
	_coyote = 0.0
	_shake = max(_shake, 0.03)


func _do_wall_jump() -> void:
	velocity.x = _wall_normal.x * wall_jump_push
	velocity.z = _wall_normal.z * wall_jump_push
	velocity.y = wall_jump_up
	_coyote = 0.0
	if wall_jump_refill_dash:
		_dashes = max_dashes
		_dash_refill_timer = 0.0
	_tech_t = max(_tech_t, 0.4)
	_shake = max(_shake, 0.05)


func _refill_dashes(delta: float) -> void:
	if _dashes >= max_dashes:
		_dash_refill_timer = 0.0
		return
	_dash_refill_timer -= delta
	if _dash_refill_timer <= 0.0:
		_dashes += 1
		_dash_refill_timer = dash_refill_ground if is_on_floor() else dash_refill_air


func _detect_wall() -> void:
	_on_wall = false
	if is_on_floor():
		return
	for i in range(get_slide_count()):
		var n := get_slide_collision(i).normal
		if abs(n.y) < 0.3:
			_on_wall = true
			_wall_normal = n
			return


# ---------------------------------------------------------------- camera

func _update_camera(delta: float) -> void:
	var hs := horizontal_speed()
	var target_fov := clamp(fov_base + max(0.0, hs - move_speed) * fov_speed_kick,
			fov_base, max(fov_max, fov_base + 15.0))
	if weapons != null and weapons.is_aiming():
		_zoom = lerp(_zoom, 0.62 if weapons.is_phone() else 0.75, clamp(10.0 * delta, 0.0, 1.0))
	else:
		_zoom = lerp(_zoom, 1.0, clamp(10.0 * delta, 0.0, 1.0))
	target_fov *= _zoom
	_fov_current = lerp(_fov_current, target_fov, 8.0 * delta)
	camera.fov = _fov_current

	if is_on_floor() and hs > 1.0 and _dash_timer <= 0.0:
		_bob += delta * (7.0 + hs * 0.7)
	else:
		_bob = lerp(_bob, 0.0, 6.0 * delta)
	var amount := min(hs / move_speed, 1.0)
	var bob_y := sin(_bob * 2.0) * 0.045 * amount * bob_scale
	var bob_x := cos(_bob) * 0.03 * amount * bob_scale
	var target_h := head_height * (0.6 if _sliding else 1.0)
	camera_pivot.translation.y = lerp(camera_pivot.translation.y, target_h, 12.0 * delta)

	var run_t := clamp(hs / max(0.01, move_speed), 0.0, 1.0)
	if not is_on_floor():
		run_t = 0.0
	_run_fwd = lerp(_run_fwd, -run_t * 0.28, 7.0 * delta)

	_shake = lerp(_shake, 0.0, 9.0 * delta)
	var sx := (randf() * 2.0 - 1.0) * _shake * shake_scale
	var sy := (randf() * 2.0 - 1.0) * _shake * shake_scale
	camera.translation = _cam_base + Vector3(bob_x + sx, bob_y + sy, _run_fwd)

	if third_person and camera_tp != null:
		camera_tp.fov = camera.fov
		var from := camera_pivot.global_transform.origin
		var dir3 := camera_tp.global_transform.origin - from
		var dist3 := dir3.length()
		if dist3 > 0.3:
			var hit := ray_hit(from, from + dir3.normalized() * (dist3 + 0.25))
			if not hit.empty():
				var hit_d = (hit["position"] - from).length()
				var k := clamp((hit_d - 0.25) / dist3, 0.15, 1.0)
				camera_tp.translation = _tp_local * k
			else:
				camera_tp.translation = _tp_local


# ---------------------------------------------------------------- viewmodel

func _update_viewmodel(delta: float) -> void:
	if _model_view == null or not _vm_base_valid:
		return
	if not _model_view.visible:
		return

	var vm_fov := clamp(viewmodel_fov, viewmodel_fov_min, viewmodel_fov_max)
	if weapons != null and weapons.is_aiming():
		vm_fov *= viewmodel_fov_zoom

	var actual := deg2rad(max(0.1, _fov_current))
	var target := deg2rad(clamp(vm_fov, 1.0, 179.0))
	# Objects on a camera-facing plane at fixed depth look the same when the
	# tangent of half the fov matches. Scaling the viewmodel by this ratio along
	# the camera's forward axis makes its apparent fov equal viewmodel_fov
	# regardless of the world camera's fov, while keeping its screen position.
	var k := tan(actual * 0.5) / tan(target * 0.5)
	k = clamp(k, 0.25, 4.0)

	var scale := _vm_base_scale
	scale.z *= k
	_model_view.scale = scale
	_model_view.translation = _vm_base_translation
	_model_view.rotation = _vm_base_rotation


func set_viewmodel_fov(v: float) -> void:
	viewmodel_fov = clamp(v, viewmodel_fov_min, viewmodel_fov_max)
	Settings.data["viewmodel_fov"] = viewmodel_fov


func set_base_fov(value: float) -> void:
	fov_base = clamp(value, 70.0, 140.0)
	_fov_current = fov_base
	camera.fov = fov_base
	if camera_tp != null:
		camera_tp.fov = fov_base


func aim_transform() -> Transform:
	if third_person and camera_tp != null:
		return camera_tp.global_transform
	return camera.global_transform


func look_pitch() -> float:
	return _pitch


func add_shake(amount: float) -> void:
	_shake = max(_shake, amount)


func set_draw_distance(far: float) -> void:
	if camera != null:
		camera.far = far
	if camera_tp != null:
		camera_tp.far = far


func ensure_active_camera() -> void:
	if camera == null:
		return
	# Tiny near plane: the first-person arms/gun sit only a few centimetres
	# from the eye. Leaving the default 0.05+ made them shear/cut on some
	# GPUs (the "strange viewmodel" report).
	camera.near = 0.015
	if camera_tp != null:
		camera_tp.near = 0.05
	if third_person and camera_tp != null:
		camera.current = false
		camera_tp.current = true
	else:
		camera.current = true
		if camera_tp != null:
			camera_tp.current = false


func set_third_person(on: bool) -> void:
	third_person = on
	Settings.data["third_person"] = on
	ensure_active_camera()
	_apply_body_model()
	if weapons != null:
		weapons.select(weapons.index, true)


func toggle_third_person() -> void:
	set_third_person(not third_person)


func set_show_body(v: bool) -> void:
	show_body = v
	_apply_body_model()


# ---------------------------------------------------------------- health

func take_damage(amount: float) -> void:
	if dead or amount <= 0.0 or _god:
		return
	health = max(0.0, health - amount)
	_shake = max(_shake, 0.22)
	emit_signal("damaged", amount, health)
	Log.game("damage -%.0f, hp=%.0f" % [amount, health])
	if health <= 0.0:
		_die()


func heal(amount: float) -> void:
	if dead:
		return
	health = clamp(health + amount, 0.0, max_health)
	Log.game("heal +%.0f, hp=%.0f" % [amount, health])


func _die() -> void:
	if dead:
		return
	dead = true
	_respawn_timer = 2.2
	_shake = max(_shake, 0.55)
	_apply_body_model()
	if weapons != null:
		weapons.physics_release(false)
	_release_carry()
	_spawn_corpse()
	emit_signal("died")
	Log.game("player died")


func respawn() -> void:
	dead = false
	health = max_health
	velocity = Vector3.ZERO
	_pitch = 0.0
	rotation.y = 0.0
	global_transform.origin = _spawn_point
	_dashes = max_dashes
	_sliding = false
	_slamming = false
	_dash_timer = 0.0
	_respawn_timer = 0.0
	if weapons != null:
		weapons.select(weapons.index, true)
	_apply_body_model()
	ensure_active_camera()
	Log.game("respawn")


func refill_ammo() -> void:
	if weapons != null and weapons.has_method("refill_ammo"):
		weapons.refill_ammo(true)
		Log.game("ammo refilled")


func _spawn_corpse() -> void:
	if not ResourceLoader.exists(PLAYER_MODEL):
		return
	var packed = load(PLAYER_MODEL)
	if not (packed is PackedScene):
		return
	var rb := RigidBody.new()
	rb.name = "Corpse%d" % OS.get_ticks_msec()
	rb.mass = 40.0
	rb.collision_layer = 1
	rb.collision_mask = 1
	var inst = (packed as PackedScene).instance()
	rb.add_child(inst)
	var cs := CollisionShape.new()
	var cap := CapsuleShape.new()
	cap.radius = 0.32
	cap.height = 1.4
	cs.shape = cap
	cs.translation = Vector3(0, 0.7, 0)
	rb.add_child(cs)
	get_parent().add_child(rb)
	rb.global_transform = Transform(Basis(Vector3(0, rotation.y, 0)), global_transform.origin)
	rb.linear_velocity = Vector3((randf() - 0.5) * 3.0, 3.0, (randf() - 0.5) * 3.0)
	rb.angular_velocity = Vector3(randf() * 4.0 - 2.0, randf() * 4.0 - 2.0, randf() * 4.0 - 2.0)
	_corpses.append(rb)
	while _corpses.size() > CORPSE_MAX:
		var old = _corpses.pop_front()
		if is_instance_valid(old):
			old.queue_free()
	var timer := get_tree().create_timer(12.0)
	timer.connect("timeout", rb, "queue_free")


# ---------------------------------------------------------------- animation

func _update_anim() -> void:
	var driver: AnimationPlayer = _anim if _anim != null else _anim_view
	if driver == null:
		return
	var grounded := is_on_floor() if not is_remote else _remote_grounded
	var airborne := (not grounded) and (_air_time > 0.14 or is_remote)
	var spd := horizontal_speed()
	# Speed tiers with hysteresis: crossing a threshold back and forth used to
	# restart the clip every other frame. Hysteresis keeps walk/run/sprint
	# stable until the speed clearly leaves the band.
	if spd > 7.9:
		_move_tier = 3
	elif spd > 4.35 and _move_tier >= 1:
		_move_tier = 2
	elif spd > 0.75:
		if _move_tier == 0:
			_move_tier = 1
		elif _move_tier == 2 and spd < 3.65:
			_move_tier = 1
		elif _move_tier == 3 and spd < 6.9:
			_move_tier = 2
	elif spd < 0.55:
		_move_tier = 0
	elif _move_tier == 3:
		_move_tier = 2

	var clip := ""
	if dead:
		clip = "Death"
	elif airborne:
		clip = "Jump" if velocity.y > 0.5 else "Fall_loop"
	elif _sliding:
		clip = "Crouch_Walk_loop"
	else:
		match _move_tier:
			2:
				clip = "Run_loop"
			1:
				clip = "Walk_loop"
			_:
				clip = _idle_variant
	if not driver.has_animation(clip):
		clip = "Idle_loop"
	if clip == _anim_clip and driver.is_playing():
		if clip == "Walk_loop" or clip == "Run_loop" or clip == "Sprint_loop":
			driver.playback_speed = clamp(spd / 6.0, 0.65, 2.2)
		return
	_anim_clip = clip
	var speed := clamp(spd / 6.0, 0.65, 2.2)
	for a in [_anim, _anim_view]:
		if a == null:
			continue
		var anim: Animation = a.get_animation(clip)
		if anim != null:
			anim.loop = clip != "Death" and clip != "Land"
		a.play(clip, 0.10, 1.0, false)
		a.playback_speed = speed if clip == "Walk_loop" or clip == "Run_loop" or clip == "Sprint_loop" else 1.0


# ---------------------------------------------------------------- carry

func held_object() -> Node:
	return _held


func carried() -> RigidBody:
	return _held


func look_pickable() -> bool:
	return _look_prop != null


func look_heavy() -> bool:
	if _look_prop == null or (weapons != null and weapons.is_physgun()):
		return false
	return not _hold_allowed(_look_prop)


func _hold_allowed(p: Node) -> bool:
	if p == null or not (p is RigidBody):
		return false
	if (p as RigidBody).mass > HOLD_MAX_MASS:
		return false
	var sz = p.get("body_size")
	if sz is Vector3:
		if max(sz.x, max(sz.y, sz.z)) > HOLD_MAX_DIM:
			return false
	return true


func _ray_prop() -> RigidBody:
	if camera == null:
		return null
	var t := aim_transform()
	var from := t.origin
	var hit := ray_hit(from, from - t.basis.z * PICKUP_RANGE)
	if hit.empty():
		return null
	var c = hit["collider"]
	if c is RigidBody:
		return c as RigidBody
	return null


func _update_look_prop() -> void:
	if _held != null or (weapons != null and weapons.held_physics_prop() != null):
		_look_prop = null
		return
	_look_tick += 1
	if _look_tick % 2 == 0:
		_look_prop = _ray_prop()


func toggle_carry() -> void:
	if _held != null:
		_release_carry()
		return
	var p := _ray_prop()
	if p == null or not _hold_allowed(p):
		return
	_held = p
	var from := aim_transform().origin
	_hold_dist = clamp(p.global_transform.origin.distance_to(from), 1.2, 3.4)
	p.add_collision_exception_with(self)
	p.sleeping = false
	p.gravity_scale = 0.0
	p.linear_damp = HOLD_DAMP
	p.angular_damp = HOLD_DAMP
	if p.has_method("net_grab"):
		p.net_grab()


func release_carry() -> void:
	_release_carry()


func _release_carry() -> void:
	if _held == null:
		return
	if is_instance_valid(_held):
		_held.remove_collision_exception_with(self)
		_held.gravity_scale = 1.0
		_held.linear_damp = 0.25
		_held.angular_damp = 0.55
		var throw_dir := -aim_transform().basis.z
		_held.linear_velocity = velocity * 0.5 + throw_dir * 6.0
	_held = null


func _update_carry(delta: float) -> void:
	if _held == null:
		return
	if not is_instance_valid(_held):
		_held = null
		return
	var from := aim_transform().origin
	if _held.global_transform.origin.distance_to(from) > PICKUP_DROP_DIST:
		_release_carry()
		return
	var target := from - aim_transform().basis.z * _hold_dist
	var v := (target - _held.global_transform.origin) * 15.0
	if v.length() > 16.0:
		v = v.normalized() * 16.0
	_held.linear_velocity = v
	_held.angular_velocity = _held.angular_velocity.linear_interpolate(
			Vector3.ZERO, clamp(9.0 * delta, 0.0, 1.0))


# ---------------------------------------------------------------- combat helpers

func ray_hit(from: Vector3, to: Vector3) -> Dictionary:
	return get_world().direct_space_state.intersect_ray(from, to, [self])


func hit_object(obj: Object, dmg: float, dir := Vector3.ZERO, from := Vector3.ZERO) -> void:
	if obj == null or not is_instance_valid(obj):
		return
	if obj is RigidBody:
		var push := dir
		if push.length_squared() < 0.0001 and from != Vector3.ZERO:
			push = (obj.global_transform.origin - from).normalized()
		if push.length_squared() > 0.0001 and obj.has_method("push"):
			obj.push(push, clamp(dmg, 1.0, 80.0) * 0.9)
		return
	if obj is KinematicBody and obj.has_method("health_points"):
		var opid := int(obj.get("peer_id"))
		if opid != 0 and opid != Net.my_id() and Net.is_online():
			var w := world()
			if w != null and w.has_method("send_damage"):
				w.send_damage(opid, dmg)
		return
	if obj.has_method("take_damage"):
		obj.take_damage(dmg)
		if obj is StaticBody and Net.is_online():
			Net.send_target_hit(obj.name, dmg)


func explode_at(pos: Vector3, blast: float, radius: float) -> void:
	Log.game("explosion at %.1f %.1f %.1f" % [pos.x, pos.y, pos.z])
	_shake = max(_shake, 0.5)
	_show_explosion(pos)
	_apply_explosion_to_self(pos, blast, radius)
	var shape := SphereShape.new()
	shape.radius = radius
	var q := PhysicsShapeQueryParameters.new()
	q.set_shape(shape)
	q.transform = Transform(Basis(), pos)
	q.collision_mask = collision_mask
	q.exclude = [get_rid()]
	var hits := get_world().direct_space_state.intersect_shape(q, 36)
	var once: Array = []
	for h in hits:
		var obj = h.get("collider")
		if obj == null or once.has(obj):
			continue
		once.append(obj)
		var dist := 0.0
		if obj is Spatial:
			dist = (obj as Spatial).global_transform.origin.distance_to(pos)
		var dmg := blast * clamp(1.0 - dist / max(radius, 0.01), 0.0, 1.0)
		if dmg > 0.5:
			hit_object(obj, dmg)


func _apply_explosion_to_self(pos: Vector3, blast: float, radius: float) -> void:
	if dead or radius <= 0.0:
		return
	var origin := global_transform.origin + Vector3(0, 0.7, 0)
	var dist := origin.distance_to(pos)
	var reach := radius * 1.15
	if dist > reach:
		return
	var k: float = clamp(1.0 - dist / max(radius, 0.01), 0.0, 1.0)
	var dir := origin - pos
	if dir.length_squared() < 0.0001:
		dir = Vector3.UP
	else:
		dir = dir.normalized()
	var force := blast * 0.22 * k
	velocity += dir * force
	velocity.y += blast * 0.14 * k
	if velocity.y > 0.0:
		_coyote = 0.0
	_shake = max(_shake, 0.35 * k)


func _explode(pos: Vector3, blast: float, radius: float) -> void:
	explode_at(pos, blast, radius)


func _show_explosion(pos: Vector3) -> void:
	var parent := get_parent()
	if parent == null:
		return
	var mi := MeshInstance.new()
	var sm := SphereMesh.new()
	sm.radius = 0.7
	sm.height = 1.4
	mi.mesh = sm
	var mat := SpatialMaterial.new()
	mat.albedo_color = Color(1.0, 0.62, 0.22)
	mat.emission_enabled = true
	mat.emission = Color(1.0, 0.5, 0.16)
	mat.emission_energy = 3.0
	mat.flags_unshaded = true
	mat.flags_transparent = true
	mat.params_blend_mode = SpatialMaterial.BLEND_MODE_ADD
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	mi.global_transform.origin = pos
	var light := OmniLight.new()
	light.light_color = Color(1.0, 0.65, 0.3)
	light.light_energy = 4.0
	light.omni_range = 12.0
	light.shadow_enabled = false
	parent.add_child(light)
	light.global_transform.origin = pos
	var tw := Tween.new()
	parent.add_child(tw)
	tw.interpolate_property(mi, "scale", Vector3.ONE, Vector3.ONE * 9.0, 0.38,
			Tween.TRANS_QUAD, Tween.EASE_OUT)
	tw.interpolate_property(light, "light_energy", 4.0, 0.0, 0.38)
	tw.start()
	var timer := get_tree().create_timer(0.45)
	timer.connect("timeout", mi, "queue_free")
	var timer2 := get_tree().create_timer(0.45)
	timer2.connect("timeout", light, "queue_free")
	var timer3 := get_tree().create_timer(0.5)
	timer3.connect("timeout", tw, "queue_free")


func spawn_projectile(pos: Vector3, dir: Vector3, blast: float, radius: float, shooter: Node) -> void:
	var proj = PROJECTILE.new()
	proj.translation = pos
	proj.vel = dir.normalized() * 34.0
	proj.blast = blast
	proj.radius = radius
	proj.shooter = shooter
	var parent := get_parent()
	if parent == null:
		parent = get_tree().current_scene
	parent.add_child(proj)


func _delete_look_prop() -> void:
	var p := _ray_prop()
	var w = world()
	if p != null and w != null and w.has_method("delete_prop"):
		if _held == p:
			_release_carry()
		if weapons != null and weapons.held_physics_prop() == p:
			weapons.physics_release(false)
		w.delete_prop(p)


func _duplicate_look_prop() -> void:
	var p := _ray_prop()
	var w = world()
	if p != null and w != null and w.has_method("duplicate_prop"):
		w.duplicate_prop(p)


# ---------------------------------------------------------------- cheats / API

func set_noclip(v: bool) -> void:
	_noclip = v
	if v:
		_fly = false
		_sliding = false
		_slamming = false
		_reset_windows()
		var cs := get_node_or_null("CollisionShape")
		if cs != null:
			cs.disabled = true
	else:
		var cs2 := get_node_or_null("CollisionShape")
		if cs2 != null:
			cs2.disabled = false
		velocity = Vector3.ZERO
	Log.game("noclip " + ("ON" if v else "OFF"))


func is_noclip() -> bool:
	return _noclip


func set_fly(v: bool) -> void:
	_fly = v
	if v:
		_noclip = false
		_sliding = false
		_slamming = false
		_reset_windows()
		velocity.y = 0.0
		var cs := get_node_or_null("CollisionShape")
		if cs != null:
			cs.disabled = false
	Log.game("fly " + ("ON" if v else "OFF"))


func is_fly() -> bool:
	return _fly


func set_god(v: bool) -> void:
	_god = v
	Log.game("god " + ("ON" if v else "OFF"))


func is_god() -> bool:
	return _god


func kill_player() -> void:
	if dead or _god:
		return
	health = 0.0
	_die()


func teleport_to(pos: Vector3) -> void:
	global_transform.origin = pos
	velocity = Vector3.ZERO
	_net_pos = pos
	_net_valid = true
	Log.game("teleport %.2f %.2f %.2f" % [pos.x, pos.y, pos.z])


func _reset_windows() -> void:
	_slam_store_t = 0.0
	_slam_store_power = 0.0
	_dash_jump_window = 0.0
	_jump_buf = 0.0


func _process_noclip(delta: float) -> void:
	var iv := Vector3(
		Input.get_action_strength("move_right") - Input.get_action_strength("move_left"),
		Input.get_action_strength("jump") - Input.get_action_strength("crouch"),
		Input.get_action_strength("move_back") - Input.get_action_strength("move_forward"))
	var dir := global_transform.basis.xform(iv)
	if dir.length() > 0.001:
		dir = dir.normalized()
	var sp := move_speed * NOCLIP_SPEED_MULT
	if Input.is_action_pressed("dash"):
		sp *= 3.0
	global_transform.origin += dir * sp * delta
	velocity = dir * sp


func _fly_move(wish: Vector3, delta: float) -> void:
	var sp := move_speed * FLY_SPEED_MULT
	velocity.x = wish.x * sp
	velocity.z = wish.z * sp
	var up := 0.0
	if Input.is_action_pressed("jump"):
		up += sp
	if Input.is_action_pressed("crouch"):
		up -= sp
	velocity.y = up
	_sliding = false
	_slamming = false
	velocity = move_and_slide(velocity, Vector3.UP)


func weapon_equip(id) -> void:
	if weapons != null:
		weapons.equip_id(String(id))


func weapon_reload() -> void:
	if weapons != null:
		weapons.reload()


func set_base_speed(v: float) -> void:
	move_speed = v


func phone_toggle_flashlight(v = null) -> void:
	if phone != null:
		phone.toggle_flashlight(v)


# ---------------------------------------------------------------- HUD API

func display_name() -> String:
	if is_remote:
		return _net_nick if _net_nick != "" else "..."
	return nickname if nickname != "" else Settings.player_nick()


func dashes_left() -> int:
	return _dashes


func dash_capacity() -> int:
	return max_dashes


func health_points() -> float:
	return health


func max_health_points() -> float:
	return max_health


func is_dead() -> bool:
	return dead


func weapon_name() -> String:
	return weapons.name_text() if weapons != null else ""


func weapon_key() -> String:
	return weapons.key_text() if weapons != null else ""


func weapon_number() -> int:
	return weapons.number_text() if weapons != null else 1


func weapon_hint() -> String:
	return weapons.weapon_hint() if weapons != null else ""


func weapon_has_ammo() -> bool:
	return weapons != null and weapons.has_ammo()


func ammo_text() -> String:
	return weapons.ammo_text() if weapons != null else ""


func is_reloading() -> bool:
	return weapons != null and weapons.is_reloading()


func world() -> Node:
	var sc := get_tree().current_scene
	if sc != null and sc.has_method("spawn_prop_def"):
		return sc
	return null


# ---------------------------------------------------------------- network

func _setup_remote() -> void:
	set_physics_process(false)
	set_process_unhandled_input(false)
	set_process_input(false)
	health = max_health
	_dashes = max_dashes
	if camera != null:
		camera.current = false
	if camera_tp != null:
		camera_tp.current = false
	_setup_body()
	if model != null:
		model.visible = true
	_apply_body_model()
	_create_name_tag()
	_net_pos = global_transform.origin
	_net_yaw = rotation.y
	_net_valid = true
	set_network_master(peer_id, true)
	Log.net("remote player ready: id=%d" % peer_id)


func _create_name_tag() -> void:
	if _name_tag != null:
		return
	_name_tag = Label3D.new()
	_name_tag.name = "NameTag"
	_name_tag.billboard = SpatialMaterial.BILLBOARD_ENABLED
	_name_tag.no_depth_test = true
	_name_tag.double_sided = true
	_name_tag.pixel_size = 0.0032
	_name_tag.render_priority = 4
	_name_tag.outline_modulate = Color(0, 0, 0, 0.9)
	_name_tag.modulate = Color(1, 1, 1, 0.95)
	var f := DynamicFont.new()
	f.font_data = load("res://assets/fonts/Inter-Black.ttf")
	f.size = 40
	f.outline_size = 8
	f.outline_color = Color(0, 0, 0, 0.9)
	f.use_filter = true
	_name_tag.font = f
	_name_tag.translation = Vector3(0, 2.15, 0)
	add_child(_name_tag)
	_update_name_tag()


func _update_name_tag() -> void:
	if _name_tag == null:
		return
	var n := display_name()
	_name_tag.text = n if n != "" else "..."
	_name_tag.visible = not dead


func set_nickname(n: String) -> void:
	_net_nick = n
	nickname = n
	_update_name_tag()


func _update_remote(delta: float) -> void:
	if not _net_valid:
		return
	var t := clamp(NET_LERP * delta, 0.0, 1.0)
	global_transform.origin = global_transform.origin.linear_interpolate(_net_pos, t)
	rotation.y = rotation.y + wrapf(_net_yaw - rotation.y, -PI, PI) * t
	velocity = _net_vel
	_pitch = _net_pitch
	_remote_grounded = (_net_flags & 8) != 0
	dead = (_net_flags & 1) != 0
	if dead and not _net_prev_dead:
		_spawn_corpse()
	_net_prev_dead = dead
	_apply_body_model()
	health = _net_hp
	_update_anim()
	_net_send_t += delta


func _net_send(delta: float) -> void:
	if is_remote or not Net.is_online() or not Net.has_peers():
		return
	_net_send_t -= delta
	if _net_send_t > 0.0:
		return
	_net_send_t = NET_SEND_INTERVAL
	var flags := 0
	if dead:
		flags |= 1
	if _sliding:
		flags |= 2
	if _slamming:
		flags |= 4
	if is_on_floor():
		flags |= 8
	var w := world()
	if w != null and w.has_method("send_state"):
		w.send_state(global_transform.origin, rotation.y, _pitch, velocity, flags,
			weapons.index if weapons != null else 0, display_name(), health)


func send_shot(from: Vector3, ends: Array, w: int) -> void:
	var wn := world()
	if wn != null and wn.has_method("send_shot"):
		wn.send_shot(from, ends, w)


func send_projectile(pos: Vector3, dir: Vector3, blast: float, radius: float) -> void:
	var wn := world()
	if wn != null and wn.has_method("send_projectile"):
		wn.send_projectile(pos, dir, blast, radius)


func apply_net_state(pos: Vector3, yaw: float, pitch: float, vel: Vector3,
		flags: int, _weapon: int, nick: String, hp: float) -> void:
	_net_pos = pos
	_net_yaw = yaw
	_net_pitch = pitch
	_net_vel = vel
	_net_flags = flags
	if nick != "" and nick != _net_nick:
		set_nickname(nick)
	_net_hp = hp
	_net_valid = true


func apply_net_shot(from: Vector3, ends: Array, _w: int) -> void:
	if weapons != null:
		weapons.remote_shot(from, ends)


func apply_net_projectile(pos: Vector3, dir: Vector3, blast: float, radius: float) -> void:
	spawn_projectile(pos, dir, blast, radius, null)


remote func net_state(pos: Vector3, yaw: float, pitch: float, vel: Vector3,
		flags: int, weapon: int, nick: String, hp: float) -> void:
	if not is_remote:
		return
	_net_pos = pos
	_net_yaw = yaw
	_net_pitch = pitch
	_net_vel = vel
	_net_flags = flags
	_net_nick = nick
	_net_hp = hp
	_net_valid = true


remote func net_shot(from: Vector3, ends: Array, w: int) -> void:
	if not is_remote:
		return
	if weapons != null:
		weapons.remote_shot(from, ends)


remote func net_projectile(pos: Vector3, dir: Vector3, blast: float, radius: float) -> void:
	if not is_remote:
		return
	spawn_projectile(pos, dir, blast, radius, null)


remote func net_damage(amount: float) -> void:
	if is_remote:
		return
	take_damage(amount)


remote func net_phys(_holding: bool, _from: Vector3, _to: Vector3) -> void:
	pass
