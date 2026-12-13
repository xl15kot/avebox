extends Reference
# Builds all five maps from the reused geometry assets. Arena and sandbox are
# generated procedurally; de_dust is an imported OBJ and the two Logovo maps are
# imported GLB scenes. Imported geometry gets a single runtime trimesh collider
# and map bottles become physical props.

const DE_DUST_MESH := "res://assets/models/de_dust/de_dust.obj"
const LOGOVO_SCENE := "res://assets/models/logovo_kaptou/map.glb"
const WINTER_SCENE := "res://assets/models/logovo_kaptou_winter/map_winter.glb"

const DE_DUST_OFFSET := Vector3(-1.11226, 0.0, -9.39449)
const BOTTLE_PREFIX := "Bottle"


static func build(world: Node, map_id: String, parent: Node = null) -> Dictionary:
	var root := Spatial.new()
	root.name = "MapGeometry"
	(parent if parent != null else world).add_child(root)

	match map_id:
		"arena":
			_build_arena(root)
		"sandbox":
			_build_sandbox(root)
		"de_dust":
			_build_de_dust(root)
		"logovo":
			_build_imported(root, LOGOVO_SCENE, false, world)
		"logovo_winter":
			_build_imported(root, WINTER_SCENE, true, world)
		_:
			_build_arena(root)

	return {
		"root": root,
		"light": light_setup(map_id),
		"spawn": Settings.MAPS[Settings.map_index_by_id(map_id)]["spawn"],
	}


# ---------------------------------------------------------------- palettes

static func light_setup(id: String) -> Dictionary:
	match id:
		"de_dust":
			return {
				"sun_color": Color(1.0, 0.91, 0.74),
				"sun_energy": 1.45,
				"sun_rotation": Vector3(deg2rad(-48), deg2rad(-38), 0),
				"ambient": Color(0.78, 0.72, 0.60),
				"ambient_energy": 0.72,
				"sky_zenith": Color(0.16, 0.34, 0.62),
				"sky_horizon": Color(0.94, 0.80, 0.59),
				"sky_ground": Color(0.34, 0.27, 0.19),
				"sun_shader": Color(1.0, 0.86, 0.62),
				"clouds": 0.28,
			}
		"sandbox":
			return {
				"sun_color": Color(0.94, 0.96, 1.0),
				"sun_energy": 1.20,
				"sun_rotation": Vector3(deg2rad(-54), deg2rad(-24), 0),
				"ambient": Color(0.68, 0.76, 0.88),
				"ambient_energy": 0.68,
				"sky_zenith": Color(0.10, 0.22, 0.42),
				"sky_horizon": Color(0.70, 0.78, 0.84),
				"sky_ground": Color(0.12, 0.14, 0.17),
				"sun_shader": Color(0.90, 0.95, 1.0),
				"clouds": 0.62,
			}
		"logovo":
			return {
				"sun_color": Color(0.74, 0.86, 0.62),
				"sun_energy": 0.34,
				"sun_rotation": Vector3(deg2rad(-18), deg2rad(-62), 0),
				"ambient": Color(0.36, 0.45, 0.38),
				"ambient_energy": 0.34,
				"sky_zenith": Color(0.055, 0.09, 0.085),
				"sky_horizon": Color(0.28, 0.34, 0.30),
				"sky_ground": Color(0.03, 0.04, 0.035),
				"sun_shader": Color(0.70, 0.82, 0.58),
				"clouds": 0.86,
			}
		"logovo_winter":
			return {
				"sun_color": Color(0.78, 0.86, 1.0),
				"sun_energy": 0.58,
				"sun_rotation": Vector3(deg2rad(-24), deg2rad(-48), 0),
				"ambient": Color(0.66, 0.74, 0.88),
				"ambient_energy": 0.58,
				"sky_zenith": Color(0.14, 0.22, 0.34),
				"sky_horizon": Color(0.70, 0.78, 0.86),
				"sky_ground": Color(0.20, 0.24, 0.28),
				"sun_shader": Color(0.88, 0.93, 1.0),
				"clouds": 0.94,
			}
		_:
			return {
				"sun_color": Color(1.0, 0.88, 0.68),
				"sun_energy": 1.28,
				"sun_rotation": Vector3(deg2rad(-42), deg2rad(-36), 0),
				"ambient": Color(0.72, 0.76, 0.82),
				"ambient_energy": 0.66,
				"sky_zenith": Color(0.08, 0.16, 0.32),
				"sky_horizon": Color(0.84, 0.70, 0.52),
				"sky_ground": Color(0.12, 0.10, 0.08),
				"sun_shader": Color(1.0, 0.84, 0.58),
				"clouds": 0.46,
			}


