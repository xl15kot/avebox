extends Node
# Player weapon system.
#
# Owns the animated viewmodel imported from viewmodel_.glb, the per-weapon ammo
# pools, hitscan/projectile firing, reloads, muzzle effects and weapon-specific
# behaviour (knife, phone, physgun). Player owns locomotion and calls into this
# node once per frame.

const WEAPON_DB := preload("res://scripts/game/WeaponDB.gd")
const PROJECTILE := preload("res://scripts/game/Projectile.gd")

const VIEWMODEL_PATH := "res://assets/models/viewmodel.glb"
const VIEWMODEL_LEGACY := "res://assets/models/viewmodel_.glb"
const VIEWMODEL_OFFSET := Vector3(0.054, -0.045, -0.15)

const MAX_RANGE := 240.0
const PHYS_RANGE := 16.0
const PHYS_MIN_DIST := 1.6
const PHYS_MAX_DIST := 11.0
const PHYS_STEP := 0.55
const PHYS_PULL := 14.0
const PHYS_MAX_SPEED := 22.0
const PHYS_DROP_DIST := 20.0
const PHYS_SENS := 0.005
const PHYS_GLOW := Color(0.35, 0.85, 1.0)

var player: Node = null
var index := 0
var ammo_mag: Array = []
var ammo_reserve: Array = []

var _holder: Spatial = null
var _anim: AnimationPlayer = null
var _groups := {}
var _arms: Array = []
var _base_transform := Transform()
var _scanned := false

var _cooldown := 0.0
var _reloading := false
var _reload_t := 0.0
var _reload_duration := 0.0
var _reload_waiting := false

var _overlay := ""
var _overlay_t := 0.0
var _base_kind := ""
var _idle_t := 0.0
var _ads := false
var _sprint_shown := false
var _phone_raised := false
var _knife_alt := false

var _physics_prop: RigidBody = null
var _physics_dist := 3.0
var _physics_rot := Basis()
var _physics_rotating := false
var _physics_snap := false
var _physics_hit_local := Vector3.ZERO
var _physics_hit_pos := Vector3.ZERO
var _beam: MeshInstance = null
var _beam_tip: MeshInstance = null

var _flash_light: OmniLight = null
var _flash_t := 0.0
var _muzzle_flash: MeshInstance = null
var _tracer: MeshInstance = null
var _tracer_t := 0.0
var _impact: MeshInstance = null
var _impact_t := 0.0
var _recoil := 0.0


# ---------------------------------------------------------------- setup

func setup(p: Node) -> void:
	player = p
	name = "WeaponSystem"
	_init_ammo()
	_build_viewmodel()
	_build_effects()
	select(0, true)


func _init_ammo() -> void:
	ammo_mag.clear()
	ammo_reserve.clear()
	for i in range(WEAPON_DB.count()):
		var w: Dictionary = WEAPON_DB.at(i)
		ammo_mag.append(int(w.get("mag", 0)))
		ammo_reserve.append(int(w.get("reserve", 0)))


func _build_viewmodel() -> void:
	if player == null or player.camera == null:
		return
	var scene := _viewmodel_path()
	if scene == "":
		Log.warn("WEAPON", "viewmodel model missing")
		return
	var packed = load(scene)
	if packed == null or not (packed is PackedScene):
		return
	_holder = Spatial.new()
	_holder.name = "ViewModel"
	_holder.transform = Transform(Basis(), VIEWMODEL_OFFSET)
	player.camera.add_child(_holder)
	var inst = (packed as PackedScene).instance()
	_holder.add_child(inst)
	_base_transform = _holder.transform

	_anim = _find_animation_player(inst)
	_scan(inst)
	_prepare_viewmodel_meshes(inst)
	Log.info("WEAPON", "viewmodel: %d weapons, %d arms, %s" % [
		_groups.size(), _arms.size(), "animated" if _anim != null else "static"])


func _viewmodel_path() -> String:
	if ResourceLoader.exists(VIEWMODEL_PATH):
		return VIEWMODEL_PATH
	if ResourceLoader.exists(VIEWMODEL_LEGACY):
		return VIEWMODEL_LEGACY
	return ""


