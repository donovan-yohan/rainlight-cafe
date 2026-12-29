extends SceneTree
## Measure the shipped geometry and material roles in the native renderer.
const ROOM = preload("res://main.tscn")
const ROOF := "Stoneforest_House05_ShutterRoof"
const INFILL := "Stoneforest_House05_ShutterInfill"
const TIMBER := "Stoneforest_House05_ShutterTimber"
const LOOKS := ["day", "golden-hour", "light-rain", "heavy-snow", "night"]
var aperture := Vector2i(515, 1920)

func _initialize() -> void:
	call_deferred("run")

func side_eye(room: Node3D) -> void:
	aperture = Vector2i(1240, 800)
	root.content_scale_size = aperture
	root.size = Vector2i(930, 600)
	var eye := Camera3D.new()
	room.add_child(eye)
	eye.fov = 38.0
	eye.far = 2000.0
	eye.global_position = Vector3(22.9, 14.8, -186.3)
	eye.look_at(Vector3(30.57, 11.57, -196.1))
	eye.make_current()

func run() -> void:
	var out := OS.get_environment("SHUTTER_HOUSE_CONTROL_OUT")
	if out.is_empty() or DisplayServer.get_name() == "headless" or DirAccess.make_dir_recursive_absolute(out) != OK:
		quit(2)
		return
	var room = ROOM.instantiate()
	root.add_child(room)
	if not room.startup_error.is_empty():
		printerr(room.startup_error)
		quit(3)
		return
	room.capture_active = true
	room.set_process(false)
	room.wind_clock = 2.59
	var ok := true
	if OS.get_environment("SHUTTER_HOUSE_BASELINE") == "1":
		side_eye(room)
		for look: String in ["day", "heavy-snow"]:
			room._set_look(look)
			room.apply_visual_state()
			ok = (await shot(out, "side-old-" + look)) and ok
		if ok:
			print("SHUTTER_HOUSE_SIDE_BASELINE_OK")
		quit(0 if ok else 4)
		return
	var nodes: Dictionary = {}
	var materials: Dictionary = {}
	var roles := {}
	for name: String in [ROOF, INFILL, TIMBER]:
		var mesh := room.find_child(name, true, false) as MeshInstance3D
		if mesh == null or mesh.mesh == null or mesh.mesh.get_surface_count() != 2 or mesh.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
			quit(5)
			return
		nodes[name] = mesh
		for i in mesh.mesh.get_surface_count():
			var material := mesh.get_active_material(i) as ShaderMaterial
			if material == null or material.get_shader_parameter("authored_finish") != 6 or not material.get_shader_parameter("has_albedo_map") or material.get_shader_parameter("alpha_cutout"):
				quit(6)
				return
			materials[material] = true
			roles[int(material.get_shader_parameter("material_role"))] = true
	if materials.size() != 5 or roles.size() != 3 or not roles.has_all([1, 3, 4]):
		quit(7)
		return
	for look: String in LOOKS:
		room._set_look(look)
		room.apply_visual_state()
		ok = (await shot(out, look + "-on")) and ok
		for material: ShaderMaterial in materials:
			material.set_shader_parameter("authored_finish", 0)
		ok = (await shot(out, look + "-finish-off")) and ok
		for material: ShaderMaterial in materials:
			material.set_shader_parameter("authored_finish", 6)
		ok = (await shot(out, look + "-restored")) and ok
	side_eye(room)
	var roof: MeshInstance3D = nodes[ROOF]
	for look: String in ["day", "golden-hour", "light-rain", "heavy-snow"]:
		room._set_look(look)
		room.apply_visual_state()
		ok = (await shot(out, "side-" + look)) and ok
		if look in ["day", "golden-hour"]:
			var cast := roof.cast_shadow
			roof.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			ok = (await shot(out, "side-" + look + "-caster-off")) and ok
			roof.cast_shadow = cast
		else:
			var key := "surface_wetness" if look == "light-rain" else "snow_cover"
			var saved := {}
			for i in roof.mesh.get_surface_count():
				var material := roof.get_active_material(i) as ShaderMaterial
				saved[material] = material.get_shader_parameter(key)
				material.set_shader_parameter(key, 0.0)
			ok = (await shot(out, "side-" + look + "-roof-weather-off")) and ok
			for material: ShaderMaterial in saved:
				material.set_shader_parameter(key, saved[material])
		ok = (await shot(out, "side-" + look + "-restored")) and ok
	if ok:
		print("SHUTTER_HOUSE_NATIVE_CONTROLS_OK 27")
	quit(0 if ok else 8)

func shot(out: String, name: String) -> bool:
	for i in 8:
		await process_frame
		RenderingServer.force_draw(false)
	var frame := root.get_texture().get_image()
	return frame != null and frame.get_size() == aperture and frame.save_png(out.path_join(name + ".png")) == OK
