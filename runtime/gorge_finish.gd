extends RefCounted
## Applies to named gorge geometry only, after the existing cel/batch adapters.
const STONE = preload("res://gorge_stone.gdshader")
const RIVER = preload("res://shore_water.gdshader")
const RIGHT_STONE = preload("res://right_bank_stone.gdshader")
const STONE_MARKS = preload("res://assets/gorge/stone-markings.png")
const RIVER_FIELD = preload("res://assets/gorge/river-field.png")
const RIVER_REACHES = preload("res://assets/gorge/river-reaches.png")
const SHORE_CONTACT = preload("res://assets/shore/shore_contact.png")
const SHORE_HORIZON = preload("res://assets/shore/shore_horizon.png")
const SHORE_FACETS = preload("res://assets/shore/shore_facets.png")
const BED_FIELD = preload("res://assets/shore/riverbed-field.png")
const POOL_FIELD_PATH := "res://assets/shore/bridge-pool-bed.png"
const CHANNEL_FIELD = preload("res://assets/shore/channel-reflection.png")
const STONE_MESHES := ["CliffLandscape", "CliffRock_BeddingLedges", "ForestedDistanceRidge_00", "ForestedDistanceRidge_01", "ForestedDistanceRidge_02"]
const SKY_PARAMS := ["zenith_tint", "horizon_tint", "horizon_sun_tint", "toward_sun", "day_clear"]
var stone: Array[ShaderMaterial] = []
var cliff_stone: ShaderMaterial
var keyed_stone: Array[ShaderMaterial] = []
var landing_stone: Array[ShaderMaterial] = []
var upper_bank_stone: Array[ShaderMaterial] = []
var ridge_stone: Array[ShaderMaterial] = []
var backreach_stone: Array[ShaderMaterial] = []
var escarpment_stone: Array[ShaderMaterial] = []
var gully_stone: Array[ShaderMaterial] = []
var pool_stone: Array[ShaderMaterial] = []
var cutbank_stone: Array[ShaderMaterial] = []
var high_face_stone: Array[ShaderMaterial] = []
var terrace_seam_stone: Array[ShaderMaterial] = []
var stair_shelf_stone: Array[ShaderMaterial] = []
var terrace_spur_stone: Array[ShaderMaterial] = []
var scree_garden_stone: Array[ShaderMaterial] = []
var wooded_saddle_stone: Array[ShaderMaterial] = []
var limestone_bed_materials: Array[ShaderMaterial] = []
var cliff: MeshInstance3D
var water: ShaderMaterial
var apron: MeshInstance3D
var _published_rain_stone := -1.0
var report := {"terrain": [], "river": "", "water_screen_reads": 0, "water_texture_fetches": 6, "stone_texture_fetches": 3}

func bind_bank_faces(root: Node3D, label: String, dest: Array[ShaderMaterial], ridge_role := false) -> String:
	var target := root.find_child(label, true, false) as MeshInstance3D
	if target == null or target.mesh == null or target.mesh.get_surface_count() != 3:
		return label + " lost its three material faces"
	for surface in target.mesh.get_surface_count():
		var source := target.get_active_material(surface) as ShaderMaterial
		if source == null or not source.resource_name.begins_with("Cel_EV2_Rock__Stoneforest_KeyedLimestone"):
			return label + " lost the authored metric material"
		var atlas := source.get_shader_parameter("albedo_map") as Texture2D
		if atlas == null:
			return label + " lost its atlas during glTF import"
		var material := ShaderMaterial.new()
		material.shader = RIGHT_STONE
		material.set_shader_parameter("rock_atlas", atlas)
		if ridge_role:
			var suffix := source.resource_name.right(1)
			if suffix not in ["0", "1", "2"]:
				return label + " lost its ridge pigment role"
			material.set_shader_parameter("ridge_gain", [0.99, 0.82, 1.06][suffix.to_int()])
			material.set_shader_parameter("ridge_role", true)
		target.set_surface_override_material(surface, material)
		dest.append(material)
	return ""