func rebuild_viewmodel() -> void:
	if _holder != null and is_instance_valid(_holder):
		if _holder.get_parent() != null:
			_holder.get_parent().remove_child(_holder)
		_holder.queue_free()
	_holder = null
	_anim = null
	_groups.clear()
	_arms.clear()
	_base_transform = Transform()
	_scanned = false
	_build_viewmodel()
	select(index, true)


func _find_animation_player(n: Node) -> AnimationPlayer:
	if n is AnimationPlayer:
		return n as AnimationPlayer
	for c in n.get_children():
		var found := _find_animation_player(c)
		if found != null:
			return found
	return null


func _scan(n: Node) -> void:
	for c in n.get_children():
		var nm := String(c.name)
		if nm.ends_with("_Weapon"):
			_groups[nm.substr(0, nm.length() - 7)] = c
		elif nm.begins_with("Arm_"):
			_arms.append(c)
		_scan(c)


func _prepare_viewmodel_meshes(n: Node) -> void:
	# The viewmodel lives in the same 3D pass. No-depth materials keep it in
	# front of walls at point-blank range without a second viewport.
	if n is MeshInstance and n.mesh != null:
		var mi := n as MeshInstance
		mi.cast_shadow = GeometryInstance.SHADOW_CASTING_SETTING_OFF
		for i in range(mi.mesh.get_surface_count()):
			var src: Material = mi.get_surface_material(i)
			if src == null:
				src = mi.mesh.surface_get_material(i)
			var out: SpatialMaterial = null
			if src is SpatialMaterial:
				out = (src as SpatialMaterial).duplicate()
			else:
				out = SpatialMaterial.new()
				out.albedo_color = Color(0.72, 0.70, 0.66)
			out.flags_no_depth_test = true
			# The GLB exports every material with culling disabled (Blender
			# defaults). That made the first-person arms and gun show their
			# interior faces, which read as semi-transparent. Force back-face
			# culling except on flat muzzle-flash cards.
			if not String(mi.name).ends_with("_flash"):
				out.params_cull_mode = SpatialMaterial.CULL_BACK
			out.params_use_alpha_scissor = out.flags_transparent
			out.roughness = clamp(out.roughness, 0.25, 0.9)
			mi.set_surface_material(i, out)
	for c in n.get_children():
		_prepare_viewmodel_meshes(c)


func _build_effects() -> void:
	if player == null or player.camera == null:
		return
	var tracer_mat := SpatialMaterial.new()
	tracer_mat.albedo_color = Color(1.0, 0.9, 0.55)
	tracer_mat.emission_enabled = true
	tracer_mat.emission = Color(1.0, 0.78, 0.35)
	tracer_mat.emission_energy = 2.6
	tracer_mat.flags_unshaded = true
	tracer_mat.flags_no_depth_test = true
	tracer_mat.params_blend_mode = SpatialMaterial.BLEND_MODE_ADD
	tracer_mat.flags_transparent = true
	_tracer = MeshInstance.new()
	var box := CubeMesh.new()
	box.size = Vector3(0.012, 0.012, 1.0)
	_tracer.mesh = box
	_tracer.material_override = tracer_mat
	_tracer.visible = false
	_tracer.set_as_toplevel(true)
	player.camera.add_child(_tracer)

	var impact_mat := SpatialMaterial.new()
	impact_mat.albedo_color = Color(1.0, 0.72, 0.30)
	impact_mat.emission_enabled = true
	impact_mat.emission = Color(1.0, 0.50, 0.18)
	impact_mat.emission_energy = 2.4
	impact_mat.flags_unshaded = true
	impact_mat.flags_no_depth_test = true
	_impact = MeshInstance.new()
	var sphere := SphereMesh.new()
	sphere.radius = 0.035
	sphere.height = 0.07
	_impact.mesh = sphere
	_impact.material_override = impact_mat
	_impact.visible = false
	_impact.set_as_toplevel(true)
	player.camera.add_child(_impact)

	_flash_light = OmniLight.new()
	_flash_light.light_color = Color(1.0, 0.82, 0.48)
	_flash_light.light_energy = 2.2
	_flash_light.omni_range = 7.0
	_flash_light.shadow_enabled = false
	_flash_light.visible = false
	player.camera.add_child(_flash_light)

	var beam_mat := SpatialMaterial.new()
	beam_mat.albedo_color = Color(0.55, 0.9, 1.0, 0.8)
	beam_mat.emission_enabled = true
	beam_mat.emission = Color(0.40, 0.85, 1.0)
	beam_mat.emission_energy = 3.0
	beam_mat.flags_unshaded = true
	beam_mat.flags_transparent = true
	beam_mat.params_blend_mode = SpatialMaterial.BLEND_MODE_ADD
	beam_mat.params_cull_mode = SpatialMaterial.CULL_DISABLED
	_beam = MeshInstance.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.014
	cyl.bottom_radius = 0.014
	cyl.height = 1.0
	_beam.mesh = cyl
	_beam.material_override = beam_mat
	_beam.visible = false
	_beam.set_as_toplevel(true)
	player.camera.add_child(_beam)

	var tip_mat := beam_mat.duplicate() as SpatialMaterial
	_beam_tip = MeshInstance.new()
	var tip := SphereMesh.new()
	tip.radius = 0.06
	tip.height = 0.12
	_beam_tip.mesh = tip
	_beam_tip.material_override = tip_mat
	_beam_tip.visible = false
	_beam_tip.set_as_toplevel(true)
	player.camera.add_child(_beam_tip)


