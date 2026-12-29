extends SceneTree
## Causal native geometry fixture; no forced-open clearance.
const Forest = preload("res://forest_atmosphere.gd")
var output := ""
var checks: Array[Dictionary] = []
func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	for i in args.size()-1:
		if args[i] == "--output": output = args[i+1]
		if args[i] == "--report":
			output = args[i+1].get_base_dir()
			call_deferred("integrated");return
	call_deferred("run")
func check(label: String, ok: bool, detail: Variant=null) -> void:
	checks.append({"name":label,"passed":ok,"detail":detail})
	if not ok: printerr("FAIL: "+label)
func run() -> void:
	var scene := Node3D.new(); root.add_child(scene)
	var source := Node3D.new(); scene.add_child(source)
	var camera := Camera3D.new(); scene.add_child(camera)
	var sun := DirectionalLight3D.new(); scene.add_child(sun)
	# Sun up. A single disconnected terrain/envelope mesh with a large empty
	# interior: its AABB intersects all upward rays, its actual triangles don't.
	var mesh := ArrayMesh.new()
	var arrays := []; arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array([
		Vector3(-500,100,-600),Vector3(-480,100,0),Vector3(-500,100,0),
		Vector3(500,100,-600),Vector3(500,100,0),Vector3(480,100,0)])
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	var envelope := MeshInstance3D.new(); envelope.mesh=mesh;source.add_child(envelope)
	envelope.name="DisconnectedTerrainEnvelope"
	# Nonuniform scale and rotation require local segment conversion.
	source.rotation.y=0.08; source.scale=Vector3(1.1,0.8,1.2)
	sun.rotation_degrees=Vector3(-90,0,0)
	var owner := Forest.new();scene.add_child(owner);owner.forest_required=false
	check("fixture binds",owner.bind(source,camera).is_empty())
	owner.apply(sun,12,0.12,0,0,true,true)
	check("empty terrain AABB interior admits actual clear corridor",owner.report.obscurance.clear,owner.report.obscurance.duplicate(true))
	# Actual nonuniformly transformed triangles, both directions, not bounds.
	var local_hit := Vector3(-495,100,-100)
	var world_hit := source.global_transform*local_hit
	check("transformed actual triangle blocks world segment",owner._sun_blocker(world_hit-Vector3.UP*20,world_hit+Vector3.UP*20)=="DisconnectedTerrainEnvelope")
	check("transformed triangle blocks reverse segment",owner._sun_blocker(world_hit+Vector3.UP*20,world_hit-Vector3.UP*20)=="DisconnectedTerrainEnvelope")
	check("empty mesh interior stays clear",owner._sun_blocker(Vector3(0,0,-100),Vector3(0,200,-100)).is_empty())
	check("bind refuses reuse of static geometry snapshot",not owner.bind(source,camera).is_empty())
	var bvh_id: int=owner.proxies[0].bvh.get_instance_id()
	owner.apply(sun,12,0.12,0,30,false,true)
	check("apply retains cached BVH identity",owner.proxies[0].bvh.get_instance_id()==bvh_id)
	owner.composite.free();owner.free()
	# One local blocker must not globally close unrelated source corridors.
	var blocker := MeshInstance3D.new();blocker.name="LocalActualBlocker";blocker.mesh=BoxMesh.new();blocker.mesh.size=Vector3(22,2,22)
	source.add_child(blocker);blocker.global_position=Vector3(0,40,-150)
	owner=Forest.new();scene.add_child(owner);owner.forest_required=false
	check("changed static source rebinds through a new owner",owner.bind(source,camera).is_empty())
	owner.apply(sun,12,0.12,0,0,true,true)
	check("local opaque blocker has real blocked witnesses",owner.report.obscurance.blocked_corridors>0,owner.report.obscurance.duplicate(true))
	check("local opaque blocker leaves unrelated corridors admitted",owner.report.obscurance.clear_corridors>0,owner.report.obscurance.clear_corridors)
	var passed := true
	for item in checks: passed=passed and item.passed
	DirAccess.make_dir_recursive_absolute(output)
	var file := FileAccess.open(output.path_join("result.json"),FileAccess.WRITE)
	file.store_string(JSON.stringify({"passed":passed,"checks":checks},"\t"));file.close()
	scene.free();quit(0 if passed else 1)

func snapshot(label: String) -> Image:
	for i in 3: await process_frame
	RenderingServer.force_draw(false)
	var image := root.get_texture().get_image()
	check("capture "+label,image!=null and image.save_png(output.path_join(label+".png"))==OK)
	return image

