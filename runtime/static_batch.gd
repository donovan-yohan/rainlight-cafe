extends RefCounted
## One-shot import adapter, not an engine/performance selection. Call after the
## imported scene enters the tree, before rendering, with static source/destination
## ancestry. No process loop, source reparenting, resource mutation or geometry bake.
## Moving/editing foliage, its ancestors, materials or visibility afterwards needs
## an explicit rebuild by the caller; interactive subtrees never enter this adapter.

const CELL_SIZE := 64.0
const MIN_INSTANCES := 8
const MAX_INSTANCES := 256
const PREFIXES := ["CliffTree_", "MapleLeaf_", "PlanterMapleLeaf_", "EV2_Foliage__"]
const SETTINGS := [
	"material_override", "material_overlay", "cast_shadow", "layers",
	"transparency", "extra_cull_margin", "ignore_occlusion_culling", "gi_mode",
	"lod_bias", "sorting_offset", "sorting_use_aabb_center",
]

static func batch(source: Node3D, destination: Node3D) -> Dictionary:
	var report := {
		"adapter": "static-foliage-spatial-multimesh-v1",
		"cell_size_m": CELL_SIZE, "minimum_instances": MIN_INSTANCES,
		"maximum_instances_per_batch": MAX_INSTANCES,
		"candidate_count": 0, "batched_instance_count": 0, "batch_count": 0,
		"below_threshold_instances": 0, "skipped": {}, "batches": [],
		"draw_submission_reduction_potential": {
			"original_surface_submissions": 0, "batched_surface_submissions": 0,
			"surface_submissions_avoided": 0,
			"scope": "eligible foliage only; theoretical one submission per surface, excluding culling, LOD, shadow/additional passes; NOT measured draws, FPS, watts or target-device performance"
		},
		"limitations": [
			"One-shot static snapshot: source and destination ancestry must remain fixed after batching.",
			"64m world-origin cells bound culling granularity, not each tree canopy; explicit bounds contain full transformed geometry.",
			"Positive orthogonal nonuniform scale is retained in full Transform3D; reflected, singular and sheared world bases are refused.",
			"Surface overrides, shaders, animated/skinned/blend-shape meshes, ranged visibility and transparent sorting are refused rather than approximated.",
			"Headless tests prove scene/instance data, not rendered parity or performance; Godot remains a provisional portable GLB baseline."
		]
	}
	if not is_instance_valid(source) or not is_instance_valid(destination):
		report["error"] = "source and destination must be valid Node3D instances"
		return report
	# Use the outer imported root, never a loop member, for all batch identities.
	var source_id := source.get_instance_id()
	report["source_root_id"] = source_id
	if not source.is_inside_tree() or not destination.is_inside_tree() or source.get_world_3d() != destination.get_world_3d():
		report["error"] = "source and destination must be in the same live World3D"
		return report
	if not destination.is_visible_in_tree() or not destination.global_transform.is_finite() or absf(destination.global_basis.determinant()) < 0.000001:
		report["error"] = "destination must be visible with a finite invertible world transform"
		return report
	var animated := _animated_nodes(source)
	var groups := {}
	var pending: Array[Node] = [source]
	while not pending.is_empty():
		var node: Node = pending.pop_back()
		for child: Node in node.get_children():
			pending.append(child)
		if not node is MeshInstance3D or not _target_name(str(node.name)):
			continue
		var member := node as MeshInstance3D
		report.candidate_count += 1
		var refusal := _refusal(member, source, animated)
		if not refusal.is_empty():
			_skip(report, refusal)
			continue
		var cell := Vector3i((member.global_position / CELL_SIZE).floor())
		var key := "%s|%s|%s" % [member.mesh.get_instance_id(), cell, _settings_key(member)]
		if not groups.has(key):
			groups[key] = {"members": [], "cell": cell}
		groups[key].members.append(member)
	for key: String in groups:
		var group: Dictionary = groups[key]
		var members: Array = group.members
		var offset := 0
		while offset < members.size():
			var count := mini(MAX_INSTANCES, members.size() - offset)
			if count < MIN_INSTANCES:
				report.below_threshold_instances += count
				break
			var chunk := members.slice(offset, offset + count)
			_create_batch(source, destination, source_id, group.cell, chunk, report)
			offset += count
	var potential: Dictionary = report.draw_submission_reduction_potential
	potential.surface_submissions_avoided = potential.original_surface_submissions - potential.batched_surface_submissions
	return report

