extends Node3D
## All pointer callers, including CLI checks, enter pointer_event and physics ray picking.
const PICK_LAYER: int = 1 << 19
const BUTTON_ACTIONS: Dictionary = {
	"ButtonPrevious": "previous", "ButtonPlayPause": "play_pause", "ButtonNext": "next",
}
var camera: Camera3D
var state: RefCounted
var nodes: Dictionary = {}
var areas: Dictionary = {}
var dragging: bool = false
var handle_rest: Transform3D
var handle_pick_center := Vector3.ZERO
var fader_origin: Vector3
var fader_axis: Vector3
var fader_axis_scale: float
var fader_normal: Vector3
var fader_min: float = -0.20
var fader_max: float = 0.20
var button_rest: Dictionary = {}
var button_timers: Dictionary = {}
var button_axes: Dictionary = {}

static func mesh_bounds(owner: Node3D) -> Dictionary:
	var result := AABB()
	var valid := false
	var meshes: Array[Node] = owner.find_children("*", "MeshInstance3D", true, false)
	if owner is MeshInstance3D:
		meshes.push_front(owner)
	for child in meshes:
		var mesh := child as MeshInstance3D
		if mesh.mesh == null:
			continue
		var local_box: AABB = (owner.global_transform.affine_inverse() * mesh.global_transform) * mesh.get_aabb()
		result = result.merge(local_box) if valid else local_box
		valid = true
	return {"valid": valid, "box": result}

static func thin_axis(box: AABB) -> Vector3:
	var extent := box.size.abs()
	if extent.x <= extent.y and extent.x <= extent.z:
		return Vector3.RIGHT
	if extent.y <= extent.z:
		return Vector3.UP
	return Vector3.BACK

static func exported_property(node: Node, key: String, fallback: Variant) -> Variant:
	# Godot preserves glTF custom properties inside its extras metadata dictionary.
	var extras: Variant = node.get_meta("extras", {})
	if extras is Dictionary and extras.has(key):
		return extras[key]
	return node.get_meta(key) if node.has_meta(key) else fallback

func configure(view: Camera3D, semantic_nodes: Dictionary, controller_state: RefCounted) -> String:
	camera = view
	nodes = semantic_nodes
	state = controller_state
	for key in ["ButtonPrevious", "ButtonPlayPause", "ButtonNext", "VolumeRail", "VolumeHandle"]:
		if not nodes.has(key) or not nodes[key] is Node3D:
			return "Missing control node " + key
		if not mesh_bounds(nodes[key]).valid:
			return "Control has no mesh bounds: " + key
	var handle: Node3D = nodes.VolumeHandle
	handle_rest = handle.transform
	fader_origin = handle.global_position
	fader_axis_scale = handle.global_basis.x.length()
	fader_axis = handle.global_basis.x.normalized()
	var rail: Node3D = nodes.VolumeRail
	fader_normal = (rail.global_basis.inverse().transposed() * thin_axis(mesh_bounds(rail).box)).normalized()
	# Exported GLTF extras can be on handle or rail. A 40 cm local-X range is the contract fallback.
	fader_min = float(exported_property(handle, "fader_min", exported_property(rail, "fader_min", -0.20)))
	fader_max = float(exported_property(handle, "fader_max", exported_property(rail, "fader_max", 0.20)))
	# Authored position limits are absolute in the handle's parent-local X frame.
	# Convert once to offsets from the actual imported rest transform.
	var position_min: Variant = exported_property(handle, "fader_position_min", null)
	var position_max: Variant = exported_property(handle, "fader_position_max", null)
	if position_min != null and position_max != null:
		fader_min = float(position_min) - handle_rest.origin.x
		fader_max = float(position_max) - handle_rest.origin.x
	if not is_finite(fader_min) or not is_finite(fader_max) or fader_max <= fader_min or fader_axis_scale < 0.00001:
		return "Invalid exported fader range or degenerate X axis"
	for key: String in BUTTON_ACTIONS:
		var button: Node3D = nodes[key]
		button_rest[key] = button.transform
		button_axes[key] = thin_axis(mesh_bounds(button).box)
		_add_area(key, button, mesh_bounds(button).box)
	# A tall swept-handle box across the entire rail intercepted button rays.
	# Pick the thin visible rail and the actual moving grip separately.
	_add_area("VolumeRail", rail, mesh_bounds(rail).box)
	var handle_box: AABB = mesh_bounds(handle).box
	handle_pick_center = handle_box.get_center()
	_add_area("VolumeHandle", handle, handle_box)
	apply_feedback(0.0)
	return ""

