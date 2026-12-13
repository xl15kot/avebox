extends Spatial
# Visual map editor for custom sandbox maps — Godot-editor style controls.
#
# Controls (Godot 3.x editor-like):
#   RMB (hold)      — look around (free-look)
#   Wheel           — dolly forward/back
#   Shift+Wheel     — faster dolly
#   MMB (hold)      — pan
#   Shift+MMB       — faster pan
#   WASD            — fly forward/left/back/right (along view)
#   Q / E           — down / up
#   Shift           — 3x speed
#   Alt             — 0.25x speed
#   F               — focus on last placed
#   LMB             — place object
#   RMB click (tap) — delete last (if no drag)
#   1..6            — tools
#   Del             — delete last
#   Ctrl+Z / Ctrl+Y — undo/redo
#   Esc             — menu

const Ui := preload("res://scripts/ui/UiKit.gd")

const PALETTE := [
	Color(0.52, 0.54, 0.58),
	Color(0.62, 0.58, 0.50),
	Color(0.38, 0.40, 0.44),
	Color(0.58, 0.30, 0.24),
	Color(0.30, 0.44, 0.34),
	Color(0.30, 0.38, 0.52),
]

const TOOLS := [
	{"label": "ПОЛ",      "id": "floor", "key": "1", "size": Vector3(8, 0.4, 8)},
	{"label": "БЛОК",     "id": "box",   "key": "2", "size": Vector3(2, 2, 2)},
	{"label": "РАМПА",    "id": "ramp",  "key": "3", "size": Vector3(4, 0.4, 4)},
	{"label": "СПАВН",    "id": "spawn", "key": "4", "size": Vector3(0.4, 0.4, 0.4)},
	{"label": "СВЕТ",     "id": "light", "key": "5", "size": Vector3(0.4, 0.4, 0.4)},
	{"label": "ПРЕДМЕТ",  "id": "prop",  "key": "6", "size": Vector3(0.8, 0.8, 0.8)},
]

# --- data
var _objects: Array = []
var _undo: Array = []
var _redo: Array = []
var _preview_nodes: Array = []
var _preview_root: Spatial
var _gizmo_root: Spatial

# --- state
var _tool := "box"
var _color: Color = PALETTE[0]
var _rot_y := 0.0
var _prop_ids: Array = []
var _hover_ghost: Spatial = null

# --- camera (Godot-editor-like free-fly)
var _cam_pos := Vector3(18, 16, 22)
var _cam_yaw := -0.62
var _cam_pitch := -0.55
var _cam_speed := 20.0
var _looking := false
var _panning := false
var _rmb_tap_pos := Vector2.ZERO
var _rmb_dragged := false

# --- UI refs
var _ui_root: Control
var _id_field: LineEdit
var _name_field: LineEdit
var _desc_field: LineEdit
var _size_x: SpinBox
var _size_y: SpinBox
var _size_z: SpinBox
var _rot_value: Label
var _prop_row: HBoxContainer
var _prop_option: OptionButton
var _palette_row: HBoxContainer
var _tool_buttons: Array = []
var _count_label: Label
var _status: Label
var _mode_label: Label
var _coords_label: Label
var _load_option: OptionButton
var _load_ids: Array = []

# Responsive refs: narrow windows drop the tool rail and compact the top bar.
var _brand: Label
var _mode_box: PanelContainer
var _top_tag: Label
var _left_panel: PanelContainer
var _right_panel: PanelContainer
var _undo_btn: Button
var _redo_btn: Button
var _back_btn: Button
var _save_btn: Button
var _test_btn: Button

# Quality follows the same settings as the game (environment, shadows,
# reflections), while the editor keeps its own dark grid palette.
var _editor_env: Environment = null
var _editor_sun: DirectionalLight = null

onready var camera: Camera = get_node_or_null("Camera")


func _ready() -> void:
	_build_world_helpers()
	_build_ui()
	if Settings.is_custom_map():
		_load_map(Settings.map_id())
	else:
		_add_object({
			"type": "floor",
			"pos": [0, 0.2, 0],
			"size": [16, 0.4, 16],
			"rot": [0, 0, 0],
			"color": [0.44, 0.46, 0.50, 1.0],
			"solid": true,
		})
	Settings.ui_open = false
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	_apply_camera()
	_apply_ui_layout()
	_apply_quality()
	if not get_viewport().is_connected("size_changed", self, "_apply_ui_layout"):
		get_viewport().connect("size_changed", self, "_apply_ui_layout")
	if not Settings.is_connected("changed", self, "_apply_quality"):
		Settings.connect("changed", self, "_apply_quality")
	Log.info("EDITOR", "map editor ready")


# ================================================================ LAYOUT

