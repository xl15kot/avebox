extends Spatial
# Game world controller.
#
# Owns the shared Game.tscn layout: a Viewport renders the 3D scene, a
# TextureRect presents it, and a full-screen shader pass grades the image.
# MapBuilder constructs the selected map at runtime. This node also owns props,
# targets, remote players, build save/load and the small API the UI and console
# use.

const PLAYER_SCENE := preload("res://scenes/Player.tscn")
const PROP_SCRIPT := preload("res://scripts/game/Prop.gd")
const TARGET_SCRIPT := preload("res://scripts/game/Target.gd")
const CUSTOM_MAP := preload("res://scripts/game/CustomMap.gd")
const MAP_BUILDER := preload("res://scripts/game/MapBuilder.gd")

const MAX_PROPS := 250
const PROP_KILL_Y := -60.0
const BUILD_DIR := "user://builds"
const BUILD_PATH := "user://builds/build.json"

onready var game_view: TextureRect = $GameView
onready var world_env: WorldEnvironment = get_node_or_null("WorldEnvironment")
onready var sun: DirectionalLight = get_node_or_null("DirectionalLight")
var game: Viewport = null
onready var postfx_rect: ColorRect = get_node_or_null("PostFX/ColorRect")
onready var hud: CanvasLayer = get_node_or_null("Hud")
onready var pause_menu: CanvasLayer = get_node_or_null("Pause")
onready var spawn_menu: CanvasLayer = get_node_or_null("SpawnMenu")

var environment: Environment = null
var _player: KinematicBody = null
var _props: Array = []
var _targets: Array = []
var _remotes := {}
var _postfx: ShaderMaterial = null
var _map_root: Spatial = null
var _props_root: Spatial = null
var _spawn: Vector3 = Vector3.ZERO
var _net_state_t := 0.0
var _chat_lines: Array = []
var _tod_base: Dictionary = {}
var _tod_tween: Tween = null


func _ready() -> void:
	Settings.game_node = self
	Settings.ui_open = false
	get_tree().paused = false

	_spawn = Settings.map_spawn()
	_create_viewport()
	_setup_environment()
	_setup_postfx()

	_props_root = Spatial.new()
	_props_root.name = "Props"
	game.add_child(_props_root)

	_build_map()
	refresh_render_scale()
	_spawn_player()
	_spawn_decor()
	_spawn_targets()
	_setup_reflections()

	Net.connect("roster_changed", self, "_on_roster")
	Net.connect("chat_message", self, "_on_chat")
	Net.connect("target_hit", self, "_on_target_hit")
	Net.connect("kicked", self, "_on_kicked")
	if not Settings.is_connected("changed", self, "_on_settings_changed"):
		Settings.connect("changed", self, "_on_settings_changed")
	_on_roster(Net.roster())
	if Net.is_online():
		Net.request_register()

	apply_quality()
	apply_fog()
	apply_time_of_day()
	Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)
	Log.game("world ready: %s" % Settings.map_id())


func _on_settings_changed() -> void:
	if not is_inside_tree():
		return
	refresh_render_scale()
	if postfx_rect != null:
		Settings.apply_postfx(postfx_rect)
	Settings.apply_environment(environment)
	if sun != null:
		Settings.apply_light(sun)


func _exit_tree() -> void:
	if Settings.is_connected("changed", self, "_on_settings_changed"):
		Settings.disconnect("changed", self, "_on_settings_changed")
	Settings.game_node = null
	Settings.ui_open = false


# ---------------------------------------------------------------- setup

func _create_viewport() -> void:
	# A Viewport authored inside a .tscn can fail to render its 3D world on
	# some GLES3 drivers, so it is created at runtime: that path is reliable
	# and keeps the scene file small.
	game = Viewport.new()
	game.name = "Game"
	game.own_world = true
	game.usage = Viewport.USAGE_3D
	game.render_target_update_mode = Viewport.UPDATE_ALWAYS
	game.render_target_v_flip = true
	game.msaa = Settings.msaa_level()
	game.shadow_atlas_size = 2048
	var root_vp := get_viewport()
	var win: Vector2 = root_vp.size if root_vp != null else OS.window_size
	game.size = Vector2(max(320, int(win.x)), max(180, int(win.y)))
	add_child(game)
	if root_vp != null and not root_vp.is_connected("size_changed", self, "refresh_render_scale"):
		root_vp.connect("size_changed", self, "refresh_render_scale")
	if world_env != null:
		world_env.get_parent().remove_child(world_env)
		game.add_child(world_env)
	if sun != null:
		sun.get_parent().remove_child(sun)
		game.add_child(sun)