# ---------------------------------------------------------------- queries

func current() -> Dictionary:
	return WEAPON_DB.at(index)


func name_text() -> String:
	return WEAPON_DB.display_name(index)


func key_text() -> String:
	return String(current().get("id", ""))


func number_text() -> int:
	return index + 1


func has_ammo() -> bool:
	return current().has("mag")


func ammo_text() -> String:
	if not has_ammo():
		return ""
	return "%d / %d" % [int(ammo_mag[index]), int(ammo_reserve[index])]


func is_reloading() -> bool:
	return _reloading


func is_phone() -> bool:
	return bool(current().get("phone", false))


func is_physgun() -> bool:
	return bool(current().get("physgun", false))


func is_melee() -> bool:
	return bool(current().get("melee", false))


func is_aiming() -> bool:
	return _ads or _phone_raised


func held_physics_prop() -> RigidBody:
	return _physics_prop


func weapon_hint() -> String:
	if not is_physgun():
		if is_phone():
			return "[ПКМ] поднять телефон   [ЛКМ] нажать   [R] перезарядить"
		return ""
	if _physics_prop != null:
		return "[ЛКМ] отпустить   [ПКМ]+мышь вращать   [колесо] ближе/дальше   [R] заморозить"
	return "[ЛКМ] притянуть предмет   [R] заморозить под прицелом"


func muzzle_position() -> Vector3:
	var vm_prefix := WEAPON_DB.vm_prefix(index)
	var group: Spatial = _groups.get(vm_prefix, null)
	if group != null and is_instance_valid(group):
		var flash = group.get_node_or_null(vm_prefix + "_flash")
		if flash is Spatial:
			return (flash as Spatial).global_transform.origin
	return player.aim_transform().xform(Vector3(0.14, -0.12, -0.6))


func phone_weapon_node() -> Spatial:
	return _groups.get("Phone", null)


# ---------------------------------------------------------------- selection

func equip_id(id: String) -> void:
	var i := WEAPON_DB.find(id)
	if i >= 0:
		select(i)


func select(i: int, instant := false) -> void:
	var ni := int(clamp(i, 0, WEAPON_DB.count() - 1))
	if ni == index and not instant and _holder != null:
		return
	physics_release(false)
	index = ni
	_ads = false
	_phone_raised = false
	_reloading = false
	_overlay = ""
	_overlay_t = 0.0
	_base_kind = ""
	_idle_t = 0.0
	_apply_group_visibility()
	_start_draw()
	Log.debug("WEAPON", "equip: %s" % name_text())


func cycle(step: int) -> void:
	var n := WEAPON_DB.count()
	if n <= 0:
		return
	select((index + step + n) % n)


func switch_slot(slot: int) -> void:
	var i := WEAPON_DB.slot_next(slot, index)
	if i >= 0:
		select(i)


