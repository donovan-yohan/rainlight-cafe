extends Node3D
## Authored patches only. No runtime forest geometry, terrain or coverage generation.
const Look = preload("res://cel_look.gd")
const FIELD = preload("res://forest_field.gdshader")
const AIR = preload("res://gorge_atmosphere.gdshader")
const CLOUD_BANKS = preload("res://assets/sculpted-cloud-banks.png")
const SCENE_MANIFEST := "res://assets/forest/manifest.json"
const MAX_PATCHES := 256
const MAX_PROXIES := 4096
var manifest_path := SCENE_MANIFEST
var forest_required := true # False only for explicit --no-forest diagnostic.
var clouds_enabled := true
var camera: Camera3D
var materials: Array[ShaderMaterial] = []
var composite: MeshInstance3D
var air_material: ShaderMaterial
var sky_material: ShaderMaterial
var _palette_key := Vector4(-1, -1, -1, -1)
var _palette_sun := Vector3.ZERO
const CORRIDORS := 12
const CORRIDOR_RADIUS := 6.0
const CORRIDOR_HEIGHT := 10.0
const CORRIDOR_LENGTH := 160.0
const MAX_BVH_TRIANGLES := 1000000
var proxies: Array[Dictionary] = []
var _query_aabbs := 0
var _query_triangles := 0
var report: Dictionary = {"bound": false, "active_patches": 0, "approximation": "Compatibility endpoint depth/height air and 12 finite sun-oriented sampled corridors. Cached static triangle BVHs, conservative moving bounds. Not native volumetrics, continuous visibility or distant sun shadows.", "limits": {"forest_texture_samples_per_fragment": 2, "composite_texture_samples_max": 6, "composite_draws": 1, "screen_color_copies": 1, "depth_copies": 1, "noise_size": [256,256], "noise_rgba8_mips_bytes": 349524, "cpu_forest_regeneration_per_frame": 0, "bvh_generation_per_frame": 0, "max_bvh_triangles": MAX_BVH_TRIANGLES, "max_patch_chunks": MAX_PATCHES, "max_obscurance_proxies": MAX_PROXIES, "sun_corridors": CORRIDORS, "sun_corridor_rays_max": 60, "shader_analytic_corridor_tests_max": CORRIDORS, "shaft_extra_texture_samples": 0, "corridor_radius_m": CORRIDOR_RADIUS, "corridor_length_m": CORRIDOR_LENGTH, "corridor_height_above_view_samples_m": CORRIDOR_HEIGHT, "sunward_query_length_m": 1800.0, "aabb_tests_per_state_change_max": 60*MAX_PROXIES, "bvh_queries_per_state_change_max": 60*MAX_PROXIES}}
var _last_obscurance := ""
var _frozen_clock := 0.0
var _was_moving := true
var _published_clock := -INF
var _published_hour := -INF
var _published_cloud := -INF
var _published_rain := -INF
var _published_sun := Color()
var _published_motion := false
var _published_air := false
var _published_clouds := false

func bind(source: Node3D, target_camera: Camera3D) -> String:
	if report.bound or composite != null:
		return "ForestAtmosphere.bind is one-shot; retire the owner before rebinding."
	if source == null or target_camera == null:
		return "Forest requires an actual source and camera."
	camera = target_camera
	if forest_required:
		var error := _bind_fields(source)
		if not error.is_empty():
			report.error = error
			return error
	else:
		report.diagnostic = "--no-forest: retained source, forest completion NOT claimed"
	var proxy_error := _collect_proxies(source)
	if not proxy_error.is_empty():
		return proxy_error
	_make_composite()
	report.bound = true
	return ""

