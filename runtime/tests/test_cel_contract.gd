extends SceneTree
## Synthetic contract fixture only, never a replacement cafe or normal-launch path.
const Look = preload("res://cel_look.gd")
const Batch = preload("res://static_batch.gd")
const Shaft = preload("res://bounded_shaft.gd")
var checks: Array[Dictionary] = []
var options: Dictionary = {}

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	for index in args.size():
		if args[index] in ["--report", "--capture-dir"] and index + 1 < args.size():
			options[args[index].trim_prefix("--")] = args[index + 1]
	call_deferred("run")

func check(label: String, ok: bool) -> void:
	checks.append({"name": label, "passed": ok})
	if not ok:
		printerr("CONTRACT FAILED " + label)

static func mesh_with_mask(white: bool = false) -> ArrayMesh:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3(-0.30, 0, 0), Vector3(0.30, 0, 0), Vector3(-0.24, 2, 0), Vector3(0.24, 2, 0)])
	arrays[Mesh.ARRAY_NORMAL] = PackedVector3Array([Vector3.BACK, Vector3.BACK, Vector3.BACK, Vector3.BACK])
	arrays[Mesh.ARRAY_TEX_UV] = PackedVector2Array([Vector2(0, 1), Vector2(1, 1), Vector2(0, 0), Vector2(1, 0)])
	arrays[Mesh.ARRAY_COLOR] = PackedColorArray([Color.WHITE, Color.WHITE, Color.WHITE, Color.WHITE]) if white else PackedColorArray([Color(0, 0.23, 0, 1), Color(0, 0.23, 0, 1), Color(1, 0.23, 1, 1), Color(1, 0.23, 1, 1)])
	arrays[Mesh.ARRAY_INDEX] = PackedInt32Array([0, 1, 2, 2, 1, 3])
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.42, 0.68, 0.16)
	mesh.surface_set_material(0, material)
	return mesh

static func drift(point: Vector3, color: Color, clock: float) -> Vector3:
	var phase := color.g * TAU
	var gust := sin(clock * 0.83 + point.x * 0.035 + point.z * 0.028)
	var branch := sin(clock * 1.51 + phase)
	var leaf := sin(clock * 5.7 + phase * 1.7)
	var flutter := color.b * color.r
	var value := Vector3(0.83, 0, 0.55) * (0.075 * gust * color.r + 0.035 * branch * color.r)
	value += Vector3(0.55, 0, -0.83) * (0.030 * leaf * flutter)
	value.y = 0.025 * sin(clock * 2.1 + phase) * flutter
	return value