func _apply_group_visibility() -> void:
	var active := WEAPON_DB.vm_prefix(index)
	for k in _groups.keys():
		var g = _groups[k]
		if is_instance_valid(g):
			g.visible = String(k) == active
			if not g.visible:
				var fl = g.get_node_or_null(String(k) + "_flash")
				if fl is Spatial:
					(fl as Spatial).visible = false
	for a in _arms:
		if is_instance_valid(a):
			a.visible = active != ""
	if _anim != null:
		_anim.stop(true)
	_muzzle_flash = null
	var group: Spatial = _groups.get(active, null)
	if group != null:
		var flash = group.get_node_or_null(active + "_flash")
		if flash is MeshInstance:
			_muzzle_flash = flash as MeshInstance


# ---------------------------------------------------------------- animation

func _clip(action: String) -> String:
	var vm := WEAPON_DB.vm_prefix(index)
	if _anim == null or vm == "":
		return ""
	var c := vm + "_" + action
	return c if _anim.has_animation(c) else ""


func _play(clip: String, loop: bool, speed := 1.0, blend := 0.12) -> float:
	if _anim == null or clip == "" or not _anim.has_animation(clip):
		return 0.0
	var a: Animation = _anim.get_animation(clip)
	if a == null:
		return 0.0
	a.loop = loop
	if _anim.current_animation == clip and _anim.is_playing():
		_anim.seek(0.0, true)
	else:
		_anim.play(clip, blend, 1.0, false)
	_anim.playback_speed = speed
	return a.length


func _overlay_start(clip: String, tag: String, loop := false, speed := 1.0) -> bool:
	var dur := _play(clip, loop, speed)
	if dur <= 0.0:
		return false
	_overlay = tag
	_overlay_t = -1.0 if loop else dur
	return true


func _overlay_end() -> void:
	var tag := _overlay
	_overlay = ""
	_overlay_t = 0.0
	if tag == "draw":
		_base_kind = ""
		_apply_base(true)
	elif tag == "holster":
		_start_draw()
	elif tag == "reload":
		_finish_reload()
	else:
		_base_kind = ""
		_apply_base(true)


func _start_draw() -> void:
	if _holder == null:
		return
	_overlay = ""
	_overlay_t = 0.0
	_base_kind = ""
	_idle_t = 0.0
	_ads = false
	_sprint_shown = false
	if not _overlay_start(_clip("Draw"), "draw"):
		_apply_base(true)


func _base_want() -> String:
	if _physics_prop != null:
		return "hold"
	if is_phone():
		return "none"
	if _ads:
		return "ads"
	if player.horizontal_speed() > player.move_speed * 1.16 and player.moving_forward():
		return "sprint"
	if player.horizontal_speed() > 0.9:
		return "walk"
	if _idle_t > 5.0:
		return "idle_calm"
	return "idle"


func _apply_base(force: bool) -> void:
	if _overlay != "" or _holder == null:
		return
	var want := _base_want()
	if want == "none":
		# The phone only has draw/holster/use clips. Leave whatever the use
		# animation is doing instead of stopping it mid-raise.
		_base_kind = want
		return
	var speed := clamp(player.horizontal_speed() / 9.0, 0.55, 3.2)
	if not force and want == _base_kind and _anim != null and _anim.is_playing():
		if want == "walk":
			_anim.playback_speed = speed
		return
	_base_kind = want
	match want:
		"hold":
			if _play(_clip("Hold_loop"), true) <= 0.0:
				_play(_clip("Idle_loop"), true)
		"ads":
			if _play(_clip("ADS_Idle_loop"), true) <= 0.0:
				_play(_clip("Idle_loop"), true)
		"sprint":
			if _play(_clip("Sprint_loop"), true) <= 0.0:
				_play(_clip("Walk_loop"), true, speed)
		"walk":
			_play(_clip("Walk_loop"), true, speed)
		"idle_calm":
			if _play(_clip("Idle_Calm_loop"), true) <= 0.0:
				_play(_clip("Idle_loop"), true)
		_:
			_play(_clip("Idle_loop"), true)