func _apply_ui_layout() -> void:
	if _brand == null or not is_instance_valid(_brand):
		return
	var vp: Vector2 = get_viewport().size
	var narrow := vp.x < 820.0
	_brand.visible = not narrow
	_mode_box.visible = not narrow
	_top_tag.visible = not narrow
	if _left_panel != null and is_instance_valid(_left_panel):
		_left_panel.visible = not narrow
	if _right_panel != null and is_instance_valid(_right_panel):
		var w: float = min(360.0, vp.x * 0.72) if narrow else 360.0
		_right_panel.margin_left = -w
		_right_panel.margin_right = -10
		_right_panel.margin_top = 64 if narrow else 74
	if _undo_btn != null:
		_undo_btn.rect_min_size = Vector2(34 if narrow else 40, 32 if narrow else 36)
	if _redo_btn != null:
		_redo_btn.rect_min_size = Vector2(34 if narrow else 40, 32 if narrow else 36)
	if _back_btn != null:
		_back_btn.text = "МЕНЮ" if narrow else "В МЕНЮ"
		_back_btn.rect_min_size = Vector2(72 if narrow else 100, 32 if narrow else 36)
	if _save_btn != null:
		_save_btn.text = "СОХР." if narrow else "СОХРАНИТЬ"
		_save_btn.rect_min_size = Vector2(78 if narrow else 120, 32 if narrow else 36)
	if _test_btn != null:
		_test_btn.rect_min_size = Vector2(60 if narrow else 90, 32 if narrow else 36)


# ================================================================ QUALITY

func _apply_quality() -> void:
	if _editor_env != null:
		Settings.apply_environment(_editor_env, false)
		# Editor atmosphere stays dark; only the toggles come from settings.
		var fog_on := bool(Settings.data.get("fog", true))
		_editor_env.fog_enabled = fog_on
		if fog_on:
			_editor_env.fog_color = Color(0.075, 0.08, 0.095)
			_editor_env.fog_depth_begin = 80.0
			_editor_env.fog_depth_end = 260.0
	if _editor_sun != null and is_instance_valid(_editor_sun):
		Settings.apply_light(_editor_sun)
	var vp := get_viewport()
	if vp != null:
		vp.msaa = Settings.msaa_level()
	Settings.ensure_reflection_probe(self, Vector3(0, 8, 0), Vector3(80, 42, 80))


func _exit_tree() -> void:
	if Settings.is_connected("changed", self, "_apply_quality"):
		Settings.disconnect("changed", self, "_apply_quality")


# ================================================================ WORLD

func _build_world_helpers() -> void:
	if camera == null:
		camera = Camera.new()
		camera.name = "Camera"
		add_child(camera)
	camera.current = true

	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.075, 0.08, 0.095)
	e.ambient_light_color = Color(0.55, 0.58, 0.65)
	e.ambient_light_energy = 0.55
	e.fog_enabled = true
	e.fog_color = Color(0.075, 0.08, 0.095)
	e.fog_depth_begin = 80.0
	e.fog_depth_end = 260.0
	env.environment = e
	add_child(env)
	_editor_env = e

	var sun := DirectionalLight.new()
	sun.name = "EditorSun"
	sun.rotation_degrees = Vector3(-52, 38, 0)
	sun.light_color = Color(1.0, 0.95, 0.88)
	sun.light_energy = 0.85
	add_child(sun)
	_editor_sun = sun

	_preview_root = Spatial.new()
	_preview_root.name = "Preview"
	add_child(_preview_root)

	_gizmo_root = Spatial.new()
	_gizmo_root.name = "Gizmos"
	add_child(_gizmo_root)

	# ground
	var ground := MeshInstance.new()
	ground.name = "EditorGround"
	var plane := PlaneMesh.new()
	plane.size = Vector2(400, 400)
	ground.mesh = plane
	var mat := SpatialMaterial.new()
	mat.albedo_color = Color(0.09, 0.10, 0.115)
	mat.roughness = 0.98
	ground.material_override = mat
	ground.translation = Vector3(0, -0.02, 0)
	ground.cast_shadow = GeometryInstance.SHADOW_CASTING_SETTING_OFF
	add_child(ground)

	# grid
	var grid := ImmediateGeometry.new()
	grid.name = "Grid"
	var gmat := SpatialMaterial.new()
	gmat.flags_unshaded = true
	gmat.flags_transparent = true
	gmat.vertex_color_use_as_albedo = true
	grid.material_override = gmat
	add_child(grid)
	grid.clear()
	grid.begin(Mesh.PRIMITIVE_LINES)
	var half := 60
	for i in range(-half, half + 1):
		var major := i % 10 == 0
		var alpha := 0.22 if major else 0.06
		var c := Color(0.85, 0.88, 0.95, alpha)
		if i == 0:
			c = Color(0.90, 0.32, 0.32, 0.9)
		grid.set_color(c)
		grid.add_vertex(Vector3(float(i), 0.0, -half))
		grid.set_color(c)
		grid.add_vertex(Vector3(float(i), 0.0, half))
		var c2 := Color(0.85, 0.88, 0.95, alpha)
		if i == 0:
			c2 = Color(0.30, 0.60, 0.95, 0.9)
		grid.set_color(c2)
		grid.add_vertex(Vector3(-half, 0.0, float(i)))
		grid.set_color(c2)
		grid.add_vertex(Vector3(half, 0.0, float(i)))
	grid.end()

	_build_axis_gizmo()


func _build_axis_gizmo() -> void:
	var ax := ImmediateGeometry.new()
	var am := SpatialMaterial.new()
	am.flags_unshaded = true
	am.vertex_color_use_as_albedo = true
	ax.material_override = am
	_gizmo_root.add_child(ax)
	ax.clear()
	ax.begin(Mesh.PRIMITIVE_LINES)
	ax.set_color(Color(0.95, 0.30, 0.30)); ax.add_vertex(Vector3.ZERO); ax.add_vertex(Vector3(2, 0, 0))
	ax.set_color(Color(0.35, 0.90, 0.40)); ax.add_vertex(Vector3.ZERO); ax.add_vertex(Vector3(0, 2, 0))
	ax.set_color(Color(0.30, 0.55, 0.95)); ax.add_vertex(Vector3.ZERO); ax.add_vertex(Vector3(0, 0, 2))
	ax.end()