func _add_area(key: String, owner: Node3D, bounds: AABB) -> void:
	var area := Area3D.new()
	area.name = "Pick" + key
	area.collision_layer = PICK_LAYER
	area.collision_mask = 0
	area.monitoring = false
	area.set_meta("control", key)
	add_child(area)
	var scale_abs := owner.global_basis.get_scale().abs()
	area.global_transform = Transform3D(owner.global_basis.orthonormalized(), owner.to_global(bounds.get_center()))
	var collision := CollisionShape3D.new()
	var box := BoxShape3D.new()
	# Two millimeters minimum thickness for planar meshes. No viewport-sized hit overlay.
	box.size = (bounds.size * scale_abs).max(Vector3.ONE * 0.002)
	collision.shape = box
	area.add_child(collision)
	areas[key] = area

func pick(position: Vector2) -> Dictionary:
	if camera == null or not get_viewport().get_visible_rect().has_point(position):
		return {}
	var origin := camera.project_ray_origin(position)
	var query := PhysicsRayQueryParameters3D.create(origin, origin + camera.project_ray_normal(position) * camera.far, PICK_LAYER)
	query.collide_with_areas = true
	query.collide_with_bodies = false
	return get_world_3d().direct_space_state.intersect_ray(query)

func pointer_event(phase: String, position: Vector2) -> bool:
	if phase == "release":
		var captured := dragging
		dragging = false
		return captured
	if phase == "move":
		return _drag_to(position) if dragging else false
	if phase != "press":
		return false
	dragging = false
	var hit := pick(position)
	if hit.is_empty():
		return false
	var key: String = hit.collider.get_meta("control", "")
	if key in ["VolumeRail", "VolumeHandle"]:
		dragging = true
		return _drag_to(position)
	if BUTTON_ACTIONS.has(key):
		state.command(BUTTON_ACTIONS[key])
		button_timers[key] = 0.16
		apply_feedback(0.0)
		return true
	return false

func _drag_to(position: Vector2) -> bool:
	var origin := camera.project_ray_origin(position)
	var direction := camera.project_ray_normal(position)
	var denominator := fader_normal.dot(direction)
	if absf(denominator) < 0.00001:
		return false
	var distance := fader_normal.dot(fader_origin - origin) / denominator
	if distance < 0.0:
		return false
	var local_x := (origin + direction * distance - fader_origin).dot(fader_axis) / fader_axis_scale
	state.set_volume(inverse_lerp(fader_min, fader_max, local_x))
	apply_feedback(0.0)
	return true

func cancel_drag() -> void:
	dragging = false

func apply_feedback(delta: float) -> void:
	var handle: Node3D = nodes.VolumeHandle
	var moved := handle_rest
	moved.origin += handle_rest.basis.x * lerpf(fader_min, fader_max, state.media.volume)
	if not handle.transform.is_equal_approx(moved):
		handle.transform = moved
		if areas.has("VolumeHandle"):
			areas.VolumeHandle.global_transform = Transform3D(handle.global_basis.orthonormalized(), handle.to_global(handle_pick_center))
	for key: String in button_rest:
		var remaining: float = maxf(0.0, float(button_timers.get(key, 0.0)) - delta)
		button_timers[key] = remaining
		var button: Node3D = nodes[key]
		var rest: Transform3D = button_rest[key]
		var axis: Vector3 = button_axes[key]
		rest.origin -= rest.basis * axis * (0.004 if remaining > 0.0 else 0.0)
		if not button.transform.is_equal_approx(rest):
			button.transform = rest