func _play_shot() -> void:
	if _anim == null:
		return
	_idle_t = 0.0
	if is_melee():
		_knife_alt = not _knife_alt
		if not _overlay_start(_clip("Slash_1" if _knife_alt else "Slash_2"), "fire"):
			_overlay_start(_clip("Melee"), "fire")
		return
	if is_phone():
		_overlay_start(_clip("Use"), "fire")
		return
	var clip := _clip("Fire_ADS" if _ads else "Fire")
	if clip == "":
		clip = _clip("Fire")
	_overlay_start(clip, "fire")


func _start_inspect() -> void:
	if _reloading or _overlay == "draw" or _overlay == "holster":
		return
	_idle_t = 0.0
	_overlay_start(_clip("Inspect"), "inspect")


func tick(delta: float) -> void:
	_cooldown = max(0.0, _cooldown - delta)
	_recoil = lerp(_recoil, 0.0, 8.0 * delta)
	if player != null and player.camera_pivot != null:
		player.camera_pivot.rotation.x = player.look_pitch() + _recoil
	if _holder != null:
		# The animated viewmodel belongs to the first-person camera only.
		_holder.visible = player != null and not player.dead and not player.is_remote \
				and not bool(player.third_person)
	_update_effects(delta)
	if player == null or player.dead or player.is_remote:
		_hide_effects()
		return

	if _reloading:
		_reload_t -= delta
		if _reload_t <= 0.0:
			_finish_reload()

	if _anim != null:
		_idle_t += delta
		if _reloading:
			return
		if _overlay != "":
			if _overlay_t > 0.0:
				_overlay_t -= delta
				if _overlay_t > 0.0:
					return
			_overlay_end()
		else:
			_update_ads()
			_update_phone_pose()
			if _overlay == "":
				_apply_base(false)

	_update_physics(delta)
	_update_beam()


func _update_ads() -> void:
	if is_phone() or is_physgun() or is_melee():
		return
	var want := Input.is_action_pressed("aim") and _clip("ADS_In") != ""
	if want == _ads:
		return
	_ads = want
	_idle_t = 0.0
	if want:
		_overlay_start(_clip("ADS_In"), "ads_in")
	else:
		_overlay_start(_clip("ADS_Out"), "ads_out")


func _update_phone_pose() -> void:
	if not is_phone():
		if _phone_raised:
			_phone_raised = false
			_raise_phone(false)
		return
	var want := Input.is_action_pressed("aim")
	if want == _phone_raised:
		return
	_phone_raised = want
	_raise_phone(want)


func _raise_phone(up: bool) -> void:
	if _anim == null:
		return
	var clip := _clip("Use")
	if clip == "" or not _anim.has_animation(clip):
		return
	if _anim.current_animation == clip and _anim.is_playing():
		_anim.playback_speed = 1.0 if up else -1.0
	else:
		_anim.play(clip, 0.08, 1.0, not up)


func _finish_reload() -> void:
	if not _reloading:
		return
	_reloading = false
	_reload_t = 0.0
	var w := current()
	if w.has("mag"):
		var need := int(w["mag"]) - int(ammo_mag[index])
		var take := int(min(need, int(ammo_reserve[index])))
		ammo_mag[index] = int(ammo_mag[index]) + take
		ammo_reserve[index] = int(ammo_reserve[index]) - take
	_overlay = ""
	_overlay_t = 0.0
	_base_kind = ""
	_apply_base(true)
	Log.debug("WEAPON", "reload -> " + ammo_text())


func refill_ammo(all_weapons := true) -> void:
	for i in range(WEAPON_DB.count()):
		if not all_weapons and i != index:
			continue
		var w: Dictionary = WEAPON_DB.at(i)
		if w.has("mag"):
			ammo_mag[i] = int(w.get("mag", 0))
			ammo_reserve[i] = int(w.get("reserve", 0))


func reload() -> void:
	if _reloading:
		return
	var w := current()
	if not w.has("mag"):
		return
	if int(ammo_mag[index]) >= int(w["mag"]) or int(ammo_reserve[index]) <= 0:
		return
	if _overlay == "draw" or _overlay == "holster":
		return
	_reloading = true
	_ads = false
	_idle_t = 0.0
	var empty := int(ammo_mag[index]) <= 0
	var clip := _clip("Reload_Empty") if empty else _clip("Reload")
	if clip == "":
		clip = _clip("Reload")
	_reload_duration = _play(clip, false)
	if _reload_duration <= 0.0:
		_reload_duration = 1.1
	_overlay = "reload"
	_overlay_t = -1.0
	_reload_t = _reload_duration


