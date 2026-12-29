extends SceneTree
## Isolate the cutbank finish, atmosphere and directional water field.
const SIZE := Vector2i(1030, 3840)
const LOOKS := ["day", "clear-blue", "partly-cloudy", "heavy-cloud", "overcast", "heavy-wind",
	"light-rain", "rain", "thunderstorm", "light-snow", "heavy-snow", "blizzard", "autumn",
	"dawn", "golden-hour", "blue-hour", "night"]
var out: String
var count := 0

func _initialize() -> void:
	call_deferred("run")

func shot(tag: String) -> bool:
	for i in 8:
		await process_frame
	RenderingServer.force_draw(false)
	var img := root.get_texture().get_image()
	if img == null or img.get_size() != SIZE or img.save_png(out.path_join(tag + ".png")) != OK:
		printerr("Invalid River Ribs capture: ", tag)
		return false
	count += 1
	return true

func matte(meshes: Array[MeshInstance3D], tag: String) -> bool:
	var saved: Array[Material] = []
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.disable_fog = true
	for mesh in meshes:
		saved.append(mesh.material_override)
		mesh.material_override = m
	m.albedo_color = Color.WHITE
	var ok := await shot(tag + "-white")
	m.albedo_color = Color.BLACK
	ok = (await shot(tag + "-black")) and ok
	for i in meshes.size():
		meshes[i].material_override = saved[i]
	return ok

func run() -> void:
	out = OS.get_environment("RIVER_RIBS_OUT")
	var path := OS.get_environment("RIVER_RIBS_DONOR_HORIZON")
	if out.is_empty() or path.is_empty() or DisplayServer.get_name() == "headless" or DirAccess.make_dir_recursive_absolute(out) != OK:
		quit(2)
		return
	root.content_scale_size = SIZE
	var room = (load("res://main.tscn") as PackedScene).instantiate()
	root.add_child(room)
	var rock := room.find_child("Stoneforest_Cutbank", true, false) as MeshInstance3D
	var river := room.find_child("RiverSurface", true, false) as MeshInstance3D
	var apron: MeshInstance3D = room.gorge.apron
	var water: ShaderMaterial = room.gorge.water
	var stone: Array[ShaderMaterial] = room.gorge.cutbank_stone
	if not room.startup_error.is_empty() or rock == null or river == null or apron == null or water == null or stone.size() != 3:
		printerr(room.startup_error)
		quit(3)
		return
	var horizon := water.get_shader_parameter("shore_horizon") as Texture2D
	var prior_image := Image.new()
	if horizon == null or prior_image.load_png_from_buffer(FileAccess.get_file_as_bytes(path)) != OK or prior_image.get_size() != Vector2i(horizon.get_size()):
		quit(4)
		return
	if horizon.get_image().has_mipmaps():
		prior_image.generate_mipmaps()
	var prior := ImageTexture.create_from_image(prior_image)
	room.capture_active = true
	room.set_process(false)
	room.wind_clock = 2.59
	room._set_look("golden-hour")
	room.apply_visual_state()
	for i in 12:
		await process_frame
	RenderingServer.force_draw(false)
	var ok := true
	for look: String in LOOKS:
		room._set_look(look)
		room.apply_visual_state()
		ok = (await shot(look + "-on")) and ok
		water.set_shader_parameter("shore_horizon", prior)
		ok = (await shot(look + "-old-horizon")) and ok
		water.set_shader_parameter("shore_horizon", horizon)
		if look == "thunderstorm" and OS.get_environment("RIVER_RIBS_REPLAY") == "1":
			ok = (await shot(look + "-restore")) and ok
			water.set_shader_parameter("shore_horizon", prior)
			ok = (await shot(look + "-old-horizon-repeat")) and ok
			water.set_shader_parameter("shore_horizon", horizon)
		if look in ["light-rain", "heavy-snow"]:
			var key := "wetness" if look == "light-rain" else "snow_cover"
			var saved: Array[float] = []
			for material in stone:
				var value: Variant = material.get_shader_parameter(key)
				if not value is float or value <= 0.0:
					quit(5)
					return
				saved.append(value)
				material.set_shader_parameter(key, 0.0)
			ok = (await shot(look + "-no-finish")) and ok
			for i in stone.size():
				stone[i].set_shader_parameter(key, saved[i])
		if look in ["day", "golden-hour", "light-rain", "heavy-snow"]:
			ok = (await shot(look + "-restore")) and ok
	room._set_look("day")
	room.apply_visual_state()
	room.forest.composite.hide()
	ok = (await shot("day-air-off")) and ok
	ok = (await matte([rock], "rock")) and ok
	ok = (await matte([river, apron], "water")) and ok
	var expected := 47 if OS.get_environment("RIVER_RIBS_REPLAY") == "1" else 45
	if ok and count == expected:
		print("RIVER_RIBS_NATIVE_OK ", count)
	quit(0 if ok and count == expected else 6)
