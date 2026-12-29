extends SceneTree

var failed := false
var checks := 0

func check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failed = true
		printerr("FAIL: " + message)

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	if not FileAccess.file_exists("res://static_batch.gd"):
		check(false, "static foliage adapter must exist")
		quit(1)
		return
	var adapter = load("res://static_batch.gd")
	var packed = load("res://assets/rainlight-cafe.glb")
	check(packed is PackedScene, "actual imported GLB loads")
	if not packed is PackedScene:
		quit(1)
		return
	var outer := Node3D.new()
	outer.name = "Outer"
	root.add_child(outer)
	var source: Node3D = packed.instantiate()
	outer.add_child(source)
	var destination := Node3D.new()
	destination.name = "Batches"
	outer.add_child(destination)
	# Keep the actual exported world placement for baseline cell/potential stats;
	# exercise transformed source ancestry separately in the boundary fixture.
	destination.transform = Transform3D(Basis(Vector3.UP, -0.18).scaled(Vector3(1.2, 0.9, 1.1)), Vector3(-3, 2, 5))
	var before := snapshot(source)
	var report: Dictionary = adapter.batch(source, destination)
	check(report.get("batched_instance_count", 0) >= 8, "real GLB has useful repeated static foliage batches")
	check(report.get("batch_count", 0) > 0, "actual MultiMeshes created")
	check(before.size() == snapshot(source).size(), "all semantic nodes retained")
	var found := {}
	var instances := 0
	for generated: Node in destination.get_children():
		check(generated is MultiMeshInstance3D, "destination contains only batch siblings")
		if not generated is MultiMeshInstance3D:
			continue
		var mm: MultiMesh = generated.multimesh
		var paths: Array = generated.get_meta("static_batch_members", [])
		var submitted: PackedFloat32Array = mm.get_meta("static_batch_submitted_buffer")
		check(submitted.size() == mm.instance_count * 12, "complete native 3D transform buffer submitted")
		check(paths.size() == mm.instance_count, "one source identity per actual instance")
		check(mm.instance_count >= 8, "minimum eight members per spatial/material group")
		check(generated.get_meta("static_batch_source_id", 0) == source.get_instance_id(), "batch identity belongs to outer imported root")
		for i: int in range(paths.size()):
			var path: NodePath = paths[i]
			var member: MeshInstance3D = source.get_node(path)
			var old: Dictionary = before[str(path)]
			check(not found.has(str(path)), "member appears once")
			found[str(path)] = true
			check(not member.visible, "original hidden after replacement")
			check(member.mesh == mm.mesh and old.mesh == mm.mesh, "shared mesh identity unchanged")
			check(generated.material_override == member.material_override, "effective material override identity preserved")
			for surface: int in range(mm.mesh.get_surface_count()):
				check(member.get_active_material(surface) == (generated.material_override if generated.material_override else mm.mesh.surface_get_material(surface)), "actual surface material identity preserved")
				check(member.get_active_material(surface) == old.materials[surface], "pre-batch effective material identity unchanged")
			var native_transform := decode_transform(submitted, i)
			var actual: Transform3D = generated.global_transform * native_transform
			check(transform_close(actual, old.global), "submitted actual GLB instance transform matches pre-batch global transform")
			if DisplayServer.get_name() != "headless":
				check(transform_close(mm.get_instance_transform(i), native_transform), "native RenderingServer readback matches submitted transform")
				check(mm.buffer == submitted, "native RenderingServer buffer equals exact submitted payload")
			check(transform_close(member.global_transform, old.global), "source hierarchy/global transforms unchanged")
			check(member.get_parent() == old.parent, "original parent unchanged")
			check(generated.cast_shadow == member.cast_shadow, "shadow mode preserved")
			var bound: AABB = native_transform * member.get_aabb()
			check(aabb_contains(mm.custom_aabb, bound), "explicit MultiMesh bounds enclose every instance")
			instances += 1
	check(instances == report.get("batched_instance_count", -1), "reported retained member count equals real MultiMesh instances")
	for path: String in before:
		var node: Node = source.get_node(NodePath(path))
		check(node.get_parent() == before[path].parent, "all original parent identities retained")
		if node is Node3D:
			check(transform_close(node.global_transform, before[path].global), "all original transforms retained")
			if not found.has(path):
				check(node.visible == before[path].visible, "unbatched/control/prop visibility unchanged")
	for semantic: String in ["PlayerDeck", "RecordDisc", "ButtonPrevious", "ButtonPlayPause", "ButtonNext", "VolumeRail", "VolumeHandle"]:
		var node: Node3D = source.find_child(semantic, true, false)
		check(node != null and node.is_visible_in_tree(), "excluded physical control remains visible: " + semantic)
	var second: Dictionary = adapter.batch(source, destination)
	check(second.get("batched_instance_count", -1) == 0, "second call creates no duplicate visible foliage")
	report["boundary_verification"] = test_boundaries(adapter)
	report["asset_sha256"] = FileAccess.get_sha256("res://assets/rainlight-cafe.glb")
	report["godot_version"] = Engine.get_version_info().string
	report["test_command"] = OS.get_executable_path() + " " + ("--headless " if DisplayServer.get_name() == "headless" else "") + "--path " + ProjectSettings.globalize_path("res://") + " --script res://tests/test_static_batch.gd"
	report["verification"] = {"status": "failed" if failed else "passed", "checks": checks, "asset": "runtime/assets/rainlight-cafe.glb", "submitted_instance_global_transforms_compared": instances, "original_node_count_retained": before.size(), "headless": DisplayServer.get_name() == "headless", "native_rendering_server_readback_verified": DisplayServer.get_name() != "headless", "renderer_performance_measured": false, "readback_limitation": "Dummy rendering does not provide native transform readback; the submitted buffer was checked instead." if DisplayServer.get_name() == "headless" else "Native RenderingServer transform and buffer readback verified for actual imported instances. Rendered appearance and performance are separate gates."}
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://reports"))
	var output := FileAccess.open("res://reports/static-batch-report.json", FileAccess.WRITE)
	check(output != null, "evidence report opens")
	report.verification.checks = checks
	if output:
		output.store_string(JSON.stringify(report, "\t") + "\n")
		output.close()
	outer.free()
	print("PASS: %d static foliage checks" % checks if not failed else "FAIL: static foliage checks")
	quit(1 if failed else 0)