func _bind_fields(source: Node3D) -> String:
	if not FileAccess.file_exists(manifest_path):
		return "Forest manifest missing: " + manifest_path + ". Final startup requires authored active patches; --no-forest is diagnostic only."
	var parser := JSON.new()
	if parser.parse(FileAccess.get_file_as_string(manifest_path)) != OK or not parser.data is Dictionary:
		return "Malformed forest manifest JSON."
	var data: Dictionary = parser.data
	if data.get("version") != 1 or data.get("normal_frame") != "godot_world_y_up" or not data.get("patches") is Array or not data.get("retired_nodes") is Array or not data.get("field_texture") is String:
		return "Forest manifest v1/frame/patches/retired_nodes/field_texture contract mismatch."
	if data.patches.is_empty() or data.patches.size() > MAX_PATCHES:
		return "Forest manifest must have 1..256 active authored patches."
	var field_path: String = data.field_texture
	if not field_path.ends_with(".png") or not FileAccess.file_exists(field_path):
		return "Missing actual linear forest PNG field: " + field_path
	var field_hash := FileAccess.get_sha256(field_path)
	if manifest_path == SCENE_MANIFEST and (field_hash.is_empty() or data.get("field_sha256") != field_hash or data.get("glb_sha256") != FileAccess.get_sha256("res://assets/rainlight-cafe.glb")):
		return "Sky and Valley requires its matched forest GLB and canopy field. Rebuild the successor pair."
	var image := Image.load_from_file(field_path)
	if image == null or image.is_empty() or image.get_width() < 2 or image.get_height() < 2 or image.get_width() > 4096 or image.get_height() > 4096 or image.get_format() != Image.FORMAT_RGBA8:
		return "Forest field must decode as bounded 2..4096 RGBA8 PNG."
	image.generate_mipmaps()
	var field := ImageTexture.create_from_image(image)
	var names := {}
	var ids := {}
	var inventory := {}
	var meshes: Array[Node] = source.find_children("*", "MeshInstance3D", true, false)
	if source is MeshInstance3D:
		meshes.push_front(source)
	for node in meshes:
		if Look.metadata(node,"forest_version") != null or Look.metadata(node,"forest_patch_id") != null:
			var id: Variant = Look.metadata(node,"forest_patch_id")
			if not id is String or str(id).is_empty() or inventory.has(id):
				return "Unknown/missing/duplicate imported forest patch ID."
			inventory[id] = node
	# Validate EVERYTHING before installing any overrides.
	var accepted: Array[Dictionary] = []
	for entry in data.patches:
		if not entry is Dictionary or not entry.get("node") is String or not entry.get("patch_id") is String or entry.get("kind") not in ["canopy","grove","ridge"] or not (entry.get("motion_radius_m") is float or entry.get("motion_radius_m") is int):
			return "Malformed forest patch entry."
		var radius := float(entry.motion_radius_m)
		if entry.node.is_empty() or entry.patch_id.is_empty() or names.has(entry.node) or ids.has(entry.patch_id) or not is_finite(radius) or radius < 0.0 or radius > 0.2:
			return "Duplicate/empty patch identity or invalid motion radius."
		names[entry.node] = true
		ids[entry.patch_id] = true
		var matches := source.find_children(str(entry.node), "", true, false)
		if str(source.name) == entry.node:
			matches.push_front(source)
		if matches.size() != 1 or not matches[0] is MeshInstance3D or inventory.get(entry.patch_id) != matches[0]:
			return "Forest node/ID mismatch: " + entry.node
		var node := matches[0] as MeshInstance3D
		if Look.metadata(node,"forest_version") != 1 or Look.metadata(node,"forest_kind") != entry.kind or Look.metadata(node,"forest_motion_radius_m") != radius or bool(Look.metadata(node,"ld_foliage",false)):
			return "Forest extras disagree with manifest: " + entry.node
		if node.material_override != null:
			return "Forest node-wide material override would hide dedicated surface overrides."
		if not node.is_visible_in_tree() or node.mesh == null or node.mesh.get_surface_count() == 0 or node.skin != null or not node.global_transform.is_finite() or absf(node.global_basis.determinant()) < 0.000001:
			return "Invalid forest mesh/transform/visibility: " + entry.node
		if entry.kind == "canopy" and radius > 0.0:
			return "Far canopy positions must remain static."
		if radius > 0.0 and not Look.valid_masks(node.mesh):
			return "Moving forest patch needs anchored COLOR_0 masks."
		for surface in node.mesh.get_surface_count():
			var arrays := node.mesh.surface_get_arrays(surface)
			var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV] if arrays[Mesh.ARRAY_TEX_UV] != null else PackedVector2Array()
			var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL] if arrays[Mesh.ARRAY_NORMAL] != null else PackedVector3Array()
			if uv.size() != vertices.size() or normals.size() != vertices.size():
				return "Forest needs actual matching primary UV and exported normals."
			for index in vertices.size():
				if not vertices[index].is_finite() or not normals[index].is_finite() or normals[index].length_squared() < 0.5 or not uv[index].is_finite():
					return "Nonfinite/invalid forest vertex/normal/UV."
			var preview := node.get_active_material(surface) as StandardMaterial3D
			if preview == null or preview.resource_name not in ["ForestPatch__v1","ForestEdge__v1"] or preview.albedo_texture == null or not preview.albedo_color.is_equal_approx(Color.WHITE) or preview.uv1_triplanar or preview.normal_enabled:
				return "Forest requires white-factor standard preview atlas material, primary UVs, no tangent normal map."
			if preview.transparency not in [BaseMaterial3D.TRANSPARENCY_DISABLED,BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR]:
				return "Forest preview BLEND is refused; use opaque or explicit MASK."
			if preview.albedo_texture.get_width() != image.get_width() or preview.albedo_texture.get_height() != image.get_height():
				return "Forest albedo and field atlas dimensions must match."
			accepted.append({"node":node,"surface":surface,"preview":preview,"radius":radius,"kind":entry.kind})
	if inventory.size() != ids.size():
		return "Imported tagged forest contains IDs absent from manifest."
	var retired := {}
	for label in data.retired_nodes:
		if not label is String or label.is_empty() or retired.has(label) or names.has(label):
			return "Invalid/duplicate retired forest name."
		retired[label] = true
		for node in source.find_children(label,"",true,false):
			if node is GeometryInstance3D and node.is_visible_in_tree():
				return "Retired source mesh survives: " + label
			for child in node.find_children("*","GeometryInstance3D",true,false):
				if child.is_visible_in_tree():
					return "Retired source descendant survives: " + label
	for entry in accepted:
		var node: MeshInstance3D = entry.node
		var preview: StandardMaterial3D = entry.preview
		var material := ShaderMaterial.new()
		material.shader = FIELD
		material.set_shader_parameter("albedo_map",preview.albedo_texture)
		material.set_shader_parameter("field_map",field)
		material.set_shader_parameter("base_color",preview.albedo_color)
		material.set_shader_parameter("uv_scale",Vector2(preview.uv1_scale.x,preview.uv1_scale.y))
		material.set_shader_parameter("uv_offset",Vector2(preview.uv1_offset.x,preview.uv1_offset.y))
		material.set_shader_parameter("repeat_uv",preview.texture_repeat)
		material.set_shader_parameter("alpha_cutout",preview.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR)
		material.set_shader_parameter("alpha_cutoff",preview.alpha_scissor_threshold)
		material.set_shader_parameter("motion_radius",entry.radius)
		material.set_shader_parameter("far_patch",entry.kind == "canopy")
		node.set_surface_override_material(entry.surface,material)
		materials.append(material)
		var inverse := node.global_basis.inverse()
		var extent := Vector3(inverse.transposed().x.length(),inverse.transposed().y.length(),inverse.transposed().z.length())*float(entry.radius)
		var box := node.get_aabb()
		node.custom_aabb = AABB(box.position-extent,box.size+extent*2.0)
	report.active_patches = ids.size()
	report.patch_surface_draws = accepted.size()
	report.field_dimensions = [image.get_width(),image.get_height()]
	report.field_rgba8_mips_bytes = image.get_data_size()
	report.manifest_sha256 = FileAccess.get_sha256(manifest_path)
	report.field_sha256 = field_hash
	return ""

