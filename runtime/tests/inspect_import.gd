extends SceneTree

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var scene := load("res://assets/rainlight-cafe.glb").instantiate() as Node3D
	root.add_child(scene)
	for key in ["ViewMain", "VolumeRail", "VolumeHandle"]:
		var node := scene.find_child(key, true, false) as Node3D
		var metadata: Dictionary = {}
		for field in node.get_meta_list():
			metadata[str(field)] = node.get_meta(field)
		print("IMPORTED_NODE ", key, " ", JSON.stringify({"position": [node.position.x, node.position.y, node.position.z], "metadata": metadata}))
	scene.queue_free()
	await process_frame
	quit()
