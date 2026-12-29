extends SceneTree
## In the ordinary scene, isolate new water and mist independently.
const Room = preload("res://main.tscn")
const CHANNEL = "res://assets/shore/channel-reflection.png"

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var out := OS.get_environment("CHANNEL_CONTROL_OUT")
	if out.is_empty() or DisplayServer.get_name() == "headless" or DirAccess.make_dir_recursive_absolute(out) != OK:
		quit(2)
		return
	var room = Room.instantiate()
	root.add_child(room)
	if not room.startup_error.is_empty() or room.gorge.water == null or room.forest.air_material == null:
		printerr(room.startup_error)
		quit(3)
		return
	room.capture_active = true
	room.set_process(false)
	room.wind_clock = 2.59
	var water: ShaderMaterial = room.gorge.water
	var air: ShaderMaterial = room.forest.air_material
	var eye: Vector3 = water.get_shader_parameter("channel_eye")
	if room.camera.global_position.distance_to(eye) > 0.001:
		printerr("Baked eye does not match the imported seated camera")
		quit(4)
		return
	var imported: Texture2D = water.get_shader_parameter("channel_reflection")
	var native := imported.get_image()
	var source := Image.new()
	# This byte oracle is diagnostic only; runtime itself preloads the resource.
	if source.load_png_from_buffer(FileAccess.get_file_as_bytes(CHANNEL)) != OK or native == null or not native.has_mipmaps():
		quit(5)
		return
	native.clear_mipmaps()
	native.convert(Image.FORMAT_RGB8)
	source.convert(Image.FORMAT_RGB8)
	if native.get_size() != Vector2i(320, 768) or native.get_data() != source.get_data():
		printerr("Channel field changed on import")
		quit(6)
		return
	var ok := true
	for look in ["day", "golden-hour", "light-rain", "blizzard", "night"]:
		room._set_look(look)
		room.apply_visual_state()
		ok = await capture(out, look + "-on") and ok
		water.set_shader_parameter("channel_enabled", false)
		ok = await capture(out, look + "-water-off") and ok
		if look == "golden-hour":
			air.set_shader_parameter("channel_mist_enabled", false)
			ok = await capture(out, look + "-both-off") and ok
			air.set_shader_parameter("channel_mist_enabled", true)
		water.set_shader_parameter("channel_enabled", true)
		if look == "golden-hour":
			water.set_shader_parameter("channel_eye", eye + Vector3.RIGHT)
			ok = await capture(out, look + "-outside-eye") and ok
			water.set_shader_parameter("channel_eye", eye)
		air.set_shader_parameter("channel_mist_enabled", false)
		ok = await capture(out, look + "-mist-off") and ok
		air.set_shader_parameter("channel_mist_enabled", true)
		ok = await capture(out, look + "-restored") and ok
	if ok:
		print("RIVER_CHANNEL_CONTROLS_OK")
	quit(0 if ok else 7)

func capture(out: String, label: String) -> bool:
	for settle in 6:
		await process_frame
		RenderingServer.force_draw(false)
	var image := root.get_texture().get_image()
	return image != null and image.get_size() == Vector2i(515, 1920) and image.save_png(out.path_join(label + ".png")) == OK
