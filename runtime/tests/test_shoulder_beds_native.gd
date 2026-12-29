extends SceneTree
## Show the actual retained rock coverage, local weather response, and side join.
const ROOM = preload("res://main.tscn")
const LOOKS := ["day", "light-rain", "heavy-snow", "golden-hour", "night"]
var size := Vector2i(1030, 3840)
var out: String
var count := 0

func _initialize() -> void:
	call_deferred("run")

func shot(tag: String) -> bool:
	for frame in 8:
		await process_frame
	RenderingServer.force_draw(false)
	var pic := root.get_texture().get_image()
	if pic == null or pic.get_size() != size or pic.save_png(out.path_join(tag + ".png")) != OK:
		printerr("Invalid Shoulder Beds capture: ", tag)
		return false
	count += 1
	return true

func matte(meshes: Array[MeshInstance3D], tag: String) -> bool:
	var overrides: Array[Material] = []
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.disable_fog = true
	for mesh in meshes:
		overrides.append(mesh.material_override)
		mesh.material_override = mat
	mat.albedo_color = Color.WHITE
	var ok := await shot(tag + "-white")
	mat.albedo_color = Color.BLACK
	ok = (await shot(tag + "-black")) and ok
	for i in meshes.size():
		meshes[i].material_override = overrides[i]
	return ok

func side(room: Node3D) -> void:
	size = Vector2i(1280,800)
	root.content_scale_size = size
	root.size = Vector2i(960,600)
	var eye := Camera3D.new()
	room.add_child(eye)
	eye.global_position = Vector3(5.0, 4.2, -174.0)
	eye.look_at(Vector3(25.0, 0.0, -191.0))
	eye.fov = 42.0
	eye.far = 2000.0
	eye.make_current()

func run() -> void:
	out = OS.get_environment("SHOULDER_BEDS_OUT")
	if out.is_empty() or DisplayServer.get_name() == "headless" or DirAccess.make_dir_recursive_absolute(out) != OK:
		quit(2)
		return
	root.content_scale_size = size
	var room = ROOM.instantiate()
	root.add_child(room)
	var rock := room.find_child("Stoneforest_UpperBankShoulders",true,false) as MeshInstance3D
	var river := room.find_child("RiverSurface",true,false) as MeshInstance3D
	var apron: MeshInstance3D = room.gorge.apron
	var water: ShaderMaterial = room.gorge.water
	var mats: Array[ShaderMaterial] = room.gorge.upper_bank_stone
	if not room.startup_error.is_empty() or rock == null or river == null or apron == null or water == null or mats.size() != 3:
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
	var prior_path := OS.get_environment("SHOULDER_BEDS_PRIOR_HORIZON")
	if not prior_path.is_empty():
		var horizon := water.get_shader_parameter("shore_horizon") as Texture2D
		var png := Image.new()
		if horizon == null or png.load_png_from_buffer(FileAccess.get_file_as_bytes(prior_path)) != OK or png.get_size() != Vector2i(horizon.get_size()):
			quit(4)
			return
		if horizon.get_image().has_mipmaps():
			png.generate_mipmaps()
		var prior := ImageTexture.create_from_image(png)
		for look: String in LOOKS:
			room._set_look(look)
			room.apply_visual_state()
			ok = (await shot(look + "-on")) and ok
			water.set_shader_parameter("shore_horizon", prior)
			ok = (await shot(look + "-prior-horizon")) and ok
			water.set_shader_parameter("shore_horizon", horizon)
			if look in ["light-rain", "heavy-snow"]:
				var key := "wetness" if look == "light-rain" else "snow_cover"
				var saved: Array[float] = []
				for mat in mats:
					var value: Variant = mat.get_shader_parameter(key)
					if not value is float or value <= 0.0:
						quit(5)
						return
					saved.append(value)
					mat.set_shader_parameter(key, 0.0)
				ok = (await shot(look + "-weather-off")) and ok
				for i in mats.size():
					mats[i].set_shader_parameter(key, saved[i])
			ok = (await shot(look + "-restore")) and ok
	else:
		for look: String in LOOKS:
			room._set_look(look)
			room.apply_visual_state()
			ok = (await shot(look + "-on")) and ok
	room._set_look("day")
	room.apply_visual_state()
	room.forest.composite.hide()
	ok = (await shot("air-off")) and ok
	ok = (await matte([rock], "rock")) and ok
	ok = (await matte([river, apron], "water")) and ok
	side(room)
	ok = (await shot("side")) and ok
	var expected := 23 if not prior_path.is_empty() else 11
	if ok and count == expected:
		print("SHOULDER_BEDS_NATIVE_OK ", count)
	quit(0 if ok and count == expected else 6)
