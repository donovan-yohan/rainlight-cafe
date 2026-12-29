extends SceneTree
## Original-seat preview and supplemental physical roof/finish witnesses.
const Room = preload("res://main.tscn")
const PARTS := ["Stoneforest_House07_HipRoof", "Stoneforest_House07_Infill", "Stoneforest_House07_EaveTimber"]
const LOOKS := ["day", "golden-hour", "light-rain", "heavy-snow", "night"]
var size := Vector2i(1030, 3840)
var files := 0

func _initialize() -> void:
	call_deferred("run")

func take(path: String) -> bool:
	for i in 8:
		await process_frame
		RenderingServer.force_draw(false)
	var screenshot := root.get_texture().get_image()
	var ok := screenshot != null and screenshot.get_size() == size and screenshot.save_png(path + ".png") == OK
	files += int(ok)
	return ok

func take_look(room: Node3D, look: String, path: String) -> bool:
	room._set_look(look)
	room.apply_visual_state()
	return await take(path)

func run() -> void:
	var out := OS.get_environment("SPLIT_ROOFS_OUT")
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
	var prior := OS.get_environment("SPLIT_ROOFS_BASELINE") == "1"
	var ok := true
	var roof: MeshInstance3D
	var roof_mats: Array[ShaderMaterial] = []
	if not prior:
		var materials: Dictionary = {}
		for member: String in PARTS:
			var mesh := room.find_child(member, true, false) as MeshInstance3D
			if mesh == null or mesh.mesh.get_surface_count() != 2 or member not in room.night_terraces.bindings:
				quit(4)
				return
			if member == PARTS[0]:
				roof = mesh
			for i in mesh.mesh.get_surface_count():
				var material := mesh.get_active_material(i) as ShaderMaterial
				if material == null or not material.get_shader_parameter("has_albedo_map") or material.get_shader_parameter("authored_finish") != 5 or material.get_shader_parameter("alpha_cutout"):
					quit(5)
					return
				materials[material] = true
				if mesh == roof:
					roof_mats.append(material)
		if materials.size() != 5 or roof.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
			quit(6)
			return
		root.content_scale_size = size
		for look: String in ["day", "heavy-snow"]:
			ok = await take_look(room, look, out.path_join("seated-" + look)) and ok
	size = Vector2i(1240, 800)
	root.content_scale_size = size
	root.size = Vector2i(930, 600)
	var side := Camera3D.new()
	room.add_child(side)
	side.position = Vector3(22.6, 28.0, -221.4)
	side.far = 2000.0
	side.fov = 46.0
	side.look_at(Vector3(30.0, 23.3, -233.4))
	side.make_current()
	for look: String in LOOKS:
		var path := out.path_join(("before-" if prior else "side-") + look)
		ok = await take_look(room, look, path) and ok
		if prior or look == "night":
			continue
		if look in ["day", "golden-hour"]:
			var cast := roof.cast_shadow
			roof.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			ok = await take(path + "-caster-off") and ok
			roof.cast_shadow = cast
		else:
			var key := "snow_cover" if look == "heavy-snow" else "surface_wetness"
			var saved: Array[float] = []
			for material: ShaderMaterial in roof_mats:
				var amount: float = material.get_shader_parameter(key)
				if amount <= 0.0:
					quit(7)
					return
				saved.append(amount)
				material.set_shader_parameter(key, 0.0)
			ok = await take(path + "-roof-weather-off") and ok
			for i in saved.size():
				roof_mats[i].set_shader_parameter(key, saved[i])
		ok = await take(path + "-restored") and ok
	if ok:
		print("SPLIT_ROOFS_BASELINE_OK " if prior else "SPLIT_ROOFS_NATIVE_OK ", files)
	quit(0 if ok else 8)