# ---------------------------------------------------------------- helpers

static func _mat(c: Color, rough: float = 0.82, metal: float = 0.0) -> SpatialMaterial:
	var m := SpatialMaterial.new()
	m.albedo_color = c
	m.roughness = rough
	m.metallic = metal
	return m


static func _emissive(c: Color, energy: float = 2.0) -> SpatialMaterial:
	var m := SpatialMaterial.new()
	m.albedo_color = c
	m.emission_enabled = true
	m.emission = c
	m.emission_energy = energy
	m.roughness = 0.4
	return m


static func _add_box(body: StaticBody, pos: Vector3, size: Vector3, mat: Material,
		rot: Vector3 = Vector3.ZERO, collide: bool = true) -> MeshInstance:
	var mi := MeshInstance.new()
	var cm := CubeMesh.new()
	cm.size = size
	mi.mesh = cm
	mi.material_override = mat
	mi.translation = pos
	mi.rotation = rot
	mi.cast_shadow = GeometryInstance.SHADOW_CASTING_SETTING_ON
	body.add_child(mi)
	if collide:
		var cs := CollisionShape.new()
		var bs := BoxShape.new()
		bs.extents = size * 0.5
		cs.shape = bs
		cs.translation = pos
		cs.rotation = rot
		body.add_child(cs)
	return mi


static func _add_ramp(body: StaticBody, pos: Vector3, size: Vector3, rot: Vector3, mat: Material) -> void:
	_add_box(body, pos, size, mat, rot, true)


static func _floor_plane(body: StaticBody, pos: Vector3, size: Vector2, shader_path: String) -> void:
	var mi := MeshInstance.new()
	var pm := PlaneMesh.new()
	pm.size = size
	mi.mesh = pm
	mi.translation = pos
	var mat := ShaderMaterial.new()
	mat.shader = load(shader_path)
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance.SHADOW_CASTING_SETTING_OFF
	body.add_child(mi)

	var cs := CollisionShape.new()
	var bs := BoxShape.new()
	bs.extents = Vector3(size.x * 0.5, 0.5, size.y * 0.5)
	cs.shape = bs
	cs.translation = pos + Vector3(0, -0.5, 0)
	body.add_child(cs)


# ---------------------------------------------------------------- arena

