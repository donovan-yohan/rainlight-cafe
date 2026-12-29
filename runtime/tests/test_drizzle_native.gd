extends SceneTree
## Frozen ordinary scene, with the rain batch as the only changed input.
const Room = preload("res://main.tscn")
const Rain = preload("res://bounded_rain.gd")
const PHASES := [2.59, 2.83, 3.11, 3.36]

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var out := OS.get_environment("DRIZZLE_CONTROL_OUT")
	if out.is_empty() or DisplayServer.get_name() == "headless" or DirAccess.make_dir_recursive_absolute(out) != OK:
		quit(2)
		return
	var room = Room.instantiate()
	root.add_child(room)
	if not room.startup_error.is_empty() or not verify_bounds(room):
		quit(3)
		return
	room.capture_active = true
	room.set_process(false)
	room.wind_clock = 2.59
	var material: ShaderMaterial = room.rain.rain_material
	var ok := true
	var cases := {"light-rain":57,"rain":134,"thunderstorm":168,"night-drizzle":57}
	for label: String in cases:
		room._set_look("light-rain" if label == "night-drizzle" else label)
		if label == "night-drizzle":
			room.state.set_hour(22.0)
		room.apply_visual_state()
		if room.rain.multimesh.visible_instance_count != cases[label] or material.render_priority <= room.forest.air_material.render_priority:
			quit(4)
			return
		room.rain.visible = false
		ok = (await capture(out, label + "-off")) and ok
		room.rain.visible = true
		for i in PHASES.size():
			room.rain.set_phase(PHASES[i])
			ok = (await capture(out, label + "-phase-" + str(i))) and ok
		room.rain.set_phase(PHASES[0])
		if label == "light-rain":
			material.set_shader_parameter("tier_visibility", Vector2(1,0))
			ok = (await capture(out,"near-only")) and ok
			material.set_shader_parameter("tier_visibility", Vector2(0,1))
			ok = (await capture(out,"far-only")) and ok
			material.set_shader_parameter("tier_visibility", Vector2.ONE)
			room.rain.set_phase(PHASES[0]+120.0)
			ok = (await capture(out,"wrapped")) and ok
		ok = (await capture(out, label + "-restored")) and ok
	if ok:
		print("DRIZZLE_NATIVE_CONTROLS_OK")
	quit(0 if ok else 5)

func verify_bounds(room: Node3D) -> bool:
	var rain := room.rain as MultiMeshInstance3D
	var world_box: AABB = rain.global_transform * rain.custom_aabb
	var roof_far := INF
	var roof_parts := 0
	for node in room.find_children("*", "MeshInstance3D", true, false):
		if str(node.name).begins_with("Eave") or node.name == "CafeEaveRoofPlane":
			var mesh := node as MeshInstance3D
			roof_far = minf(roof_far, (mesh.global_transform * mesh.get_aabb()).position.z)
			roof_parts += 1
	if roof_parts == 0 or roof_far - world_box.end.z < 1.5 or rain.get_parent() is Camera3D:
		printerr("Rain envelope not outdoors: ", roof_far, " / ", world_box)
		return false
	for i in Rain.MAX_STREAKS:
		var p := rain.multimesh.get_instance_transform(i).origin
		var distant := (i % 3 != 0)
		# Conservative displacement extrema derived from the shader envelope,
		# including width, both tips, drift and full gust. Test every emitter.
		var box := AABB(p + (Vector3(-2.25,-10.5,-.26) if distant else Vector3(-1.23,-5.17,-.14)),
			Vector3(4.5,22.7,.31) if distant else Vector3(2.46,11.2,.19))
		if not rain.custom_aabb.encloses(box):
			printerr("Uncontained rain instance ", i, " ", box)
			return false
	print("DRIZZLE_ROOF_CLEARANCE_M ", roof_far-world_box.end.z)
	return true

func capture(out: String, label: String) -> bool:
	for i in 6:
		await process_frame
		RenderingServer.force_draw(false)
	var im := root.get_texture().get_image()
	return im != null and im.get_size() == Vector2i(515,1920) and im.save_png(out.path_join(label + ".png")) == OK