static func _target_name(node_name: String) -> bool:
	for prefix: String in PREFIXES:
		if node_name.begins_with(prefix):
			return true
	return false

static func _excluded_name(node_name: String) -> bool:
	var lower := node_name.to_lower()
	for prefix: String in ["playerdeck", "recorddisc", "button", "volumerail", "volumehandle", "ownwindow", "windowframe", "counter", "teaservice", "teacup", "lamp"]:
		if lower.begins_with(prefix):
			return true
	return false

static func _refusal(member: MeshInstance3D, source: Node3D, animated: Dictionary) -> String:
	var ancestor: Node = member
	while ancestor != null:
		if _excluded_name(str(ancestor.name)):
			return "interactive_or_own_prop_subtree"
		if animated.has(ancestor.get_instance_id()):
			return "animated_subtree"
		if ancestor.get_script() != null:
			return "scripted_subtree"
		if ancestor is GeometryInstance3D and (ancestor.visibility_range_begin != 0.0 or ancestor.visibility_range_end != 0.0):
			return "ranged_visibility"
		if ancestor is Node3D and not ancestor.visibility_parent.is_empty():
			return "visibility_parent"
		if ancestor == source:
			break
		ancestor = ancestor.get_parent()
	if not member.is_visible_in_tree():
		return "already_hidden"
	if member.mesh == null:
		return "no_mesh"
	# Hiding a semantic mesh must not hide any children as a side effect.
	if member.get_child_count() > 0:
		return "mesh_has_children"
	if member.skin != null or (member.mesh is ArrayMesh and member.mesh.get_blend_shape_count() > 0):
		return "skinned_or_blend_shapes"
	if not _supported_basis(member.global_transform):
		return "reflected_singular_or_sheared_transform"
	for surface: int in range(member.mesh.get_surface_count()):
		if member.get_surface_override_material(surface) != null:
			return "surface_material_override"
		if not _static_material(member.get_active_material(surface)):
			return "unsupported_material"
	if not _static_material(member.material_overlay):
		return "unsupported_overlay"
	# Geometry transparency requires per-object sorting; a MultiMesh sorts as one.
	if member.transparency != 0.0:
		return "per_instance_transparency"
	return ""

static func _supported_basis(value: Transform3D) -> bool:
	if not value.is_finite() or value.basis.determinant() < 0.000001:
		return false
	var x := value.basis.x.normalized()
	var y := value.basis.y.normalized()
	var z := value.basis.z.normalized()
	return absf(x.dot(y)) < 0.0001 and absf(x.dot(z)) < 0.0001 and absf(y.dot(z)) < 0.0001

static func _static_material(material: Material, seen: Dictionary = {}) -> bool:
	if material == null:
		return true
	if seen.has(material.get_instance_id()) or not material is BaseMaterial3D:
		return false
	seen[material.get_instance_id()] = true
	var base := material as BaseMaterial3D
	if base.billboard_mode != BaseMaterial3D.BILLBOARD_DISABLED or base.grow or base.proximity_fade_enabled or base.distance_fade_mode != BaseMaterial3D.DISTANCE_FADE_DISABLED:
		return false
	if base.transparency not in [BaseMaterial3D.TRANSPARENCY_DISABLED, BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR, BaseMaterial3D.TRANSPARENCY_ALPHA_HASH]:
		return false
	return _static_material(base.next_pass, seen)

static func _settings_key(member: MeshInstance3D) -> String:
	var parts: Array[String] = []
	for property: String in SETTINGS:
		var value = member.get(property)
		parts.append(str(value.get_instance_id()) if value is Resource else str(value))
	return "|".join(parts)