func snapshot(source: Node) -> Dictionary:
	var result := {}
	var pending: Array[Node] = [source]
	while not pending.is_empty():
		var node: Node = pending.pop_back()
		var entry := {"parent": node.get_parent()}
		if node is Node3D:
			entry["global"] = node.global_transform
			entry["visible"] = node.visible
		if node is MeshInstance3D:
			entry["mesh"] = node.mesh
			entry["materials"] = []
			if node.mesh:
				for surface: int in range(node.mesh.get_surface_count()):
					entry.materials.append(node.get_active_material(surface))
		result[str(source.get_path_to(node))] = entry
		for child: Node in node.get_children():
			pending.append(child)
	return result

func transform_close(a: Transform3D, b: Transform3D) -> bool:
	return a.origin.distance_to(b.origin) < 0.001 and a.basis.x.distance_to(b.basis.x) < 0.0001 and a.basis.y.distance_to(b.basis.y) < 0.0001 and a.basis.z.distance_to(b.basis.z) < 0.0001

func aabb_contains(outer: AABB, inner: AABB) -> bool:
	return outer.grow(0.002).encloses(inner)

func decode_transform(buffer: PackedFloat32Array, index: int) -> Transform3D:
	var i := index * 12
	return Transform3D(Basis(Vector3(buffer[i], buffer[i + 4], buffer[i + 8]), Vector3(buffer[i + 1], buffer[i + 5], buffer[i + 9]), Vector3(buffer[i + 2], buffer[i + 6], buffer[i + 10])), Vector3(buffer[i + 3], buffer[i + 7], buffer[i + 11]))