# ---------------------------------------------------------------- firing

func try_fire() -> void:
	if _cooldown > 0.0 or _reloading and not is_physgun():
		return
	var w := current()
	if w.get("physgun", false):
		return
	if is_phone():
		_cooldown = float(w.get("rate", 0.3))
		_play_shot()
		if _phone_raised and player.phone != null:
			player.phone.ui.press()
		return
	if is_melee():
		if Input.is_action_pressed("aim"):
			_melee_swing(w)
			_cooldown = float(w.get("rate", 0.45))
			return
	if w.get("no_fire", false):
		_play_shot()
		return
	_cooldown = float(w.get("rate", 0.3))
	_do_fire(w)


func _melee_swing(w: Dictionary) -> void:
	_cooldown = float(w.get("rate", 0.45))
	_play_shot()
	var t: Transform = player.aim_transform()
	var hit = player.ray_hit(t.origin, t.origin - t.basis.z * float(w.get("range", 2.6)))
	if not hit.empty():
		player.hit_object(hit["collider"], float(w.get("dmg", 25.0)),
				-t.basis.z, t.origin)
		_show_impact(hit["position"])
	player.add_shake(0.06)


func bash() -> void:
	var w := current()
	if w.get("no_fire", false) or w.get("melee", false):
		return
	if _overlay == "holster" or _overlay == "reload":
		return
	var t: Transform = player.aim_transform()
	var hit = player.ray_hit(t.origin, t.origin - t.basis.z * 2.2)
	if not hit.empty():
		player.hit_object(hit["collider"], 22.0, -t.basis.z, t.origin)
		_show_impact(hit["position"])
	_cooldown = max(_cooldown, 0.55)
	_play_shot()
	player.add_shake(0.05)


func _do_fire(w: Dictionary) -> void:
	if w.has("mag") and int(ammo_mag[index]) <= 0:
		reload()
		return
	if w.has("mag"):
		ammo_mag[index] = int(ammo_mag[index]) - 1

	_play_shot()
	var t: Transform = player.aim_transform()
	var from := t.origin
	var base_dir := -t.basis.z
	var spawn := muzzle_position()

	if w.get("projectile", false):
		_launch_projectile(spawn, base_dir, w)
		_recoil += float(w.get("kick", 0.02))
		player.add_shake(0.14)
		_flash_t = 0.08
		return

	var ends: Array = []
	var pellets := int(w.get("pellets", 1))
	var spread := float(w.get("spread", 0.0))
	for _p in range(max(1, pellets)):
		var dir := base_dir
		if spread > 0.001:
			dir = (base_dir + Vector3(
				(randf() - 0.5) * 2.0,
				(randf() - 0.5) * 2.0,
				(randf() - 0.5) * 2.0) * spread).normalized()
		var to := from + dir * MAX_RANGE
		var hit = player.ray_hit(from, to)
		var point := to
		if not hit.empty():
			player.hit_object(hit["collider"], float(w.get("dmg", 10.0)), dir, from)
			point = hit["position"]
			_show_impact(point)
		ends.append(point)
		if pellets == 1:
			_show_tracer(spawn, point)

	_recoil += float(w.get("kick", 0.01))
	player.add_shake(0.07)
	_flash_t = 0.06
	_flash_light.visible = true
	if _muzzle_flash != null:
		_muzzle_flash.visible = true
		_muzzle_flash.rotation = Vector3(randf() * TAU, randf() * TAU, randf() * TAU)
	if not player.is_remote and Net.is_online():
		player.send_shot(spawn, ends, index)


func _launch_projectile(spawn: Vector3, dir: Vector3, w: Dictionary) -> void:
	var blast := float(w.get("blast", 80.0))
	var radius := float(w.get("blast_radius", 5.0))
	if Net.is_online() and not player.is_remote:
		player.send_projectile(spawn, dir, blast, radius)
	player.spawn_projectile(spawn, dir, blast, radius, player)


# ---------------------------------------------------------------- effects

