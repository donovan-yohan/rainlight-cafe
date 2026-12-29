extends SceneTree
## Bounded material contract. Synthetic pixels are not cafe art acceptance.
const Look = preload("res://cel_look.gd")
const Batch = preload("res://static_batch.gd")
var checks: Array[Dictionary] = []

func check(label: String, passed: bool) -> void:
	checks.append({"name": label, "passed": passed})
	if not passed:
		printerr("FAIL: " + label)

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var source := StandardMaterial3D.new()
	source.resource_name = "EV2_Foliage__Canopy"
	var image := Image.create(8, 8, false, Image.FORMAT_RGBA8)
	image.fill(Color(0.6, 0.8, 0.2, 0.0))
	image.set_pixel(4, 4, Color(0.2, 0.7, 0.1, 1.0))
	source.albedo_texture = ImageTexture.create_from_image(image)
	source.uv1_scale = Vector3(2, 3, 1)
	source.uv1_offset = Vector3(0.125, 0.25, 0)
	source.roughness = 0.67
	source.roughness_texture = source.albedo_texture
	source.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
	source.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	var look := Look.new()
	var material: ShaderMaterial = look._convert(source, false)
	check("imported albedo texture retained", material.get_shader_parameter("albedo_map") == source.albedo_texture)
	check("uv1 scale retained", material.get_shader_parameter("uv_scale") == Vector2(2, 3))
	check("uv1 offset retained", material.get_shader_parameter("uv_offset") == Vector2(0.125, 0.25))
	check("roughness scalar retained", is_equal_approx(float(material.get_shader_parameter("surface_roughness")), 0.67))
	check("roughness map retained", material.get_shader_parameter("roughness_map") == source.roughness_texture)
	check("roughness packed green channel retained", material.get_shader_parameter("roughness_channel") == Vector4(0, 1, 0, 0))
	check("textured foliage uses explicit cutout", material.get_shader_parameter("alpha_cutout") == true)
	var fixture := Node3D.new()
	root.add_child(fixture)
	var destination := Node3D.new()
	root.add_child(destination)
	var mesh := QuadMesh.new()
	mesh.material = source
	for index in 8:
		var member := MeshInstance3D.new()
		member.name = "CliffTree_Static%d" % index
		member.mesh = mesh
		fixture.add_child(member)
	look.prepare_wind(fixture)
	check("blend source remains unmodified", source.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA)
	var qualified: BaseMaterial3D = fixture.get_child(0).get_active_material(0)
	check("static blend foliage qualified before batching", qualified.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR)
	var batch := Batch.batch(fixture, destination)
	check("static textured cutouts remain batchable", batch.batched_instance_count == 8)
	look.finish_materials(destination)
	if destination.get_child_count() > 0:
		var batched: ShaderMaterial = destination.get_child(0).multimesh.mesh.surface_get_material(0)
		check("batched cutout retains map", batched.get_shader_parameter("albedo_map") == source.albedo_texture)
		check("batched cutout never receives wind", batched.get_shader_parameter("wind_metadata") == false)
	var roles := ["Wood", "Bark", "Plaster", "Roof", "Rock", "Moss", "Foliage", "Metal", "Ceramic", "Water"]
	var role_ids := {}
	for role in roles:
		var base := StandardMaterial3D.new()
		base.resource_name = "EV2_%s__Fixture" % role
		var converted: ShaderMaterial = look._convert(base, false)
		role_ids[str(converted.get_shader_parameter("material_role"))] = true
	check("ten supported roles have explicit shading identities", role_ids.size() == 10)
	check("role parser is exact and delimited", Look.material_role("EV2_Wood__FG_Walnut") == 1 and Look.material_role("EV2_Woodish__Fake") == 0 and Look.material_role("Other_EV2_Wood__Fake") == 0 and Look.material_role("EV2_Wood") == 0)
	var glow := StandardMaterial3D.new()
	glow.resource_name = "EV2_Emissive__LampPane"
	glow.emission_enabled = true
	glow.emission = Color(0.7, 0.4, 0.12)
	glow.emission_texture = source.albedo_texture
	glow.emission_energy_multiplier = 2.5
	glow.emission_operator = BaseMaterial3D.EMISSION_OP_MULTIPLY
	var glow_material: ShaderMaterial = look._convert(glow, false)
	check("explicit emissive role retains authored energy", is_equal_approx(float(glow_material.get_shader_parameter("glow_strength")), 2.5))
	check("localized emission map retained", glow_material.get_shader_parameter("glow_map") == glow.emission_texture and glow_material.get_shader_parameter("has_glow_map") == true)
	check("emission map operator retained", glow_material.get_shader_parameter("glow_add") == false)
	look.apply_palette(12.0, 0.12, 0.0, 0.0)
	check("day ambient floor is bounded below former self-lit floor", float(material.get_shader_parameter("ambient_strength")) < 0.5)
	var legacy := StandardMaterial3D.new()
	legacy.resource_name = "Walnut"
	legacy.albedo_color = Color(0.3, 0.18, 0.12)
	var fallback: ShaderMaterial = look._convert(legacy, false)
	check("legacy fallback colour remains exact", fallback.get_shader_parameter("base_color") == legacy.albedo_color)
	check("legacy missing texture stays disabled", fallback.get_shader_parameter("has_albedo_map") == false)
	var passed := true
	for item in checks:
		passed = passed and item.passed
	var report := {"passed": passed, "scope": "synthetic texture/material contracts, not final cafe art", "checks": checks}
	var args := OS.get_cmdline_user_args()
	if "--report" in args:
		var path: String = args[args.find("--report") + 1]
		DirAccess.make_dir_recursive_absolute(path.get_base_dir())
		var file := FileAccess.open(path, FileAccess.WRITE)
		file.store_string(JSON.stringify(report, "\t") + "\n")
	print(JSON.stringify(report))
	fixture.free()
	destination.free()
	quit(0 if passed else 1)