func pixel_delta(a: Image,b: Image,rect: Rect2i) -> Dictionary:
	var count := 0;var maximum := 0.0;var total := 0.0
	for y in range(rect.position.y,rect.end.y):
		for x in range(rect.position.x,rect.end.x):
			var ca := a.get_pixel(x,y);var cb := b.get_pixel(x,y)
			var d := maxf(absf(ca.r-cb.r),maxf(absf(ca.g-cb.g),absf(ca.b-cb.b)))
			if d>0.0: count+=1
			maximum=maxf(maximum,d);total+=d
	return {"changed_pixels":count,"max":maximum,"mean":total/float(rect.size.x*rect.size.y)}

func integrated() -> void:
	if DisplayServer.get_name()=="headless": quit(2);return
	DirAccess.make_dir_recursive_absolute(output)
	root.size=Vector2i(515,1920);root.content_scale_size=Vector2i(515,1920)
	var app = load("res://main.tscn").instantiate()
	root.add_child(app)
	check("actual integrated ordinary startup",app.startup_error.is_empty(),app.startup_error)
	if not app.startup_error.is_empty(): app.free();quit(1);return
	app.capture_active=true;app.wind_enabled=false;app.wind_clock=1.25
	app.controls.apply_feedback(1.0)
	var states := []
	for look in ["day","golden-hour"]:
		app._set_look(look);app.apply_visual_state()
		var ob: Dictionary=app.forest.report.obscurance.duplicate(true)
		check(look+" has real clear corridors",ob.clear_corridors>0,ob.clear_corridors)
		check(look+" retains real blocked corridors",ob.blocked_corridors>0,ob.blocked_corridors)
		var on: Image=await snapshot(look)
		if look == "golden-hour":
			var toward: Vector3 = app.sun.global_basis.z.normalized()
			var eye: Vector3 = app.camera.global_position
			var pixel := Vector2i(app.camera.unproject_position(eye+toward*1000.0))
			check("late-day sun projects inside the composed valley pass",Rect2i(270,750,95,100).has_point(pixel),str(pixel))
			# The shaft envelope deliberately treats entire alpha cards and
			# moving foliage bounds as opaque. For this landscape sightline
			# check, restrict it to the actual terrain/solid canopy meshes;
			# the next pixel check covers the apparent rendered sun itself.
			var terrain_blockers: Array[String] = []
			for proxy: Dictionary in app.forest.proxies:
				var name: String = proxy.name
				if name == "CliffLandscape" or name.begins_with("ForestedDistanceRidge_") or (name.begins_with("ForestRidge_") and not name.ends_with("_LeafEdge")):
					var inverse: Transform3D = proxy.inverse
					if not proxy.bvh.intersect_segment(inverse*eye,inverse*(eye+toward*1800.0)).is_empty():
						terrain_blockers.append(name)
			check("late-day sun's landscape sightline is clear",terrain_blockers.is_empty(),terrain_blockers)
			var centre := on.get_pixelv(pixel)
			var outside := on.get_pixelv(pixel+Vector2i(0,-24))
			check("native bright solar disk agrees with the light direction",centre.r > outside.r+0.06 and centre.g > outside.g+0.06,{"center":str(centre),"outside":str(outside)})
		app.forest.air_material.set_shader_parameter("shaft_strength",0.0)
		var off: Image=await snapshot(look+"-shafts-disabled")
		app.forest.air_material.set_shader_parameter("shaft_strength",0.22)
		var d := pixel_delta(on,off,Rect2i(0,0,515,1920))
		check(look+" real admitted shafts visibly affect native pixels",d.changed_pixels>250 and d.max>0.02,d)
		var near := pixel_delta(on,off,Rect2i(0,1570,515,350))
		check(look+" foreground exact with shafts",near.changed_pixels==0,near)
		states.append({"name":look,"obscurance":ob,"shaft_pixels":d,"near":near,"camera":app._camera_signature()})
	var passed := true
	for item in checks: passed=passed and item.passed
	var file := FileAccess.open(output.path_join("result.json"),FileAccess.WRITE)
	file.store_string(JSON.stringify({"passed":passed,"checks":checks,"states":states,"scope":"actual imported source, ordinary day/golden presets, shaft-disabled differential only; not target-device performance"},"	"));file.close()
	app.free();quit(0 if passed else 1)