func _collect_proxies(source: Node3D) -> String:
	# Snapshot BEFORE batching/material conversion. Cache each shared mesh once.
	# Deliberately one-shot: source topology/transforms/visibility must stay static
	# for this owner's lifetime. A changed source requires retiring and rebinding.
	var cache := {}
	var triangles := 0
	var moving := 0
	var members := source.find_children("*","MeshInstance3D",true,false)
	if source is MeshInstance3D: members.push_front(source)
	for node in members:
		var member := node as MeshInstance3D
		if not member.is_visible_in_tree() or member.mesh == null: continue
		if not member.global_transform.is_finite() or absf(member.global_basis.determinant()) < 0.000001 or member.skin != null:
			return "Static obscurance needs finite invertible unskinned source transforms."
		var local_box := member.custom_aabb if member.custom_aabb.size != Vector3.ZERO else member.get_aabb()
		var dynamic := bool(Look.metadata(member,"ld_foliage",false)) or float(Look.metadata(member,"forest_motion_radius_m",0.0)) > 0.0
		var box := (member.global_transform*local_box).grow(0.4 if dynamic else 0.001)
		if not box.position.is_finite() or not box.size.is_finite(): return "Nonfinite source obscurance proxy."
		var bvh: TriangleMesh
		if dynamic:
			moving += 1
		else:
			var key := member.mesh.get_instance_id()
			if not cache.has(key):
				var faces := member.mesh.get_faces()
				triangles += faces.size()/3
				if triangles > MAX_BVH_TRIANGLES: return "Source exceeds bounded cached triangle budget."
				bvh = TriangleMesh.new()
				if faces.is_empty() or not bvh.create_from_faces(faces): return "Cannot build actual source triangle BVH: "+str(member.name)
				cache[key] = bvh
			bvh = cache[key]
		proxies.append({"box":box,"inverse":member.global_transform.affine_inverse(),"bvh":bvh,"name":str(member.name)})
		if proxies.size() > MAX_PROXIES: return "Source exceeds bounded 4096 obscurance proxies."
	report.obscurance = {"proxy_count":proxies.size(),"cached_bvhs":cache.size(),"cached_triangles":triangles,"moving_conservative_bounds":moving,"method":"12 independent finite sun-oriented corridors, five sunward samples each; world AABB broadphase then cached local triangle BVH", "bind_lifetime":"One static source snapshot before batching; retire/rebind on source geometry, transform or visibility change. BVHs built once at bind, never in apply.","limitations":"Five rays qualify each finite corridor, not continuous/per-pixel sun visibility. Cutout triangles treated opaque; moving leaves use conservative expanded bounds. No distant shadow-map or native volumetric claim."}
	return ""