func _setup_environment() -> void:
	if world_env == null:
		return
	environment = world_env.environment
	if environment == null:
		environment = load("res://default_env.tres")
		world_env.environment = environment
	environment = environment.duplicate(true)
	world_env.environment = environment

	var light: Dictionary = MAP_BUILDER.light_setup(Settings.map_id())
	_tod_base = light.duplicate()
	if sun != null:
		sun.light_color = light["sun_color"]
		sun.light_energy = float(light["sun_energy"])
		sun.rotation = light["sun_rotation"]
	var sky = environment.background_sky
	if sky is ProceduralSky:
		sky.sky_top_color = light["sky_zenith"]
		sky.sky_horizon_color = light["sky_horizon"]
		sky.ground_bottom_color = light["sky_ground"]
		sky.ground_horizon_color = light["sky_horizon"]
		sky.sun_color = light["sun_shader"]
		sky.sun_energy = 0.8
	environment.ambient_light_color = light["ambient"]
	environment.ambient_light_energy = float(light["ambient_energy"])


func _setup_postfx() -> void:
	if postfx_rect == null:
		return
	_postfx = postfx_rect.material as ShaderMaterial
	if _postfx != null:
		_postfx.set_shader_param("scene_tex", game.get_texture())
	if game_view != null:
		game_view.texture = game.get_texture()


func _build_map() -> void:
	var def := Settings.map_def()
	_map_root = Spatial.new()
	_map_root.name = "MapGeometry"
	game.add_child(_map_root)

	if bool(def.get("custom", false)):
		var data: Dictionary = CUSTOM_MAP.build(self, _map_root,
				Settings.custom_map_objects(Settings.map_id()))
		_spawn = data.get("spawn", Settings.map_spawn())
		return

	var scene_path: String = Settings.external_map_scene(Settings.map_id())
	if scene_path == "":
		scene_path = String(def.get("scene", ""))
	if scene_path != "" and (ResourceLoader.exists(scene_path) or File.new().file_exists(scene_path)):
		var packed = load(scene_path)
		if packed is PackedScene:
			var inst: Spatial = (packed as PackedScene).instance()
			inst.name = "MapScene"
			_map_root.add_child(inst)
			_convert_bottles(inst)
			_tune_baked_snow(inst)
			_spawn = _scene_spawn(inst)
			Log.game("map scene loaded: " + scene_path)
			return
	Log.warn("WORLD", "map scene missing, falling back to builder: " + scene_path)
	var data2: Dictionary = MAP_BUILDER.build(self, Settings.map_id(), _map_root)
	_spawn = data2.get("spawn", Settings.map_spawn())


# External map scenes may ship a Spawn / PlayerSpawn marker. It overrides the
# generic 0,2,0 fallback so mappers can place the player without extra metadata.
func _scene_spawn(scene: Node) -> Vector3:
	var marker = _find_spawn_node(scene)
	if marker is Spatial:
		return (marker as Spatial).global_transform.origin
	return Settings.map_spawn()


func _find_spawn_node(n: Node):
	for c in n.get_children():
		var lname := String(c.name).to_lower().replace("_", "").replace(" ", "")
		if c is Spatial and (lname == "spawn" or lname == "spawnpoint" \
				or lname == "playerspawn" or lname == "playerstart"):
			return c
		var found = _find_spawn_node(c)
		if found != null:
			return found
	return null


func _setup_reflections() -> void:
	var center := Vector3(0, 8, 0)
	var span := Vector3(90, 42, 90)
	if Settings.map_id() == "logovo" or Settings.map_id() == "logovo_winter":
		span = Vector3(70, 32, 70)
	Settings.ensure_reflection_probe(game, center, span)


