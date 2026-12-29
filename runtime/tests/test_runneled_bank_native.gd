extends SceneTree
## Independently switch the rooted grove, stone weather and water horizon.
const ROOM = preload("res://main.tscn")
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
		printerr("Invalid Runneled Bank capture: ", tag)
		return false
	count += 1
	return true

func matte(meshes: Array[MeshInstance3D], tag: String) -> bool:
	var saved: Array[Material] = []
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.disable_fog = true
	for mesh in meshes:
		saved.append(mesh.material_override)
		mesh.material_override = material
	material.albedo_color = Color.WHITE
	var ok := await shot(tag + "-white")
	material.albedo_color = Color.BLACK
	ok = (await shot(tag + "-black")) and ok
	for i in meshes.size():
		meshes[i].material_override = saved[i]
	return ok

func run() -> void:
	out = OS.get_environment("RUNNELED_BANK_OUT")
	var path := OS.get_environment("RUNNELED_BANK_PRIOR_HORIZON")
	if out.is_empty() or path.is_empty() or DisplayServer.get_name() == "headless" or DirAccess.make_dir_recursive_absolute(out) != OK:
		quit(2)
		return
	root.content_scale_size = SIZE
	var room = ROOM.instantiate()
	root.add_child(room)
	var rock := room.find_child("Stoneforest_UpperBankShoulders", true, false) as MeshInstance3D
	var grove := room.find_child("Stoneforest_RunneledBankGroves", true, false) as MeshInstance3D
	var river := room.find_child("RiverSurface", true, false) as MeshInstance3D
	var apron: MeshInstance3D = room.gorge.apron
	var water: ShaderMaterial = room.gorge.water
	var stone: Array[ShaderMaterial] = room.gorge.upper_bank_stone
	if not room.startup_error.is_empty() or rock == null or grove == null or river == null or apron == null or water == null or stone.size() != 3:
		printerr(room.startup_error)
		quit(3)
		return
	var cutouts := 0
	for i in grove.mesh.get_surface_count():
		var m := grove.get_active_material(i) as ShaderMaterial
		if m != null and m.get_shader_parameter("alpha_cutout") == true and m.get_shader_parameter("has_albedo_map") == true:
			cutouts += 1
	if cutouts != 1 or grove.mesh.get_surface_count() != 3:
		quit(4)
		return
	var horizon := water.get_shader_parameter("shore_horizon") as Texture2D
	var png := Image.new()
	if horizon == null or png.load_png_from_buffer(FileAccess.get_file_as_bytes(path)) != OK or png.get_size() != Vector2i(horizon.get_size()):
		quit(5)
		return
	if horizon.get_image().has_mipmaps():
		png.generate_mipmaps()
	var prior := ImageTexture.create_from_image(png)
	room.capture_active = true
	room.set_process(false)
	room.wind_clock = 2.59
	room._set_look("golden-hour")
	room.apply_visual_state()
	for i in 10:
		await process_frame
	RenderingServer.force_draw(false)
	var ok := true
	for look: String in ["day", "overcast", "golden-hour", "light-rain", "heavy-snow", "night"]:
		room._set_look(look)
		room.apply_visual_state()
		ok = (await shot(look + "-on")) and ok
		if look in ["day", "golden-hour"]:
			water.set_shader_parameter("shore_horizon", prior)
			ok = (await shot(look + "-prior-horizon")) and ok
			water.set_shader_parameter("shore_horizon", horizon)
		if look in ["day", "heavy-snow", "night"]:
			grove.hide()
			ok = (await shot(look + "-no-grove")) and ok
			grove.show()
		if look in ["light-rain", "heavy-snow"]:
			var key := "wetness" if look == "light-rain" else "snow_cover"
			var saved: Array[float] = []
			for m in stone:
				var value: Variant = m.get_shader_parameter(key)
				if not value is float or value <= 0.0:
					quit(6)
					return
				saved.append(value)
				m.set_shader_parameter(key, 0.0)
			ok = (await shot(look + "-weather-off")) and ok
			for i in stone.size():
				stone[i].set_shader_parameter(key, saved[i])
			room.forest.composite.hide()
			ok = (await matte([rock], look + "-rock")) and ok
			room.forest.composite.show()
		ok = (await shot(look + "-restore")) and ok
	room._set_look("day")
	room.apply_visual_state()
	room.forest.composite.hide()
	ok = (await shot("day-air-off")) and ok
	grove.hide()
	ok = (await shot("day-air-and-grove-off")) and ok
	grove.show()
	ok = (await matte([river, apron], "day-water")) and ok
	if ok and count == 27:
		print("RUNNELED_BANK_NATIVE_OK 27")
	quit(0 if ok and count == 27 else 7)