func run() -> void:
	var fixture := Node3D.new()
	root.add_child(fixture)
	var source := Node3D.new()
	fixture.add_child(source)
	var destination := Node3D.new()
	fixture.add_child(destination)
	var mask_mesh := mesh_with_mask()
	check("authored anchored masks admitted", Look.valid_masks(mask_mesh))
	check("default white cannot become wind metadata", not Look.valid_masks(mesh_with_mask(true)))
	check("absent COLOR_0 refused", not Look.valid_masks(BoxMesh.new()))
	var look := Look.new()
	for index in 8:
		var member := MeshInstance3D.new()
		member.name = "CliffTree_Wind%d" % index
		member.mesh = mask_mesh
		member.set_meta("extras", {"ld_foliage": true})
		source.add_child(member)
		member.transform = Transform3D(Basis.from_euler(Vector3(0.25, 0.6, 0.1)) * Basis.from_scale(Vector3(1.2, 0.7, 1.9)), Vector3(index * 3, 0, 0))
	look.prepare_wind(source)
	check("extras masks create finite individual wind instances", look.wind_members.size() == 8)
	var batch := Batch.batch(source, destination)
	check("unchanged static adapter refuses qualified wind shaders", batch.batched_instance_count == 0 and batch.skipped.get("surface_material_override", 0) == 8)
	var expanded := true
	var anchored := true
	var moving := false
	for member in look.wind_members:
		var arrays := member.mesh.surface_get_arrays(0)
		var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var colors: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
		for frame in 180:
			var time := float(frame) / 30.0
			for index in points.size():
				var world := member.global_transform * points[index]
				var offset := drift(world, colors[index], time)
				var local := member.global_transform.affine_inverse() * (world + offset)
				expanded = expanded and member.custom_aabb.has_point(local) and offset.length() <= Look.MAX_WORLD_DRIFT
				if is_zero_approx(colors[index].r):
					anchored = anchored and offset == Vector3.ZERO
				else:
					moving = moving or offset.length() > 0.02
	check("sampled layered wind is nonzero at tips", moving)
	check("zero bend roots exactly fixed at every sampled time", anchored)
	check("rotated nonuniform transformed bounds enclose all sampled motion", expanded)
	look.apply_palette(12.0, 0.12, 0.65, 0.0)
	var material: ShaderMaterial = look.wind_members[0].get_surface_override_material(0)
	look.set_clock(1.25)
	check("renderer uniform receives deterministic wind clock", is_equal_approx(material.get_shader_parameter("wind_clock"), 1.25))
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-55, 15, 0)
	sun.light_energy = 0.6
	fixture.add_child(sun)
	var camera := Camera3D.new()
	fixture.add_child(camera)
	camera.position = Vector3(0, 1, 5)
	camera.current = true
	var shaft := Shaft.new()
	fixture.add_child(shaft)
	shaft.enabled = true
	shaft.bind(source)
	shaft.apply(sun, camera, 12.0, 0.12, 0.0)
	check("unqualified shaft never shines through guessed corridor", not shaft.visible)
	var anchor := Node3D.new()
	anchor.name = "LD_SunShaftAnchor"
	anchor.set_meta("ld_shaft_clearance", true)
	anchor.basis = Basis(Quaternion(Vector3.DOWN, -sun.global_basis.z))
	source.add_child(anchor)
	shaft.bind(source)
	shaft.apply(sun, camera, 12.0, 0.12, 0.0)
	check("qualified sun corridor admits bounded shaft", shaft.visible)
	shaft.apply(sun, camera, 14.0, 1.0, 0.8)
	check("rain weather disables shaft", not shaft.visible)
	shaft.apply(sun, camera, 0.0, 0.12, 0.0)
	check("night disables shaft", not shaft.visible)
	shaft.visible = false
	var captures: Array[String] = []
	if options.has("capture-dir") and DisplayServer.get_name() != "headless":
		shaft.apply(sun, camera, 12.0, 0.12, 0.0)
		await process_frame
		RenderingServer.force_draw(false)
		shaft.visible = false
		# Only one isolated masked test leaf enters this diagnostic viewport.
		for index in look.wind_members.size():
			look.wind_members[index].visible = index == 0
		look.wind_members[0].transform = Transform3D.IDENTITY
		root.size = Vector2i(512, 512)
		root.content_scale_size = Vector2i(512, 512)
		var directory: String = options["capture-dir"]
		DirAccess.make_dir_recursive_absolute(directory)
		for frame in 30:
			look.set_clock(float(frame) / 10.0)
			await process_frame
			RenderingServer.force_draw(false)
			var image := root.get_texture().get_image()
			var path := directory.path_join("fixture-%03d.png" % frame)
			check("actual fixture renderer frame %d" % frame, image != null and image.save_png(path) == OK)
			captures.append(path)
	var passed := true
	for item in checks:
		passed = passed and item.passed
	var report := {"passed": passed, "scope": "synthetic wind/shaft contract, not final cafe visual acceptance", "checks": checks, "captures": captures, "display_server": DisplayServer.get_name()}
	if options.has("report"):
		var path: String = options.report
		DirAccess.make_dir_recursive_absolute(path.get_base_dir())
		var file := FileAccess.open(path, FileAccess.WRITE)
		file.store_string(JSON.stringify(report, "\t") + "\n")
		file.close()
	print(JSON.stringify(report))
	fixture.free()
	quit(0 if passed else 1)
