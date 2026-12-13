extends Reference
# Builds user maps saved by the map editor.
#
# A custom map is a JSON document (user://custom_maps/<id>.json) with a list of
# primitive objects. Everything is assembled from boxes, so the map stays
# low-poly, cheap to collide and trivial to edit. Props are spawned through the
# world so they stay physical.

const DEFAULT_FOG := Color(0.55, 0.60, 0.68, 1.0)


static func build(world: Node, root: Spatial, objects: Array) -> Dictionary:
	var spawn := Vector3(0, 2, 0)
	var found_spawn := false
	var has_floor := false
	var palette := [Color(0.52, 0.54, 0.58), Color(0.44, 0.46, 0.50),
			Color(0.60, 0.58, 0.54), Color(0.38, 0.40, 0.44)]

	for i in range(objects.size()):
		var o = objects[i]
		if not (o is Dictionary):
			continue
		var kind := String(o.get("type", "box"))
		var pos := _v3(o.get("pos", [0, 0, 0]))
		if kind == "spawn":
			if not found_spawn:
				spawn = pos + Vector3(0, 0.1, 0)
				found_spawn = true
			_add_marker(root, pos)
			continue
		if kind == "light":
			_add_light(root, pos, o)
			continue
		if kind == "prop":
			if world != null and world.has_method("spawn_prop_def"):
				var def: Dictionary = world.find_prop_def(String(o.get("id", "cube")))
				if not def.empty():
					world.spawn_prop_def(def, pos + Vector3(0, 1, 0), false)
			continue
		var size := _v3(o.get("size", [4, 3, 4]))
		var rot := _v3(o.get("rot", [0, 0, 0]))
		var col := _col(o.get("color", []), palette[i % palette.size()])
		if kind == "floor":
			has_floor = true
			size.y = max(0.4, size.y if size.y > 0.4 else 0.4)
		if kind == "ramp":
			# A ramp is a thin box tilted around X; rot holds the angle.
			_add_box(root, pos, size, Vector3(rot.x if rot.x != 0.0 else 22.0, rot.y, rot.z),
					col, true, "Ramp%d" % i)
			continue
		_add_box(root, pos, size, rot, col, bool(o.get("solid", true)),
				"%s%d" % [kind.capitalize(), i])

	if not has_floor:
		# Safety floor far below: prevents falling forever if the author forgot one.
		_add_box(root, Vector3(0, -2.0, 0), Vector3(160, 1.0, 160),
				Vector3.ZERO, Color(0.30, 0.31, 0.34), true, "SafetyFloor")

	if not found_spawn:
		# Fall back to the highest solid top under the origin.
		spawn = Vector3(0, 8, 0)

	Log.info("CUSTOMMAP", "built %d objects, spawn=%s" % [objects.size(), str(spawn)])
	return {"spawn": spawn}


static func _add_box(root: Spatial, pos: Vector3, size: Vector3, rot_deg: Vector3,
		col: Color, solid: bool, node_name: String) -> void:
	var body := StaticBody.new()
	body.name = node_name
	body.translation = pos
	body.rotation_degrees = rot_deg
	body.collision_layer = 1
	body.collision_mask = 0
	var mi := MeshInstance.new()
	mi.name = "Mesh"
	var cube := CubeMesh.new()
	cube.size = size
	mi.mesh = cube
	var mat := SpatialMaterial.new()
	mat.albedo_color = col
	mat.roughness = 0.82
	mat.metallic = 0.05
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance.SHADOW_CASTING_SETTING_ON
	body.add_child(mi)
	if solid:
		var cs := CollisionShape.new()
		cs.name = "Shape"
		var box := BoxShape.new()
		box.extents = size * 0.5
		cs.shape = box
		body.add_child(cs)
	root.add_child(body)


static func _add_marker(root: Spatial, pos: Vector3) -> void:
	var mi := MeshInstance.new()
	mi.name = "SpawnMarker"
	mi.translation = pos
	var cube := CubeMesh.new()
	cube.size = Vector3(0.25, 0.25, 0.25)
	mi.mesh = cube
	var mat := SpatialMaterial.new()
	mat.albedo_color = Color(0.30, 0.85, 0.55)
	mat.emission_enabled = true
	mat.emission = Color(0.20, 0.80, 0.45)
	mat.emission_energy = 1.4
	mat.flags_unshaded = true
	mi.material_override = mat
	root.add_child(mi)


static func _add_light(root: Spatial, pos: Vector3, o: Dictionary) -> void:
	var l := OmniLight.new()
	l.translation = pos
	l.light_color = _col(o.get("color", []), Color(1.0, 0.85, 0.65))
	l.light_energy = float(o.get("energy", 1.0))
	l.omni_range = float(o.get("range", 14.0))
	l.shadow_enabled = false
	root.add_child(l)


static func _v3(v) -> Vector3:
	if v is Array and v.size() >= 3:
		return Vector3(float(v[0]), float(v[1]), float(v[2]))
	if v is Vector3:
		return v
	return Vector3.ZERO


static func _col(v, def: Color) -> Color:
	if v is Array and v.size() >= 3:
		return Color(float(v[0]), float(v[1]), float(v[2]),
				float(v[3]) if v.size() >= 4 else 1.0)
	if v is Color:
		return v
	return def