# ================================================================ CAMERA (Godot-editor-like)

func _apply_camera() -> void:
	if camera == null:
		return
	var basis := Basis(Vector3.UP, _cam_yaw) * Basis(Vector3.RIGHT, _cam_pitch)
	camera.transform = Transform(basis, _cam_pos)
	if _coords_label != null:
		_coords_label.text = "x %.1f   y %.1f   z %.1f" % [_cam_pos.x, _cam_pos.y, _cam_pos.z]


func _get_cam_basis() -> Basis:
	return Basis(Vector3.UP, _cam_yaw) * Basis(Vector3.RIGHT, _cam_pitch)


func _process(delta: float) -> void:
	if camera == null:
		return
	var focus := _ui_root.get_focus_owner() if _ui_root != null else null
	var editing_text: bool = focus is LineEdit or focus is SpinBox

	if not editing_text:
		# Godot-style fly: WASD + QE, W = forward along view, S = backward
		var dir := Vector3.ZERO
		if Input.is_key_pressed(KEY_W): dir.z += 1.0
		if Input.is_key_pressed(KEY_S): dir.z -= 1.0
		if Input.is_key_pressed(KEY_A): dir.x -= 1.0
		if Input.is_key_pressed(KEY_D): dir.x += 1.0
		if Input.is_key_pressed(KEY_E): dir.y += 1.0
		if Input.is_key_pressed(KEY_Q): dir.y -= 1.0
		if dir.length() > 0.0:
			var mult := 1.0
			if Input.is_key_pressed(KEY_SHIFT): mult = 3.0
			if Input.is_key_pressed(KEY_ALT): mult = 0.25
			var b := _get_cam_basis()
			var right := b.xform(Vector3(1, 0, 0))
			var forward := b.xform(Vector3(0, 0, -1))
			var up := Vector3.UP
			var speed := _cam_speed * mult
			_cam_pos += (right * dir.x + forward * dir.z + up * dir.y) * speed * delta
			_apply_camera()

	_update_hover_ghost()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		# RMB: hold to look, release = click if not dragged
		if mb.button_index == BUTTON_RIGHT:
			if mb.pressed:
				_looking = true
				_rmb_tap_pos = mb.position
				_rmb_dragged = false
				Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)
			else:
				_looking = false
				Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
				if not _rmb_dragged and not _point_in_ui(_rmb_tap_pos):
					_delete_last()
			return
		# MMB: pan
		if mb.button_index == BUTTON_MIDDLE:
			_panning = mb.pressed
			return
		# Wheel: dolly
		if mb.pressed and mb.button_index == BUTTON_WHEEL_UP:
			_dolly(-1.0, Input.is_key_pressed(KEY_SHIFT))
			return
		if mb.pressed and mb.button_index == BUTTON_WHEEL_DOWN:
			_dolly(1.0, Input.is_key_pressed(KEY_SHIFT))
			return
		# LMB: place
		if mb.pressed and mb.button_index == BUTTON_LEFT:
			if not _point_in_ui(mb.position):
				_stamp_at(mb.position)
			return

	if event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if _looking:
			var sens := 0.004
			_cam_yaw -= mm.relative.x * sens
			_cam_pitch = clamp(_cam_pitch - mm.relative.y * sens, -1.54, 1.54)
			if mm.relative.length() > 2.0:
				_rmb_dragged = true
			_apply_camera()
		elif _panning:
			var b := _get_cam_basis()
			var right := b.xform(Vector3(1, 0, 0))
			var up := b.xform(Vector3(0, 1, 0))
			var k := 0.02
			if Input.is_key_pressed(KEY_SHIFT): k = 0.06
			_cam_pos -= right * mm.relative.x * k
			_cam_pos += up * mm.relative.y * k
			_apply_camera()


func _dolly(sign_dir: float, fast: bool) -> void:
	var b := _get_cam_basis()
	var forward := b.xform(Vector3(0, 0, -1))
	var step := _cam_speed * (0.10 if fast else 0.035) * sign_dir
	_cam_pos += forward * step * -1.0
	_apply_camera()


func _point_in_ui(pos: Vector2) -> bool:
	if _ui_root == null:
		return false
	var c := _ui_root.get_global_rect()
	if not c.has_point(pos):
		return false
	if pos.y < 74: return true
	if pos.y > c.size.y - 56: return true
	if pos.x < 140: return true
	if pos.x > c.size.x - 370: return true
	return false


# ================================================================ HOVER GHOST

