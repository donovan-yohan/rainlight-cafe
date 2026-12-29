extends SceneTree
## Isolate ordinary settled geometry from airborne motion on the exact same view.
const Room = preload("res://main.tscn")

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var out := OS.get_environment("AUTUMN_CONTROL_OUT")
	if out.is_empty() or DisplayServer.get_name() == "headless" or DirAccess.make_dir_recursive_absolute(out) != OK:
		quit(2)
		return
	var room = Room.instantiate()
	root.add_child(room)
	if not room.startup_error.is_empty() or not room.weather.fallen is MeshInstance3D:
		quit(3)
		return
	room.capture_active = true
	room.set_process(false)
	room.wind_clock = 2.59
	room._set_look("autumn")
	room.apply_visual_state()
	var fallen: MeshInstance3D = room.weather.fallen
	var drift: MultiMeshInstance3D = room.weather.leaves
	if not fallen.visible or not drift.visible or fallen.mesh.get_surface_count() != 4:
		quit(4)
		return
	for i in fallen.mesh.get_surface_count():
		var pigment := fallen.get_active_material(i) as ShaderMaterial
		if pigment == null or pigment.get_shader_parameter("authored_finish") != 4 or pigment.get_shader_parameter("wind_metadata"):
			quit(5)
			return
	var ok := await capture(out, "autumn-on")
	fallen.visible = false
	ok = await capture(out, "ground-off") and ok
	fallen.visible = true
	drift.visible = false
	ok = await capture(out, "air-off") and ok
	drift.visible = true
	# Only update the particle clock. The settled leaf shape/lighting must
	# stay fixed when the air particles later return to the same phase.
	var air_material := drift.material_override as ShaderMaterial
	var phase := float(air_material.get_shader_parameter("phase"))
	air_material.set_shader_parameter("phase", phase + 1.27)
	ok = await capture(out, "air-advanced") and ok
	air_material.set_shader_parameter("phase", phase)
	ok = await capture(out, "autumn-restored") and ok
	for look in ["day", "heavy-snow", "light-rain"]:
		room._set_look(look)
		room.apply_visual_state()
		ok = not fallen.visible and not drift.visible and ok
	if ok:
		print("AUTUMN_NATIVE_ISOLATION_OK")
	quit(0 if ok else 6)

func capture(out: String, label: String) -> bool:
	for _i in 8:
		await process_frame
		RenderingServer.force_draw(false)
	var im := root.get_texture().get_image()
	return im != null and im.get_size() == Vector2i(515,1920) and im.save_png(out.path_join(label + ".png")) == OK
