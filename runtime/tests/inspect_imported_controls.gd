extends SceneTree

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var stage = load("res://main.tscn").instantiate()
	root.add_child(stage)
	await physics_frame
	await physics_frame
	for key in ["ButtonPrevious", "ButtonPlayPause", "ButtonNext", "VolumeRail", "VolumeHandle"]:
		var area: Area3D = stage.controls.areas[key]
		var point: Vector2 = stage.camera.unproject_position(area.global_position)
		var hit: Dictionary = stage.controls.pick(point)
		var collision: CollisionShape3D = area.get_child(0)
		print("CONTROL_PROBE ",key," ",JSON.stringify({"origin":str(area.global_position),"shape":str(collision.shape.size),"projected":str(point),"hit":str(hit.get("collider")),"hit_position":str(hit.get("position")),"camera":str(stage.camera.global_position),"direction":str(stage.camera.project_ray_normal(point))}))
	stage.queue_free()
	await process_frame
	quit()
