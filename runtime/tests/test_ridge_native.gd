extends SceneTree
## Observe only ridge uniforms and nodes through the original seated camera.
const Room = preload("res://main.tscn")
const PILLARS := ["Stoneforest_KarstPillar_01", "Stoneforest_KarstPillar_02"]
const PLANT := ["Stoneforest_RidgeShelfSoil", "Stoneforest_RidgeUnderstory"]

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var folder := OS.get_environment("RIDGE_CONTROL_OUT")
	if folder.is_empty() or DisplayServer.get_name() == "headless" or DirAccess.make_dir_recursive_absolute(folder) != OK:
		quit(2)
		return
	var room = Room.instantiate()
	root.add_child(room)
	if not room.startup_error.is_empty() or room.gorge.ridge_stone.size() != 6:
		quit(3)
		return
	room.capture_active = true
	room.set_process(false)
	room.wind_clock = 2.59
	var camera := root.get_camera_3d()
	var shapes: Array[MeshInstance3D] = []
	for label in PILLARS + PLANT:
		var mesh := room.find_child(label, true, false) as MeshInstance3D
		if mesh == null or mesh.mesh == null:
			quit(4)
			return
		shapes.append(mesh)
	var ok := true
	for look in ["day", "heavy-snow", "light-rain"]:
		room._set_look(look)
		room.apply_visual_state()
		ok = (await snapshot(folder, look, camera)) and ok
		if look == "day":
			for i in 2:
				shapes[i].hide()
				ok = (await snapshot(folder, "day-tier-%d-off" % i, camera)) and ok
				shapes[i].show()
		else:
			var uniform := "snow_cover" if look == "heavy-snow" else "wetness"
			var prior: Array[float] = []
			for material: ShaderMaterial in room.gorge.ridge_stone:
				var value := float(material.get_shader_parameter(uniform))
				if value <= 0.0 or not material.get_shader_parameter("ridge_role"):
					quit(5)
					return
				prior.append(value)
				material.set_shader_parameter(uniform, 0.0)
			ok = (await snapshot(folder, look + "-off", camera)) and ok
			for i in prior.size():
				room.gorge.ridge_stone[i].set_shader_parameter(uniform, prior[i])
		ok = (await snapshot(folder, look + "-restored", camera)) and ok
	if ok:
		print("RIDGE_NATIVE_CONTROLS_OK")
	quit(0 if ok else 6)

func snapshot(folder: String, name: String, camera: Camera3D) -> bool:
	for i in 8:
		await process_frame
		RenderingServer.force_draw(false)
	var im := root.get_texture().get_image()
	return camera.is_current() and im != null and im.get_size() == Vector2i(515, 1920) and im.save_png(folder.path_join(name + ".png")) == OK
