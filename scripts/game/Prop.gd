extends RigidBody
# Physical sandbox prop.
#
# Every prop is a RigidBody with a rendered model or a procedural primitive.
# Model files are bottom-origin, so the visual is re-centred on the body origin
# and the collision box is derived from the real subtree AABB. That keeps large
# furniture and tiny bottles behaving consistently when kicked, carried or
# frozen by the physgun.

const NET_SEND_MOVING := 0.05
const NET_SEND_IDLE := 1.0
const NET_LERP := 18.0

const GLOW_HOLD := Color(0.35, 0.85, 1.0)
const GLOW_FROZEN := Color(0.28, 0.50, 1.0)

var prop_id := "prop"
var body_size := Vector3.ONE
var base_color := Color(0.7, 0.7, 0.7)
var frozen := false
var glow_on := false
var glow_color := Color(0, 0, 0)

# Network ownership: the owner simulates and streams transforms, everyone else
# holds a static snapshot and interpolates towards it.
var net_id := ""
var net_owner := 0
var is_owner := true
var _net_send_t := 0.0
var _net_has := false
var _net_pos := Vector3.ZERO
var _net_basis := Basis()

var _visual: Node = null
var _mat: SpatialMaterial = null
var _lod_low: MeshInstance = null
var _lod_using_low := false
var _lod_t := 0.0
var _kind := "box"


func _ready() -> void:
	# Keep props out of the "player" collision layer (layer 2), but they do
	# collide with the world and with each other.
	collision_layer = 4
	collision_mask = 1 | 4
	gravity_scale = 1.0
	linear_damp = 0.25
	angular_damp = 0.55
	contact_monitor = false


func setup(def: Dictionary) -> void:
	prop_id = String(def.get("id", "prop"))
	name = "Prop_%s_%d" % [prop_id, OS.get_ticks_msec()]
	base_color = def.get("color", base_color)
	mass = max(0.2, float(def.get("mass", 5.0)))
	var kind := String(def.get("kind", "box"))
	_kind = kind
	var nominal: Vector3 = def.get("size", Vector3.ONE)
	var custom: Mesh = def.get("mesh", null)
	var mesh_scale := float(def.get("mesh_scale", 1.0))

	if custom != null:
		_build_mesh(custom, mesh_scale)
	else:
		var path := _resolve_model(def)
		if path != "":
			_build_scene(path)
		if _visual == null:
			_build_primitive(kind, nominal)

	body_size = def.get("col_size", body_size)
	_build_collision(kind, body_size)
	_tune_visual()
	_build_lod()
	set_process(true)
	set_physics_process(true)


# ---------------------------------------------------------------- LOD

func _build_lod() -> void:
	if _visual == null or _lod_low != null:
		return
	var low := MeshInstance.new()
	low.name = "LOD"
	low.mesh = _make_low_mesh()
	low.cast_shadow = GeometryInstance.SHADOW_CASTING_SETTING_OFF
	var m := SpatialMaterial.new()
	m.albedo_color = base_color
	m.roughness = 0.92
	m.metallic = 0.0
	low.material_override = m
	low.visible = false
	add_child(low)
	_lod_low = low


func _make_low_mesh() -> Mesh:
	var s := Vector3(max(body_size.x, 0.05), max(body_size.y, 0.05), max(body_size.z, 0.05))
	match _kind:
		"sphere":
			var sm := SphereMesh.new()
			sm.radius = min(s.x, s.z) * 0.5
			sm.height = s.y
			sm.radial_segments = 8
			sm.rings = 4
			return sm
		"cylinder", "cone":
			var cm := CylinderMesh.new()
			cm.top_radius = (s.x * 0.5) if _kind == "cylinder" else (s.x * 0.10)
			cm.bottom_radius = s.x * 0.5
			cm.height = s.y
			cm.radial_segments = 7
			return cm
		_:
			var bm := CubeMesh.new()
			bm.size = s * 0.94
			return bm


func _lod_camera() -> Camera:
	var w = Settings.game_node
	if w == null or not is_instance_valid(w):
		return null
	if not w.has_method("player"):
		return null
	var p = w.player()
	if p == null or not is_instance_valid(p):
		return null
	if p.third_person and p.camera_tp != null:
		return p.camera_tp
	return p.camera