static func _animated_nodes(source: Node) -> Dictionary:
	var result := {}
	# Track owners can be siblings of the import; inspect the live scene once,
	# not every frame. A tracked ancestor of source invalidates the whole import.
	var pending: Array[Node] = [source.get_tree().root]
	while not pending.is_empty():
		var node: Node = pending.pop_back()
		for child: Node in node.get_children():
			pending.append(child)
		if not node is AnimationMixer:
			continue
		var animation_root: Node = node.get_node_or_null(node.root_node)
		for name: String in node.get_animation_list():
			var animation: Animation = node.get_animation(name)
			for track: int in range(animation.get_track_count()):
				var path := animation.track_get_path(track)
				var target: Node = animation_root.get_node_or_null(NodePath(path.get_concatenated_names())) if animation_root != null else null
				if target == null or target.is_ancestor_of(source) or animation.track_get_type(track) == Animation.TYPE_METHOD:
					result[source.get_instance_id()] = true
				else:
					result[target.get_instance_id()] = true
	return result

static func _create_batch(source: Node3D, destination: Node3D, source_id: int, cell: Vector3i, members: Array, report: Dictionary) -> void:
	var exemplar: MeshInstance3D = members[0]
	var generated := MultiMeshInstance3D.new()
	generated.name = "FoliageBatch_%s_%s" % [source_id, report.batch_count]
	generated.visible = false
	for property: String in SETTINGS:
		generated.set(property, exemplar.get(property))
	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.mesh = exemplar.mesh
	multimesh.instance_count = members.size()
	generated.multimesh = multimesh
	var batch_world := Transform3D(Basis.IDENTITY, Vector3(cell) * CELL_SIZE)
	var inverse := batch_world.affine_inverse()
	var paths: Array[NodePath] = []
	# Submit one native 3x4-row buffer, retaining the identical CPU payload for
	# headless auditing. Godot's dummy RenderingServer does not retain/read back
	# MultiMesh transforms; this is submitted data, not pretend GPU readback.
	var buffer := PackedFloat32Array()
	buffer.resize(members.size() * 12)
	var bounds := AABB()
	var first := true
	for i: int in range(members.size()):
		var member: MeshInstance3D = members[i]
		var instance_transform := inverse * member.global_transform
		var transform_rows := [instance_transform.basis.x.x, instance_transform.basis.y.x, instance_transform.basis.z.x, instance_transform.origin.x, instance_transform.basis.x.y, instance_transform.basis.y.y, instance_transform.basis.z.y, instance_transform.origin.y, instance_transform.basis.x.z, instance_transform.basis.y.z, instance_transform.basis.z.z, instance_transform.origin.z]
		for component: int in range(12):
			buffer[i * 12 + component] = transform_rows[component]
		var local_bounds: AABB = member.custom_aabb if member.custom_aabb.size != Vector3.ZERO else member.get_aabb()
		var transformed_bounds: AABB = instance_transform * local_bounds.grow(member.extra_cull_margin)
		bounds = transformed_bounds if first else bounds.merge(transformed_bounds)
		first = false
		paths.append(source.get_path_to(member))
	multimesh.buffer = buffer
	multimesh.set_meta("static_batch_submitted_buffer", buffer)
	multimesh.custom_aabb = bounds
	generated.set_meta("static_batch_source_id", source_id)
	generated.set_meta("static_batch_members", paths)
	generated.set_meta("static_batch_cell", cell)
	destination.add_child(generated)
	generated.global_transform = batch_world
	# No original is hidden until every buffer, bound and destination is installed.
	generated.visible = true
	for member: MeshInstance3D in members:
		member.visible = false
	var surfaces := exemplar.mesh.get_surface_count()
	report.batched_instance_count += members.size()
	report.batch_count += 1
	report.draw_submission_reduction_potential.original_surface_submissions += surfaces * members.size()
	report.draw_submission_reduction_potential.batched_surface_submissions += surfaces
	report.batches.append({"name": str(generated.name), "cell": [cell.x, cell.y, cell.z], "member_count": members.size(), "surface_count": surfaces, "mesh_name": exemplar.mesh.resource_name, "member_paths": paths.map(func(path: NodePath) -> String: return str(path)), "local_bounds": {"position": [bounds.position.x, bounds.position.y, bounds.position.z], "size": [bounds.size.x, bounds.size.y, bounds.size.z]}})

static func _skip(report: Dictionary, reason: String) -> void:
	report.skipped[reason] = report.skipped.get(reason, 0) + 1