func _update_hover_ghost() -> void:
	if camera == null or _ui_root == null:
		return
	var mp := get_viewport().get_mouse_position()
	if _point_in_ui(mp) or _looking:
		if _hover_ghost != null:
			_hover_ghost.visible = false
		return

	var from := camera.project_ray_origin(mp)
	var dir := camera.project_ray_normal(mp)
	var hit: Dictionary = get_world().direct_space_state.intersect_ray(
			from, from + dir * 900.0, [], 1)
	var base := Vector3.ZERO
	if not hit.empty():
		base = hit["position"]
	elif abs(dir.y) > 0.0001:
		var t := -from.y / dir.y
		if t > 0.0:
			base = from + dir * t
		else:
			return
	else:
		return

	if _hover_ghost == null:
		_hover_ghost = Spatial.new()
		_hover_ghost.name = "HoverGhost"
		_gizmo_root.add_child(_hover_ghost)
		var mi := MeshInstance.new()
		var cube := CubeMesh.new()
		cube.size = Vector3.ONE
		mi.mesh = cube
		var m := SpatialMaterial.new()
		m.flags_unshaded = true
		m.flags_transparent = true
		m.albedo_color = Color(1, 1, 1, 0.18)
		m.params_cull_mode = SpatialMaterial.CULL_DISABLED
		mi.material_override = m
		_hover_ghost.add_child(mi)

	var size := _current_size()
	var p := base + Vector3(0, max(0.2, size.y) * 0.5, 0)
	if _tool == "spawn":
		p = base + Vector3(0, 0.15, 0)
	elif _tool == "light":
		p = base + Vector3(0, 3.0, 0)
	elif _tool == "prop":
		p = base + Vector3(0, 1.0, 0)

	_hover_ghost.visible = true
	_hover_ghost.translation = _snap(p, 0.5)
	_hover_ghost.rotation_degrees = Vector3(0, _rot_y, 0)
	if _tool == "ramp":
		_hover_ghost.rotation_degrees = Vector3(22, _rot_y, 0)
	var mi: MeshInstance = _hover_ghost.get_child(0)
	var cube: CubeMesh = mi.mesh
	cube.size = Vector3(max(0.2, size.x), max(0.2, size.y), max(0.2, size.z))
	var m: SpatialMaterial = mi.material_override
	m.albedo_color = Color(_color.r, _color.g, _color.b, 0.22)


# ================================================================ PLACEMENT

func _stamp_at(screen: Vector2) -> void:
	var from := camera.project_ray_origin(screen)
	var dir := camera.project_ray_normal(screen)
	var hit: Dictionary = get_world().direct_space_state.intersect_ray(
			from, from + dir * 900.0, [], 1)
	var base := Vector3.ZERO
	if not hit.empty():
		base = hit["position"]
	elif abs(dir.y) > 0.0001:
		var t := -from.y / dir.y
		if t > 0.0:
			base = from + dir * t
		else:
			return
	else:
		return

	var pos := base
	var obj: Dictionary = {}
	var size := _current_size()

	match _tool:
		"floor":
			pos = base + Vector3(0, max(0.2, size.y) * 0.5, 0)
			obj = _solid_object("floor", pos, size)
		"box":
			pos = base + Vector3(0, max(0.2, size.y) * 0.5, 0)
			obj = _solid_object("box", pos, size)
		"ramp":
			pos = base + Vector3(0, max(0.2, size.y) * 0.5, 0)
			obj = _solid_object("ramp", pos, size)
		"spawn":
			pos = base + Vector3(0, 0.15, 0)
			obj = {"type": "spawn", "pos": _a3(_snap(pos, 0.5))}
		"light":
			pos = base + Vector3(0, 3.0, 0)
			obj = {
				"type": "light",
				"pos": _a3(_snap(pos, 0.5)),
				"color": _a4(_color.linear_interpolate(Color(1, 0.86, 0.66), 0.5)),
				"energy": 1.4,
				"range": 16.0,
			}
		"prop":
			if _prop_ids.empty():
				_set_status("нет каталога предметов")
				return
			var id := String(_prop_ids[int(clamp(_prop_option.selected, 0, _prop_ids.size() - 1))])
			obj = {"type": "prop", "id": id,
					"pos": _a3(_snap(base + Vector3(0, 1.0, 0), 0.5))}
		_:
			return

	_push_undo()
	_add_object(obj)
	_redo.clear()
	_set_status("добавлено: %s · объектов %d" % [_tool.to_upper(), _objects.size()])


func _solid_object(kind: String, pos: Vector3, size: Vector3) -> Dictionary:
	return {
		"type": kind,
		"pos": _a3(_snap(pos, 0.5)),
		"size": _a3(Vector3(max(0.2, size.x), max(0.2, size.y), max(0.2, size.z))),
		"rot": [22.0 if kind == "ramp" else 0.0, _rot_y, 0.0],
		"color": _a4(_color),
		"solid": true,
	}


func _add_object(o: Dictionary) -> void:
	_objects.append(o)
	_spawn_preview(o)
	_refresh_count()


func _spawn_preview(o: Dictionary) -> void:
	var node := Spatial.new()
	node.name = "Obj%d_%s" % [_objects.size(), String(o.get("type", "box"))]
	node.translation = _v3(o.get("pos", [0, 0, 0]))
	var rot := _v3(o.get("rot", [0, 0, 0]))
	node.rotation_degrees = rot
	_preview_root.add_child(node)
	_preview_nodes.append(node)

	var kind := String(o.get("type", "box"))
	var col := _col(o.get("color", []), _color)

	match kind:
		"spawn":
			var mi := MeshInstance.new()
			var cube := CubeMesh.new()
			cube.size = Vector3(0.35, 0.35, 0.35)
			mi.mesh = cube
			var m := SpatialMaterial.new()
			m.albedo_color = Color(0.30, 0.85, 0.55)
			m.emission_enabled = true
			m.emission = Color(0.20, 0.80, 0.45)
			m.emission_energy = 1.5
			m.flags_unshaded = true
			mi.material_override = m
			node.add_child(mi)
		"light":
			var l := OmniLight.new()
			l.light_color = col
			l.light_energy = float(o.get("energy", 1.4))
			l.omni_range = float(o.get("range", 16.0))
			node.add_child(l)
			var bulb := MeshInstance.new()
			var bm := SphereMesh.new()
			bm.radius = 0.18
			bm.height = 0.36
			bulb.mesh = bm
			var bmat := SpatialMaterial.new()
			bmat.albedo_color = col
			bmat.emission_enabled = true
			bmat.emission = col
			bmat.emission_energy = 2.0
			bmat.flags_unshaded = true
			bulb.material_override = bmat
			node.add_child(bulb)
		"prop":
			var pmi := MeshInstance.new()
			var pc := CubeMesh.new()
			pc.size = Vector3(0.8, 0.8, 0.8)
			pmi.mesh = pc
			var pm := SpatialMaterial.new()
			pm.albedo_color = Color(0.72, 0.62, 0.30)
			pm.emission_enabled = true
			pm.emission = Color(0.45, 0.36, 0.12)
			pm.emission_energy = 0.5
			pmi.material_override = pm
			node.add_child(pmi)
		_:
			_build_solid_preview(node, o, kind, col)