func bind(root: Node3D, use_stone: bool, use_water: bool) -> String:
	if use_stone:
		for index in STONE_MESHES.size():
			var label: String = STONE_MESHES[index]
			var target := root.find_child(label, true, false) as MeshInstance3D
			if target == null or target.mesh == null:
				return "Gorge finish needs the authored mesh " + label
			var index_in_materials := 0 if index<2 else 1
			if index_in_materials >= stone.size():
				var material := ShaderMaterial.new()
				material.shader = STONE
				material.set_shader_parameter("stone_marks", STONE_MARKS)
				material.set_shader_parameter("distant_ridge", index_in_materials==1)
				stone.append(material)
			if label == "CliffLandscape":
				cliff = target
				var matches := 0
				for surface in target.mesh.get_surface_count():
					var source := target.get_active_material(surface) as ShaderMaterial
					if source != null and source.resource_name == "Cel_EV2_Rock__RightBankFracturedStone":
						matches += 1
						cliff_stone = ShaderMaterial.new()
						cliff_stone.shader = RIGHT_STONE
						var atlas := source.get_shader_parameter("albedo_map") as Texture2D
						if atlas == null:
							return "Right-bank stone atlas lost during glTF import"
						cliff_stone.set_shader_parameter("rock_atlas", atlas)
						target.set_surface_override_material(surface, cliff_stone)
					else:
						target.set_surface_override_material(surface, stone[index_in_materials])
				if matches != 1:
					return "Right-bank finish needs exactly one authored fractured-stone surface"
				report.right_bank_stone_texture_fetches = 1
			else:
				target.material_override = stone[index_in_materials]
			report.terrain.append(label)
		var error := bind_bank_faces(root, "Stoneforest_KeyedButtresses", keyed_stone)
		if not error.is_empty():
			return error
		error = bind_bank_faces(root, "Stoneforest_LandingBedrock", landing_stone)
		if not error.is_empty():
			return error
		report.keyed_stone_texture_fetches = 1
		report.landing_bedrock_texture_fetches = 1
		error = bind_bank_faces(root, "Stoneforest_UpperBankShoulders", upper_bank_stone)
		if not error.is_empty():
			return error
		# The ledge is part of the same dry terrace face in sun, rain and night fill.
		error = bind_bank_faces(root, "Stoneforest_PlantedLedge", upper_bank_stone)
		if not error.is_empty():
			return error
		report.upper_bank_bedrock_texture_fetches = 1
		for label: String in ["Stoneforest_KarstPillar_01", "Stoneforest_KarstPillar_02"]:
			error = bind_bank_faces(root, label, ridge_stone, true)
			if not error.is_empty():
				return error
		report.ridge_stone_texture_fetches = 1
		error = bind_bank_faces(root, "Stoneforest_BackreachTalus", backreach_stone, true)
		if not error.is_empty():
			return error
		for material in backreach_stone:
			material.set_shader_parameter("ridge_gain", float(material.get_shader_parameter("ridge_gain"))*.86)
		report.backreach_stone_texture_fetches = 1
		error = bind_bank_faces(root, "Stoneforest_RearEscarpment", escarpment_stone, true)
		if not error.is_empty():
			return error
		for material in escarpment_stone:
			material.set_shader_parameter("ridge_gain", float(material.get_shader_parameter("ridge_gain"))*.90)
			material.set_shader_parameter("ridge_soil", .48)
		report.escarpment_stone_texture_fetches = 1
		error = bind_bank_faces(root, "Stoneforest_GullyShoulder", gully_stone, true)
		if not error.is_empty():
			return error
		for material in gully_stone:
			material.set_shader_parameter("wooded_gully", true)
		report.gully_stone_texture_fetches = 1
		error = bind_bank_faces(root, "Stoneforest_BridgePoolShelves", pool_stone, true)
		if not error.is_empty():
			return error
		for material in pool_stone:
			material.set_shader_parameter("bridge_pool_rock", true)
			material.set_shader_parameter("ridge_soil", .17)
		report.bridge_pool_stone_texture_fetches = 1
		error = bind_bank_faces(root, "Stoneforest_Cutbank", cutbank_stone)
		if not error.is_empty():
			return error
		for material in cutbank_stone:
			material.set_shader_parameter("cutbank_rock", true)
		report.cutbank_stone_texture_fetches = 1
		error = bind_bank_faces(root, "Stoneforest_HighFace", high_face_stone)
		if not error.is_empty():
			return error
		for material in high_face_stone:
			material.set_shader_parameter("high_face_rock", true)
		report.high_face_stone_texture_fetches = 1
		error = bind_bank_faces(root, "Stoneforest_TerraceSeamRock", terrace_seam_stone)
		if not error.is_empty():
			return error
		for material in terrace_seam_stone:
			material.set_shader_parameter("terrace_seam_rock", true)
		report.terrace_seam_stone_texture_fetches = 1
		error = bind_bank_faces(root, "Stoneforest_StairShelfRock", stair_shelf_stone)
		if not error.is_empty():
			return error
		for material in stair_shelf_stone:
			material.set_shader_parameter("terrace_seam_rock", true)
		report.stair_shelf_stone_texture_fetches = 1
		error = bind_bank_faces(root, "Stoneforest_TerraceSpur", terrace_spur_stone)
		if not error.is_empty():
			return error
		for material in terrace_spur_stone:
			material.set_shader_parameter("terrace_spur_rock", true)
		report.terrace_spur_stone_texture_fetches = 1
		error = bind_bank_faces(root, "Stoneforest_ScreeGarden", scree_garden_stone)
		if not error.is_empty():
			return error
		for material in scree_garden_stone:
			material.set_shader_parameter("terrace_spur_rock", true)
		error = bind_bank_faces(root, "Stoneforest_WoodedSaddle", wooded_saddle_stone)
		if not error.is_empty():
			return error
		for material in wooded_saddle_stone:
			material.set_shader_parameter("terrace_spur_rock", true)
	report.scree_garden_stone_texture_fetches = 1
	report.wooded_saddle_stone_texture_fetches = 1
	# Only the dry settlement face and adjoining rock roles. The station and
	# height falloffs are evaluated in the common world frame in the shader.
	for group in [high_face_stone, terrace_seam_stone, terrace_spur_stone, scree_garden_stone, wooded_saddle_stone, upper_bank_stone, landing_stone]:
		for material: ShaderMaterial in group:
			material.set_shader_parameter("limestone_bed_strength", 0.73)
			limestone_bed_materials.append(material)
	if cliff_stone != null:
		cliff_stone.set_shader_parameter("limestone_bed_strength", 0.83)
		limestone_bed_materials.append(cliff_stone)
	report.limestone_bed_materials = limestone_bed_materials.size()
	apron = root.find_child("RiverShoreAprons", true, false) as MeshInstance3D
	if apron == null or apron.mesh == null:
		return "Shore-water runtime needs the editable, exported RiverShoreAprons"
	apron.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	apron.visible = use_water
	if use_water:
		var river := root.find_child("RiverSurface", true, false) as MeshInstance3D
		if river == null or river.mesh == null:
			return "Gorge finish needs the authored RiverSurface mesh"
		water = ShaderMaterial.new()
		water.shader = RIVER
		var json: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://assets/shore/shore_water.json"))
		if not json is Dictionary or not json.get("shader_shore_bounds") is Array or json.shader_shore_bounds.size() != 4:
			return "Missing or malformed evaluated shore bounds"
		var terminal: Variant = json.get("terminal_contact")
		var glb_sha := FileAccess.get_sha256("res://assets/rainlight-cafe.glb")
		if not terminal is Dictionary or terminal.get("schema") != "rainlight.backreach-terminal.v1" or terminal.get("glb_sha256") != glb_sha:
			return "Backreach contact requires the authored wet rock and matching GLB"
		var cutbank: Variant = json.get("cutbank")
		if not cutbank is Dictionary or cutbank.get("schema") != "rainlight.cutbank-near.v1" or cutbank.get("node") != "Stoneforest_Cutbank" or cutbank.get("glb_sha256") != glb_sha or root.find_child("Stoneforest_Cutbank",true,false) == null:
			return "Cutbank shoreline requires its matching authored rock"
		for pair in [["field", SHORE_CONTACT], ["horizon", SHORE_HORIZON]]:
			var entry: Variant = json.get(pair[0])
			if not entry is Dictionary or entry.get("sha256") != FileAccess.get_sha256(pair[1].resource_path):
				return "Backreach contact or sky exposure field does not match the bake"
		var bounds: Array = json.shader_shore_bounds
		water.set_shader_parameter("shore_bounds", Vector4(bounds[0], bounds[1], bounds[2], bounds[3]))
		water.set_shader_parameter("shore_contact", SHORE_CONTACT)
		water.set_shader_parameter("shore_horizon", SHORE_HORIZON)
		water.set_shader_parameter("shore_facets", SHORE_FACETS)
		water.set_shader_parameter("river_reaches", RIVER_REACHES)
		var bed: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://assets/shore/riverbed-field.json"))
		if not bed is Dictionary or not bed.get("bounds") is Array or bed.bounds.size() != 4 or not bed.get("depth_scale_m") is float:
			return "Missing or malformed physical riverbed field"
		if bed.get("glb_sha256") != glb_sha or bed.get("field_sha256") != FileAccess.get_sha256(BED_FIELD.resource_path):
			return "Cutbank near-bed field does not match its bake or GLB"
		var bed_mesh := root.find_child(str(bed.get("node", "")), true, false) as MeshInstance3D
		var size: Variant = bed.get("size")
		if bed_mesh == null or not size is Array or size.size() != 2 or BED_FIELD.get_size() != Vector2(size[0], size[1]):
			return "Physical riverbed mesh or atlas does not match its manifest"
		# It remains editable in Blender and the import, but the ordinary view
		# consumes the baked relief so it doesn't pay for fully covered draws.
		bed_mesh.visible = false
		var box: Array = bed.bounds
		water.set_shader_parameter("bed_bounds", Vector4(box[0], box[1], box[2], box[3]))
		water.set_shader_parameter("bed_depth_scale", float(bed.depth_scale_m))
		water.set_shader_parameter("riverbed_field", BED_FIELD)
		var error := bind_pool_field(root, float(box[1])+float(box[3]))
		if not error.is_empty():
			return error
		var channel: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://assets/shore/channel-reflection.json"))
		if not channel is Dictionary or channel.get("schema") != "rainlight.fixed-eye-channel.v2" or channel.get("field") != CHANNEL_FIELD.resource_path.get_file() or not channel.get("bounds") is Array or channel.bounds.size() != 4 or channel.get("size") != [320.0, 768.0] or CHANNEL_FIELD.get_size() != Vector2(320, 768):
			return "Missing or malformed channel reflection atlas"
		# The bake emits this as a Godot world-space point, not a model-space
		# attribute. Refuse a stale scene even when the texture dimensions match.
		if channel.get("glb_sha256") != FileAccess.get_sha256("res://assets/rainlight-cafe.glb") or not channel.get("eye_godot") is Array or channel.eye_godot.size() != 3:
			return "Channel reflection atlas does not match the authored scene"
		if channel.get("field_sha256") != FileAccess.get_sha256(CHANNEL_FIELD.resource_path):
			return "Reflected Reach atlas does not match its bake"
		var field_image := CHANNEL_FIELD.get_image()
		if field_image == null or field_image.get_format() != Image.FORMAT_RGBA8 or not field_image.has_mipmaps():
			return "Reflected Reach atlas requires linear RGBA8 and mipmaps"
		var reach: Array = channel.bounds
		var eye: Array = channel.eye_godot
		water.set_shader_parameter("channel_bounds", Vector4(reach[0], reach[1], reach[2], reach[3]))
		water.set_shader_parameter("channel_eye", Vector3(eye[0], eye[1], eye[2]))
		water.set_shader_parameter("channel_reflection", CHANNEL_FIELD)
		report.channel_field = String(CHANNEL_FIELD.resource_path)
		report.backreach_contact_bound = true
		report.cutbank_contact_bound = true
		report.bed_atlas = String(BED_FIELD.resource_path)
		report.bed_mesh = str(bed_mesh.name)
		river.material_override = water
		apron.material_override = water
		report.shore_apron = str(apron.name)
		report.river = str(river.name)
	return ""