func _sun_blocker(begin: Vector3, end: Vector3) -> String:
	for proxy in proxies:
		_query_aabbs += 1
		var box: AABB = proxy.box
		if box.intersects_segment(begin,end) == null: continue
		if proxy.bvh == null: return proxy.name
		_query_triangles += 1
		var inverse: Transform3D = proxy.inverse
		var hit: Dictionary = proxy.bvh.intersect_segment(inverse*begin,inverse*end)
		if not hit.is_empty(): return proxy.name
	return ""

func _update_corridors(toward: Vector3) -> void:
	_query_aabbs = 0; _query_triangles = 0
	var side := toward.cross(Vector3.FORWARD).normalized()
	if side.length_squared() < 0.5: side = toward.cross(Vector3.RIGHT).normalized()
	var across := toward.cross(side).normalized()
	var corridors := PackedVector4Array()
	var witnesses: Array[Dictionary] = []
	var clear_count := 0
	# Fixed finite support 10m above the view-centre samples: lower shadowed
	# troughs stay blocked, while higher sunlit air can admit its own corridors.
	# Do not broadcast one clear sample across the screen.
	for distance_m in [75.0,150.0,260.0,420.0]:
		for lateral in [-0.12,0.0,0.12]:
			var point: Vector3 = camera.global_position-camera.global_basis.z*float(distance_m)+camera.global_basis.x*float(distance_m)*float(lateral)+Vector3.UP*CORRIDOR_HEIGHT
			var blockers: Array[String] = []
			var samples: Array[Dictionary] = []
			for offset in [Vector3.ZERO,side*CORRIDOR_RADIUS,-side*CORRIDOR_RADIUS,across*CORRIDOR_RADIUS,-across*CORRIDOR_RADIUS]:
				var start: Vector3 = point+offset
				var blocker := _sun_blocker(start,start+toward*1800.0)
				samples.append({"start":str(start),"end":str(start+toward*1800.0),"blocker":blocker})
				if not blocker.is_empty(): blockers.append(blocker)
			var clear := blockers.is_empty()
			if clear: clear_count += 1
			corridors.append(Vector4(point.x,point.y,point.z,1.0 if clear else 0.0))
			witnesses.append({"point":str(point),"clear":clear,"blockers":blockers,"samples":samples})
	air_material.set_shader_parameter("shaft_corridors",corridors)
	air_material.set_shader_parameter("shaft_radius",CORRIDOR_RADIUS)
	air_material.set_shader_parameter("shaft_length",CORRIDOR_LENGTH)
	report.obscurance.clear = clear_count > 0
	report.obscurance.clear_corridors = clear_count
	report.obscurance.blocked_corridors = CORRIDORS-clear_count
	report.obscurance.witnesses = witnesses
	report.obscurance.aabb_tests_on_last_state_change = _query_aabbs
	report.obscurance.bvh_queries_on_last_state_change = _query_triangles

