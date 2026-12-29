extends SceneTree
## Admit the wet pass only from the original seat, with matched lightning and depth masks.
const SIZE := Vector2i(1030, 3840)
const POSES := [1.25, 2.59, 3.72]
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
		printerr("Invalid Bridge Mist capture: ", tag)
		return false
	count += 1
	return true

func run() -> void:
	out = OS.get_environment("RAINLIGHT_BRIDGE_MIST_OUT")
	if out.is_empty() or DirAccess.dir_exists_absolute(out) or DisplayServer.get_name() == "headless" or DirAccess.make_dir_recursive_absolute(out) != OK:
		quit(2)
		return
	root.content_scale_size = SIZE
	var room = (load("res://main.tscn") as PackedScene).instantiate()
	root.add_child(room)
	var air: ShaderMaterial = room.forest.air_material
	var river := room.find_child("RiverSurface", true, false) as MeshInstance3D
	var apron: MeshInstance3D = room.gorge.apron
	if not room.startup_error.is_empty() or air == null or river == null or apron == null or room.gorge.water == null or not room.camera.current:
		quit(3)
		return
	room.capture_active = true
	room.set_process(false)
	room.day_cycle = false
	room.wind_clock = 2.59
	room._set_look("golden-hour")
	room.apply_visual_state()
	root.grab_focus()
	var has_tail := OS.has_environment("RAINLIGHT_BRIDGE_MIST_CANDIDATE")
	var found_tail := false
	for uniform_info in air.shader.get_shader_uniform_list():
		found_tail = found_tail or uniform_info.name == "bridge_tail_enabled"
	if found_tail != has_tail:
		printerr("Bridge-tail uniform disagrees with selected runtime")
		quit(4)
		return
	for frame in 24:
		await RenderingServer.frame_post_draw
	var expected := (4 if has_tail else 2) * POSES.size() + 2
	var cases: Array[Dictionary] = []
	for pose: float in POSES:
		room.wind_clock = pose
		room._set_look("thunderstorm")
		room.apply_visual_state()
		var tag := "storm-%.2f" % pose
		for variant: String in (["on", "off", "restored", "bare"] if has_tail else ["on", "bare"]):
			if has_tail:
				air.set_shader_parameter("bridge_tail_enabled", variant != "off")
			room.forest.composite.visible = variant != "bare"
			if not await shot(tag + "-" + variant):
				quit(5)
				return
		cases.append({"pose": pose, "flash": air.get_shader_parameter("lightning"),
			"rain": air.get_shader_parameter("rain_amount"), "camera": room._camera_signature(),
			"water_clock": room.gorge.water.get_shader_parameter("river_clock"),
			"air_clock": air.get_shader_parameter("nature_clock")})
	var white := StandardMaterial3D.new()
	white.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	white.cull_mode = BaseMaterial3D.CULL_DISABLED
	white.disable_fog = true
	river.material_override = white
	apron.material_override = white
	if not await shot("water-white"):
		quit(5)
		return
	white.albedo_color = Color.BLACK
	if not await shot("water-black") or count != expected:
		quit(5)
		return
	var receipt := FileAccess.open(out.path_join("witness.json"), FileAccess.WRITE)
	if receipt == null:
		quit(6)
		return
	receipt.store_line(JSON.stringify({"count": count, "cases": cases}))
	receipt.close()
	print("BRIDGE_MIST_WITNESS_OK ", count)
	quit()