func bind_pool_field(root: Node3D, end_of_near_bed: float) -> String:
	var field: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://assets/shore/bridge-pool-bed.json"))
	if not field is Dictionary or field.get("schema") != "rainlight.bridge-pools-bed.v1" or field.get("node") != "Stoneforest_BridgePoolShelves" or field.get("field") != POOL_FIELD_PATH.get_file() or field.get("size") != [272.0,384.0]:
		return "Malformed Bridge Pools bed manifest"
	if field.get("glb_sha256") != FileAccess.get_sha256("res://assets/rainlight-cafe.glb") or field.get("field_sha256") != FileAccess.get_sha256(POOL_FIELD_PATH):
		return "Bridge Pools bed must match its bake and editable scene"
	var bounds: Variant = field.get("bounds")
	var scale: Variant = field.get("depth_scale_m")
	if not bounds is Array or bounds.size() != 4 or not scale is float or scale <= 0.0 or scale > 1.0:
		return "Invalid Bridge Pools field bounds or scale"
	for n in bounds:
		if not n is float or not is_finite(n):
			return "Nonfinite Bridge Pools field bounds"
	if bounds[1] <= end_of_near_bed or bounds[2] <= 0.0 or bounds[3] <= 0.0 or root.find_child(field.node,true,false) == null:
		return "Bridge Pools field overlaps near bed or lost its source shelves"
	var texture := load(POOL_FIELD_PATH) as Texture2D
	if texture == null or texture.get_size() != Vector2(272,384):
		return "Bridge Pools field texture did not import as 272 × 384"
	water.set_shader_parameter("pool_bounds", Vector4(bounds[0],bounds[1],bounds[2],bounds[3]))
	water.set_shader_parameter("pool_depth_scale", scale)
	water.set_shader_parameter("pool_field", texture)
	report.bridge_pool_field_bound = true
	return ""

