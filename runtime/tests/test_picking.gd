extends SceneTree
## Synthetic control-only test rig. Never saved/exported or used as a scene fallback.
var failed: bool = false

func _initialize() -> void:
	call_deferred("run")

func check(condition: bool, message: String) -> void:
	if not condition:
		failed = true
		printerr("FAIL: " + message)

func run() -> void:
	if not FileAccess.file_exists("res://world_controls.gd"):
		printerr("FAIL: production world picking implementation is absent")
		quit(1)
		return
	var stage = load("res://main.gd").new()
	stage.load_scene_on_ready = false
	root.add_child(stage)
	var camera := Camera3D.new()
	stage.add_child(camera)
	camera.position = Vector3(0, 3, 4)
	camera.look_at(Vector3.ZERO)
	camera.current = true
	var deck := Node3D.new()
	stage.add_child(deck)
	deck.rotation.y = 0.23
	deck.scale = Vector3(1.2, 0.9, 1.1)
	var nodes: Dictionary = {}
	var names := ["ButtonPrevious", "ButtonPlayPause", "ButtonNext", "VolumeRail", "VolumeHandle"]
	for i in names.size():
		var item := MeshInstance3D.new()
		item.name = names[i]
		var box := BoxMesh.new()
		box.size = Vector3(0.22, 0.05, 0.15) if i < 3 else Vector3(0.5, 0.02, 0.06)
		if i == 4:
			box.size = Vector3(0.05, 0.07, 0.08)
		item.mesh = box
		deck.add_child(item)
		item.position = Vector3((i - 1) * 0.3, 0, 0.0) if i < 3 else Vector3(0, 0.01 if i == 4 else 0.0, 0.4)
		nodes[names[i]] = item
	var state = stage.state
	var controls = load("res://world_controls.gd").new()
	stage.add_child(controls)
	check(controls.configure(camera, nodes, state).is_empty(), "valid transformed test geometry admitted")
	await physics_frame
	await physics_frame
	var report: Dictionary = controls.exercise_projected_controls()
	for item in report.checks:
		check(item.passed, item.name)
	check(not controls.pointer_event("press", Vector2(-999, -999)), "offscreen pointer refused")
	check(not controls.dragging, "offscreen press does not capture drag")
	stage.camera = camera
	stage.controls = controls
	var disc := MeshInstance3D.new()
	var cylinder := CylinderMesh.new()
	cylinder.height = 0.01
	cylinder.top_radius = 0.15
	cylinder.bottom_radius = 0.15
	disc.mesh = cylinder
	stage.add_child(disc)
	disc.position = Vector3(0, 0.0, -0.8)
	stage.bind_record(disc)
	var renderer_report: Dictionary = stage._exercise_runtime_states()
	for item in renderer_report.checks:
		check(item.passed, item.name)
	check(state.snapshot() == report.before, "whole self-test restores controller state")
	print(JSON.stringify({"scope": "synthetic_control_rig_not_final_glb", "passed": not failed, "picking": report, "renderer": renderer_report}, "	"))
	stage.queue_free()
	await process_frame
	quit(1 if failed else 0)