func _build_solid_preview(node: Spatial, o: Dictionary, kind: String, col: Color) -> void:
	var size := _v3(o.get("size", [4, 1, 4]))
	var mi := MeshInstance.new()
	mi.name = "Mesh"
	var cube := CubeMesh.new()
	cube.size = size
	mi.mesh = cube
	var mat := SpatialMaterial.new()
	mat.albedo_color = col
	mat.roughness = 0.84
	mat.metallic = 0.04
	mi.material_override = mat
	node.add_child(mi)

	# Soft white shell instead of a wireframe shader (GLES3 has no wireframe
	# render mode). It reads as a clean selection outline in the same UI style.
	var wf := MeshInstance.new()
	var wc := CubeMesh.new()
	wc.size = size * 1.012
	wf.mesh = wc
	var wm := SpatialMaterial.new()
	wm.flags_unshaded = true
	wm.albedo_color = Color(1, 1, 1, 0.10)
	wm.params_cull_mode = SpatialMaterial.CULL_FRONT
	wm.flags_transparent = true
	wf.material_override = wm
	node.add_child(wf)

	if bool(o.get("solid", true)):
		var body := StaticBody.new()
		body.name = "Body"
		body.collision_layer = 1
		body.collision_mask = 0
		var cs := CollisionShape.new()
		var box := BoxShape.new()
		box.extents = size * 0.5
		cs.shape = box
		body.add_child(cs)
		node.add_child(body)


func _delete_last() -> void:
	if _objects.empty():
		return
	_push_undo()
	_objects.pop_back()
	if not _preview_nodes.empty():
		var n = _preview_nodes.pop_back()
		if n != null and is_instance_valid(n):
			n.queue_free()
	_redo.clear()
	_refresh_count()
	_set_status("удалён последний объект")


func _clear_all() -> void:
	if _objects.empty():
		return
	_push_undo()
	for n in _preview_nodes:
		if n != null and is_instance_valid(n):
			n.queue_free()
	_preview_nodes.clear()
	_objects.clear()
	_redo.clear()
	_refresh_count()
	_set_status("карта очищена")


func _push_undo() -> void:
	_undo.append(JSON.print(_objects))
	if _undo.size() > 64:
		_undo.pop_front()


func _undo_action() -> void:
	if _undo.empty():
		return
	_redo.append(JSON.print(_objects))
	var data: String = _undo.pop_back()
	_rebuild_from_json(data)
	_set_status("undo")


func _redo_action() -> void:
	if _redo.empty():
		return
	_undo.append(JSON.print(_objects))
	var data: String = _redo.pop_back()
	_rebuild_from_json(data)
	_set_status("redo")


func _rebuild_from_json(data: String) -> void:
	var parsed = JSON.parse(data)
	if parsed.error != OK or not (parsed.result is Array):
		return
	for n in _preview_nodes:
		if n != null and is_instance_valid(n):
			n.queue_free()
	_preview_nodes.clear()
	_objects.clear()
	for o in parsed.result:
		if o is Dictionary:
			_objects.append(o)
			_spawn_preview(o)
	_refresh_count()


func _focus_last() -> void:
	if _preview_nodes.empty():
		return
	var n = _preview_nodes.back()
	if n != null and is_instance_valid(n):
		_cam_pos = n.translation - _get_cam_basis().xform(Vector3(0, 0, -8))
		_apply_camera()


func _refresh_count() -> void:
	if _count_label != null:
		_count_label.text = "объектов: %d" % _objects.size()


# ================================================================ SAVE / LOAD

func _save_map() -> String:
	var id := _id_field.text.strip_edges()
	if id == "":
		id = "map_%d" % OS.get_unix_time()
		_id_field.text = id
	var nm := _name_field.text.strip_edges()
	if nm == "":
		nm = "СВОЯ КАРТА"
	var spawn := Vector3(0, 2, 0)
	for o in _objects:
		if String(o.get("type", "")) == "spawn":
			spawn = _v3(o.get("pos", [0, 2, 0]))
			break
	var def := {
		"name": nm,
		"desc": _desc_field.text.strip_edges(),
		"spawn": spawn,
		"fog": Color(0.55, 0.60, 0.68, 1.0),
		"fog_dist": 220.0,
	}
	if Settings.save_custom_map(id, def, _objects):
		_refresh_load_list()
		_set_status("сохранено: " + id)
		return id
	_set_status("ошибка сохранения")
	return ""