func _convert_bottles(n: Node) -> void:
	var bottles: Array = []
	var meshes: Array = []
	_collect_tagged(n, "Bottle", bottles)
	if bottles.empty():
		return
	var def := find_prop_def("bottle").duplicate()
	if def.empty():
		return
	var idx := 0
	for mi in bottles:
		if not (mi is MeshInstance) or mi.mesh == null:
			continue
		var sc: float = mi.global_transform.basis.xform(Vector3(1, 0, 0)).length()
		if sc <= 0.0001:
			sc = 1.0
		var a: AABB = mi.global_transform.xform(mi.mesh.get_aabb())
		var d: Dictionary = def.duplicate()
		d["mesh"] = mi.mesh
		d["mesh_scale"] = sc
		d["col_size"] = Vector3(a.size.x * 0.45, a.size.y, a.size.z * 0.45)
		var p = spawn_prop_def(d, Vector3.ZERO, true, "MapBottle%d" % idx, 0, false)
		if p == null:
			break
		idx += 1
		p.translation = Vector3(a.position.x + a.size.x * 0.5,
				a.position.y + float(p.half_height()) + 0.01,
				a.position.z + a.size.z * 0.5)
		p.sleeping = true
		mi.queue_free()
	Log.info("WORLD", "map bottles -> %d props" % idx)


func _collect_tagged(n: Node, prefix: String, out: Array) -> void:
	if n is MeshInstance and n.mesh != null and String(n.name).begins_with(prefix):
		out.append(n)
	for c in n.get_children():
		_collect_tagged(c, prefix, out)


func _tune_baked_snow(n: Node) -> void:
	var p = n.get_node_or_null("Snow")
	if p is CPUParticles:
		_apply_snow_settings(p as CPUParticles)


func _apply_snow_settings(p: CPUParticles) -> void:
	# Baked winter maps carry a CPU snow emitter. Keep it small, dim and
	# spread over the whole play area instead of a bright column in the middle.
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
	if p.mesh is QuadMesh:
		var q := p.mesh as QuadMesh
		q.size = Vector2(1, 1)
		if q.material is SpatialMaterial:
			var m := q.material as SpatialMaterial
			m.albedo_color = Color(0.78, 0.85, 0.96, 0.55)
			m.emission_enabled = false
	Log.info("WORLD", "snow tuned")


func _spawn_player() -> void:
	if _player != null:
		return
	_player = PLAYER_SCENE.instance()
	_player.name = "Player"
	game.add_child(_player)
	var p := _spawn
	var from := p + Vector3(0, 12, 0)
	var to := p - Vector3(0, 30, 0)
	var hit := get_world().direct_space_state.intersect_ray(from, to, [])
	if not hit.empty():
		p = hit["position"] + Vector3(0, 0.05, 0)
	_player.global_transform.origin = p
	_player.nickname = Settings.player_nick()
	Log.game("spawn at %.2f %.2f %.2f" % [p.x, p.y, p.z])


func _spawn_decor() -> void:
	if Settings.map_id() != "sandbox":
		return
	var defs := ["crate", "crate", "barrel", "cube", "plank"]
	for i in range(defs.size()):
		var def := find_prop_def(String(defs[i]))
		if def.empty():
			continue
		var ang := float(i) * 1.3
		var pos := Vector3(cos(ang) * 9.0, 2.0, 6.0 + sin(ang) * 9.0)
		spawn_prop_def(def, pos, false)


func _spawn_targets() -> void:
	if Settings.map_id() != "arena" and Settings.map_id() != "sandbox":
		return
	var defs := [
		[Vector3(3.5, 0.55, -6.0), Vector3(1.0, 1.0, 1.0), 30.0],
		[Vector3(-3.5, 0.7, -7.0), Vector3(1.2, 1.2, 1.2), 40.0],
		[Vector3(5.5, 0.85, -11.0), Vector3(1.4, 1.4, 1.4), 55.0],
		[Vector3(-5.5, 0.45, -13.0), Vector3(0.8, 0.8, 0.8), 20.0],
	]
	for i in range(defs.size()):
		var d: Array = defs[i]
		var t := StaticBody.new()
		t.name = "Target%d" % (i + 1)
		t.set_script(TARGET_SCRIPT)
		t.translation = d[0]
		var mi := MeshInstance.new()
		mi.name = "Mesh"
		var cube := CubeMesh.new()
		cube.size = d[1]
		mi.mesh = cube
		t.add_child(mi)
		var cs := CollisionShape.new()
		cs.name = "Shape"
		var box := BoxShape.new()
		box.extents = d[1] * 0.5
		cs.shape = box
		t.add_child(cs)
		t.max_health = float(d[2])
		game.add_child(t)
		_targets.append(t)


