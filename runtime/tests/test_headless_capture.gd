extends SceneTree
## Exercise the production CLI's headless capture refusal without creating an asset.
func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var runtime = load("res://main.gd").new()
	runtime.load_scene_on_ready = false
	root.add_child(runtime)
	if DisplayServer.get_name() != "headless":
		printerr("This negative control must run with --headless")
		quit(2)
		return
	runtime.cli["capture-dir"] = "unused-headless-capture-directory"
	# This must write passed=false/capture_error and exit 1, never await a dummy draw.
	runtime._run_cli()