func _load_map(id: String) -> void:
	var def := Settings.map_def(id)
	var objects := Settings.custom_map_objects(id)
	_clear_all()
	_id_field.text = id
	_name_field.text = String(def.get("name", "СВОЯ КАРТА"))
	_desc_field.text = String(def.get("desc", ""))
	for o in objects:
		if o is Dictionary:
			_objects.append(o)
			_spawn_preview(o)
	_refresh_count()
	_set_status("загружено: %s · объектов %d" % [id, _objects.size()])


func _refresh_load_list() -> void:
	Settings.reload_custom_maps()
	_load_ids.clear()
	_load_option.clear()
	for m in Settings.MAPS:
		if not bool(m.get("custom", false)):
			continue
		_load_ids.append(String(m["id"]))
		_load_option.add_item(String(m["name"]))
	_load_option.disabled = _load_ids.empty()


# ================================================================ UI

func _build_ui() -> void:
	var layer := CanvasLayer.new()
	layer.name = "EditorUi"
	layer.layer = 210
	add_child(layer)

	var root := Control.new()
	root.name = "Root"
	root.set_anchors_and_margins_preset(Control.PRESET_WIDE)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(root)
	_ui_root = root

	# ---- TOP BAR
	var top := PanelContainer.new()
	top.anchor_right = 1.0
	top.margin_left = 10
	top.margin_right = -10
	top.margin_top = 10
	top.margin_bottom = 10
	top.rect_min_size = Vector2(0, 52)
	top.mouse_filter = Control.MOUSE_FILTER_STOP
	top.add_stylebox_override("panel", Ui.panel_style(Ui.BG, Ui.BORDER_HOT, 1, 3))
	root.add_child(top)

	var trow := Ui.row(12)
	top.add_child(trow)

	var brand := Ui.heading("РЕДАКТОР КАРТ", 22)
	brand.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	trow.add_child(brand)
	_brand = brand

	var mode_box := PanelContainer.new()
	mode_box.add_stylebox_override("panel", Ui.panel_style(Ui.ACCENT_SOFT, Ui.ACCENT, 1, 2))
	mode_box.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	trow.add_child(mode_box)
	_mode_box = mode_box
	_mode_label = Ui.label("ОБЪЕКТ", 11, Ui.ACCENT)
	_mode_label.rect_min_size = Vector2(80, 0)
	_mode_label.align = Label.ALIGN_CENTER
	mode_box.add_child(_mode_label)

	var tag := Ui.caption("ПКМ — обзор · колесо — вперёд/назад · MMB — панорама · ЛКМ — поставить")
	tag.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tag.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	trow.add_child(tag)
	_top_tag = tag

	var undo_btn := Ui.button("↶", 14)
	undo_btn.rect_min_size = Vector2(40, 36)
	undo_btn.connect("pressed", self, "_undo_action")
	trow.add_child(undo_btn)
	_undo_btn = undo_btn
	var redo_btn := Ui.button("↷", 14)
	redo_btn.rect_min_size = Vector2(40, 36)
	redo_btn.connect("pressed", self, "_redo_action")
	trow.add_child(redo_btn)
	_redo_btn = redo_btn

	var back := Ui.button("В МЕНЮ", 12)
	back.rect_min_size = Vector2(100, 36)
	back.connect("pressed", self, "_to_menu")
	trow.add_child(back)
	_back_btn = back
	var save := Ui.button("СОХРАНИТЬ", 12, true)
	save.rect_min_size = Vector2(120, 36)
	save.connect("pressed", self, "_on_save_pressed")
	trow.add_child(save)
	_save_btn = save
	var test := Ui.button("ТЕСТ", 12)
	test.rect_min_size = Vector2(90, 36)
	test.connect("pressed", self, "_on_test")
	trow.add_child(test)
	_test_btn = test

	# ---- LEFT TOOL PALETTE
	var left := PanelContainer.new()
	left.anchor_top = 0.0
	left.anchor_bottom = 1.0
	left.margin_left = 10
	left.margin_top = 74
	left.margin_bottom = -56
	left.rect_min_size = Vector2(120, 0)
	left.mouse_filter = Control.MOUSE_FILTER_STOP
	left.add_stylebox_override("panel", Ui.panel_style(Ui.BG, Ui.BORDER, 1, 3))
	root.add_child(left)
	_left_panel = left

	var lcol := Ui.col(6)
	left.add_child(lcol)
	lcol.add_child(Ui.caption("ИНСТРУМЕНТЫ"))
	for item in TOOLS:
		var b := Ui.button(String(item["label"]), 12)
		b.rect_min_size = Vector2(0, 40)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.align = Button.ALIGN_LEFT
		b.connect("pressed", self, "_on_tool", [String(item["id"])])
		lcol.add_child(b)
		_tool_buttons.append({"button": b, "tool": String(item["id"]), "key": String(item["key"])})

	lcol.add_child(Ui.spacer(10))
	lcol.add_child(Ui.caption("ЦВЕТ"))
	_palette_row = Ui.row(4)
	_palette_row.rect_min_size = Vector2(0, 0)
	lcol.add_child(_palette_row)
	for c in PALETTE:
		var pb := Button.new()
		pb.rect_min_size = Vector2(24, 24)
		pb.add_stylebox_override("normal", Ui.panel_style(c, Color(1, 1, 1, 0.35), 1, 2))
		pb.add_stylebox_override("hover", Ui.panel_style(c.lightened(0.15),
				Color(1, 1, 1, 0.9), 1, 2))
		pb.add_stylebox_override("pressed", Ui.panel_style(c.lightened(0.2),
				Ui.ACCENT, 2, 2))
		pb.connect("pressed", self, "_on_color", [c])
		_palette_row.add_child(pb)

	# ---- RIGHT PROPERTIES
	var panel := PanelContainer.new()
	panel.anchor_left = 1.0
	panel.anchor_right = 1.0
	panel.anchor_top = 0.0
	panel.anchor_bottom = 1.0
	panel.margin_left = -360
	panel.margin_right = -10
	panel.margin_top = 74
	panel.margin_bottom = -56
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	panel.add_stylebox_override("panel", Ui.panel_style(Ui.BG, Ui.BORDER, 1, 3))
	root.add_child(panel)
	_right_panel = panel

	var scroll := ScrollContainer.new()
	scroll.scroll_horizontal_enabled = false
	panel.add_child(scroll)
	var col := Ui.col(8)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(col)

	_section(col, "КАРТА")
	col.add_child(Ui.caption("ID (латиница)"))
	_id_field = Ui.field("", "my_map")
	col.add_child(_id_field)
	col.add_child(Ui.caption("НАЗВАНИЕ"))
	_name_field = Ui.field("", "МОЯ КАРТА")
	col.add_child(_name_field)
	col.add_child(Ui.caption("ОПИСАНИЕ"))
	_desc_field = Ui.field("", "карта для друзей")
	col.add_child(_desc_field)

	_section(col, "ПАРАМЕТРЫ")
	var size_row := Ui.row(6)
	col.add_child(size_row)
	size_row.add_child(Ui.caption("РАЗМЕР"))
	_size_x = _spin(4.0, 0.2, 60.0, 0.5)
	_size_y = _spin(1.0, 0.2, 30.0, 0.5)
	_size_z = _spin(4.0, 0.2, 60.0, 0.5)
	size_row.add_child(_size_x)
	size_row.add_child(_size_y)
	size_row.add_child(_size_z)

	var rot_row := Ui.row(6)
	col.add_child(rot_row)
	var rot_lbl := Ui.caption("ПОВОРОТ Y")
	rot_lbl.rect_min_size = Vector2(90, 0)
	rot_row.add_child(rot_lbl)
	var rot := Ui.slider(0.0, 360.0, 5.0)
	rot.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rot.connect("value_changed", self, "_on_rot")
	rot_row.add_child(rot)
	_rot_value = Ui.label("0°", 11, Ui.ACCENT)
	_rot_value.rect_min_size = Vector2(44, 0)
	rot_row.add_child(_rot_value)

	_prop_row = Ui.row(6)
	col.add_child(_prop_row)
	_prop_row.add_child(Ui.caption("ПРЕДМЕТ"))
	_prop_option = Ui.option(["—"], 0)
	_prop_option.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_prop_row.add_child(_prop_option)
	for d in Settings.PROPS:
		_prop_ids.append(String(d["id"]))
		_prop_option.clear()
	for i in range(_prop_ids.size()):
		_prop_option.add_item(String(Settings.PROPS[i]["name"]))
	if _prop_option.get_item_count() > 0:
		_prop_option.selected = 0
	_prop_row.visible = false

	_section(col, "ОБЪЕКТЫ")
	_count_label = Ui.caption("объектов: 0")
	col.add_child(_count_label)
	var orow := Ui.row(6)
	col.add_child(orow)
	var del := Ui.button("УДАЛИТЬ", 10)
	del.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	del.rect_min_size = Vector2(0, 32)
	del.connect("pressed", self, "_delete_last")
	orow.add_child(del)
	var clr := Ui.button("ОЧИСТИТЬ", 10)
	clr.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	clr.rect_min_size = Vector2(0, 32)
	clr.connect("pressed", self, "_clear_all")
	orow.add_child(clr)

	_section(col, "ЗАГРУЗИТЬ СВОЮ")
	_load_option = Ui.option(["—"], 0)
	col.add_child(_load_option)
	var lb := Ui.button("ЗАГРУЗИТЬ", 11)
	lb.rect_min_size = Vector2(0, 32)
	lb.connect("pressed", self, "_on_load_pressed")
	col.add_child(lb)

	_section(col, "УПРАВЛЕНИЕ")
	col.add_child(Ui.caption(
		"ПКМ (удерж.) — обзор · ПКМ (клик) — удалить\n" +
		"Колесо — вперёд/назад · Shift — быстрее\n" +
		"MMB — панорама · Shift+MMB — быстрее\n" +
		"WASD — полёт · Q/E — вниз/вверх\n" +
		"Shift — 3x · Alt — 0.25x скорость\n" +
		"1..6 — инструменты · F — фокус\n" +
		"Ctrl+Z/Y — undo/redo · Del — удалить\n" +
		"ЛКМ — поставить объект"))

	# ---- BOTTOM STATUS BAR
	var bottom := PanelContainer.new()
	bottom.anchor_top = 1.0
	bottom.anchor_right = 1.0
	bottom.anchor_bottom = 1.0
	bottom.margin_left = 10
	bottom.margin_right = -10
	bottom.margin_top = -46
	bottom.margin_bottom = -10
	bottom.rect_min_size = Vector2(0, 36)
	bottom.mouse_filter = Control.MOUSE_FILTER_STOP
	bottom.add_stylebox_override("panel", Ui.panel_style(Ui.BG, Ui.BORDER, 1, 3))
	root.add_child(bottom)
	var brow := Ui.row(14)
	bottom.add_child(brow)
	var dot := ColorRect.new()
	dot.color = Ui.ACCENT
	dot.rect_min_size = Vector2(8, 8)
	dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	brow.add_child(dot)
	_status = Ui.caption("готов")
	_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	brow.add_child(_status)
	_coords_label = Ui.label("x 0.0   y 0.0   z 0.0", 11, Ui.ACCENT)
	_coords_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	brow.add_child(_coords_label)

	_refresh_load_list()
	_refresh_count()
	_on_tool("box")


