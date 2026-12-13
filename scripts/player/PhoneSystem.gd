extends Node
# In-game phone.
#
# The UI is rendered into a 300x600 SubViewport and mapped onto a QuadMesh
# attached to the animated phone model in the player's hand. The phone supports
# a flashlight, a camera that stores real screenshots, a player list, a gallery,
# chat and system info. Music is intentionally unavailable: this build ships
# without any audio assets.

const PHONE_UI := preload("res://scripts/player/PhoneUI.gd")
const SCREEN_SIZE := Vector2(300, 600)
const PHOTO_DIR := "user://photos"

var player: Node = null
var viewport: Viewport = null
var ui: Control = null
var screen: MeshInstance = null
var flashlight: SpotLight = null

var _screen_material: SpatialMaterial = null
var _photo_cache := {}
var _flash_on := false
var _photo_seq := 0


func setup(p: Node) -> void:
	player = p
	name = "PhoneSystem"
	_build_flashlight()
	call_deferred("_build_screen")


func _build_flashlight() -> void:
	if player == null or player.camera == null:
		return
	flashlight = SpotLight.new()
	flashlight.name = "PhoneFlashlight"
	flashlight.spot_range = 28.0
	flashlight.spot_angle = 34.0
	flashlight.light_energy = 3.4
	flashlight.light_color = Color(1.0, 0.96, 0.86)
	flashlight.shadow_enabled = false
	flashlight.visible = false
	flashlight.translation = Vector3(0.0, -0.06, 0.0)
	player.camera.add_child(flashlight)


func _build_screen() -> void:
	if player == null or player.weapons == null:
		return
	var phone_group: Spatial = player.weapons.phone_weapon_node()
	if phone_group == null or not is_instance_valid(phone_group):
		return
	var body := phone_group.get_node_or_null("Phone_body")
	if body == null or not (body is Spatial):
		return

	viewport = Viewport.new()
	viewport.name = "PhoneViewport"
	viewport.size = SCREEN_SIZE
	viewport.usage = Viewport.USAGE_2D
	viewport.render_target_update_mode = Viewport.UPDATE_ALWAYS
	viewport.render_target_v_flip = true
	viewport.transparent_bg = false
	viewport.own_world = false
	add_child(viewport)

	ui = PHONE_UI.new()
	ui.name = "PhoneUI"
	ui.phone = self
	ui.rect_size = SCREEN_SIZE
	ui.set_anchors_and_margins_preset(Control.PRESET_WIDE)
	viewport.add_child(ui)

	_screen_material = SpatialMaterial.new()
	_screen_material.flags_unshaded = true
	_screen_material.flags_no_depth_test = true
	_screen_material.albedo_color = Color(1, 1, 1)
	_screen_material.albedo_texture = viewport.get_texture()
	_screen_material.params_cull_mode = SpatialMaterial.CULL_DISABLED

	screen = MeshInstance.new()
	screen.name = "PhoneDisplay"
	var quad := QuadMesh.new()
	quad.size = Vector2(0.0636, 0.1292)
	screen.mesh = quad
	screen.material_override = _screen_material
	screen.cast_shadow = GeometryInstance.SHADOW_CASTING_SETTING_OFF
	screen.translation = Vector3(0.0, 0.0, 0.0054)
	body.add_child(screen)
	Log.info("PHONE", "screen attached to phone model")


func tick(delta: float) -> void:
	if ui == null or player == null:
		return
	var c: Vector2 = player.phone_cursor
	ui.cursor = Vector2(c.x * SCREEN_SIZE.x, c.y * SCREEN_SIZE.y)
	ui.visible_hint = player.weapons != null and player.weapons.is_phone()


# ---------------------------------------------------------------- flashlight

func flashlight_on() -> bool:
	return _flash_on


func toggle_flashlight(value = null) -> void:
	if value != null:
		_flash_on = bool(value)
	else:
		_flash_on = not _flash_on
	if flashlight != null:
		flashlight.visible = _flash_on
	Log.game("flashlight: " + ("ON" if _flash_on else "OFF"))


# ---------------------------------------------------------------- photos

func take_photo() -> String:
	if player == null:
		return ""
	var vp: Viewport = player.get_viewport()
	if vp == null:
		return ""
	var img: Image = vp.get_texture().get_data()
	if img == null:
		return ""
	img.flip_y()
	var d := Directory.new()
	if not d.dir_exists(PHOTO_DIR):
		d.make_dir_recursive(PHOTO_DIR)
	var stamp := OS.get_unix_time()
	_photo_seq += 1
	var path := "%s/shot_%d_%d.png" % [PHOTO_DIR, stamp, _photo_seq]
	if img.save_png(path) != OK:
		Log.warn("PHONE", "cannot save photo " + path)
		return ""
	_photo_cache.erase(path)
	Log.game("photo saved: " + path)
	return path


func photo_paths() -> Array:
	var out: Array = []
	var d := Directory.new()
	if d.open(PHOTO_DIR) != OK:
		return out
	d.list_dir_begin(true, true)
	var f := d.get_next()
	while f != "":
		if f.ends_with(".png"):
			out.append(PHOTO_DIR + "/" + f)
		f = d.get_next()
	d.list_dir_end()
	out.sort()
	return out


func photo_texture(path: String) -> Texture:
	if _photo_cache.has(path):
		return _photo_cache[path]
	var img := Image.new()
	if img.load(path) != OK:
		return null
	var tex := ImageTexture.new()
	tex.create_from_image(img, Texture.FLAG_FILTER)
	_photo_cache[path] = tex
	return tex


# ---------------------------------------------------------------- system data

func players() -> Array:
	var world: Node = player.world()
	if world != null and world.has_method("phone_players"):
		return world.phone_players()
	return [{
		"name": player.display_name(),
		"hp": player.health,
		"local": true,
	}]


func send_chat(text: String) -> void:
	var sc: Node = player.get_tree().current_scene
	if sc != null and sc.has_method("chat_send"):
		sc.chat_send(text)
	else:
		Net.send_chat(text)


func chat_log() -> Array:
	return Net.chat_log


func stats() -> Dictionary:
	var o: Vector3 = player.global_transform.origin
	var tm := OS.get_datetime()
	return {
		"time": "%02d:%02d" % [int(tm["hour"]), int(tm["minute"])],
		"nick": player.display_name(),
		"fps": Engine.get_frames_per_second(),
		"ping": 0,
		"online": Net.is_online(),
		"pos": "%.1f %.1f %.1f" % [o.x, o.y, o.z],
		"weapon": player.weapons.name_text() if player.weapons != null else "-",
	}


# Music is deliberately omitted in this build (no audio assets).
func music_tracks() -> Array:
	return []


func music_current() -> int:
	return -1


func music_play(_i: int) -> void:
	pass


func music_stop() -> void:
	pass
