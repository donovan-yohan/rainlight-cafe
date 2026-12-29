extends SceneTree
## Inspection of the same imported scene; the extra eye is not the wallpaper camera.
const Room = preload("res://main.tscn")

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var out := OS.get_environment("UPPER_BANK_SIDE_OUT")
	if out.is_empty() or DisplayServer.get_name() == "headless" or DirAccess.make_dir_recursive_absolute(out) != OK:
		quit(2)
		return
	var room = Room.instantiate()
	root.add_child(room)
	if not room.startup_error.is_empty():
		printerr(room.startup_error)
		quit(3)
		return
	room.capture_active = true
	room.set_process(false)
	room.wind_clock = 2.59
	for i in range(9):
		var house := room.find_child("OppositeCliffHouse_%02d" % i, true, false) as MeshInstance3D
		var p := root.get_camera_3d().unproject_position(house.to_global(house.get_aabb().get_center()))
		print("HOUSE_AT ", house.name, " ", p)
	root.content_scale_size = Vector2i(1240, 780)
	root.size = Vector2i(930, 585)
	var target := Vector3(27.7, 9.0, -224.0)
	var camera := Camera3D.new()
	room.add_child(camera)
	camera.fov = 56.0
	camera.far = 2000.0
	camera.global_position = target + Vector3(-35.0, 9.5, -18.0)
	camera.look_at(target)
	camera.make_current()
	var ok := true
	var kind := OS.get_environment("UPPER_BANK_SIDE_KIND")
	for look in ["day", "heavy-snow", "light-rain"]:
		room._set_look(look)
		room.apply_visual_state()
		ok = await capture(camera, out.path_join(kind + look + ".png")) and ok
		if kind != "" or look == "day":
			continue
		var materials: Array = room.gorge.upper_bank_stone
		if materials.size() != 3:
			quit(5)
			return
		var uniform := "snow_cover" if look == "heavy-snow" else "wetness"
		var cover := float(materials[0].get_shader_parameter(uniform))
		if cover <= 0.0:
			quit(6)
			return
		for material: ShaderMaterial in materials:
			material.set_shader_parameter(uniform, 0.0)
		ok = await capture(camera, out.path_join(look + "-bank-off.png")) and ok
		for material: ShaderMaterial in materials:
			material.set_shader_parameter(uniform, cover)
		ok = await capture(camera, out.path_join(look + "-restored.png")) and ok
	if ok:
		print("UPPER_BANK_SIDE_CAPTURE_OK ", target)
	quit(0 if ok else 4)

func capture(camera: Camera3D, path: String) -> bool:
	for i in 12:
		await process_frame
		RenderingServer.force_draw(false)
	var image := root.get_texture().get_image()
	return camera.is_current() and image != null and image.get_size() == Vector2i(1240, 780) and image.save_png(path) == OK