static func _build_arena(root: Spatial) -> void:
	var body := StaticBody.new()
	body.name = "ArenaGeometry"
	body.collision_layer = 1
	body.collision_mask = 0
	root.add_child(body)

	var concrete := _mat(Color(0.28, 0.30, 0.33), 0.88)
	var dark := _mat(Color(0.13, 0.14, 0.16), 0.75)
	var steel := _mat(Color(0.46, 0.49, 0.54), 0.42, 0.55)
	var rust := _mat(Color(0.43, 0.24, 0.14), 0.78)
	var warm := _emissive(Color(1.0, 0.62, 0.26), 2.2)

	_floor_plane(body, Vector3(0, 0, 0), Vector2(112, 112), "res://shaders/grid_floor.shader")

	# Perimeter. Two layers: a tall concrete wall and a dark metal cap.
	_add_box(body, Vector3(0, 5.5, -56), Vector3(112, 11, 1.4), concrete)
	_add_box(body, Vector3(0, 5.5, 56), Vector3(112, 11, 1.4), concrete)
	_add_box(body, Vector3(-56, 5.5, 0), Vector3(1.4, 11, 112), concrete)
	_add_box(body, Vector3(56, 5.5, 0), Vector3(1.4, 11, 112), concrete)
	_add_box(body, Vector3(0, 11.1, -56), Vector3(112, 0.3, 1.8), steel)
	_add_box(body, Vector3(0, 11.1, 56), Vector3(112, 0.3, 1.8), steel)
	_add_box(body, Vector3(-56, 11.1, 0), Vector3(1.8, 0.3, 112), steel)
	_add_box(body, Vector3(56, 11.1, 0), Vector3(1.8, 0.3, 112), steel)

	# Central dais and two stair flights.
	_add_box(body, Vector3(0, 0.6, 0), Vector3(18, 1.2, 18), concrete)
	_add_box(body, Vector3(0, 1.24, 0), Vector3(15, 0.12, 15), steel)
	for i in range(4):
		var h := 0.24 * (i + 1)
		_add_box(body, Vector3(0, h - 0.12, 9.0 + 1.1 * (3 - i)), Vector3(6, h * 2.0, 1.1), concrete)
		_add_box(body, Vector3(0, h - 0.12, -9.0 - 1.1 * (3 - i)), Vector3(6, h * 2.0, 1.1), concrete)

	# Corner cover blocks + pillars.
	var covers := [
		[-34, 0, -32, 7, 3.2, 7], [34, 0, -32, 7, 3.2, 7],
		[-34, 0, 32, 7, 3.2, 7], [34, 0, 32, 7, 3.2, 7],
		[-20, 0, 24, 4, 2.2, 4], [20, 0, -24, 4, 2.2, 4],
		[-24, 0, -4, 3, 1.6, 8], [24, 0, 4, 3, 1.6, 8],
	]
	for c in covers:
		_add_box(body, Vector3(c[0], c[1] + c[4] * 0.5, c[2]), Vector3(c[3], c[4], c[5]), concrete)

	for p in [Vector3(-44, 5, -44), Vector3(44, 5, -44), Vector3(-44, 5, 44), Vector3(44, 5, 44)]:
		_add_box(body, p, Vector3(2.4, 10, 2.4), dark)
		_add_box(body, p + Vector3(0, 4.8, 0), Vector3(2.9, 0.35, 2.9), rust)

	# Two ramps onto the dais.
	_add_ramp(body, Vector3(-14, 0.6, 0), Vector3(10, 0.4, 5), Vector3(0, 0, deg2rad(-7)), steel)
	_add_ramp(body, Vector3(14, 0.6, 0), Vector3(10, 0.4, 5), Vector3(0, 0, deg2rad(7)), steel)

	# Light strips on the perimeter — cheap, readable night accents.
	for i in range(-4, 5):
		_add_box(body, Vector3(i * 12.0, 9.2, -55.1), Vector3(4.0, 0.12, 0.12), warm, Vector3.ZERO, false)
		_add_box(body, Vector3(i * 12.0, 9.2, 55.1), Vector3(4.0, 0.12, 0.12), warm, Vector3.ZERO, false)

	_add_lights(root, [
		[Vector3(-30, 9, -30), Color(1.0, 0.68, 0.34), 1.2, 24.0],
		[Vector3(30, 9, -30), Color(1.0, 0.68, 0.34), 1.2, 24.0],
		[Vector3(-30, 9, 30), Color(1.0, 0.68, 0.34), 1.2, 24.0],
		[Vector3(30, 9, 30), Color(1.0, 0.68, 0.34), 1.2, 24.0],
	])


# ---------------------------------------------------------------- sandbox

static func _build_sandbox(root: Spatial) -> void:
	var body := StaticBody.new()
	body.name = "SandboxGeometry"
	body.collision_layer = 1
	body.collision_mask = 0
	root.add_child(body)

	var wall := _mat(Color(0.24, 0.27, 0.31), 0.86)
	var steel := _mat(Color(0.44, 0.47, 0.52), 0.45, 0.45)
	var accent := _emissive(Color(0.30, 0.72, 1.0), 1.8)

	_floor_plane(body, Vector3(0, 0, 0), Vector2(280, 280), "res://shaders/grid_floor.shader")

	var half := 140.0
	_add_box(body, Vector3(0, 4, -half), Vector3(280, 8, 1.2), wall)
	_add_box(body, Vector3(0, 4, half), Vector3(280, 8, 1.2), wall)
	_add_box(body, Vector3(-half, 4, 0), Vector3(1.2, 8, 280), wall)
	_add_box(body, Vector3(half, 4, 0), Vector3(1.2, 8, 280), wall)

	# Low launch ramps and a few platforms, deliberately sparse.
	var ramps := [
		[Vector3(-22, 0.7, -14), Vector3(12, 0.5, 6), Vector3(0, 0, deg2rad(-11))],
		[Vector3(22, 0.7, 14), Vector3(12, 0.5, 6), Vector3(0, 0, deg2rad(11))],
		[Vector3(0, 1.0, -46), Vector3(16, 2.0, 16), Vector3.ZERO],
		[Vector3(0, 1.6, 46), Vector3(20, 3.2, 20), Vector3.ZERO],
	]
	for r in ramps:
		_add_box(body, r[0], r[1], steel, r[2])

	for i in range(-5, 6):
		_add_box(body, Vector3(i * 20.0, 6.5, -139.2), Vector3(6.0, 0.16, 0.16), accent, Vector3.ZERO, false)
		_add_box(body, Vector3(i * 20.0, 6.5, 139.2), Vector3(6.0, 0.16, 0.16), accent, Vector3.ZERO, false)

	_add_lights(root, [
		[Vector3(-50, 10, -50), Color(0.45, 0.70, 1.0), 1.0, 35.0],
		[Vector3(50, 10, 50), Color(1.0, 0.55, 0.30), 1.0, 35.0],
	])