func _update_lod(delta: float) -> void:
	if _lod_low == null:
		return
	_lod_t -= delta
	if _lod_t > 0.0:
		return
	_lod_t = 0.22
	var use_low := false
	if Settings.lod_enabled():
		var cam := _lod_camera()
		if cam != null:
			var d := cam.global_transform.origin.distance_to(global_transform.origin)
			use_low = d > Settings.lod_distance()
	if use_low != _lod_using_low:
		_lod_using_low = use_low
		if _visual is Spatial:
			(_visual as Spatial).visible = not use_low
		_lod_low.visible = use_low


# ---------------------------------------------------------------- visuals

func _resolve_model(def: Dictionary) -> String:
	var path := String(def.get("model", ""))
	if path != "" and ResourceLoader.exists(path):
		return path
	var guess := "res://assets/models/%s.glb" % prop_id
	if ResourceLoader.exists(guess):
		return guess
	return ""


func _build_scene(path: String) -> void:
	var packed = load(path)
	if packed == null or not (packed is PackedScene):
		return
	var inst = (packed as PackedScene).instance()
	add_child(inst)
	var box := _subtree_aabb(inst, inst.transform)
	if box.size.length() < 0.0001:
		inst.queue_free()
		return
	body_size = box.size
	inst.translation -= box.position + box.size * 0.5
	_visual = inst


func _build_mesh(mesh: Mesh, scale_factor: float) -> void:
	var mi := MeshInstance.new()
	mi.name = "Mesh"
	mi.mesh = mesh
	mi.scale = Vector3.ONE * scale_factor
	mi.cast_shadow = GeometryInstance.SHADOW_CASTING_SETTING_ON
	add_child(mi)
	var box := mesh.get_aabb()
	body_size = box.size * scale_factor
	if body_size.length() < 0.0001:
		body_size = Vector3.ONE
	mi.translation = -(box.position + box.size * 0.5) * scale_factor
	_visual = mi


func _build_primitive(kind: String, size: Vector3) -> void:
	body_size = size
	var mi := MeshInstance.new()
	mi.name = "Mesh"
	mi.mesh = _make_mesh(kind, size)
	mi.cast_shadow = GeometryInstance.SHADOW_CASTING_SETTING_ON
	_mat = SpatialMaterial.new()
	_mat.albedo_color = base_color
	_mat.roughness = 0.74
	_mat.metallic = 0.03
	mi.material_override = _mat
	add_child(mi)
	_visual = mi


func _make_mesh(kind: String, size: Vector3) -> Mesh:
	match kind:
		"sphere":
			var s := SphereMesh.new()
			s.radius = size.x * 0.5
			s.height = size.y
			s.radial_segments = 24
			s.rings = 12
			return s
		"cylinder":
			var c := CylinderMesh.new()
			c.top_radius = size.x * 0.5
			c.bottom_radius = size.x * 0.5
			c.height = size.y
			c.radial_segments = 24
			return c
		"cone":
			var p := CylinderMesh.new()
			p.top_radius = 0.02
			p.bottom_radius = size.x * 0.5
			p.height = size.y
			p.radial_segments = 24
			return p
		"torus":
			var t := TorusMesh.new()
			t.outer_radius = size.x * 0.5
			t.inner_radius = max(size.x * 0.5 - size.y, 0.05)
			return t
		_:
			var b := CubeMesh.new()
			b.size = size
			return b


func _build_collision(kind: String, size: Vector3) -> void:
	var cs := CollisionShape.new()
	cs.name = "Shape"
	if kind == "sphere":
		var s := SphereShape.new()
		s.radius = max(min(min(size.x, size.y), size.z) * 0.5, 0.03)
		cs.shape = s
	else:
		var b := BoxShape.new()
		b.extents = Vector3(
			max(size.x * 0.5, 0.02),
			max(size.y * 0.5, 0.02),
			max(size.z * 0.5, 0.02))
		cs.shape = b
	add_child(cs)


func _tune_visual() -> void:
	if _visual == null or _mat != null:
		return
	# Imported GLB materials are often flat; nudge them towards a physically
	# plausible response without destroying the authored textures.
	_apply_material_tuning(_visual)


func _apply_material_tuning(n: Node) -> void:
	if n is MeshInstance and n.mesh != null:
		var mi := n as MeshInstance
		for i in range(mi.mesh.get_surface_count()):
			var mat: Material = mi.get_surface_material(i)
			if mat == null:
				mat = mi.mesh.surface_get_material(i)
			if mat is SpatialMaterial:
				var sm := mat as SpatialMaterial
				sm.roughness = clamp(sm.roughness, 0.45, 0.95)
				sm.metallic = clamp(sm.metallic, 0.0, 0.35)
	for c in n.get_children():
		_apply_material_tuning(c)


