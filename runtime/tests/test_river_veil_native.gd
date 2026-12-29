extends SceneTree
## Isolate continuous low air in the mounted scene. The diagnostic depth shader replaces the composite only for its matte pair.
const SIZE := Vector2i(1030, 3840)
const DEPTH = preload("res://tests/river_veil_depth.gdshader")
const FEATURE := "river_veil_enabled"
const WET := ["light-rain", "rain", "thunderstorm"]
const LOOKS := ["day", "overcast", "heavy-snow", "blizzard", "night"] + WET
var out: String
var count := 0

func _initialize() -> void:
	call_deferred("run")

func shot(tag: String) -> bool:
	for frame in 8:
		await process_frame
	RenderingServer.force_draw(false)
	var img := root.get_texture().get_image()
	if img == null or img.get_size() != SIZE or img.save_png(out.path_join(tag + ".png")) != OK:
		printerr("Invalid river veil capture: ", tag)
		return false
	count += 1
	return true

func run() -> void:
	out = OS.get_environment("RIVER_VEIL_OUT")
	if out.is_empty() or DisplayServer.get_name() == "headless" or DirAccess.make_dir_recursive_absolute(out) != OK:
		quit(2)
		return
	root.content_scale_size = SIZE
	var room = (load("res://main.tscn") as PackedScene).instantiate()
	root.add_child(room)
	var air: ShaderMaterial = room.forest.air_material
	var composite: MeshInstance3D = room.forest.composite
	if not room.startup_error.is_empty() or air == null or composite == null or room.gorge.water == null:
		quit(3)
		return
	room.capture_active = true
	room.set_process(false)
	room.wind_clock = 2.59
	room._set_look("golden-hour")
	room.apply_visual_state()
	for frame in 12:
		await process_frame
	RenderingServer.force_draw(false)
	var ok := true
	for look: String in LOOKS:
		room._set_look(look)
		room.apply_visual_state()
		var rain: float = air.get_shader_parameter("rain_amount")
		if (rain > 0.0) != WET.has(look):
			quit(4)
			return
		air.set_shader_parameter(FEATURE, true)
		ok = (await shot(look + "-on")) and ok
		air.set_shader_parameter(FEATURE, false)
		ok = (await shot(look + "-off")) and ok
		air.set_shader_parameter(FEATURE, true)
		if WET.has(look):
			ok = (await shot(look + "-restored")) and ok
	# Disabling the opaque endpoint branch must not alter sky lightning or water.
	air.set_shader_parameter("atmosphere_enabled", false)
	ok = (await shot("air-off-on")) and ok
	air.set_shader_parameter(FEATURE, false)
	ok = (await shot("air-off-off")) and ok
	air.set_shader_parameter("atmosphere_enabled", true)
	air.set_shader_parameter(FEATURE, true)
	var witness := ShaderMaterial.new()
	witness.shader = DEPTH
	witness.render_priority = air.render_priority
	witness.set_shader_parameter("rain_amount", air.get_shader_parameter("rain_amount"))
	composite.material_override = witness
	ok = (await shot("reach-black")) and ok
	witness.set_shader_parameter("white", true)
	ok = (await shot("reach-white")) and ok
	composite.material_override = air
	ok = (await shot("material-restored")) and ok
	if ok and count == 24:
		print("RIVER_VEIL_NATIVE_OK 24")
	quit(0 if ok and count == 24 else 5)