# ---------------------------------------------------------------- quality

func refresh_render_scale() -> void:
	var scale := Settings.render_scale()
	var root_vp := get_viewport()
	var win: Vector2 = root_vp.size if root_vp != null else OS.window_size
	var size := Vector2(max(320, int(win.x * scale)), max(180, int(win.y * scale)))
	game.size = size
	game.render_target_update_mode = Viewport.UPDATE_ALWAYS
	if _postfx != null:
		_postfx.set_shader_param("scene_size", size)
		_postfx.set_shader_param("scene_tex", game.get_texture())
	if game_view != null:
		game_view.texture = game.get_texture()
		game_view.rect_min_size = Vector2.ZERO


func apply_quality() -> void:
	refresh_render_scale()
	if game != null:
		game.msaa = Settings.msaa_level()
	if postfx_rect != null:
		Settings.apply_postfx(postfx_rect)
	Settings.apply_environment(environment)
	if sun != null:
		Settings.apply_light(sun)
	_setup_reflections()
	_sun_for_player()
	Log.debug("WORLD", "quality applied")


func apply_fog() -> void:
	Settings.apply_environment(environment)
	var p := player()
	if p != null:
		p.set_draw_distance(Settings.draw_distance())


func _sun_for_player() -> void:
	# Reserved for per-map sun tweaks that need the player position.
	pass


# ---------------------------------------------------------------- time of day

func apply_time_of_day() -> void:
	if environment == null or sun == null:
		return
	if _tod_base.empty():
		_tod_base = MAP_BUILDER.light_setup(Settings.map_id())
	var h := Settings.time_of_day()
	# Phase weights: 0 = night, 1 = full day, plus dawn/dusk accents.
	var day: float = clamp(sin((h - 6.0) / 12.0 * PI), 0.0, 1.0)
	var night: float = clamp(1.0 - day * 2.1, 0.0, 1.0)
	var dusk: float = clamp(1.0 - abs(h - 18.3) / 2.6, 0.0, 1.0)
	var dawn: float = clamp(1.0 - abs(h - 5.9) / 2.2, 0.0, 1.0)

	var base_sun: Color = _tod_base.get("sun_color", Color(1, 1, 1))
	var sun_col: Color = base_sun.linear_interpolate(Color(1.0, 0.58, 0.28), dusk * 0.92)
	sun_col = sun_col.linear_interpolate(Color(1.0, 0.74, 0.52), dawn * 0.65)
	sun_col = sun_col.linear_interpolate(Color(0.46, 0.58, 0.92), night)
	sun.light_color = sun_col
	sun.light_energy = lerp(0.04, float(_tod_base.get("sun_energy", 1.0)) * 1.10, day) + dusk * 0.20

	# Sun path: rises in the east, peaks at noon, sets in the west.
	var t: float = clamp((h - 6.0) / 12.0, 0.0, 1.0)
	var elev: float = sin(t * PI) * 62.0
	if h < 6.0 or h > 18.0:
		elev = -28.0
	var yaw: float = lerp(-100.0, 100.0, t)
	sun.rotation_degrees = Vector3(-elev, yaw, 0.0)

	var amb: Color = _tod_base.get("ambient", Color(0.7, 0.7, 0.7))
	amb = amb.linear_interpolate(Color(0.10, 0.13, 0.22), night * 0.9)
	amb = amb.linear_interpolate(Color(0.62, 0.40, 0.30), dusk * 0.35)
	environment.ambient_light_color = amb
	environment.ambient_light_energy = lerp(
			0.18, float(_tod_base.get("ambient_energy", 0.7)), day)

	var sky = environment.background_sky
	if sky is ProceduralSky:
		var top: Color = _tod_base.get("sky_zenith", Color(0.1, 0.2, 0.4))
		var hor: Color = _tod_base.get("sky_horizon", Color(0.7, 0.8, 0.9))
		top = top.linear_interpolate(Color(0.015, 0.02, 0.055), night)
		hor = hor.linear_interpolate(Color(0.06, 0.08, 0.15), night)
		hor = hor.linear_interpolate(Color(0.72, 0.32, 0.16), dusk * 0.85)
		hor = hor.linear_interpolate(Color(0.80, 0.46, 0.30), dawn * 0.7)
		sky.sky_top_color = top
		sky.sky_horizon_color = hor
		sky.ground_bottom_color = _tod_base.get("sky_ground", Color(0.1, 0.1, 0.1)).linear_interpolate(
				Color(0.01, 0.012, 0.02), night)
		sky.ground_horizon_color = hor
		sky.sun_color = sun_col
		sky.sun_energy = 0.8 * day

	# Fog gets denser and darker at night; the shader tint lets the map palette
	# survive while the world still reads as night.
	Settings.data["tod_fog_darken"] = night * 0.78 + dusk * 0.12
	var base_fog_dist := Settings.map_fog_dist()
	Settings.data["fog_dist"] = lerp(base_fog_dist, base_fog_dist * 0.6, night)
	Settings.apply_environment(environment)
	if postfx_rect != null:
		Settings.apply_postfx(postfx_rect)