func _section(parent: Node, text: String) -> void:
	parent.add_child(Ui.spacer(4))
	var row := Ui.row(8)
	var l := Ui.label(text, 11, Ui.ACCENT)
	l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(l)
	var line := ColorRect.new()
	line.color = Ui.BORDER
	line.rect_min_size = Vector2(0, 1)
	line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(line)
	parent.add_child(row)


func _spin(value: float, minv: float, maxv: float, step: float) -> SpinBox:
	var s := SpinBox.new()
	s.min_value = minv
	s.max_value = maxv
	s.step = step
	s.value = value
	s.rect_min_size = Vector2(0, 30)
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.add_font_override("font", Ui.mono_font(12))
	return s


func _on_tool(tool_id: String) -> void:
	_tool = tool_id
	for item in TOOLS:
		if String(item["id"]) == tool_id:
			var s: Vector3 = item["size"]
			_set_size(s.x, s.y, s.z)
	for item in _tool_buttons:
		var b: Button = item["button"]
		var on := String(item["tool"]) == _tool
		b.text = ("▸ " if on else "  ") + String(b.text).strip_edges().trim_prefix("▸ ").strip_edges()
		b.add_color_override("font_color", Ui.ACCENT if on else Ui.TEXT)
		var st := Ui.panel_style(Ui.ACCENT_SOFT if on else Ui.PANEL,
				Ui.BORDER_HOT if on else Ui.BORDER, 1, 3)
		b.add_stylebox_override("normal", st)
	if _prop_row != null:
		_prop_row.visible = tool_id == "prop"
	_set_status("инструмент: " + tool_id.to_upper())


