extends SceneTree
## Native rain/snow reach ablation with opaque depth, matched clocks and exact restores.
const ROOM = preload("res://main.tscn")
const DEPTH = preload("res://tests/rain_reach_depth.gdshader")
const SIZE := Vector2i(1030,3840)
const LOOKS := ["day", "golden-hour", "overcast", "light-rain", "rain", "thunderstorm", "light-snow", "heavy-snow", "blizzard"]
var out: String
var count := 0

func _initialize() -> void:
	call_deferred("run")

func shot(tag: String) -> bool:
	for frame in 8:
		await process_frame
	RenderingServer.force_draw(false)
	var pic := root.get_texture().get_image()
	if pic == null or pic.get_size() != SIZE or pic.save_png(out.path_join(tag + ".png")) != OK:
		printerr("Invalid Rain Reach capture: ", tag)
		return false
	count += 1
	return true

func run() -> void:
	out = OS.get_environment("RAIN_REACH_OUT")
	if out.is_empty() or DisplayServer.get_name() == "headless" or DirAccess.make_dir_recursive_absolute(out) != OK:
		quit(2)
		return
	root.content_scale_size = SIZE
	var room = ROOM.instantiate()
	root.add_child(room)
	var air: ShaderMaterial = room.forest.air_material
	var composite: MeshInstance3D = room.forest.composite
	if not room.startup_error.is_empty() or air == null or composite == null or room.gorge.water == null:
		printerr(room.startup_error)
		quit(3)
		return
	room.capture_active = true
	room.set_process(false)
	room.wind_clock = 2.59
	room._set_look("golden-hour")
	room.apply_visual_state()
	for i in 10:
		await process_frame
	RenderingServer.force_draw(false)
	var ok := true
	for look: String in LOOKS:
		room._set_look(look)
		room.apply_visual_state()
		air.set_shader_parameter("rain_reach_enabled", true)
		ok = (await shot(look + "-on")) and ok
		air.set_shader_parameter("rain_reach_enabled", false)
		ok = (await shot(look + "-off")) and ok
		air.set_shader_parameter("rain_reach_enabled", true)
		if look not in ["day", "golden-hour", "overcast"]:
			ok = (await shot(look + "-restore")) and ok
	room._set_look("light-rain")
	room.apply_visual_state()
	# Same endpoint and water clocks; change only the published air clock.
	var initial: float = air.get_shader_parameter("nature_clock")
	air.set_shader_parameter("nature_clock", initial + 115.0)
	ok = (await shot("moved-on")) and ok
	air.set_shader_parameter("rain_reach_enabled", false)
	ok = (await shot("moved-off")) and ok
	air.set_shader_parameter("nature_clock", initial)
	air.set_shader_parameter("rain_reach_enabled", true)
	ok = (await shot("clock-restore")) and ok
	air.set_shader_parameter("atmosphere_enabled", false)
	ok = (await shot("air-off-yes")) and ok
	air.set_shader_parameter("rain_reach_enabled", false)
	ok = (await shot("air-off-no")) and ok
	air.set_shader_parameter("atmosphere_enabled", true)
	air.set_shader_parameter("rain_reach_enabled", true)
	var witness := ShaderMaterial.new()
	witness.shader = DEPTH
	witness.render_priority = air.render_priority
	composite.material_override = witness
	witness.set_shader_parameter("white", true)
	ok = (await shot("reach-white")) and ok
	witness.set_shader_parameter("white", false)
	ok = (await shot("reach-black")) and ok
	composite.material_override = air
	ok = (await shot("material-restore")) and ok
	if ok and count == 32:
		print("RAIN_REACH_NATIVE_OK 32")
	quit(0 if ok and count == 32 else 4)
