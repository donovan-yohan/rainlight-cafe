extends RefCounted
## One-shot imported-material adapter plus one shared deterministic wind clock.
## Qualify textured cutouts before the static adapter; finite wind stays individual.
const SURFACE = preload("res://cel_surface.gdshader")
const MAX_WORLD_DRIFT := 0.17 # Conservative sphere around <=sqrt(.14^2+.025^2).
var materials: Array[ShaderMaterial] = []
var wind_members: Array[MeshInstance3D] = []
var report: Dictionary = {"adapter": "cel-textured-roles-cutout-v2", "unsupported_material_features": [], "textured_materials": 0, "cutout_materials": 0, "wind_instances": 0, "static_unmasked": 0, "refused_masks": [], "world_deformation_radius_m": MAX_WORLD_DRIFT, "wind_batched": false}
var _material_cache: Dictionary = {}
var _mesh_cache: Dictionary = {}
var _cutout_mesh_cache: Dictionary = {}
var _cutout_material_cache: Dictionary = {}
const ROLES := ["Wood", "Bark", "Plaster", "Roof", "Rock", "Moss", "Foliage", "Metal", "Ceramic", "Water", "Emissive"]
# 0 is the legacy family. Exact EV2 role is delimited, never substring-guessed.
static func material_role(label: String) -> int:
	if not label.begins_with("EV2_") or "__" not in label:
		return 0
	return ROLES.find(label.trim_prefix("EV2_").split("__", true, 1)[0]) + 1

func _qualify_cutout(source: Material) -> Material:
	if not source is BaseMaterial3D or material_role(source.resource_name) != 7 or source.albedo_texture == null:
		return source
	var key := source.get_instance_id()
	if _cutout_material_cache.has(key):
		return _cutout_material_cache[key]
	var result := source.duplicate() as BaseMaterial3D
	result.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	result.alpha_scissor_threshold = source.alpha_scissor_threshold if source.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR else 0.5
	# COLOR_0 is wind data, never an albedo multiplier, including pre-batch copies.
	result.vertex_color_use_as_albedo = false
	_cutout_material_cache[key] = result
	return result

func prepare_cutouts(root: Node) -> void:
	# Standard-material copies keep the existing strict static-batch admission.
	# No generic shader admission, no sorted transparency, no source mutation.
	for node in root.find_children("*", "MeshInstance3D", true, false):
		var member := node as MeshInstance3D
		if member.mesh == null:
			continue
		var key := member.mesh.get_instance_id()
		if not _cutout_mesh_cache.has(key):
			var mesh: Mesh = member.mesh
			for surface in mesh.get_surface_count():
				var source := mesh.surface_get_material(surface)
				var qualified := _qualify_cutout(source)
				if source != qualified:
					if mesh == member.mesh:
						mesh = mesh.duplicate() as Mesh
					mesh.surface_set_material(surface, qualified)
			_cutout_mesh_cache[key] = mesh
		member.mesh = _cutout_mesh_cache[key]
		member.material_override = _qualify_cutout(member.material_override)
		for surface in member.mesh.get_surface_count():
			var override := member.get_surface_override_material(surface)
			if override != null:
				member.set_surface_override_material(surface, _qualify_cutout(override))

static func metadata(node: Node, key: String, fallback: Variant = null) -> Variant:
	if node.has_meta(key):
		return node.get_meta(key)
	var extras: Variant = node.get_meta("extras", {})
	return extras.get(key, fallback) if extras is Dictionary else fallback

static func semantic_foliage(node: MeshInstance3D) -> bool:
	var label := str(node.name)
	return label.begins_with("EV2_Foliage__") or label.begins_with("PlanterMapleLeaf_") or label.begins_with("MapleLeaf_") or label.begins_with("LD_Maple") or label.begins_with("CliffTree_") or label == "Stoneforest_LedgeGrasses"

static func valid_masks(mesh: Mesh) -> bool:
	if mesh == null or mesh.get_surface_count() == 0:
		return false
	var has_root := false
	var has_tip := false
	for surface in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(surface)
		var colors: PackedColorArray = arrays[Mesh.ARRAY_COLOR] if arrays[Mesh.ARRAY_COLOR] != null else PackedColorArray()
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		if colors.is_empty() or colors.size() != vertices.size():
			return false
		for color in colors:
			if not is_finite(color.r) or not is_finite(color.g) or not is_finite(color.b) or not is_equal_approx(color.a, 1.0) or minf(color.r, minf(color.g, color.b)) < 0.0 or maxf(color.r, maxf(color.g, color.b)) > 1.0:
				return false
			has_root = has_root or color.r <= 0.0001
			has_tip = has_tip or color.r > 0.05
	# Default white, missing colours, and unanchored all-tip masks are refused.
	return has_root and has_tip