func test_boundaries(adapter) -> Dictionary:
	var start_checks := checks
	var outer := Node3D.new()
	root.add_child(outer)
	outer.transform = Transform3D(Basis(Vector3.UP, 0.2), Vector3(10, 20, 30))
	var source := Node3D.new()
	source.name = "BoundarySource"
	outer.add_child(source)
	var destination := Node3D.new()
	outer.add_child(destination)
	destination.transform = Transform3D(Basis(Vector3.UP, -0.4).scaled(Vector3(1.3, 0.8, 1.1)), Vector3(-9, 3, 4))
	var mesh := BoxMesh.new()
	var original_material := StandardMaterial3D.new()
	original_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	mesh.material = original_material
	var red := StandardMaterial3D.new()
	red.albedo_color = Color.RED
	var blue := StandardMaterial3D.new()
	blue.albedo_color = Color.BLUE
	var expected := {}
	add_members(source, mesh, 8, "base", Vector3.ZERO, {}, expected, true)
	add_members(source, mesh, 8, "override", Vector3.ZERO, {"material_override": red}, expected, true)
	add_members(source, mesh, 7, "below", Vector3.ZERO, {"material_override": blue}, expected, false)
	add_members(source, mesh, 8, "shadow", Vector3.ZERO, {"cast_shadow": GeometryInstance3D.SHADOW_CASTING_SETTING_OFF}, expected, true)
	add_members(source, mesh, 8, "overlay", Vector3.ZERO, {"material_overlay": red}, expected, true)
	add_members(source, mesh, 8, "layer", Vector3.ZERO, {"layers": 2}, expected, true)
	add_members(source, mesh, 7, "separate_cell", Vector3(128, 0, 0), {}, expected, false)
	add_members(source, mesh, 8, "negative_cell", Vector3(-256, 0, 0), {}, expected, true)
	add_members(source, mesh, 8, "reflected", Vector3.ZERO, {"scale": Vector3(-1, 1, 1)}, expected, false)
	add_members(source, mesh, 8, "singular", Vector3.ZERO, {"scale": Vector3(0, 1, 1)}, expected, false)
	add_members(source, mesh, 8, "sheared", Vector3.ZERO, {"basis": Basis(Vector3(1, 0.2, 0), Vector3.UP, Vector3.BACK)}, expected, false)
	add_members(source, mesh, 8, "skinned", Vector3.ZERO, {"skin": Skin.new()}, expected, false)
	add_members(source, mesh, 8, "ranged", Vector3.ZERO, {"visibility_range_end": 150.0}, expected, false)
	add_members(source, mesh, 8, "transparent", Vector3.ZERO, {"transparency": 0.3}, expected, false)
	add_members(source, mesh, 8, "shader", Vector3.ZERO, {"material_override": ShaderMaterial.new()}, expected, false)
	var blend_mesh := ArrayMesh.new()
	blend_mesh.add_blend_shape("Wind")
	add_members(source, blend_mesh, 8, "blendshape", Vector3.ZERO, {}, expected, false)
	var overridden := add_members(source, mesh, 8, "surface_override", Vector3.ZERO, {}, expected, false)
	for member: MeshInstance3D in overridden:
		member.set_surface_override_material(0, red)
	var child_meshes := add_members(source, mesh, 8, "with_children", Vector3.ZERO, {}, expected, false)
	for member: MeshInstance3D in child_meshes:
		member.add_child(Node3D.new())
	for excluded: String in ["PlayerDeck", "RecordDisc", "ButtonPlayPause", "VolumeRail", "VolumeHandle", "OwnWindow", "CounterProps"]:
		var parent := Node3D.new()
		parent.name = excluded
		source.add_child(parent)
		add_members(parent, mesh, 8, "excluded", Vector3.ZERO, {}, expected, false)
	var hidden := Node3D.new()
	hidden.name = "Hidden"
	hidden.visible = false
	source.add_child(hidden)
	add_members(hidden, mesh, 8, "hidden", Vector3.ZERO, {}, expected, false)
	var animated := Node3D.new()
	animated.name = "AnimatedBranch"
	source.add_child(animated)
	add_members(animated, mesh, 8, "animated", Vector3.ZERO, {}, expected, false)
	var player := AnimationPlayer.new()
	source.add_child(player)
	var animation := Animation.new()
	var track := animation.add_track(Animation.TYPE_VALUE)
	animation.track_set_path(track, NodePath("AnimatedBranch:position"))
	animation.track_insert_key(track, 0.0, Vector3.ZERO)
	animation.track_insert_key(track, 1.0, Vector3.ONE)
	var library := AnimationLibrary.new()
	library.add_animation("wind", animation)
	player.add_animation_library("", library)
	# Animation ownership can sit outside the imported root being batched.
	var external_branch := Node3D.new()
	external_branch.name = "ExternalAnimatedBranch"
	source.add_child(external_branch)
	add_members(external_branch, mesh, 8, "external_animation", Vector3.ZERO, {}, expected, false)
	var external_player := AnimationPlayer.new()
	outer.add_child(external_player)
	var external_animation := Animation.new()
	var external_track := external_animation.add_track(Animation.TYPE_VALUE)
	external_animation.track_set_path(external_track, NodePath("BoundarySource/ExternalAnimatedBranch:position"))
	external_animation.track_insert_key(external_track, 0.0, Vector3.ZERO)
	var external_library := AnimationLibrary.new()
	external_library.add_animation("outside_wind", external_animation)
	external_player.add_animation_library("", external_library)
	# Over a full batch: 256 + 256 + 8, with no unbounded all-world group.
	var capped_mesh := BoxMesh.new()
	add_members(source, capped_mesh, 520, "capped", Vector3.ZERO, {}, expected, true)
	var unique := MeshInstance3D.new()
	unique.name = "NotFoliage"
	unique.mesh = mesh
	source.add_child(unique)
	var before := snapshot(source)
	destination.child_entered_tree.connect(func(child: Node) -> void:
		check(not child.visible, "replacement remains hidden while being installed")
		for path: NodePath in child.get_meta("static_batch_members", []):
			check(source.get_node(path).visible, "originals stay visible until their replacement is created")
	)
	var result: Dictionary = adapter.batch(source, destination)
	var found := {}
	for generated: MultiMeshInstance3D in destination.get_children():
		var mm := generated.multimesh
		check(mm.instance_count >= 8 and mm.instance_count <= 256, "spatial batches bounded by threshold and cap")
		var paths: Array = generated.get_meta("static_batch_members")
		var cell: Vector3i = generated.get_meta("static_batch_cell")
		var buffer: PackedFloat32Array = mm.get_meta("static_batch_submitted_buffer")
		for i: int in range(paths.size()):
			var member: MeshInstance3D = source.get_node(paths[i])
			found[member.get_instance_id()] = true
			check(expected.get(member.get_instance_id(), false), "only supported, static, allowlisted members admitted")
			var old: Dictionary = before[str(paths[i])]
			check(transform_close(generated.global_transform * decode_transform(buffer, i), old.global), "nonuniform/rotated ancestor instance transform preserved")
			check(Vector3i((old.global.origin / 64.0).floor()) == cell, "all members in exact floored world cell")
			check(generated.material_override == member.material_override and generated.material_overlay == member.material_overlay, "material/overlay identities separate groups")
			check(generated.cast_shadow == member.cast_shadow and generated.layers == member.layers, "shadow/layer settings separate groups")
			check(aabb_contains(mm.custom_aabb, decode_transform(buffer, i) * member.get_aabb()), "fixture transformed bounds contain geometry")
	for member_id: int in expected:
		var member: MeshInstance3D = instance_from_id(member_id)
		check(found.has(member_id) == expected[member_id], "exact admission/refusal matrix: " + str(member.name))
		check(member.visible != expected[member_id], "only admitted mesh originals hidden")
	check(unique.visible, "arbitrary nonfoliage geometry is never batched")
	check(mesh.material == original_material and mesh.material.cull_mode == BaseMaterial3D.CULL_DISABLED, "shared mesh/material/cull mode never mutated")
	check(before.size() == snapshot(source).size(), "fixture original semantic member count retained")
	check(result.batched_instance_count == found.size(), "fixture report total equals exact membership")
	var orphan := Node3D.new()
	var invalid: Dictionary = adapter.batch(orphan, destination)
	check(invalid.has("error") and invalid.batch_count == 0, "out-of-tree source refused without mutation")
	orphan.free()
	var summary := {"checks": checks - start_checks, "members_tested": expected.size(), "admitted": found.size(), "skipped": result.skipped, "minimum_threshold": 8, "maximum_batch_size": 256, "transformed_source_and_destination_ancestry": true, "native_rendering_server_readback_verified": false}
	outer.free()
	return summary

func add_members(parent: Node3D, mesh: Mesh, count: int, label: String, origin: Vector3, properties: Dictionary, expected: Dictionary, admit: bool) -> Array[MeshInstance3D]:
	var result: Array[MeshInstance3D] = []
	for i: int in range(count):
		var member := MeshInstance3D.new()
		member.name = "MapleLeaf_%s_%d" % [label, i]
		member.mesh = mesh
		parent.add_child(member)
		member.position = origin + Vector3(i % 4, 0, 0)
		member.basis = Basis(Vector3.UP, 0.31).scaled_local(Vector3(1.2, 0.7, 1.5))
		for property: String in properties:
			member.set(property, properties[property])
		expected[member.get_instance_id()] = admit
		result.append(member)
	return result