func _make_composite() -> void:
	var noise := FastNoiseLite.new()
	noise.seed = 71439
	noise.frequency = 0.035
	noise.fractal_octaves = 3
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	var image := noise.get_seamless_image(256,256,false,false,0.1,true)
	image.convert(Image.FORMAT_RGBA8)
	image.generate_mipmaps()
	air_material = ShaderMaterial.new()
	air_material.shader = AIR
	air_material.render_priority = 100
	air_material.set_shader_parameter("cached_noise",ImageTexture.create_from_image(image))
	air_material.set_shader_parameter("cloud_banks",CLOUD_BANKS)
	_palette_key.x = -1.0 # Publish to the newly created composite as well as the sky.
	var quad := QuadMesh.new()
	quad.size = Vector2(2,2)
	composite = MeshInstance3D.new()
	composite.name = "BoundedForestAtmosphereComposite"
	composite.mesh = quad
	composite.material_override = air_material
	composite.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	composite.extra_cull_margin = 16384.0
	camera.add_child(composite)
	composite.position.z = -1.0

func _publish_palette(hour: float, cloud: float, rain: float, daylight: float, toward: Vector3) -> void:
	var key := Vector4(hour, cloud, rain, daylight)
	if key == _palette_key and toward == _palette_sun:
		return
	_palette_key = key
	_palette_sun = toward
	var height := sin((hour-6.0)/24.0*TAU)
	var golden := (1.0-smoothstep(0.10,0.65,height))*daylight
	var overcast := clampf(cloud*0.78+rain*0.30,0.0,1.0)
	var zenith := Color(0.025,0.049,0.11).lerp(Color(0.23,0.48,0.72).lerp(Color(0.40,0.47,0.66),golden).lerp(Color(0.29,0.39,0.48),overcast),daylight)
	var horizon := Color(0.085,0.13,0.23).lerp(Color(0.74,0.87,0.91).lerp(Color(0.91,0.78,0.73),golden).lerp(Color(0.57,0.66,0.71),overcast),daylight)
	var warm := Color(0.98,0.95,0.82).lerp(Color(1.0,0.79,0.49),golden)
	var clear := daylight*(1.0-overcast)
	if sky_material != null:
		sky_material.set_shader_parameter("night_clear", (1.0-daylight)*(1.0-overcast))
	for material in [sky_material, air_material]:
		if material == null:
			continue
		material.set_shader_parameter("zenith_tint",zenith)
		material.set_shader_parameter("horizon_tint",horizon)
		material.set_shader_parameter("horizon_sun_tint",warm)
		material.set_shader_parameter("toward_sun",toward)
		material.set_shader_parameter("day_clear",clear)
	if air_material != null:
		var lit := Color(0.965,0.976,0.98).lerp(Color(1.0,0.88,0.78),golden).lerp(Color(0.68,0.75,0.80),overcast)
		var shade := Color(0.66,0.76,0.87).lerp(Color(0.64,0.62,0.77),golden).lerp(Color(0.43,0.52,0.60),overcast)
		air_material.set_shader_parameter("cloud_lit",Color(0.16,0.23,0.35).lerp(lit,daylight))
		air_material.set_shader_parameter("cloud_shade",Color(0.09,0.14,0.25).lerp(shade,daylight))