func prepare_wind(root: Node3D) -> void:
	prepare_cutouts(root)
	for node in root.find_children("*", "MeshInstance3D", true, false):
		var member := node as MeshInstance3D
		if not semantic_foliage(member):
			continue
		if not bool(metadata(member, "ld_foliage", false)):
			report.static_unmasked += 1
			continue
		if not valid_masks(member.mesh) or not member.global_transform.is_finite() or absf(member.global_basis.determinant()) < 0.000001 or member.skin != null:
			report.refused_masks.append(str(member.name))
			continue
		# Install shader overrides before static batching. Its qualified adapter
		# explicitly refuses these individual deformed instances.
		for surface in member.mesh.get_surface_count():
			member.set_surface_override_material(surface, _convert(member.get_active_material(surface), true))
		# World drift becomes a local axis-aligned expansion through the full
		# inverse basis, supporting rotation and positive nonuniform scale.
		var inverse := member.global_basis.inverse()
		var extent := Vector3(inverse.transposed().x.length(), inverse.transposed().y.length(), inverse.transposed().z.length()) * MAX_WORLD_DRIFT
		var bounds := member.custom_aabb if member.custom_aabb.size != Vector3.ZERO else member.get_aabb()
		member.custom_aabb = AABB(bounds.position - extent, bounds.size + extent * 2.0)
		member.set_meta("ld_wind_world_radius", MAX_WORLD_DRIFT)
		wind_members.append(member)
	report.wind_instances = wind_members.size()

func finish_materials(root: Node) -> void:
	for node in root.find_children("*", "GeometryInstance3D", true, false):
		if node is MeshInstance3D:
			var member := node as MeshInstance3D
			if wind_members.has(member) or metadata(member,"forest_version") == 1:
				continue
			if member.material_override != null:
				member.material_override = _convert(member.material_override, false)
			member.mesh = _convert_mesh(member.mesh)
			for surface in member.mesh.get_surface_count():
				if member.get_surface_override_material(surface) != null:
					member.set_surface_override_material(surface, _convert(member.get_surface_override_material(surface), false))
		elif node is MultiMeshInstance3D and str(node.name).begins_with("FoliageBatch_"):
			# Existing static batches retain exactly their transforms and bounds.
			var batch := node as MultiMeshInstance3D
			batch.multimesh.mesh = _convert_mesh(batch.multimesh.mesh)
			if batch.material_override != null:
				batch.material_override = _convert(batch.material_override, false)
	report.materials = materials.size()

func _convert_mesh(source: Mesh) -> Mesh:
	if source == null:
		return null
	var key := source.get_instance_id()
	if _mesh_cache.has(key):
		return _mesh_cache[key]
	var result := source.duplicate() as Mesh
	for surface in result.get_surface_count():
		result.surface_set_material(surface, _convert(source.surface_get_material(surface), false))
	_mesh_cache[key] = result
	return result

