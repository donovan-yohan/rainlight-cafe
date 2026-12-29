extends SceneTree
## Extra review camera for the real imported architecture, never the seated capture.
const Room = preload("res://main.tscn")

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var out := OS.get_environment("LANDING_SIDE_OUT")
	if out.is_empty() or DisplayServer.get_name() == "headless" or DirAccess.make_dir_recursive_absolute(out) != OK:
		quit(2)
		return
	var room = Room.instantiate()
	root.add_child(room)
	var house := room.find_child("OppositeCliffHouse_07", true, false) as MeshInstance3D
	if house == null or not room.startup_error.is_empty() or room.gorge.landing_stone.size() != 3:
		printerr(room.startup_error)
		quit(3)
		return
	room.capture_active = true
	room.set_process(false)
	room.wind_clock = 2.59
	root.content_scale_size = Vector2i(1080, 820)
	root.size = Vector2i(810, 615)
	var center := house.to_global(house.get_aabb().get_center())
	var target := center + Vector3(-1.7, -4.2, -5.2)
	var camera := Camera3D.new()
	room.add_child(camera)
	camera.fov = 41.0
	camera.far = 2000.0
	camera.global_position = target + Vector3(-29.0, 7.2, -9.5)
	camera.look_at(target)
	camera.make_current()
	var ok := true
	for look in ["day", "heavy-snow"]:
		room._set_look(look)
		room.apply_visual_state()
		ok = await capture(camera, out.path_join(look + "-side.png")) and ok
	# Isolate only the added uphill bedrock. Leave snow on roof, masonry,
	# paving, legacy cliff, and every atmospheric effect unchanged.
	var snow_values: Array[float] = []
	for m: ShaderMaterial in room.gorge.landing_stone:
		var cover := float(m.get_shader_parameter("snow_cover"))
		if cover <= 0.0:
			quit(5)
			return
		snow_values.append(cover)
		m.set_shader_parameter("snow_cover", 0.0)
	ok = await capture(camera, out.path_join("heavy-snow-rock-off.png")) and ok
	for i in snow_values.size():
		room.gorge.landing_stone[i].set_shader_parameter("snow_cover", snow_values[i])
	ok = await capture(camera, out.path_join("heavy-snow-rock-restored.png")) and ok
	if ok:
		print("LANDING_SIDE_CAPTURE_OK ", target)
	quit(0 if ok else 4)

func capture(camera: Camera3D, path: String) -> bool:
	for i in 12:
		await process_frame
		RenderingServer.force_draw(false)
	var image := root.get_texture().get_image()
	return camera.is_current() and image != null and image.get_size() == Vector2i(1080, 820) and image.save_png(path) == OK