func tween_time_of_day(target: float, seconds: float) -> void:
	if _tod_tween != null and is_instance_valid(_tod_tween):
		_tod_tween.stop_all()
		_tod_tween.queue_free()
	_tod_tween = Tween.new()
	_tod_tween.name = "TimeTween"
	add_child(_tod_tween)
	_tod_tween.interpolate_method(self, "_set_time_live", Settings.time_of_day(),
			target, max(0.05, seconds), Tween.TRANS_SINE, Tween.EASE_IN_OUT)
	_tod_tween.start()


func _set_time_live(h: float) -> void:
	Settings.data["time_of_day"] = clamp(h, 0.0, 24.0)
	apply_time_of_day()


# ---------------------------------------------------------------- props

func player() -> KinematicBody:
	return _player


func max_props() -> int:
	return MAX_PROPS


func prop_count() -> int:
	return _props.size()


func find_prop_def(id: String) -> Dictionary:
	return Settings.find_prop_def(id)


func spawn_prop_def(def: Dictionary, pos: Vector3, _snap := false,
		pname := "", owner_id := 0, _glow := true) -> RigidBody:
	if def.empty() or _props.size() >= MAX_PROPS:
		return null
	var p: RigidBody = PROP_SCRIPT.new()
	p.name = pname if pname != "" else "Prop_%s_%d" % [String(def.get("id", "prop")), OS.get_ticks_msec()]
	p.setup(def)
	_props_root.add_child(p)
	p.translation = pos
	p.net_id = "%s_%d_%d" % [String(def.get("id", "prop")), OS.get_ticks_msec(), randi() % 9999]
	p.net_set_owner(owner_id if owner_id != 0 else Net.my_id())
	_props.append(p)
	return p


func spawn_prop(id: String, pos: Vector3, _snap := false) -> RigidBody:
	return spawn_prop_def(find_prop_def(id), pos, _snap)


func spawn_point_in_front() -> Vector3:
	var p := player()
	if p == null:
		return _spawn + Vector3(0, 2, -4)
	if p.has_method("aim_transform"):
		var t: Transform = p.aim_transform()
		return t.origin - t.basis.z * 3.0 + Vector3(0, 0.5, 0)
	return p.global_transform.origin + Vector3(0, 2, -3)


func delete_prop(p: Node) -> void:
	if p == null or not is_instance_valid(p):
		return
	_props.erase(p)
	p.queue_free()
	Log.game("prop deleted")


func duplicate_prop(p: Node) -> void:
	if p == null or not is_instance_valid(p):
		return
	var id := String(p.get("prop_id"))
	var def := find_prop_def(id)
	if def.empty():
		return
	var np := spawn_prop_def(def, p.global_transform.origin + Vector3(0, 0.5, 0), false)
	if np != null:
		np.transform.basis = p.transform.basis


func clear_props() -> void:
	for p in _props:
		if is_instance_valid(p):
			p.queue_free()
	_props.clear()
	Log.game("props cleared")


func freeze_props() -> void:
	for p in _props:
		if is_instance_valid(p) and p.has_method("set_frozen"):
			p.set_frozen(true)


func unfreeze_props() -> void:
	for p in _props:
		if is_instance_valid(p) and p.has_method("set_frozen"):
			p.set_frozen(false)