func _convert(source: Material, wind: bool) -> Material:
	if source is ShaderMaterial:
		return source
	var key := "%s:%s" % [source.get_instance_id() if source != null else 0, wind]
	if _material_cache.has(key):
		return _material_cache[key]
	var material := ShaderMaterial.new()
	material.shader = SURFACE
	material.resource_name = "Cel_" + (source.resource_name if source != null else "fallback")
	var color := Color(0.45, 0.45, 0.45)
	var emission := Color.BLACK
	var emission_energy := 0.0
	if source is BaseMaterial3D:
		color = source.albedo_color
		if source.emission_enabled:
			emission = source.emission
			emission_energy = source.emission_energy_multiplier if material_role(source.resource_name) == 11 else minf(source.emission_energy_multiplier, 0.7)
	var label := source.resource_name if source != null else "fallback"
	var role := material_role(label)
	var lower := label.to_lower()
	material.set_shader_parameter("base_color", color)
	material.set_shader_parameter("material_role", role)
	var authored_finish := 1 if label == "EV2_Ceramic__TeaHoneyIvoryIndigo" else (2 if label == "EV2_Foliage__ArtSliceMaple" else 0)
	if label.begins_with("EV2_Rock__Stoneforest_Landing") or label.begins_with("EV2_Wood__Stoneforest_Landing"):
		authored_finish = 3
	if label.begins_with("EV2_Foliage__Stoneforest_Litter"):
		authored_finish = 4
	if label.contains("__Stoneforest_Eave_") or label.contains("__Stoneforest_Hip_"):
		authored_finish = 5
	if label.contains("__Stoneforest_Shutter_"):
		authored_finish = 6
	material.set_shader_parameter("authored_finish", authored_finish)
	material.set_shader_parameter("glow_color", emission)
	material.set_shader_parameter("glow_strength", emission_energy)
	material.set_shader_parameter("highlight_strength", 0.22 if role == 8 else (0.12 if role == 9 else (0.07 if role == 10 else (0.12 if "brasshighlight" in lower or "ceramic" in lower or "amberglaze" in lower else 0.0))))
	material.set_shader_parameter("wind_metadata", wind)
	if source is BaseMaterial3D:
		material.set_shader_parameter("has_glow_map", source.emission_enabled and source.emission_texture != null)
		material.set_shader_parameter("glow_map", source.emission_texture)
		material.set_shader_parameter("glow_add", source.emission_operator == BaseMaterial3D.EMISSION_OP_ADD)
		material.set_shader_parameter("has_albedo_map", source.albedo_texture != null)
		material.set_shader_parameter("albedo_map", source.albedo_texture)
		material.set_shader_parameter("uv_scale", Vector2(source.uv1_scale.x, source.uv1_scale.y))
		material.set_shader_parameter("uv_offset", Vector2(source.uv1_offset.x, source.uv1_offset.y))
		material.set_shader_parameter("surface_roughness", source.roughness)
		material.set_shader_parameter("has_roughness_map", source.roughness_texture != null)
		material.set_shader_parameter("roughness_map", source.roughness_texture)
		var channels := [Vector4(1, 0, 0, 0), Vector4(0, 1, 0, 0), Vector4(0, 0, 1, 0), Vector4(0, 0, 0, 1), Vector4(0.333333, 0.333333, 0.333333, 0)]
		material.set_shader_parameter("roughness_channel", channels[source.roughness_texture_channel])
		var cutout: bool = (role == 7 and source.albedo_texture != null) or source.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
		material.set_shader_parameter("alpha_cutout", cutout)
		material.set_shader_parameter("alpha_cutoff", source.alpha_scissor_threshold if source.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR else 0.5)
		material.set_shader_parameter("repeat_uv", source.texture_repeat)
		if source.albedo_texture != null:
			report.textured_materials += 1
		if cutout:
			report.cutout_materials += 1
		# These are deliberately outside the admitted albedo/roughness/emission
		# contract. Surface them in the receipt rather than silently losing maps.
		var unsupported: Array[String] = []
		if source.normal_enabled and source.normal_texture != null:
			unsupported.append("normal map (authored geometry normals retained)")
		if source.ao_enabled and source.ao_texture != null:
			unsupported.append("ambient occlusion map")
		if source.metallic_texture != null:
			unsupported.append("metallic map (use Metal role for compact graphic accent)")
		if source.uv1_triplanar or source.albedo_texture_force_srgb:
			unsupported.append("triplanar/forced sRGB source flags")
		if not unsupported.is_empty():
			report.unsupported_material_features.append({"material": label, "features": unsupported})

	materials.append(material)
	_material_cache[key] = material
	return material

func apply_palette(hour: float, cloud: float, wind: float, clock: float) -> void:
	var elevation := sin((hour - 6.0) / 24.0 * TAU)
	var daylight := smoothstep(-0.12, 0.35, elevation)
	var tint := Color(0.57, 0.66, 0.88).lerp(Color(0.45, 0.61, 0.65), daylight)
	tint = tint.lerp(Color(0.48, 0.58, 0.64), cloud * daylight * 0.45)
	for material in materials:
		material.set_shader_parameter("shadow_tint", Vector3(tint.r, tint.g, tint.b))
		material.set_shader_parameter("ambient_strength", lerpf(0.20, 0.34 + cloud * 0.08, daylight))
		material.set_shader_parameter("sky_bounce", Color(0.12,0.18,0.31).lerp(Color(0.42,0.61,0.70).lerp(Color(0.38,0.44,0.48),cloud),daylight))
		material.set_shader_parameter("cloud_response", clampf(cloud,0.0,1.0))
		material.set_shader_parameter("wind_strength", clampf(wind, 0.0, 1.0))
		material.set_shader_parameter("wind_clock", clock)

func set_clock(clock: float) -> void:
	for material in materials:
		if bool(material.get_shader_parameter("wind_metadata")):
			material.set_shader_parameter("wind_clock", clock)
