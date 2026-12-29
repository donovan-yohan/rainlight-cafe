extends SceneTree
## Real GLB round-trip + Compatibility pixels. Diagnostic, never final cafe proof.
const Look = preload("res://cel_look.gd")
var checks: Array[Dictionary] = []
var options: Dictionary = {}
var captures: Dictionary = {}
var imported: Node3D
var card: MeshInstance3D
var camera: Camera3D

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	for index in args.size():
		if args[index] in ["--report", "--capture-dir"] and index + 1 < args.size():
			options[args[index].trim_prefix("--")] = args[index + 1]
	call_deferred("run")

func check(label: String, passed: bool) -> void:
	checks.append({"name": label, "passed": passed})
	if not passed:
		printerr("FAIL: " + label)

func quad(label: String, size: Vector2, at: Vector3, material: Material) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.name = label
	var mesh := QuadMesh.new()
	mesh.size = size
	mesh.material = material
	node.mesh = mesh
	node.position = at
	return node

func save_frame(label: String) -> Image:
	for index in 3:
		await process_frame
	RenderingServer.force_draw(false)
	var image := root.get_texture().get_image()
	var path: String = options["capture-dir"].path_join(label + ".png")
	check("native frame " + label, image != null and not image.is_empty() and image.save_png(path) == OK)
	captures[label] = path
	return image