func _cleanup_props() -> void:
	for i in range(_props.size() - 1, -1, -1):
		var p = _props[i]
		if not is_instance_valid(p):
			_props.remove(i)
			continue
		if p.translation.y < PROP_KILL_Y:
			p.queue_free()
			_props.remove(i)


func save_build() -> bool:
	var d := Directory.new()
	if not d.dir_exists(BUILD_DIR):
		d.make_dir_recursive(BUILD_DIR)
	var out: Array = []
	for p in _props:
		if not is_instance_valid(p):
			continue
		out.append({
			"id": String(p.get("prop_id")),
			"pos": [p.translation.x, p.translation.y, p.translation.z],
			"rot": [p.rotation.x, p.rotation.y, p.rotation.z],
			"frozen": bool(p.get("frozen")),
		})
	var f := File.new()
	if f.open(BUILD_PATH, File.WRITE) != OK:
		return false
	f.store_string(JSON.print({"map": Settings.map_id(), "props": out}, "  "))
	f.close()
	Log.game("build saved: %d props" % out.size())
	return true


func load_build() -> bool:
	var f := File.new()
	if f.open(BUILD_PATH, File.READ) != OK:
		return false
	var parsed := JSON.parse(f.get_as_text())
	f.close()
	if parsed.error != OK or typeof(parsed.result) != TYPE_DICTIONARY:
		return false
	clear_props()
	for e in parsed.result.get("props", []):
		var def := find_prop_def(String(e.get("id", "")))
		if def.empty():
			continue
		var a: Array = e.get("pos", [0, 0, 0])
		var p := spawn_prop_def(def, Vector3(a[0], a[1], a[2]), false)
		if p == null:
			continue
		var r: Array = e.get("rot", [0, 0, 0])
		p.rotation = Vector3(r[0], r[1], r[2])
		if bool(e.get("frozen", false)):
			p.set_frozen(true)
	Log.game("build loaded")
	return true


func _physics_process(_delta: float) -> void:
	_cleanup_props()


# ---------------------------------------------------------------- networking

func _on_roster(ids: Array) -> void:
	if not Net.is_online():
		for k in _remotes.keys():
			var n = _remotes[k]
			if is_instance_valid(n):
				n.queue_free()
		_remotes.clear()
		return
	var my := Net.my_id()
	for id in ids:
		if int(id) == my:
			continue
		if not _remotes.has(int(id)):
			_spawn_remote(int(id))
		else:
			var n = _remotes[int(id)]
			if is_instance_valid(n) and n.has_method("set_nickname"):
				n.set_nickname(Net.nick_of(int(id)))
			if is_instance_valid(n) and n.has_method("set_skin"):
				var sid := Net.skin_of(int(id))
				var tex := Net.skin_texture_of(int(id))
				# Custom skins keep the same id while the PNG changes, so compare
				# the transmitted bytes as well instead of rebuilding every
				# roster broadcast.
				if String(n.skin_id) != sid or (sid == "skin" and n.get("_skin_bytes") != tex):
					n.set_skin(sid, tex)
	for id in _remotes.keys():
		if not ids.has(int(id)):
			var n = _remotes[id]
			_remotes.erase(id)
			if is_instance_valid(n):
				n.queue_free()


func _spawn_remote(id: int) -> void:
	var p: KinematicBody = PLAYER_SCENE.instance()
	p.name = "Remote%d" % id
	p.is_remote = true
	p.peer_id = id
	p.nickname = Net.nick_of(id)
	p.prepare_skin(Net.skin_of(id), Net.skin_texture_of(id))
	var ang := float(id) * 1.9
	var pos := _spawn + Vector3(cos(ang), 0, sin(ang)) * 2.5
	var from := pos + Vector3(0, 20, 0)
	var hit := get_world().direct_space_state.intersect_ray(from, pos - Vector3(0, 20, 0), [])
	if not hit.empty():
		pos = hit["position"] + Vector3(0, 0.05, 0)
	p.translation = pos
	game.add_child(p)
	if p.has_method("set_nickname"):
		p.set_nickname(Net.nick_of(id))
	_remotes[id] = p
	Log.net("remote %d spawned" % id)


