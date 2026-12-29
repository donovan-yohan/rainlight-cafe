extends SceneTree
## Compare the low-channel correction with the same water, camera and weather clock.
const ROOM = preload("res://main.tscn")
const DEPTH = preload("res://tests/rain_reach_depth.gdshader")
const SIZE := Vector2i(1030, 3840)
var out: String
var count := 0

func _initialize() -> void:
	call_deferred("run")

func shot(tag: String) -> bool:
	for i in 8:
		await process_frame
	RenderingServer.force_draw(false)
	var pic := root.get_texture().get_image()
	if pic == null or pic.get_size() != SIZE or pic.save_png(out.path_join(tag + ".png")) != OK:
		printerr("Invalid Storm Channel capture: ", tag)
		return false
	count += 1
	return true

func run() -> void:
	out = OS.get_environment("STORM_CHANNEL_OUT")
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
	for n in ["day", "light-rain", "rain", "blizzard"]:
		room._set_look(n)
		room.apply_visual_state()
		air.set_shader_parameter("storm_channel_enabled", true)
		ok = (await shot(n + "-on")) and ok
		air.set_shader_parameter("storm_channel_enabled", false)
		ok = (await shot(n + "-off")) and ok
	var pulse := []
	for phase in [1.25, 2.59, 3.72]:
		room.wind_clock = phase
		room._set_look("thunderstorm")
		room.apply_visual_state()
		var flash: float = air.get_shader_parameter("lightning")
		pulse.append(flash)
		var tag := "storm-%.2f" % phase
		air.set_shader_parameter("storm_channel_enabled", true)
		ok = (await shot(tag + "-on")) and ok
		air.set_shader_parameter("storm_channel_enabled", false)
		ok = (await shot(tag + "-off")) and ok
		air.set_shader_parameter("lightning", 0.0)
		ok = (await shot(tag + "-dark-off")) and ok
		air.set_shader_parameter("storm_channel_enabled", true)
		ok = (await shot(tag + "-dark-on")) and ok
		air.set_shader_parameter("lightning", flash)
		ok = (await shot(tag + "-restore")) and ok
	if pulse[0] != 0.0 or pulse[1] < 0.95 or pulse[2] < 0.1 or pulse[2] > 0.4:
		quit(4)
		return
	composite.hide()
	ok = (await shot("air-off-on")) and ok
	air.set_shader_parameter("storm_channel_enabled", false)
	ok = (await shot("air-off-off")) and ok
	var river := room.find_child("RiverSurface", true, false) as MeshInstance3D
	var apron: MeshInstance3D = room.gorge.apron
	if river == null or apron == null:
		quit(5)
		return
	# Transparent particles are excluded from these matte-only captures.
	room.rain.hide()
	var standard := StandardMaterial3D.new()
	standard.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	standard.cull_mode = BaseMaterial3D.CULL_DISABLED
	standard.disable_fog = true
	var saved_river := river.material_override
	var saved_apron := apron.material_override
	river.material_override = standard
	apron.material_override = standard
	standard.albedo_color = Color.WHITE
	ok = (await shot("water-white")) and ok
	standard.albedo_color = Color.BLACK
	ok = (await shot("water-black")) and ok
	river.material_override = saved_river
	apron.material_override = saved_apron
	var witness := ShaderMaterial.new()
	witness.shader = DEPTH
	witness.render_priority = air.render_priority
	composite.material_override = witness
	composite.show()
	witness.set_shader_parameter("white", true)
	ok = (await shot("reach-white")) and ok
	witness.set_shader_parameter("white", false)
	ok = (await shot("reach-black")) and ok
	if ok and count == 29:
		print("STORM_CHANNEL_NATIVE_OK 29 pulses=", pulse)
	quit(0 if ok and count == 29 else 6)
