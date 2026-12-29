extends RefCounted
## Night-only diffuse fill for two independent groups of existing opaque surfaces.
const HOUSE_PREFIX := "OppositeCliffHouse_"
const ARCHITECTURE := ["Stoneforest_House06_EaveTimber", "Stoneforest_House06_EndWall", "Stoneforest_House06_TileRoof",
	"Stoneforest_House05_ShutterRoof", "Stoneforest_House05_ShutterInfill", "Stoneforest_House05_ShutterTimber",
	"Stoneforest_House07_HipRoof", "Stoneforest_House07_Infill", "Stoneforest_House07_EaveTimber",
	"Stoneforest_UpperBankMasonry", "Stoneforest_UpperBankPaving", "Stoneforest_UpperBankRails",
	"Stoneforest_LandingPaving", "Stoneforest_LandingRetaining", "Stoneforest_LandingJoinery",
	"Stoneforest_RightVillage_DressedCourses", "Stoneforest_RightVillage_Joinery", "Stoneforest_RightVillage_RetainedSteps"]
var houses: Array[ShaderMaterial] = []
var rock: Array[ShaderMaterial] = []
var architecture_enabled := true
var rock_enabled := true
var bindings: Array[String] = []

func bind(root: Node3D, cel, gorge) -> String:
	# Use named surfaces, not a shared imported pigment name: some is reused on
	# the left bank. Override only those faces; retain their original textures.
	var copies: Dictionary = {}
	for member: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		var label := String(member.name)
		var house_index := label.trim_prefix(HOUSE_PREFIX)
		var is_house := label.begins_with(HOUSE_PREFIX) and house_index.length() == 2 and house_index.is_valid_int() and house_index.to_int() in range(9)
		if not is_house and label not in ARCHITECTURE:
			continue
		if member.mesh == null or member.material_override != null:
			return "Night Terraces needs direct surface access on " + label
		var admitted := 0
		for face in member.mesh.get_surface_count():
			var material := member.get_active_material(face) as ShaderMaterial
			if material == null or material.shader != cel.SURFACE:
				continue
			if int(material.get_shader_parameter("material_role")) not in [1, 3, 4, 5]:
				continue
			if not copies.has(material):
				var local := material.duplicate() as ShaderMaterial
				local.resource_name = material.resource_name + "__NightTerrace"
				copies[material] = local
				houses.append(local)
				cel.materials.append(local)
			member.set_surface_override_material(face, copies[material])
			admitted += 1
		if admitted > 0:
			bindings.append(label)
		elif is_house:
			return "Night Terrace house lost its admitted opaque finishes: " + label
	for index in range(9):
		if (HOUSE_PREFIX + "%02d" % index) not in bindings:
			return "Night Terraces needs all nine imported houses"
	for label: String in ARCHITECTURE:
		if label not in bindings:
			return "Night Terraces lost the finish on " + label
	cel.report.materials = cel.materials.size()
	if gorge.cliff_stone != null:
		rock.append(gorge.cliff_stone)
	for group in [gorge.landing_stone, gorge.upper_bank_stone, gorge.ridge_stone, gorge.keyed_stone,
			gorge.high_face_stone, gorge.terrace_seam_stone, gorge.stair_shelf_stone, gorge.terrace_spur_stone]:
		rock.append_array(group)
	return ""

func apply(elevation: float, cloud: float, rain: float) -> void:
	# Continuous across midnight and zero before the sun reaches the horizon.
	var amount := (1.0 - smoothstep(-0.25, -0.04, elevation)) * (1.0 - 0.43 * cloud) * (1.0 - 0.37 * rain)
	for material in houses:
		material.set_shader_parameter("terrace_night_fill", amount if architecture_enabled else 0.0)
	for material in rock:
		material.set_shader_parameter("terrace_night_fill", amount if rock_enabled else 0.0)