func run() -> void:
	if DisplayServer.get_name() == "headless" or not options.has("capture-dir"):
		printerr("FAIL: native texture fixture requires an actual display and --capture-dir")
		quit(2)
		return
	DirAccess.make_dir_recursive_absolute(options["capture-dir"])
	root.size = Vector2i(768, 512)
	root.content_scale_size = Vector2i(768, 512)
	Engine.max_fps = 30
	var scene := Node3D.new()
	scene.name = "TextureFixture"
	var atlas := Image.create(64, 64, false, Image.FORMAT_RGBA8)
	# Colour dilation in transparent texels avoids black cutout fringes.
	atlas.fill(Color(0.18, 0.52, 0.09, 0))
	for y in 64:
		for x in 64:
			if (x >= 5 and x < 27 and y >= 5 and y < 27) or (x >= 37 and x < 59 and y >= 37 and y < 59) or (x >= 5 and x < 20 and y >= 40 and y < 56):
				atlas.set_pixel(x, y, Color(0.22 + float(y) / 180.0, 0.60, 0.08, 1))
	var leaves := StandardMaterial3D.new()
	leaves.resource_name = "EV2_Foliage__NativeAtlas"
	leaves.albedo_texture = ImageTexture.create_from_image(atlas)
	# Deliberately BLEND, as some imported cards arrive. Runtime must qualify it.
	leaves.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	leaves.cull_mode = BaseMaterial3D.CULL_DISABLED
	scene.add_child(quad("EV2_Foliage__StaticFixture", Vector2(2, 2), Vector3(-1.3, 1.5, 0), leaves))
	var wood_image := Image.create(64, 64, false, Image.FORMAT_RGBA8)
	for y in 64:
		for x in 64:
			wood_image.set_pixel(x, y, Color(0.60, 0.23, 0.08) if x < 32 else Color(0.18, 0.06, 0.025))
	var wood := StandardMaterial3D.new()
	wood.resource_name = "EV2_Wood__NativeUV"
	wood.albedo_texture = ImageTexture.create_from_image(wood_image)
	wood.uv1_scale = Vector3(2, 1, 1)
	wood.uv1_offset = Vector3(0.25, 0, 0)
	wood.roughness = 0.82
	scene.add_child(quad("WoodUV", Vector2(1.5, 2), Vector3(1.9, 1.5, -0.85), wood))
	var export_state := GLTFState.new()
	var document := GLTFDocument.new()
	var glb_path: String = options["capture-dir"].path_join("fixture.glb")
	check("fixture appended to GLTFDocument", document.append_from_scene(scene, export_state) == OK)
	check("actual texture fixture GLB written", document.write_to_filesystem(export_state, glb_path) == OK)
	scene.free()
	var state := GLTFState.new()
	check("actual GLB reimport succeeds", document.append_from_file(glb_path, state) == OK)
	imported = document.generate_scene(state)
	root.add_child(imported)
	card = imported.find_child("EV2_Foliage__StaticFixture", true, false) as MeshInstance3D
	var wood_node := imported.find_child("WoodUV", true, false) as MeshInstance3D
	check("imported card semantic survives", card != null)
	var source: BaseMaterial3D = card.get_active_material(0)
	check("embedded albedo image survives actual glTF import", source.albedo_texture != null and source.albedo_texture.get_width() == 64)
	check("UV0 survives actual glTF import", card.mesh.surface_get_arrays(0)[Mesh.ARRAY_TEX_UV].size() == 4)
	var wood_source: BaseMaterial3D = wood_node.get_active_material(0)
	check("UV1 transform survives actual glTF import", wood_source.uv1_scale.is_equal_approx(Vector3(2, 1, 1)) and wood_source.uv1_offset.is_equal_approx(Vector3(0.25, 0, 0)))
	var normals: PackedVector3Array = card.mesh.surface_get_arrays(0)[Mesh.ARRAY_NORMAL].duplicate()
	var look := Look.new()
	look.prepare_wind(imported)
	look.finish_materials(imported)
	look.apply_palette(12, 0.12, 0, 0)
	var converted: ShaderMaterial = card.get_active_material(0)
	check("actual imported texture reaches cel shader", converted.get_shader_parameter("albedo_map") == source.albedo_texture)
	check("authored normals survive adapter", card.mesh.surface_get_arrays(0)[Mesh.ARRAY_NORMAL] == normals)
	check("static card stays static", look.wind_members.is_empty())
	var receiver := StandardMaterial3D.new()
	receiver.resource_name = "EV2_Plaster__Receiver"
	receiver.albedo_color = Color(0.75, 0.72, 0.57)
	var backdrop := quad("Receiver", Vector2(7, 4.4), Vector3(0, 1.5, -1), receiver)
	backdrop.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	imported.add_child(backdrop)
	look.finish_materials(imported)
	look.apply_palette(12, 0.12, 0, 0)
	var sun := DirectionalLight3D.new()
	imported.add_child(sun)
	sun.rotation_degrees = Vector3(-15, -35, 0)
	sun.light_energy = 1.1
	sun.shadow_enabled = false
	sun.directional_shadow_max_distance = 20
	sun.shadow_blur = 0
	sun.shadow_bias = 0.025
	sun.shadow_normal_bias = 0.6
	camera = Camera3D.new()
	imported.add_child(camera)
	camera.position = Vector3(0, 1.5, 7)
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = 7.6
	camera.near = 0.1
	camera.far = 20
	camera.current = true
	var environment := WorldEnvironment.new()
	environment.environment = Environment.new()
	environment.environment.background_mode = Environment.BG_COLOR
	environment.environment.background_color = Color(0.12, 0.16, 0.22)
	environment.environment.ambient_light_energy = 0
	imported.add_child(environment)
	var cutout := await save_frame("cutout")
	converted.set_shader_parameter("alpha_cutout", false)
	var opaque := await save_frame("opaque-control")
	card.visible = false
	var background := await save_frame("hidden-control")
	card.visible = true
	converted.set_shader_parameter("alpha_cutout", true)
	# Bounded world-space sample centres avoid antialiased cutout boundaries.
	var hole_point := camera.unproject_position(Vector3(-1.3, 1.5, 0))
	var leaf_point := camera.unproject_position(Vector3(-1.3 - 0.5, 1.5 + 0.5, 0))
	var hole := Vector2i(hole_point)
	var leaf := Vector2i(leaf_point)
	check("visible transparent centre reveals receiver", cutout.get_pixelv(hole).is_equal_approx(background.get_pixelv(hole)))
	check("opaque control fills same centre", not opaque.get_pixelv(hole).is_equal_approx(background.get_pixelv(hole)))
	check("opaque leaf texel remains painted", not cutout.get_pixelv(leaf).is_equal_approx(background.get_pixelv(leaf)))
	var stripe_values: Array[float] = []
	for x in [-0.6, -0.3, 0.0, 0.3, 0.6]:
		var point := Vector2i(camera.unproject_position(Vector3(1.9 + x, 1.5, -0.85)))
		var pixel := cutout.get_pixelv(point)
		stripe_values.append(pixel.r + pixel.g + pixel.b)
	check("rendered UV scale and offset produce expected five stripe samples", stripe_values[0] > stripe_values[1] * 1.5 and stripe_values[2] > stripe_values[1] * 1.5 and stripe_values[2] > stripe_values[3] * 1.5 and stripe_values[4] > stripe_values[3] * 1.5)
	# Capture scene depth through the real engine depth buffer. No proxy geometry.
	var depth_shader := Shader.new()
	depth_shader.code = "shader_type spatial; render_mode unshaded, cull_disabled, fog_disabled, depth_test_disabled, depth_draw_never; uniform sampler2D depth_map : hint_depth_texture, filter_nearest; void vertex(){ POSITION = vec4(VERTEX.xy, 1.0, 1.0); } void fragment(){ float d=texture(depth_map,SCREEN_UV).r; vec4 p=INV_PROJECTION_MATRIX*vec4(SCREEN_UV*2.0-1.0,d*2.0-1.0,1.0); float z=-p.z/p.w/20.0; ALBEDO=vec3(z); }"
	var depth_material := ShaderMaterial.new()
	depth_material.shader = depth_shader
	var depth_quad := quad("DepthProbe", Vector2(2, 2), Vector3(0, 1.5, 6), depth_material)
	depth_quad.extra_cull_margin = 100
	depth_quad.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	imported.add_child(depth_quad)
	var cutout_depth := await save_frame("depth-cutout")
	converted.set_shader_parameter("alpha_cutout", false)
	var opaque_depth := await save_frame("depth-opaque-control")
	card.visible = false
	var hidden_depth := await save_frame("depth-hidden-control")
	check("cutout hole writes no rectangular depth", cutout_depth.get_pixelv(hole).is_equal_approx(hidden_depth.get_pixelv(hole)))
	check("opaque control writes nearer hole depth", not opaque_depth.get_pixelv(hole).is_equal_approx(hidden_depth.get_pixelv(hole)))
	check("painted leaf writes nearer depth", not cutout_depth.get_pixelv(leaf).is_equal_approx(hidden_depth.get_pixelv(leaf)))
	depth_quad.visible = false
	card.visible = true
	converted.set_shader_parameter("alpha_cutout", true)
	sun.shadow_enabled = true
	cutout = await save_frame("shadow-cutout")
	converted.set_shader_parameter("alpha_cutout", false)
	opaque = await save_frame("shadow-opaque-control")
	card.visible = false
	background = await save_frame("shadow-hidden-control")
	# Real shadow-only samples are behind card but outside its projected rectangle.
	# Compare against both no-caster and rectangular opaque-caster controls.
	var shadow_pixels := 0
	var shadow_holes := 0
	for y in range(140, 370):
		for x in range(370, 440):
			var a := cutout.get_pixel(x, y)
			var b := background.get_pixel(x, y)
			var c := opaque.get_pixel(x, y)
			if not c.is_equal_approx(b):
				if not a.is_equal_approx(b):
					shadow_pixels += 1
				else:
					shadow_holes += 1
	check("directional shadow retains leaf silhouettes", shadow_pixels > 20)
	check("directional shadow retains transparent gaps", shadow_holes > 20)
	# Same actual imported card family, now consumed by the static MultiMesh path.
	wood_node.visible = false
	sun.shadow_enabled = false
	# Keep all eight instances in one positive 64m spatial cell. The camera and
	# receiver move with the fixture, so the pixels stay the same.
	imported.position.x += 10.0
	var static_source := Node3D.new()
	var batches := Node3D.new()
	imported.add_child(static_source)
	imported.add_child(batches)
	var static_mesh := card.mesh.duplicate() as Mesh
	static_mesh.surface_set_material(0, source)
	for index in 8:
		var member := MeshInstance3D.new()
		member.name = "EV2_Foliage__Batch%d" % index
		member.mesh = static_mesh
		static_source.add_child(member)
		member.position = Vector3(-2.25 + float(index % 4) * 1.5, 0.7 + float(index / 4) * 1.6, 0)
		member.scale = Vector3.ONE * 0.5
	var batch_look := Look.new()
	batch_look.prepare_wind(static_source)
	batch_look.finish_materials(static_source)
	batch_look.apply_palette(12, 0.12, 0, 0)
	var individual := await save_frame("static-individual")
	# Recreate only the admitted standard-material seam before static batching.
	for member in static_source.get_children():
		member.mesh = static_mesh
	batch_look = Look.new()
	batch_look.prepare_wind(static_source)
	var batch_report: Dictionary = load("res://static_batch.gd").batch(static_source, batches)
	check("actual imported BLEND cutouts enter static batches", batch_report.batched_instance_count == 8)
	batch_look.finish_materials(batches)
	batch_look.apply_palette(12, 0.12, 0, 0)
	var batched := await save_frame("static-batched")
	check("native static cutout batch is pixel-identical to individual path", individual.get_data() == batched.get_data())
	var passed := true
	for entry in checks:
		passed = passed and entry.passed
	var report := {"passed": passed, "scope": "native synthetic imported-texture/cutout/depth/shadow fixture, not final cafe proof", "display_server": DisplayServer.get_name(), "renderer": RenderingServer.get_current_rendering_method(), "checks": checks, "captures": captures, "glb": glb_path, "uv_stripe_samples": stripe_values, "shadow_leaf_pixels": shadow_pixels, "shadow_gap_pixels": shadow_holes, "samples": {"hole": [hole.x, hole.y], "leaf": [leaf.x, leaf.y]}}
	if options.has("report"):
		var file := FileAccess.open(options.report, FileAccess.WRITE)
		file.store_string(JSON.stringify(report, "\t") + "\n")
	print(JSON.stringify(report))
	imported.free()
	quit(0 if passed else 1)
