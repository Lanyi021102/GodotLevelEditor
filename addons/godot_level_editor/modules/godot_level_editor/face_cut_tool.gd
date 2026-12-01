@tool
extends RefCounted

const EDIT := preload("face_edit.gd")
const CUT := preload("face_cut.gd")
const GUIDE := Color(0.36, 0.88, 1.0, 0.85)
const PREVIEW := Color(1.0, 0.72, 0.16)

var plugin: EditorPlugin
var button: Button
var camera: Camera3D
var target := {}
var start: Variant = null
var hover: Variant = null
var first_press := Vector2.ZERO
var second_press := false

func setup(editor: EditorPlugin, toolbar: Control) -> void:
	plugin = editor
	button = Button.new()
	button.text = "切面"
	button.focus_mode = Control.FOCUS_NONE
	button.toggle_mode = true
	button.tooltip_text = "从白盒面的一条边拖到另一条边。切完后可拖动新边；Esc 退出。"
	button.toggled.connect(_toggle)
	toolbar.add_child(button)

func _toggle(active: bool) -> void:
	camera = null
	target = {}
	start = null
	hover = null
	second_press = false
	if active:
		var push: RefCounted = plugin.push_pull
		if push.enabled and push.mode == "face" and is_instance_valid(push.picked.get("block")):
			_set_target(push.picked)
		plugin.radial_tool.cancel()
		plugin.measurement.cancel()
		plugin.terrain_tool.cancel()
		if push.enabled: push.set_enabled(false)
		plugin.show_message("切面：从白盒面的一条边拖到另一条边，也可依次点两条边。", false)
	plugin.update_overlays()

func cancel() -> void:
	if is_instance_valid(button) and button.button_pressed: button.button_pressed = false

func process() -> void:
	button.disabled = EditorInterface.get_edited_scene_root() == null or EditorInterface.is_playing_scene()
	if button.disabled: cancel()

func _set_target(hit: Dictionary) -> void:
	target = {}
	if hit.is_empty(): return
	var block: Node3D = hit.block
	var mesh: Mesh = block.geometry()
	var triangles := mesh.get_faces()
	var triangle: int = hit.triangle
	var face := EDIT.planar_face(triangles, triangle, EDIT.cut_edges(triangles, block.cut_paths()))
	if face.is_empty(): return
	target = {"block": block, "mesh": mesh, "triangle": triangle, "face": face, "boundary": EDIT.boundary_edges(face.faces)}

func _target_valid() -> bool:
	if target.is_empty() or not is_instance_valid(target.block): return false
	var block: Node3D = target.block
	return block.is_inside_tree() and block.is_visible_in_tree() and not block.is_covered_by_terrain() and block.geometry() == target.mesh

func _boundary_point(view_camera: Camera3D, cursor: Vector2) -> Variant:
	if not _target_valid(): return null
	var block: Node3D = target.block
	var best := 11.0 * EditorInterface.get_editor_scale()
	var endpoint: Variant = null
	for edge in target.boundary:
		var candidate: Dictionary = plugin.push_pull.screen_segment(block, view_camera, cursor, edge[0], edge[1])
		if candidate.is_empty() or candidate.pixels >= best: continue
		var point: Vector3 = candidate.point
		var screen := view_camera.unproject_position(block.to_global(point))
		var origin := view_camera.project_ray_origin(screen)
		var visible: Dictionary = plugin.push_pull.pick(origin, view_camera.project_ray_normal(screen))
		if not visible.is_empty() and visible.distance < origin.distance_to(block.to_global(point)) - 0.002: continue
		best = candidate.pixels
		endpoint = point
	return endpoint

func _preview(view_camera: Camera3D, cursor: Vector2) -> void:
	if not _target_valid():
		target = {}
		start = null
	if start == null or camera == null or view_camera.get_viewport() == camera.get_viewport():
		camera = view_camera
		hover = _boundary_point(view_camera, cursor)
		if start == null and hover == null:
			var hit: Dictionary = plugin.push_pull.pick(view_camera.project_ray_origin(cursor), view_camera.project_ray_normal(cursor))
			if not _target_valid() or hit.is_empty() or hit.block != target.block or not target.face.triangles.has(hit.triangle):
				_set_target(hit)
			hover = _boundary_point(view_camera, cursor)
	plugin.update_overlays()

func input(view_camera: Camera3D, event: InputEvent) -> bool:
	if not button.button_pressed: return false
	if (event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE) or (
			event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_RIGHT):
		cancel()
		return true
	var motion := event is InputEventMouseMotion
	var click: bool = event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT
	if not (motion or click) or event.alt_pressed or event.button_mask & (MOUSE_BUTTON_MASK_MIDDLE | MOUSE_BUTTON_MASK_RIGHT):
		return false
	if start != null and is_instance_valid(camera) and view_camera.get_viewport() != camera.get_viewport():
		return click
	_preview(view_camera, event.position)
	if not click: return start != null
	if event.pressed:
		if start == null and hover != null:
			start = hover
			first_press = event.position
			plugin.update_overlays()
		elif start != null:
			second_press = true
	elif start != null and (second_press or first_press.distance_to(event.position) >= 4.0 * EditorInterface.get_editor_scale()):
		second_press = false
		if not _commit():
			plugin.show_message("请把终点放在同一面上的另一条边，或按 Esc 退出。")
	return true

func _commit() -> bool:
	if start == null or hover == null or not _target_valid(): return false
	var block: Node3D = target.block
	var after := CUT.split(block, target.triangle, start, hover)
	if after.is_empty(): return false
	var before := EDIT.capture(block)
	var push: RefCounted = plugin.push_pull
	var view_camera := camera
	var history := plugin.get_undo_redo()
	history.create_action("切分白盒面", UndoRedo.MERGE_DISABLE, block)
	history.add_do_method(block, "apply_face_state", after)
	history.add_undo_method(block, "apply_face_state", before)
	history.add_do_method(push, "clear")
	history.add_undo_method(push, "clear")
	history.commit_action()
	cancel()
	push.set_mode("edge")
	var faces: PackedVector3Array = block.geometry().get_faces()
	var path: PackedInt32Array = block.cut_paths()[-1]
	var points := EDIT.path_points(faces, path)
	var new_edge: Dictionary = push.topology(block).all_edges.get(EDIT.edge_key(points[0], points[1]), {})
	if not new_edge.is_empty():
		push._select_hit({"block": block, "element": new_edge.id, "kind": "edge"}, view_camera)
	plugin.show_message("已切开白盒面。拖动操作轴可移动新边。", false)
	return true

func _screen(point: Vector3) -> Vector2:
	return camera.unproject_position(target.block.to_global(point))

func draw(control: Control) -> void:
	if not button.button_pressed or not _target_valid() or not plugin.push_pull.owns_overlay(camera, control): return
	var scale := EditorInterface.get_editor_scale()
	for edge in target.boundary:
		if camera.is_position_behind(target.block.to_global(edge[0])) or camera.is_position_behind(target.block.to_global(edge[1])): continue
		control.draw_line(_screen(edge[0]), _screen(edge[1]), GUIDE, 1.5 * scale, true)
	if start != null:
		if hover != null and CUT.can_cut(target.face, target.boundary, start, hover):
			control.draw_line(_screen(start), _screen(hover), PREVIEW, 2.5 * scale, true)
		control.draw_circle(_screen(start), 4.5 * scale, PREVIEW, true, -1.0, true)
	if hover != null:
		control.draw_circle(_screen(hover), 4.5 * scale, GUIDE, true, -1.0, true)