func stone_materials() -> Array[ShaderMaterial]:
	return stone + keyed_stone + landing_stone + upper_bank_stone + ridge_stone + backreach_stone + escarpment_stone + gully_stone + pool_stone + cutbank_stone + high_face_stone + terrace_seam_stone + stair_shelf_stone + terrace_spur_stone + scree_garden_stone + wooded_saddle_stone + ([cliff_stone] if cliff_stone != null else [])

func rain_stone_materials() -> Array[ShaderMaterial]:
	var materials: Array[ShaderMaterial] = []
	materials.append_array(keyed_stone)
	materials.append_array(upper_bank_stone)
	materials.append_array(cutbank_stone)
	if cliff_stone != null:
		materials.append(cliff_stone)
	return materials

func palette(sky: ShaderMaterial, daylight: float, rain_amount: float, wetness: float, solar_tint: Color) -> void:
	for material in stone_materials():
		material.set_shader_parameter("daylight", daylight)
		material.set_shader_parameter("wetness", wetness)
		material.set_shader_parameter("shade_tint", Color(0.52,0.62,0.89).lerp(Color(0.80,0.87,0.91), daylight))
	var rain_stone := smoothstep(0.10, 0.90, rain_amount)
	if rain_stone != _published_rain_stone:
		var targets := rain_stone_materials()
		for material in targets:
			material.set_shader_parameter("rain_stone", rain_stone)
		# main.gd publishes its initial look once before these surfaces are bound.
		if not targets.is_empty():
			_published_rain_stone = rain_stone
	if water != null:
		for key in SKY_PARAMS:
			water.set_shader_parameter(key, sky.get_shader_parameter(key))
		water.set_shader_parameter("daylight", daylight)
		water.set_shader_parameter("rain_amount", rain_amount)
		water.set_shader_parameter("solar_tint", solar_tint)

func set_clock(clock: float) -> void:
	if water != null:
		water.set_shader_parameter("river_clock", clock)

func set_weather(visual) -> void:
	for material in stone_materials():
		material.set_shader_parameter("snow_cover", visual.snow_cover)
	if water != null:
		water.set_shader_parameter("wind_level", visual.wind)
