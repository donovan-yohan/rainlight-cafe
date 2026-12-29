extends SceneTree
## Compare buttress ownership and weather on the same warmed seated sequence.
const SIZE := Vector2i(1030, 3840)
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
		printerr("Invalid Joined Faces capture: ", tag)
		return false
	count += 1
	return true

func matte(meshes: Array[MeshInstance3D], tag: String) -> bool:
	var saved: Array[Material] = []
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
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
	out = OS.get_environment("JOINED_FACES_OUT")
	if out.is_empty() or DisplayServer.get_name() == "headless" or DirAccess.make_dir_recursive_absolute(out) != OK:
		quit(2)
		return
	root.content_scale_size = SIZE
	var room = (load("res://main.tscn") as PackedScene).instantiate()
	root.add_child(room)
	var rock := room.find_child("Stoneforest_KeyedButtresses", true, false) as MeshInstance3D
	var river := room.find_child("RiverSurface", true, false) as MeshInstance3D
	var apron: MeshInstance3D = room.gorge.apron
	var materials: Array[ShaderMaterial] = room.gorge.keyed_stone
	if not room.startup_error.is_empty() or rock == null or river == null or apron == null or materials.size() != 3:
		printerr(room.startup_error)
		quit(3)
		return
	room.capture_active = true
	room.set_process(false)
	room.wind_clock = 2.59
	room._set_look("golden-hour")
	room.apply_visual_state()
	for i in 12:
		await process_frame
	RenderingServer.force_draw(false)
	var ok := true
	for n: String in ["day", "light-rain", "heavy-snow", "thunderstorm", "night"]:
		room._set_look(n)
		room.apply_visual_state()
		ok = (await shot(n + "-on")) and ok
		if n in ["light-rain", "heavy-snow"]:
			var key := "wetness" if n == "light-rain" else "snow_cover"
			var values: Array[float] = []
			for m in materials:
				var v: Variant = m.get_shader_parameter(key)
				if not v is float or v <= 0.0:
					quit(4)
					return
				values.append(v)
				m.set_shader_parameter(key, 0.0)
			ok = (await shot(n + "-off")) and ok
			for i in values.size():
				materials[i].set_shader_parameter(key, values[i])
			ok = (await shot(n + "-restore")) and ok
	room._set_look("day")
	room.apply_visual_state()
	room.forest.composite.hide()
	ok = (await shot("day-air-off")) and ok
	ok = (await matte([rock], "rock")) and ok
	ok = (await matte([river, apron], "water")) and ok
	if ok and count == 14:
		print("JOINED_FACES_NATIVE_OK ", count)
	quit(0 if ok and count == 14 else 5)
