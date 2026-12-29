extends SceneTree
## Native role, roof snow/wetness, and caster witnesses; alternate eye is for joinery only.
const Room = preload("res://main.tscn")
const LOOKS := ["day", "golden-hour", "light-rain", "heavy-snow", "night"]
var aperture := Vector2i(515,1920)

func _initialize() -> void:
	call_deferred("run")

func setup_side(room: Node3D) -> void:
	aperture = Vector2i(1240,800)
	root.content_scale_size = aperture
	root.size = Vector2i(930,600)
	var side := Camera3D.new()
	room.add_child(side)
	side.fov = 46.0
	side.far = 2000.0
	side.global_position = Vector3(22.0,23.0,-206.5)
	side.look_at(Vector3(29.72,20.10,-214.6))
	side.make_current()

func run() -> void:
	var out := OS.get_environment("EAVE_CONTROL_OUT")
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
	if OS.get_environment("EAVE_SIDE_BASELINE") == "1":
		setup_side(room)
		for look: String in ["day", "heavy-snow"]:
			room._set_look(look)
			room.apply_visual_state()
			if not await capture(out,"side-old-"+look):
				quit(7)
				return
		print("EAVE_SIDE_BASELINE_OK")
		quit(0)
		return
	var roof := room.find_child("Stoneforest_House06_TileRoof",true,false) as MeshInstance3D
	var trim := room.find_child("Stoneforest_House06_EaveTimber",true,false) as MeshInstance3D
	var wall := room.find_child("Stoneforest_House06_EndWall",true,false) as MeshInstance3D
	if roof == null or trim == null or wall == null:
		quit(4)
		return
	var materials: Dictionary = {}
	for mesh: MeshInstance3D in [roof,trim,wall]:
		if mesh.mesh == null or mesh.mesh.get_surface_count() != 2:
			quit(5)
			return
		for i in mesh.mesh.get_surface_count():
			var material := mesh.get_active_material(i) as ShaderMaterial
			if material == null or material.get_shader_parameter("authored_finish") != 5 or not material.get_shader_parameter("has_albedo_map") or material.get_shader_parameter("alpha_cutout"):
				quit(5)
				return
			materials[material] = true
	if materials.size() != 5 or roof.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
		quit(6)
		return
	var ok := true
	for look: String in LOOKS:
		room._set_look(look)
		room.apply_visual_state()
		ok = (await capture(out,look+"-on")) and ok
		for material: ShaderMaterial in materials:
			material.set_shader_parameter("authored_finish",0)
		ok = (await capture(out,look+"-finish-off")) and ok
		for material: ShaderMaterial in materials:
			material.set_shader_parameter("authored_finish",5)
		ok = (await capture(out,look+"-restored")) and ok
	setup_side(room)
	for look: String in ["day", "golden-hour", "light-rain", "heavy-snow"]:
		room._set_look(look)
		room.apply_visual_state()
		ok = (await capture(out,"side-"+look)) and ok
		if look in ["day","golden-hour"]:
			var cast := roof.cast_shadow
			roof.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			ok = (await capture(out,"side-"+look+"-caster-off")) and ok
			roof.cast_shadow = cast
		else:
			var key := "surface_wetness" if look == "light-rain" else "snow_cover"
			var saved := []
			for i in roof.mesh.get_surface_count():
				var material := roof.get_active_material(i) as ShaderMaterial
				saved.append(material.get_shader_parameter(key))
				material.set_shader_parameter(key,0.0)
			ok = (await capture(out,"side-"+look+"-roof-weather-off")) and ok
			for i in roof.mesh.get_surface_count():
				var material := roof.get_active_material(i) as ShaderMaterial
				material.set_shader_parameter(key,saved[i])
		ok = (await capture(out,"side-"+look+"-restored")) and ok
	if ok:
		print("EAVE_NATIVE_CONTROLS_OK ",materials.size())
	quit(0 if ok else 8)

func capture(out: String, name: String) -> bool:
	for i in 8:
		await process_frame
		RenderingServer.force_draw(false)
	var image := root.get_texture().get_image()
	return image != null and image.get_size() == aperture and image.save_png(out.path_join(name+".png")) == OK