# ---------------------------------------------------------------- imported maps

static func _build_de_dust(root: Spatial) -> void:
	var mesh: Mesh = load(DE_DUST_MESH)
	if mesh == null:
		Log.error("MAP", "cannot load de_dust.obj")
		_build_arena(root)
		return
	var mi := MeshInstance.new()
	mi.name = "DeDustMesh"
	mi.mesh = mesh
	mi.translation = DE_DUST_OFFSET
	root.add_child(mi)
	_tune_mesh_materials(mi)
	_build_trimesh_collision(root, mi, root.global_transform.affine_inverse() * mi.global_transform)
	Log.info("MAP", "de_dust loaded")


static func _build_imported(root: Spatial, path: String, winter: bool, world: Node) -> void:
	var ps = load(path)
	if ps == null or not (ps is PackedScene):
		Log.error("MAP", "cannot load " + path)
		return
	var scene: Node = (ps as PackedScene).instance()
	scene.name = "ImportedMap"
	# Water is not part of the game any more. Strip the imported water plane so
	# the old map asset cannot sneak a flat ugly puddle back in.
	_remove_water(scene)
	root.add_child(scene)

	var meshes: Array = []
	_collect_meshes(scene, meshes)
	Log.info("MAP", "%s: %d meshes" % [path.get_file(), meshes.size()])

	for mi in meshes:
		_tune_mesh_materials(mi)

	# One combined collision for the whole map.
	var inv: Transform = root.global_transform.affine_inverse()
	var faces := PoolVector3Array()
	for mi2 in meshes:
		if mi2.mesh == null:
			continue
		faces.append_array(_mesh_faces(mi2.mesh, inv * mi2.global_transform))
	if faces.size() >= 3:
		var shape := ConcavePolygonShape.new()
		shape.set_faces(faces)
		var body := StaticBody.new()
		body.name = "MapCollision"
		body.collision_layer = 1
		body.collision_mask = 0
		var cs := CollisionShape.new()
		cs.shape = shape
		body.add_child(cs)
		root.add_child(body)
		Log.info("MAP", "collision: %d triangles" % int(faces.size() / 3))

	# Bottles become props (only when the world is ready to own them).
	if world != null and world.has_method("spawn_prop_def"):
		_spawn_bottles(root, scene, world, inv)

	if winter:
		_create_snow(root)
		_add_lights(root, [
			[Vector3(0, 3.0, -6), Color(0.55, 0.70, 1.0), 0.55, 16.0],
			[Vector3(6, 2.5, 4), Color(0.55, 0.70, 1.0), 0.45, 14.0],
		])
	else:
		_add_lights(root, [
			[Vector3(-3, 2.6, -4), Color(1.0, 0.58, 0.28), 0.60, 12.0],
			[Vector3(5, 2.4, 2), Color(0.60, 0.85, 0.55), 0.35, 10.0],
		])


static func _remove_water(n: Node) -> void:
	for c in n.get_children():
		if String(c.name).to_lower().find("water") >= 0:
			n.remove_child(c)
			c.queue_free()
			continue
		_remove_water(c)


static func _collect_meshes(n: Node, out: Array) -> void:
	for c in n.get_children():
		if c is MeshInstance and c.mesh != null and not String(c.name).begins_with(BOTTLE_PREFIX):
			out.append(c)
		_collect_meshes(c, out)


static func _collect_bottles(n: Node, out: Array) -> void:
	for c in n.get_children():
		if c is MeshInstance and c.mesh != null and String(c.name).begins_with(BOTTLE_PREFIX):
			out.append(c)
		elif c is Node:
			_collect_bottles(c, out)


static func _mesh_faces(m: Mesh, xf: Transform) -> PoolVector3Array:
	var src := m.get_faces()
	var out := PoolVector3Array()
	out.resize(src.size())
	for i in range(src.size()):
		out[i] = xf.xform(src[i])
	return out