func phone_players() -> Array:
	var out: Array = []
	if _player != null and is_instance_valid(_player):
		out.append({"name": _player.display_name(), "hp": _player.health_points(), "local": true})
	for id in _remotes.keys():
		var n = _remotes[id]
		if is_instance_valid(n):
			out.append({"name": n.display_name(), "hp": n.health_points(), "local": false})
	return out


func chat_send(text: String) -> void:
	var t := text.strip_edges()
	if t == "":
		return
	if Net.is_online():
		Net.send_chat(t)
	else:
		Net._note_chat(Settings.player_nick(), t)
		_chat_lines.append("%s: %s" % [Settings.player_nick(), t])
		Log.game("[chat] " + t)
		if hud != null and hud.has_method("chat_line"):
			hud.chat_line(Settings.player_nick(), t)


func chat_log() -> Array:
	return Net.chat_log


func _on_chat(nick: String, text: String) -> void:
	_chat_lines.append("%s: %s" % [nick, text])
	if hud != null and hud.has_method("chat_line"):
		hud.chat_line(nick, text)


func _on_target_hit(tname: String, dmg: float) -> void:
	var t := game.get_node_or_null(tname)
	if t != null and t.has_method("take_damage"):
		t.take_damage(dmg)


func _on_kicked(reason: String) -> void:
	Log.warn("NET", "kicked: " + reason)
	if hud != null and hud.has_method("toast"):
		hud.toast("Кикнут: " + reason)
	Net.disconnect_peer()
	change_to_menu()


func send_state(pos: Vector3, yaw: float, pitch: float, vel: Vector3,
		flags: int, weapon: int, nick: String, hp: float) -> void:
	if not Net.is_online() or not Net.has_peers():
		return
	rpc_unreliable("_rpc_state", Net.my_id(), pos, yaw, pitch, vel, flags, weapon, nick, hp)


func send_shot(from: Vector3, ends: Array, w: int) -> void:
	if not Net.is_online() or not Net.has_peers():
		return
	rpc_unreliable("_rpc_shot", Net.my_id(), from, ends, w)


func send_projectile(pos: Vector3, dir: Vector3, blast: float, radius: float) -> void:
	if not Net.is_online() or not Net.has_peers():
		return
	rpc("_rpc_projectile", Net.my_id(), pos, dir, blast, radius)


func send_damage(target_id: int, amount: float) -> void:
	if not Net.is_online():
		return
	rpc_id(target_id, "_rpc_damage", amount)


remote func _rpc_damage(amount: float) -> void:
	if _player != null and is_instance_valid(_player):
		_player.take_damage(amount)


remote func _rpc_state(sender: int, pos: Vector3, yaw: float, pitch: float,
		vel: Vector3, flags: int, weapon: int, nick: String, hp: float) -> void:
	var n = _remotes.get(sender, null)
	if n != null and is_instance_valid(n):
		n.apply_net_state(pos, yaw, pitch, vel, flags, weapon, nick, hp)


remote func _rpc_shot(sender: int, from: Vector3, ends: Array, w: int) -> void:
	var n = _remotes.get(sender, null)
	if n != null and is_instance_valid(n):
		n.apply_net_shot(from, ends, w)


remote func _rpc_projectile(sender: int, pos: Vector3, dir: Vector3, blast: float, radius: float) -> void:
	var n = _remotes.get(sender, null)
	if n != null and is_instance_valid(n):
		n.apply_net_projectile(pos, dir, blast, radius)


# ---------------------------------------------------------------- console / scene

func change_to_menu() -> void:
	Settings.ui_open = false
	get_tree().paused = false
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	get_tree().change_scene("res://scenes/Menu.tscn")


func _input(event: InputEvent) -> void:
	# Nodes inside a nested Viewport do not receive OS input directly, so the
	# root-level world forwards every event into the game viewport. This keeps
	# mouse look, weapon keys and phone text input working while the 3D scene
	# renders into its own render target.
	if game != null and is_instance_valid(game):
		game.input(event)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		if pause_menu != null and pause_menu.has_method("toggle"):
			pause_menu.toggle()
			get_tree().set_input_as_handled()
			return
	if spawn_menu != null and spawn_menu.has_method("handle_event"):
		if spawn_menu.handle_event(event):
			get_tree().set_input_as_handled()