func apply(sun: DirectionalLight3D, hour: float, cloud: float, rain: float, wind_clock: float, wind_enabled: bool, atmosphere_enabled: bool, force_publication: bool = true) -> void:
	var daylight := smoothstep(-0.12,0.35,sin((hour-6.0)/24.0*TAU))
	var toward := sun.global_basis.z.normalized()
	_publish_palette(hour,cloud,rain,daylight,toward)
	if not report.bound:
		return
	# Freeze the last admitted secondary-nature time, not jump back to zero.
	if wind_enabled or _was_moving:
		_frozen_clock = wind_clock
	_was_moving = wind_enabled
	var clock := wind_clock if wind_enabled else _frozen_clock
	var draw_clouds := atmosphere_enabled and clouds_enabled
	var sun_color := sun.light_color
	var lighting_changed := hour != _published_hour or cloud != _published_cloud
	if force_publication or lighting_changed or wind_enabled != _published_motion:
		var tint := Color(0.22,0.29,0.49).lerp(Color(0.48,0.65,0.70),daylight)
		tint = tint.lerp(Color(0.40,0.47,0.51),cloud*daylight)
		var strength := lerpf(0.20,0.32+cloud*0.06,daylight)
		for material in materials:
			material.set_shader_parameter("motion_enabled",wind_enabled)
			material.set_shader_parameter("sky_tint",tint)
			material.set_shader_parameter("sky_strength",strength)
	if force_publication or lighting_changed or rain != _published_rain or sun_color != _published_sun or atmosphere_enabled != _published_air or draw_clouds != _published_clouds:
		air_material.set_shader_parameter("cloud_amount",clampf(cloud,0.0,1.0))
		air_material.set_shader_parameter("rain_amount",clampf(rain,0.0,1.0))
		air_material.set_shader_parameter("daylight",daylight)
		air_material.set_shader_parameter("sun_tint",sun_color)
		air_material.set_shader_parameter("atmosphere_enabled",atmosphere_enabled)
		air_material.set_shader_parameter("clouds_enabled",draw_clouds)
	if force_publication or clock != _published_clock:
		for material in materials:
			material.set_shader_parameter("nature_clock",clock)
		air_material.set_shader_parameter("nature_clock",clock)
		_published_clock = clock
	_published_hour = hour
	_published_cloud = cloud
	_published_rain = rain
	_published_sun = sun_color
	_published_motion = wind_enabled
	_published_air = atmosphere_enabled
	_published_clouds = draw_clouds
	var signature := str(toward)+str(camera.global_transform)
	if signature != _last_obscurance:
		_last_obscurance = signature
		_update_corridors(toward)
	if composite.visible != atmosphere_enabled:
		composite.visible = atmosphere_enabled
	report.active = {"forest":materials.size()>0,"clouds":draw_clouds,"depth_height_mist":atmosphere_enabled,"angular_scattering":atmosphere_enabled,"shaft_corridor_clear":report.obscurance.get("clear",false),"secondary_motion":wind_enabled,"nature_clock":clock,"native_volumetric_light":false}

func set_weather(visual) -> void:
	if air_material != null:
		air_material.set_shader_parameter("wind_level", visual.wind)
		air_material.set_shader_parameter("falling_snow", visual.snow)
	for material in materials:
		material.set_shader_parameter("snow_cover", visual.snow_cover)
		material.set_shader_parameter("autumn_weight", visual.autumn)