static func _build_trimesh_collision(root: Spatial, mi: MeshInstance, xf: Transform) -> void:
	if mi.mesh == null:
		return
	var faces := _mesh_faces(mi.mesh, xf)
	if faces.size() < 3:
		return
	var shape := ConcavePolygonShape.new()
	shape.set_faces(faces)
	var body := StaticBody.new()
	body.name = "MeshCollision"
	body.collision_layer = 1
	body.collision_mask = 0
	var cs := CollisionShape.new()
	cs.shape = shape
	body.add_child(cs)
	root.add_child(body)


static func _tune_mesh_materials(n: Node) -> void:
	if n is MeshInstance and n.mesh != null:
		var mi := n as MeshInstance
		for i in range(mi.mesh.get_surface_count()):
			var sm := mi.get_surface_material(i)
			if sm == null:
				sm = mi.mesh.surface_get_material(i)
			if sm is SpatialMaterial:
				var m := sm as SpatialMaterial
				m.roughness = clamp(m.roughness, 0.55, 0.95)
				if m.metallic > 0.7:
					m.metallic = 0.55
				var rn := String(m.resource_name).to_lower()
				if rn.find("lamp") >= 0 or rn.find("beacon") >= 0 or rn.find("плакат") >= 0:
					m.emission_enabled = true
					m.emission = m.albedo_color
					m.emission_energy = 1.1
	for c in n.get_children():
		_tune_mesh_materials(c)


# ---------------------------------------------------------------- bottles

static func _spawn_bottles(root: Spatial, scene: Node, world: Node, inv: Transform) -> void:
	var bottles: Array = []
	_collect_bottles(scene, bottles)
	if bottles.empty():
		return
	var def: Dictionary = world.find_prop_def("bottle").duplicate()
	if def.empty():
		return
	var idx := 0
	for mi in bottles:
		var sc = mi.global_transform.basis.xform(Vector3(1, 0, 0)).length()
		if sc <= 0.0001:
			sc = 1.0
		var a: AABB = mi.global_transform.xform(mi.mesh.get_aabb())
		def["mesh"] = mi.mesh
		def["mesh_scale"] = sc
		def["col_size"] = Vector3(a.size.x * 0.45, a.size.y, a.size.z * 0.45)
		var p = world.spawn_prop_def(def, Vector3.ZERO, true, "MapBottle%d" % idx, 0, false)
		if p == null:
			return
		idx += 1
		p.translation = Vector3(a.position.x + a.size.x * 0.5,
				a.position.y + float(p.half_height()) + 0.01,
				a.position.z + a.size.z * 0.5)
		p.sleeping = true
		mi.queue_free()
	Log.info("MAP", "map bottles -> %d props" % idx)


# ---------------------------------------------------------------- extras

static func _add_lights(root: Spatial, lights: Array) -> void:
	for d in lights:
		var l := OmniLight.new()
		l.translation = d[0]
		l.light_color = d[1]
		l.light_energy = d[2]
		l.omni_range = d[3]
		l.shadow_enabled = false
		l.light_specular = 0.4
		root.add_child(l)


static func _create_snow(root: Spatial) -> void:
	# Much smaller, dimmer flakes spread across the whole map. The previous
	# version used bright 5 cm quads in a narrow column, which read as a glowing
	# white pillar instead of snowfall.
	var p := CPUParticles.new()
	p.name = "Snow"
	p.amount = 1800
	p.lifetime = 16.0
	p.preprocess = 8.0
	p.emission_shape = CPUParticles.EMISSION_SHAPE_BOX
	p.emission_box_extents = Vector3(150, 45, 150)
	p.translation = Vector3(0, 38, 0)
	p.direction = Vector3(0.16, -1.0, 0.07)
	p.spread = 32.0
	p.gravity = Vector3(0.5, -1.1, 0.15)
	p.initial_velocity = 1.3
	p.initial_velocity_random = 0.8
	p.scale_amount = 0.022
	p.scale_amount_random = 0.016
	p.color = Color(0.72, 0.80, 0.92, 0.55)
	p.local_coords = false
	var q := QuadMesh.new()
	q.size = Vector2(1, 1)
	var m := SpatialMaterial.new()
	m.flags_unshaded = true
	m.albedo_color = Color(0.78, 0.85, 0.96, 0.55)
	m.flags_transparent = true
	m.params_billboard_mode = SpatialMaterial.BILLBOARD_ENABLED
	q.material = m
	p.mesh = q
	root.add_child(p)
	Log.info("MAP", "snow enabled")