func _show_tracer(from: Vector3, to: Vector3) -> void:
	if _tracer == null:
		return
	var d := to - from
	var dist := d.length()
	if dist < 0.05:
		return
	d /= dist
	var x := d.cross(Vector3.UP)
	if x.length_squared() < 0.0001:
		x = Vector3.RIGHT
	x = x.normalized()
	var y := d.cross(x).normalized()
	_tracer.transform = Transform(Basis(x, y, d).scaled(Vector3(1, 1, dist)),
			from + d * dist * 0.5)
	_tracer.visible = true
	_tracer_t = 0.055


func _show_impact(pos: Vector3) -> void:
	if _impact == null:
		return
	_impact.global_transform.origin = pos
	_impact.rotation = Vector3(randf() * TAU, randf() * TAU, randf() * TAU)
	_impact.visible = true
	_impact.scale = Vector3.ONE * 1.4
	_impact_t = 0.09


func _update_effects(delta: float) -> void:
	if _flash_t > 0.0:
		_flash_t -= delta
		if _flash_t <= 0.0:
			_flash_light.visible = false
			if _muzzle_flash != null:
				_muzzle_flash.visible = false
	if _tracer_t > 0.0:
		_tracer_t -= delta
		if _tracer_t <= 0.0 and _tracer != null:
			_tracer.visible = false
	if _impact_t > 0.0:
		_impact_t -= delta
		if _impact != null:
			_impact.scale = Vector3.ONE * (0.5 + max(_impact_t / 0.09, 0.0) * 1.5)
		if _impact_t <= 0.0 and _impact != null:
			_impact.visible = false


func _hide_effects() -> void:
	if _flash_light != null:
		_flash_light.visible = false
	if _muzzle_flash != null:
		_muzzle_flash.visible = false
	if _tracer != null:
		_tracer.visible = false
	if _impact != null:
		_impact.visible = false
	if _beam != null:
		_beam.visible = false
	if _beam_tip != null:
		_beam_tip.visible = false


# ---------------------------------------------------------------- physgun

func physics_ray() -> RigidBody:
	_physics_hit_pos = Vector3.ZERO
	if player == null:
		return null
	var t: Transform = player.aim_transform()
	var from := t.origin
	var to := from - t.basis.z * PHYS_RANGE
	var hit = player.ray_hit(from, to)
	if hit.empty():
		_physics_hit_pos = to
		return null
	_physics_hit_pos = hit["position"]
	var c = hit["collider"]
	if c is RigidBody:
		return c as RigidBody
	return null


func physics_grab() -> void:
	if _physics_prop != null:
		return
	var p := physics_ray()
	if p == null:
		return
	if p.has_method("is_frozen") and p.is_frozen():
		return
	if player.carried() == p:
		player.release_carry()
	_physics_prop = p
	var from: Vector3 = player.aim_transform().origin
	_physics_dist = clamp(p.global_transform.origin.distance_to(from), PHYS_MIN_DIST, PHYS_MAX_DIST)
	_physics_rot = p.global_transform.basis
	_physics_rotating = false
	_physics_hit_local = p.global_transform.affine_inverse().xform(_physics_hit_pos)
	p.add_collision_exception_with(player)
	p.sleeping = false
	p.gravity_scale = 0.0
	p.linear_damp = 7.0
	p.angular_damp = 7.0
	if p.has_method("net_grab"):
		p.net_grab()
	if p.has_method("set_glow"):
		p.set_glow(true, PHYS_GLOW)
	_idle_t = 0.0
	if not _overlay_start(_clip("Grab"), "phys_grab"):
		_base_kind = ""
		_apply_base(true)


func physics_release(animate := true) -> void:
	if _physics_prop == null:
		return
	var p := _physics_prop
	_physics_prop = null
	_physics_rotating = false
	if is_instance_valid(p):
		p.remove_collision_exception_with(player)
		p.gravity_scale = 1.0
		p.linear_damp = 0.25
		p.angular_damp = 0.55
		if p.has_method("set_glow"):
			p.set_glow(false)
	if animate and is_physgun() and _anim != null and _overlay != "holster":
		_base_kind = ""
		if not _overlay_start(_clip("Drop"), "phys_drop"):
			_apply_base(true)


