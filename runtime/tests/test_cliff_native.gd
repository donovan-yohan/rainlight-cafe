extends SceneTree
## Keep the sky, river, global clock and weather fixed; change only local inputs.
const Room = preload("res://main.tscn")

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var out := OS.get_environment("CLIFF_CONTROL_OUT")
	if out.is_empty() or DisplayServer.get_name() == "headless" or DirAccess.make_dir_recursive_absolute(out) != OK:
		quit(2)
		return
	var room = Room.instantiate()
	root.add_child(room)
	var grass := room.find_child("Stoneforest_LedgeGrasses", true, false) as MeshInstance3D
	if not room.startup_error.is_empty() or room.gorge.keyed_stone.size() != 3 or grass == null:
		quit(3)
		return
	room.capture_active = true
	room.set_process(false)
	room.wind_clock = 2.59
	var ok := true
	for pair in [["blizzard", "snow_cover"], ["rain", "wetness"], ["heavy-wind", "wind_strength"]]:
		var look := str(pair[0])
		var param := str(pair[1])
		room._set_look(look)
		room.apply_visual_state()
		var materials: Array[ShaderMaterial] = []
		if look == "heavy-wind":
			if not room.cel.wind_members.has(grass):
				printerr("Ledge grasses were not admitted to the ordinary wind path")
				quit(4)
				return
			for i in grass.mesh.get_surface_count():
				materials.append(grass.get_active_material(i) as ShaderMaterial)
		else:
			materials.assign(room.gorge.keyed_stone)
		var values: Array[float] = []
		for material in materials:
			if material == null or float(material.get_shader_parameter(param)) <= 0.0:
				printerr("Missing active cliff control: ", look, " / ", param)
				quit(5)
				return
			values.append(float(material.get_shader_parameter(param)))
		ok = await capture(out, look + "-on") and ok
		for material in materials:
			material.set_shader_parameter(param, 0.0)
		ok = await capture(out, look + "-off") and ok
		for i in materials.size():
			materials[i].set_shader_parameter(param, values[i])
		ok = await capture(out, look + "-restored") and ok
	if ok:
		print("KEYED_CLIFF_NATIVE_CONTROLS_OK")
	quit(0 if ok else 1)

func capture(out: String, label: String) -> bool:
	for settle in 6:
		await process_frame
	RenderingServer.force_draw(false)
	var image := root.get_texture().get_image()
	return image != null and not image.is_empty() and image.save_png(out.path_join(label + ".png")) == OK