func _subtree_aabb(n: Node, xf: Transform, out: AABB = AABB(), has := false) -> AABB:
	var box := out
	var got := has
	if n is MeshInstance and n.mesh != null:
		var b: AABB = n.mesh.get_aabb()
		for i in range(8):
			var p: Vector3 = xf.xform(b.get_endpoint(i))
			if not got:
				box = AABB(p, Vector3.ZERO)
				got = true
			else:
				box = box.expand(p)
	for c in n.get_children():
		var t := xf
		if c is Spatial:
			t = xf * c.transform
		var sub := _subtree_aabb(c, t, box, got)
		if sub.size != Vector3.ZERO:
			box = sub if not got else box.merge(sub)
			got = true
	return box


func half_height() -> float:
	return body_size.y * 0.5


# ---------------------------------------------------------------- physics API

func push(dir: Vector3, force: float) -> void:
	if frozen or dir.length_squared() < 0.0001:
		return
	apply_central_impulse(dir.normalized() * force)


func set_frozen(v: bool) -> void:
	frozen = v
	set_glow(v, GLOW_FROZEN)
	if not is_owner:
		mode = MODE_STATIC
		return
	mode = MODE_STATIC if v else MODE_RIGID
	if not v:
		sleeping = false
	if is_owner and net_id != "" and _net_live():
		rpc("net_frozen", v)


func is_frozen() -> bool:
	return frozen


func set_glow(on: bool, color: Color = Color(0, 0, 0)) -> void:
	if on == glow_on and (not on or color == glow_color):
		return
	glow_on = on
	glow_color = color
	_apply_glow(self)


func _apply_glow(n: Node) -> void:
	for c in n.get_children():
		if c is MeshInstance and c.mesh != null:
			var mi := c as MeshInstance
			if glow_on:
				var src: Material = mi.material_override
				if src == null and mi.get_surface_material_count() > 0:
					src = mi.get_surface_material(0)
				var sm: SpatialMaterial = null
				if src is SpatialMaterial:
					sm = (src as SpatialMaterial).duplicate()
				elif src == null:
					sm = SpatialMaterial.new()
				if sm != null:
					if not mi.has_meta("glow_prev"):
						mi.set_meta("glow_prev", mi.material_override)
					sm.emission_enabled = true
					sm.emission = glow_color
					sm.emission_energy = 1.7
					mi.material_override = sm
			elif mi.has_meta("glow_prev"):
				mi.material_override = mi.get_meta("glow_prev")
				mi.remove_meta("glow_prev")
		_apply_glow(c)


# ---------------------------------------------------------------- networking

func _net_live() -> bool:
	return Net.is_online() and Net.has_peers()


func net_set_owner(id: int) -> void:
	net_owner = id
	if not Net.is_online():
		is_owner = true
		return
	is_owner = id == 0 or id == Net.my_id()
	_net_has = false
	if not is_owner:
		mode = MODE_STATIC
	elif not frozen:
		mode = MODE_RIGID


func net_grab() -> void:
	if not Net.is_online() or net_id == "":
		return
	net_set_owner(Net.my_id())
	if Net.has_peers():
		rpc("net_take", Net.my_id())


remote func net_take(owner_id: int) -> void:
	if net_id == "":
		return
	net_set_owner(owner_id)


remote func net_frozen(v: bool) -> void:
	frozen = v
	set_glow(v, GLOW_FROZEN)
	if is_owner:
		mode = MODE_STATIC if v else MODE_RIGID
		if not v:
			sleeping = false
	else:
		mode = MODE_STATIC


remote func net_state(pos: Vector3, basis: Basis) -> void:
	if is_owner or frozen:
		return
	_net_pos = pos
	_net_basis = basis
	_net_has = true


func _physics_process(delta: float) -> void:
	if net_id == "" or not is_owner:
		return
	_net_send_t -= delta
	if _net_send_t > 0.0:
		return
	_net_send_t = NET_SEND_IDLE if sleeping else NET_SEND_MOVING
	if _net_live():
		rpc_unreliable("net_state", translation, transform.basis)


func _process(delta: float) -> void:
	_update_lod(delta)
	if is_owner or not _net_has:
		return
	var t := clamp(NET_LERP * delta, 0.0, 1.0)
	translation = translation.linear_interpolate(_net_pos, t)
	transform.basis = _net_basis