func _set_size(x: float, y: float, z: float) -> void:
	if _size_x != null: _size_x.value = x
	if _size_y != null: _size_y.value = y
	if _size_z != null: _size_z.value = z


func _current_size() -> Vector3:
	if _size_x == null:
		return Vector3(2, 2, 2)
	return Vector3(float(_size_x.value), float(_size_y.value), float(_size_z.value))


func _on_rot(v: float) -> void:
	_rot_y = v
	if _rot_value != null:
		_rot_value.text = "%d°" % int(v)


func _on_color(c: Color) -> void:
	_color = c
	_set_status("цвет выбран")


func _on_save_pressed() -> void:
	_save_map()


func _on_load_pressed() -> void:
	if _load_ids.empty():
		return
	var i := int(clamp(_load_option.selected, 0, _load_ids.size() - 1))
	_load_map(String(_load_ids[i]))


func _on_test() -> void:
	var id := _save_map()
	if id == "":
		return
	Settings.set_map(id)
	Settings.save_cfg()
	Settings.ui_open = false
	Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)
	get_tree().change_scene(Settings.GAME_SCENE)


func _to_menu() -> void:
	Settings.ui_open = false
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	get_tree().change_scene("res://scenes/Menu.tscn")


func _set_status(text: String) -> void:
	if _status != null:
		_status.text = text


# ================================================================ HOTKEYS

func _input(event: InputEvent) -> void:
	if not (event is InputEventKey):
		return
	var k := event as InputEventKey
	if not k.pressed or k.echo:
		return
	var focus := _ui_root.get_focus_owner() if _ui_root != null else null
	if focus is LineEdit or focus is SpinBox:
		return

	if k.control and k.scancode == KEY_Z:
		_undo_action(); return
	if k.control and k.scancode == KEY_Y:
		_redo_action(); return

	match k.scancode:
		KEY_1: _on_tool("floor")
		KEY_2: _on_tool("box")
		KEY_3: _on_tool("ramp")
		KEY_4: _on_tool("spawn")
		KEY_5: _on_tool("light")
		KEY_6: _on_tool("prop")
		KEY_DELETE: _delete_last()
		KEY_F: _focus_last()
		KEY_ESCAPE: _to_menu()


# ================================================================ HELPERS

func _snap(v: Vector3, step: float) -> Vector3:
	if step <= 0.0:
		return v
	return Vector3(round(v.x / step) * step, round(v.y / step) * step,
			round(v.z / step) * step)


func _v3(v) -> Vector3:
	if v is Vector3: return v
	if v is Array and v.size() >= 3:
		return Vector3(float(v[0]), float(v[1]), float(v[2]))
	return Vector3.ZERO


func _col(v, def: Color) -> Color:
	if v is Color: return v
	if v is Array and v.size() >= 3:
		return Color(float(v[0]), float(v[1]), float(v[2]),
				float(v[3]) if v.size() >= 4 else 1.0)
	return def


func _a3(v: Vector3) -> Array:
	return [v.x, v.y, v.z]


func _a4(c: Color) -> Array:
	return [c.r, c.g, c.b, c.a]