func _projected_click(key: String) -> Dictionary:
	var area: Area3D = areas[key]
	var surface_point := area.global_position
	if BUTTON_ACTIONS.has(key):
		# Aim at the visible key face, not its solid-volume center behind the grip.
		var owner: Node3D = nodes[key]
		var box: AABB = mesh_bounds(owner).box
		var axis := thin_axis(box)
		var side := 1.0 if (owner.to_local(camera.global_position) - box.get_center()).dot(axis) >= 0.0 else -1.0
		surface_point = owner.to_global(box.get_center() + axis * box.size.dot(axis.abs()) * 0.5 * side)
	var point := camera.unproject_position(surface_point)
	var in_view := not camera.is_position_behind(surface_point) and get_viewport().get_visible_rect().has_point(point)
	var hit := pick(point)
	var actual: String = hit.collider.get_meta("control", "") if not hit.is_empty() else ""
	var accepted := pointer_event("press", point) if in_view else false
	pointer_event("release", point)
	return {"control": key, "projected": [point.x, point.y], "in_view": in_view,
		"hit": actual, "accepted": accepted}

func exercise_projected_controls() -> Dictionary:
	var checks: Array[Dictionary] = []
	var hits: Array[Dictionary] = []
	var before: Dictionary = state.snapshot()
	for key: String in BUTTON_ACTIONS:
		var old_track: int = state.media.track
		var old_playing: bool = state.media.playing
		var receipt := _projected_click(key)
		hits.append(receipt)
		var effect: bool = state.media.playing != old_playing if key == "ButtonPlayPause" else state.media.track == posmod(old_track + (-1 if key == "ButtonPrevious" else 1), 3)
		checks.append({"name": key + " projected center ray and local effect", "passed": receipt.accepted and receipt.hit == key and effect})
		checks.append({"name": key + " independent track/playing", "passed": state.media.track == old_track if key == "ButtonPlayPause" else state.media.playing == old_playing})
	for fraction: float in [0.0, 0.25, 0.75, 1.0]:
		var start := camera.unproject_position(areas.VolumeRail.global_position)
		var accepted := pointer_event("press", start)
		var world := fader_origin + fader_axis * lerpf(fader_min, fader_max, fraction) * fader_axis_scale
		var target := camera.unproject_position(world)
		var in_view := not camera.is_position_behind(world) and get_viewport().get_visible_rect().has_point(target)
		var moved := pointer_event("move", target)
		pointer_event("release", target)
		checks.append({"name": "fader projected drag %.2f" % fraction, "passed": accepted and moved and in_view and absf(state.media.volume - fraction) < 0.015,
			"expected": fraction, "actual": state.media.volume, "projected": [target.x, target.y]})
		var handle: Node3D = nodes.VolumeHandle
		var absolute_min: Variant = exported_property(handle, "fader_position_min", null)
		var absolute_max: Variant = exported_property(handle, "fader_position_max", null)
		if absolute_min != null and absolute_max != null:
			var expected_x := lerpf(float(absolute_min), float(absolute_max), fraction)
			checks.append({"name": "authored fader position %.2f" % fraction, "passed": absf(handle.position.x - expected_x) < 0.0001, "expected_x": expected_x, "actual_x": handle.position.x})
	var all_passed := true
	for item in checks:
		all_passed = all_passed and item.passed
	var after: Dictionary = state.snapshot()
	# Return to the precise pre-test state through the same state API, not a new owner.
	while state.media.track != before.media.track:
		state.command("next")
	if state.media.playing != before.media.playing:
		state.command("play_pause")
	state.set_volume(before.media.volume)
	apply_feedback(0.0)
	return {"passed": all_passed, "checks": checks, "hits": hits, "before": before, "exercised": after,
		"fader_range": [fader_min, fader_max], "restored": state.snapshot()}