func _update_physics(delta: float) -> void:
	# Constant pull is required, so this runs even while an animation overlays.
	if _physics_prop == null:
		return
	if not is_instance_valid(_physics_prop):
		_physics_prop = null
		return
	var t: Transform = player.aim_transform()
	var from := t.origin
	if _physics_prop.global_transform.origin.distance_to(from) > PHYS_DROP_DIST:
		physics_release()
		return
	var target := from - t.basis.z * _physics_dist
	if _physics_snap:
		target = Vector3(round(target.x / 0.5) * 0.5, round(target.y / 0.5) * 0.5,
				round(target.z / 0.5) * 0.5)
	var v := (target - _physics_prop.global_transform.origin) * PHYS_PULL
	if v.length() > PHYS_MAX_SPEED:
		v = v.normalized() * PHYS_MAX_SPEED
	_physics_prop.linear_velocity = v
	if _physics_rotating:
		_physics_prop.global_transform = Transform(_physics_rot,
				_physics_prop.global_transform.origin)
		_physics_prop.angular_velocity = Vector3.ZERO
	else:
		_physics_prop.angular_velocity = _physics_prop.angular_velocity.linear_interpolate(
				Vector3.ZERO, clamp(12.0 * delta, 0.0, 1.0))
		_physics_rot = _physics_prop.global_transform.basis


func remote_shot(from: Vector3, ends: Array) -> void:
	if ends.size() > 0:
		_show_tracer(from, ends[0])
	for e in ends:
		_show_impact(e)
	_flash_t = 0.06
	_flash_light.visible = true
	if _muzzle_flash != null:
		_muzzle_flash.visible = true


func show_remote_projectile(pos: Vector3) -> void:
	_show_impact(pos)


func _update_beam() -> void:
	if _beam == null:
		return
	if _physics_prop == null or not is_instance_valid(_physics_prop):
		_beam.visible = false
		_beam_tip.visible = false
		return
	var from: Vector3 = muzzle_position()
	var to: Vector3 = _physics_prop.global_transform.xform(_physics_hit_local)
	_beam.visible = true
	_beam_tip.visible = true
	_beam_tip.global_transform.origin = to
	var d := to - from
	var length := d.length()
	if length < 0.05:
		d = Vector3(0, 0, -0.05)
		length = 0.05
	var up := d / length
	var right := up.cross(Vector3(0, 0, 1))
	if right.length_squared() < 0.0001:
		right = up.cross(Vector3.RIGHT)
	right = right.normalized()
	var fwd := right.cross(up).normalized()
	_beam.transform = Transform(Basis(right, up, fwd).scaled(Vector3(1, length, 1)),
			from + d * 0.5)


func physics_rotate(rel: Vector2) -> void:
	if _physics_prop == null or not _physics_rotating:
		return
	var cam: Camera = player.camera
	if cam == null:
		return
	_physics_rot = _physics_rot.rotated(cam.global_transform.basis.y, -rel.x * PHYS_SENS)
	_physics_rot = _physics_rot.rotated(cam.global_transform.basis.x, -rel.y * PHYS_SENS)
	_physics_rot = _physics_rot.orthonormalized()


func physics_wheel(closer: bool) -> void:
	_physics_dist = clamp(_physics_dist + (-PHYS_STEP if closer else PHYS_STEP),
			PHYS_MIN_DIST, PHYS_MAX_DIST)


func physics_set_rotating(v: bool) -> void:
	_physics_rotating = v and _physics_prop != null


func physics_freeze() -> void:
	if _physics_prop != null:
		var p := _physics_prop
		physics_release(false)
		if is_instance_valid(p) and p.has_method("set_frozen"):
			p.set_frozen(true)
			Log.game("prop frozen")
		return
	var p2 := physics_ray()
	if p2 != null and p2.has_method("set_frozen"):
		var nf: bool = not p2.is_frozen()
		p2.set_frozen(nf)
		Log.game("prop %s: %s" % [String(p2.get("prop_id")), "frozen" if nf else "unfrozen"])


func toggle_snap() -> void:
	_physics_snap = not _physics_snap
	Log.game("physgun snap: " + str(_physics_snap))
