extends SceneTree
var failed: bool = false

func check(condition: bool, message: String) -> void:
	if not condition:
		failed = true
		printerr("FAIL: " + message)

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	if not FileAccess.file_exists("res://main.gd"):
		printerr("FAIL: runtime controller is absent")
		quit(1)
		return
	var runtime = load("res://main.gd").new()
	runtime.load_scene_on_ready = false
	root.add_child(runtime)
	check(not runtime.help_visible, "debug status hidden by default")
	check(not runtime.help_label.visible, "debug canvas is hidden by default")
	var key := InputEventKey.new()
	key.pressed = true
	key.keycode = KEY_3
	runtime._unhandled_input(key)
	check(runtime.state.visual.preset == "CLEAR", "hidden debug mappings are inactive")
	key.keycode = KEY_H
	runtime._unhandled_input(key)
	check(runtime.help_visible and runtime.help_label.visible, "H reveals optional help")
	check(runtime.help_label.text.contains("LOCAL DEMO"), "visible help labels local-only state")
	key.keycode = KEY_3
	runtime._unhandled_input(key)
	check(runtime.state.visual.preset == "RAIN", "visible debug preset command works")
	key.keycode = KEY_H
	runtime._unhandled_input(key)
	check(not runtime.help_visible and not runtime.help_label.visible, "H removes status from normal view")
	runtime.state.set_hour(12.0)
	runtime.state.set_preset("CLEAR")
	runtime.apply_visual_state()
	var day_energy: float = runtime.sun.light_energy
	var day_sky: Color = runtime.sky_material.get_shader_parameter("zenith_tint")
	var day_direction: Vector3 = runtime.sun.rotation
	runtime.state.set_hour(0.0)
	runtime.apply_visual_state()
	check(runtime.sun.light_energy < day_energy, "night lowers actual sun energy")
	check(runtime.sky_material.get_shader_parameter("zenith_tint") != day_sky, "night changes actual sky resource")
	check(runtime.sun.rotation != day_direction, "hour rotates actual sun")
	check(runtime.lamp.light_energy > 0.0, "practical lamp is active")
	runtime.state.set_preset("RAIN")
	runtime.apply_visual_state()
	check(runtime.rain.visible and runtime.rain.multimesh.visible_instance_count > 0, "rain draws bounded real geometry")
	var rain_mesh: MultiMesh = runtime.rain.multimesh
	check(rain_mesh.instance_count == 168 and rain_mesh.mesh is QuadMesh, "168 two-triangle streaks, one bounded batch")
	runtime.state.set_preset("CLEAR")
	runtime.apply_visual_state()
	check(not runtime.rain.visible, "clear stops rain geometry")
	var disc := MeshInstance3D.new()
	disc.mesh = CylinderMesh.new()
	disc.mesh.top_radius = 0.15
	disc.mesh.bottom_radius = 0.15
	disc.mesh.height = 0.01
	runtime.add_child(disc)
	runtime.bind_record(disc)
	var stopped: Basis = disc.basis
	runtime.advance_record(0.1)
	check(disc.basis.is_equal_approx(stopped), "paused disc stays still")
	runtime.state.command("play_pause")
	runtime.advance_record(0.1)
	check(not disc.basis.is_equal_approx(stopped), "playing rotates real disc")
	check(disc.basis.y.is_equal_approx(stopped.y), "disc spins about geometric top normal")
	runtime.state.command("play_pause")
	var paused: Basis = disc.basis
	runtime.advance_record(0.1)
	check(disc.basis.is_equal_approx(paused), "pause stops physical rotation")
	var incomplete := Node3D.new()
	check(runtime.validate_scene(incomplete).contains("ViewMain"), "missing camera is a clear contract error")
	incomplete.free()
	var contract := Node3D.new()
	for semantic: String in runtime.REQUIRED:
		var node: Node3D = Camera3D.new() if semantic == "ViewMain" else Node3D.new()
		node.name = semantic
		contract.add_child(node)
	check(runtime.validate_scene(contract).is_empty(), "complete uniquely named schema accepted")
	var nested := Node3D.new()
	contract.add_child(nested)
	var duplicate := Node3D.new()
	duplicate.name = "ButtonNext"
	nested.add_child(duplicate)
	check(runtime.validate_scene(contract).contains("exactly one ButtonNext; found 2"), "nested duplicate name refused")
	contract.free()
	print("PASS: renderer state, bounded rain, practical lamp, local record motion, hidden help" if not failed else "FAIL: runtime checks")
	runtime.queue_free()
	await process_frame
	quit(1 if failed else 0)
