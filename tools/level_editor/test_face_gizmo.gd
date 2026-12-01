@tool
extends RefCounted
const FACTORY := preload("res://addons/godot_level_editor/modules/godot_level_editor/scene_factory.gd")
const EDIT := preload("res://addons/godot_level_editor/modules/godot_level_editor/face_edit.gd")
const CUT := preload("res://addons/godot_level_editor/modules/godot_level_editor/face_cut.gd")
const ELEMENTS := preload("res://addons/godot_level_editor/modules/godot_level_editor/mesh_elements.gd")
var checks := 0
var failures := 0

func check(value: bool, label: String) -> void:
	checks += 1
	if not value: failures += 1
	print("[PASS] " if value else "[FAIL] ", label)

func frames(tree: SceneTree, count := 5) -> void:
	for i in count: await tree.process_frame

func gizmo_scale(camera: Camera3D, pivot: Vector3) -> float:
	var cam_z := -camera.global_basis.z.normalized()
	var depth := absf(Plane(cam_z, camera.global_position).distance_to(pivot))
	var point := camera.global_position + cam_z * depth
	var pixels := absf(camera.unproject_position(point).y - camera.unproject_position(point - camera.global_basis.y).y)
	var ui_scale := maxf(1, EditorInterface.get_editor_scale())
	var height: float = camera.get_viewport().get_parent().size.y
	return float(EditorInterface.get_editor_settings().get_setting("editors/3d/manipulator_gizmo_size")) / maxf(pixels, 0.00001) * ui_scale * minf(400 * ui_scale, height) / (400 * ui_scale)

func run(editor: EditorPlugin) -> void:
	var tree := editor.get_tree()
	tree.create_timer(90, true).timeout.connect(func(): tree.quit(2))
	await tree.create_timer(0.5, true).timeout
	var suite := tree.get_first_node_in_group("godot_level_editor_editor_suite")
	if suite != null and is_instance_valid(suite.window): suite.window.hide()
	EditorInterface.set_main_screen_editor("3D")
	await frames(tree, 10)
	var original_step: float = editor.edit_step
	editor._set_edit_step(0.1)
	check(editor.radial_tool.button.text == "呼出轮盘" and editor.selection_buttons.face[0].text == "选中面" and editor.selection_buttons.edge[0].text == "选中线" and editor.selection_buttons.point[0].text == "选中点", "viewport toolbar exposes the wheel and all three selection modes")
	check(editor.step_input.get_parent().get_index() == editor.selection_buttons.point[0].get_index() + 1, "editable step controls sit immediately to the right of the selection modes")
	for index in editor.STEP_PRESETS.size():
		editor.step_presets.get_popup().id_pressed.emit(index)
		check(is_equal_approx(editor.edit_step, editor.STEP_PRESETS[index]) and is_equal_approx(EditorInterface.get_node_3d_translate_snap(), editor.STEP_PRESETS[index]), "step preset %s updates native translation snapping" % editor.STEP_PRESETS[index])
	editor.step_input.text = "0.25"; editor.step_input.text_submitted.emit("0.25")
	check(is_equal_approx(editor.edit_step, 0.25) and is_equal_approx(EditorInterface.get_node_3d_translate_snap(), 0.25), "custom typed step updates the actual native snapping value")
	editor._set_edit_step(0.1)
	var path := "res://tools/level_editor/face_gizmo_probe_%d.tscn" % OS.get_process_id()
	var source := Node3D.new(); source.name = "FaceGizmoProbe"
	FACTORY.block(source, "box", Vector3(4, 2, 4), Vector3(0, 1, 0))
	FACTORY.block(source, "other", Vector3(2, 2, 2), Vector3(-5, 1, 0))
	FACTORY.save_scene(source, path); source.free()
	EditorInterface.get_resource_filesystem().update_file(path)
	for i in 200:
		if not EditorInterface.get_resource_filesystem().is_scanning(): break
		await tree.create_timer(0.05, true).timeout
	await frames(tree, 10)
	EditorInterface.open_scene_from_path(path)
	for attempt in 600:
		var candidate := EditorInterface.get_edited_scene_root()
		if candidate != null and candidate.scene_file_path == path: break
		if attempt % 20 == 19: EditorInterface.open_scene_from_path(path)
		await tree.create_timer(0.05, true).timeout
	EditorInterface.set_main_screen_editor("3D")
	await frames(tree, 15)
	var root := EditorInterface.get_edited_scene_root()
	if root == null or root.scene_file_path != path:
		push_error("FACE GIZMO: fixture did not open; actual=" + (root.scene_file_path if root != null else "null")); tree.quit(1); return
	var block: Node3D = root.get_node("Box")
	var other: Node3D = root.get_node("Other")
	var view := EditorInterface.get_editor_viewport_3d(0)
	var view_camera := view.get_camera_3d()
	var tool: RefCounted = editor.push_pull
	var camera := Camera3D.new(); view.add_child(camera)
	camera.position = Vector3(7, 6, 8); camera.look_at(Vector3(0, 1, 0))
	var manager := editor.get_undo_redo()
	var history := manager.get_history_undo_redo(manager.get_object_history_id(root))
	var before := EDIT.capture(block)
	var version := history.get_version()
	await measure_checks(editor, block, camera, history)
	tool.set_enabled(true)
	var press := InputEventMouseButton.new(); press.button_index = MOUSE_BUTTON_LEFT; press.pressed = true
	press.position = camera.unproject_position(Vector3(0, 2, 0))
	check(editor._forward_3d_gui_input(camera, press) == EditorPlugin.AFTER_GUI_INPUT_STOP and tool.picked.get("block") == block and not tool.dragging, "first click selects a face without starting a geometry drag")
	await frames(tree)
	tool.refresh()
	var gizmo: EditorNode3DGizmo = tool.gizmo_for(block)
	check(gizmo != null and gizmo.is_subgizmo_selected(tool.picked.triangle), "native transform gizmo selects the face subgizmo instead of the object pivot")
	var id: int = tool.picked.triangle
	var pivot: Transform3D = editor.gizmos._get_subgizmo_transform(gizmo, id)
	var restores: Array[Transform3D] = [pivot]
	check(block.to_global(pivot.origin).is_equal_approx(Vector3(0, 2, 0)), "axes are centered on the selected face")
	check(EDIT.capture(block) == before and history.get_version() == version, "face selection changes neither mesh nor undo history")
	for pair in [[0.25, 0.38, 0.5], [0.05, 0.03, 0.05]]:
		editor._set_edit_step(pair[0])
		tool.begin(camera, press.position)
		tool.preview_distance(pair[1])
		var pushed_pivot: Transform3D = editor.gizmos._get_subgizmo_transform(gizmo, id)
		check(is_equal_approx(tool.amount, pair[2]) and absf(block.to_global(pushed_pivot.origin).y - 2.0 - float(pair[2])) < 0.0001, "custom step %s changes real face displacement rather than just its label" % pair[0])
		tool.finish(true)
	editor._set_edit_step(0.1)
	await frames(tree)
	var target := pivot; target.origin += Vector3(0.3, 0.2, 0)
	editor.gizmos._set_subgizmo_transform(gizmo, id, target)
	check(tool.dragging and block.has_mesh_edit(), "native translation callback edits the selected surface")
	# A second preview must use the original vertices, despite block recentering.
	target.origin = pivot.origin + Vector3(0.4, 0.3, 0)
	editor.gizmos._set_subgizmo_transform(gizmo, id, target)
	var live_pivot: Transform3D = editor.gizmos._get_subgizmo_transform(gizmo, id)
	check(is_equal_approx(tool.displacement, 0.5), "face displacement shows the actual world distance after repeated native gizmo updates")
	check(editor.measurement.dimensions().is_equal_approx(block.geometry().get_aabb().size), "live dimensions follow the edited geometry")
	check(block.to_global(live_pivot.origin).distance_to(Vector3(0.4, 2.3, 0)) < 0.0001, "repeated previews do not accumulate displacement from recentering")
	editor.gizmos._commit_subgizmos(gizmo, PackedInt32Array([id]), restores, false)
	var translated := EDIT.capture(block)
	check(not tool.dragging and history.get_version() == version + 1, "one completed face drag creates one native undo action")
	history.undo()
	check(EDIT.capture(block) == before and gizmo.is_subgizmo_selected(id), "undo restores geometry and keeps the face selected")
	history.redo()
	check(EDIT.capture(block) == translated, "redo restores the translated face exactly")
	pivot = editor.gizmos._get_subgizmo_transform(gizmo, id)
	target = Transform3D(Basis(Vector3.RIGHT, deg_to_rad(15)) * pivot.basis, pivot.origin)
	editor.gizmos._set_subgizmo_transform(gizmo, id, target)
	var rotated := EDIT.capture(block)
	check(rotated != translated and tool.face.normal.distance_to(Vector3.UP) > 0.1, "rotation ring callback tilts the face around its center")
	editor.gizmos._commit_subgizmos(gizmo, PackedInt32Array([id]), restores, false)
	history.undo(); check(EDIT.capture(block) == translated, "face rotation is undoable independently of translation")
	history.redo(); check(EDIT.capture(block) == rotated, "face rotation redo restores exact saved vertices")
	version = history.get_version()
	pivot = editor.gizmos._get_subgizmo_transform(gizmo, id)
	target = pivot; target.origin += Vector3(0, 0.2, 0)
	editor.gizmos._set_subgizmo_transform(gizmo, id, target)
	editor.gizmos._commit_subgizmos(gizmo, PackedInt32Array([id]), restores, true)
	check(EDIT.capture(block) == rotated and history.get_version() == version, "native drag cancellation restores the mesh without history")
	var escape := InputEventKey.new(); escape.keycode = KEY_ESCAPE; escape.pressed = true
	var escape_result := editor._forward_3d_gui_input(camera, escape)
	await frames(tree)
	check(escape_result == EditorPlugin.AFTER_GUI_INPUT_STOP and tool.picked.is_empty() and not gizmo.is_subgizmo_selected(id) and EditorInterface.get_selection().get_selected_nodes().has(block), "Escape deselects only the face, restoring the original object manipulator")
	tool.select_face(camera, camera.unproject_position(block.to_global(EDIT.planar_face(block.geometry().get_faces(), id).center)))
	editor.gizmos._subgizmos_intersect_ray(gizmo, camera, Vector2(-10000, -10000))
	await frames(tree)
	check(tool.picked.is_empty() and not gizmo.is_subgizmo_selected(id) and EditorInterface.get_selection().get_selected_nodes().has(block), "clicking empty space restores object axes and keeps the object selected")
	tool.select_face(camera, camera.unproject_position(block.to_global(EDIT.planar_face(block.geometry().get_faces(), id).center)))
	editor.gizmos._subgizmos_intersect_ray(gizmo, camera, camera.unproject_position(other.global_position + Vector3(0, 1, 0)))
	await frames(tree)
	check(tool.picked.get("block") == other and EditorInterface.get_selection().get_selected_nodes() == [other], "one face click can switch directly to another block")
	tool.set_enabled(false)
	var packed := PackedScene.new(); packed.pack(root)
	var disk_path := "user://face_gizmo_saved_%d.tscn" % OS.get_process_id()
	ResourceSaver.save(packed, disk_path)
	var saved: Node3D = ResourceLoader.load(disk_path, "PackedScene", ResourceLoader.CACHE_MODE_IGNORE).instantiate()
	check(saved.get_node("Box").mesh_edit == block.mesh_edit and saved.get_node("Box").transform == block.transform, "save and reload preserve translated and rotated face geometry")
	saved.free(); DirAccess.remove_absolute(ProjectSettings.globalize_path(disk_path))
	await component_checks(editor, block, camera, history, before)
	# Exercise actual native viewport input and render the real face manipulator.
	block.apply_face_state(before)
	tool.set_enabled(true)
	var window := EditorInterface.get_base_control().get_window()
	await frame_selection(view, window, tree)
	var zoom := InputEventMouseButton.new(); zoom.button_index = MOUSE_BUTTON_WHEEL_DOWN; zoom.pressed = true
	zoom.position = view.get_parent().get_global_transform() * (Vector2(view.size) * 0.5); zoom.global_position = zoom.position
	for i in 8: window.push_input(zoom, true)
	await frames(tree, 10)
	var face_screen := view_camera.unproject_position(Vector3(0.8, 2, 0.4))
	var click_point: Vector2 = view.get_parent().get_global_transform() * face_screen
	var motion := InputEventMouseMotion.new(); motion.position = click_point; motion.global_position = click_point
	window.push_input(motion, true)
	press.position = click_point; press.global_position = click_point; window.push_input(press, true)
	var release: InputEventMouseButton = press.duplicate(); release.pressed = false; window.push_input(release, true)
	await frames(tree, 10)
	check(tool.picked.get("block") == block and not tool.dragging, "real native viewport click selects a face and leaves it ready for axis editing")
	if tool.picked.is_empty():
		print("NATIVE PICK DEBUG screen=", face_screen, " view=", view.size, " camera=", view_camera.global_transform, " mode=", tool.mode, " enabled=", tool.enabled)
		tree.quit(1); return
	# Click two positions on the upper face through the actual editor window.
	editor.measurement.button.button_pressed = true
	for pos in [Vector3(-1, 2, 0.4), Vector3(1, 2, 0.4)]:
		var screen := view_camera.unproject_position(pos)
		var window_pos: Vector2 = view.get_parent().get_global_transform() * screen
		motion.position = window_pos
		motion.global_position = window_pos
		window.push_input(motion, true)
		press.position = window_pos
		press.global_position = window_pos
		window.push_input(press, true)
		release.position = window_pos
		release.global_position = window_pos
		window.push_input(release, true)
		await frames(tree)
	var measured: PackedVector3Array = editor.measurement.points
	check(measured.size() == 2 and absf(measured[0].distance_to(measured[1]) - 2.0) < 0.002, "native measurement clicks identify two world surface points two metres apart")
	if OS.get_cmdline_user_args().has("--capture-measurement"):
		await frames(tree, 10)
		RenderingServer.force_draw()
		var image := EditorInterface.get_base_control().get_viewport().get_texture().get_image()
		var viewport_rect := Rect2i(view.get_parent().get_global_rect())
		image.get_region(viewport_rect).save_png("res://docs/level_editor/measurement_2026-11-19/measure.png")
	editor.selection_buttons.face[0].button_pressed = true
	check(not editor.measurement.button.button_pressed and editor.measurement.points.is_empty(), "selecting a whitebox edit mode exits measurement and clears its endpoints")
	tool.select_face(view_camera, face_screen)
	await frames(tree)
	# Hit a real native arrow, then move the mouse and release through the window.
	var frame: Transform3D = editor.gizmos._get_subgizmo_transform(gizmo, tool.picked.triangle)
	var world_pivot := block.to_global(frame.origin)
	var local_mode := false
	var local_key := InputEventKey.new(); local_key.keycode = KEY_T
	for button in editor.spatial_tools.get_parent().find_children("*", "Button", true, false):
		if button.shortcut != null and button.shortcut.matches_event(local_key): local_mode = button.button_pressed
	var axis: Vector3 = (block.global_basis * frame.basis.y).normalized() if local_mode else Vector3.UP
	var arrow := world_pivot + axis * gizmo_scale(view_camera, world_pivot) * 1.575
	var arrow_screen := view_camera.unproject_position(arrow)
	var move_screen := view_camera.unproject_position(arrow + axis * 0.4)
	var native_before := EDIT.capture(block)
	motion.position = view.get_parent().get_global_transform() * arrow_screen; motion.global_position = motion.position
	window.push_input(motion, true)
	press.position = motion.position; press.global_position = motion.position; window.push_input(press, true)
	motion.relative = move_screen - arrow_screen
	motion.position = view.get_parent().get_global_transform() * move_screen; motion.global_position = motion.position; motion.button_mask = MOUSE_BUTTON_MASK_LEFT
	window.push_input(motion, true)
	await frames(tree)
	var native_dragged: bool = tool.dragging
	release.position = motion.position; release.global_position = motion.position; window.push_input(release, true)
	await frames(tree)
	check(native_dragged and not tool.dragging and EDIT.capture(block) != native_before, "real native arrow drag changes only the face and commits on mouse release")
	if not native_dragged: print("NATIVE ARROW DEBUG arrow=", arrow_screen, " end=", move_screen, " world=", arrow, " local=", local_mode, " face=", tool.picked, " viewport=", view.size)
	tool.clear()
	await frames(tree)
	# The restored manipulator must also work while face mode stays enabled.
	native_before = EDIT.capture(block)
	world_pivot = block.global_position
	axis = block.global_basis.y.normalized() if local_mode else Vector3.UP
	arrow = world_pivot + axis * gizmo_scale(view_camera, world_pivot) * 1.575
	arrow_screen = view_camera.unproject_position(arrow)
	move_screen = view_camera.unproject_position(arrow + axis * 0.4)
	motion.button_mask = 0; motion.position = view.get_parent().get_global_transform() * arrow_screen; motion.global_position = motion.position
	window.push_input(motion, true)
	press.position = motion.position; press.global_position = motion.position; window.push_input(press, true)
	motion.button_mask = MOUSE_BUTTON_MASK_LEFT; motion.relative = move_screen - arrow_screen
	motion.position = view.get_parent().get_global_transform() * move_screen; motion.global_position = motion.position; window.push_input(motion, true)
	release.position = motion.position; release.global_position = motion.position; window.push_input(release, true)
	await frames(tree)
	check(tool.picked.is_empty() and block.mesh_edit == native_before.mesh_edit and block.transform != native_before.transform, "restored original axes move the whole object while face mode remains enabled")
	# Capture a visible side so the entire manipulator fits within the viewport.
	var toward_camera := view_camera.global_position - block.global_position
	var side := Vector3.RIGHT * signf(toward_camera.x) if absf(toward_camera.x) > absf(toward_camera.z) else Vector3.BACK * signf(toward_camera.z)
	tool.select_face(view_camera, view_camera.unproject_position(block.global_position + side * 2))
	if OS.get_cmdline_user_args().has("--capture-face-gizmo"):
		await frames(tree, 10); RenderingServer.force_draw()
		EditorInterface.get_base_control().get_viewport().get_texture().get_image().save_png("res://docs/level_editor/selection_tools_2026-11-16/selected_face.png")
		tool.clear(); await frames(tree, 10); RenderingServer.force_draw()
		EditorInterface.get_base_control().get_viewport().get_texture().get_image().save_png("res://docs/level_editor/selection_tools_2026-11-16/object_axes.png")
	for mode in ["edge", "point"]:
		tool.set_mode(mode)
		await frames(tree)
		var bottom: Vector3 = block.global_position + Vector3(2 if mode == "point" else 0, -block.size.y * 0.5, 2)
		var screen_point := view_camera.unproject_position(bottom)
		motion.button_mask = 0; motion.position = view.get_parent().get_global_transform() * screen_point; motion.global_position = motion.position
		window.push_input(motion, true)
		press.position = motion.position; press.global_position = motion.position; window.push_input(press, true)
		release.position = motion.position; release.global_position = motion.position; window.push_input(release, true)
		await frames(tree)
		check(tool.picked.get("kind") == mode and not tool.dragging, "real native viewport click selects a visible %s" % mode)
		if tool.picked.get("kind") != mode: print("NATIVE COMPONENT DEBUG mode=", mode, " world=", bottom, " screen=", screen_point, " direct=", tool.pick_element(view_camera, screen_point), " picked=", tool.picked, " camera=", view_camera.global_position)
		if OS.get_cmdline_user_args().has("--capture-face-gizmo"):
			await frames(tree, 10); RenderingServer.force_draw()
			EditorInterface.get_base_control().get_viewport().get_texture().get_image().save_png("res://docs/level_editor/selection_tools_2026-11-16/selected_%s.png" % mode)
	tool.set_mode("face")
	await normal_axis_checks(editor, block, view, window, before)
	await cut_checks(editor, block, view, window, before)
	tool.set_enabled(false); camera.free()
	editor._set_edit_step(0.25)
	editor.step_input.text = "0"; editor.step_input.text_submitted.emit("0")
	check(is_equal_approx(editor.edit_step, 0.25) and editor.step_input.text == "0.25", "invalid zero input restores the last valid step")
	editor._set_edit_step(original_step)
	EditorInterface.close_scene()
	await frames(tree)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	print("FACE GIZMO: ", checks, " checks, ", failures, " failures")
	tree.quit(0 if failures == 0 else 1)

func closed_mesh(faces: PackedVector3Array) -> bool:
	var counts := {}
	for at in range(0, faces.size(), 3):
		for k in 3:
			var key := EDIT.edge_key(faces[at + k], faces[at + (k + 1) % 3])
			counts[key] = counts.get(key, 0) + 1
	return not counts.values().any(func(count: int): return count != 2)

func top_triangle(block: Node3D, x: float, z: float) -> int:
	var origin := block.to_global(Vector3(x, 5.0, z))
	var hit := EDIT.ray_pick(block, origin, -block.global_basis.y.normalized())
	return hit.get("triangle", -1)

func cut_checks(editor: EditorPlugin, block: Node3D, view: SubViewport, window: Window, original: Dictionary) -> void:
	var tree := editor.get_tree()
	var cutter: RefCounted = editor.cut_tool
	var tool: RefCounted = editor.push_pull
	var camera := view.get_camera_3d()
	var manager := editor.get_undo_redo()
	var root := EditorInterface.get_edited_scene_root()
	var history := manager.get_history_undo_redo(manager.get_object_history_id(root))
	check(cutter.button.text == "切面" and not cutter.button.button_pressed, "face cut has its own toolbar toggle, off by default")
	block.apply_face_state(original)
	tool.set_mode("face")
	tool._select_hit({"block": block, "triangle": top_triangle(block, 0, 0), "kind": "face"}, camera)
	await frames(tree)
	cutter.button.button_pressed = true
	check(not tool.enabled and not cutter.target.is_empty(), "arming the cutter retains the picked face and exits the transform tool")
	var a := Vector3(0.6, 1, 2)
	var b := Vector3(0.6, 1, -2)
	var screen: Transform2D = view.get_parent().get_global_transform()
	var mouse_start := screen * camera.unproject_position(block.to_global(a))
	var mouse_end := screen * camera.unproject_position(block.to_global(b))
	var motion := InputEventMouseMotion.new()
	motion.position = mouse_start
	motion.global_position = mouse_start
	window.push_input(motion, true)
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	press.position = mouse_start
	press.global_position = mouse_start
	window.push_input(press, true)
	motion.position = mouse_end
	motion.global_position = mouse_end
	motion.relative = mouse_end - mouse_start
	motion.button_mask = MOUSE_BUTTON_MASK_LEFT
	window.push_input(motion, true)
	await frames(tree)
	check(cutter.start != null and cutter.hover != null and CUT.can_cut(cutter.target.face, cutter.target.boundary, cutter.start, cutter.hover), "native viewport drag snaps both ends to the boundary and previews the cut")
	if OS.get_cmdline_user_args().has("--capture-face-cut"):
		RenderingServer.force_draw()
		window.get_texture().get_image().save_png("user://face-cut-preview.png")
	press.pressed = false
	press.position = mouse_end
	press.global_position = mouse_end
	window.push_input(press, true)
	await frames(tree)
	check(not cutter.button.button_pressed and tool.mode == "edge" and tool.picked.get("block") == block, "mouse release commits the cut, turns the tool off and selects the new edge")
	if block.cut_paths().size() != 1:
		print("FACE CUT DEBUG start=", cutter.start, " hover=", cutter.hover, " paths=", block.cut_paths(), " input=", [mouse_start, mouse_end])
		check(false, "the drag creates exactly one logical cut")
		return
	var once := EDIT.capture(block)
	var faces: PackedVector3Array = block.geometry().get_faces()
	var path: PackedInt32Array = block.cut_paths()[0]
	var points := EDIT.path_points(faces, path)
	check(points.size() >= 3 and points[0].distance_to(a) < 0.0002 and points[-1].distance_to(b) < 0.0002, "the cut spans tessellation edges as one control line at the clicked positions")
	check(closed_mesh(faces), "both end vertices are welded through neighboring faces and collision remains closed")
	var boundaries := EDIT.cut_edges(faces, block.cut_paths())
	var left := EDIT.planar_face(faces, top_triangle(block, -1, 0), boundaries)
	var right := EDIT.planar_face(faces, top_triangle(block, 1, 0), boundaries)
	check(not left.is_empty() and not right.is_empty() and left.triangles != right.triangles, "the coplanar faces can be selected independently")
	var captured: Dictionary = tool.pick_element(camera, camera.unproject_position(block.to_global(a.lerp(b, 0.6))))
	check(captured.get("element", -1) == tool.selection_id() and tool.face.vertices.size() == points.size(), "the whole control line is pickable including across triangle boundaries")
	var pivot: Transform3D = tool.element_frame(block, tool.selection_id())
	pivot.origin += Vector3(0, 0.25, 0)
	check(tool.preview_transform(pivot) and is_equal_approx(tool.displacement, 0.25), "dragging the selected control line moves its welded vertices")
	tool.finish(false)
	var moved := EDIT.capture(block)
	check(moved != once and block.cut_paths().size() == 1 and closed_mesh(block.geometry().get_faces()), "moving the cut keeps its logical edge and a closed collision mesh")
	history.undo()
	check(EDIT.capture(block) == once, "undo restores the cut before edge movement")
	history.undo()
	check(EDIT.capture(block) == original, "undoing the cut restores the exact original block")
	history.redo()
	check(EDIT.capture(block) == once, "redo restores the cut and its metadata")
	var second := CUT.split(block, top_triangle(block, -0.5, 0), Vector3(-0.5, 1, 2), Vector3(-0.5, 1, -2))
	check(not second.is_empty(), "a second parallel cut can split one of the new faces")
	if second.is_empty(): return
	block.apply_face_state(second)
	var between := CUT.split(block, top_triangle(block, 0.05, 0.35), Vector3(-0.5, 1, 0.35), Vector3(0.6, 1, 0.35))
	check(not between.is_empty(), "a cut can end on two already cut edges")
	if not between.is_empty():
		block.apply_face_state(between)
		var current_faces: PackedVector3Array = block.geometry().get_faces()
		var data := ELEMENTS.build(current_faces, block.cut_paths())
		check(data.control_edges.size() == 5 and closed_mesh(current_faces), "junctions split the old control lines and leave all segments selectable on a closed mesh")
	var packed := PackedScene.new()
	packed.pack(root)
	var path_for_save := "user://face-cut-roundtrip-%d.tscn" % OS.get_process_id()
	var save_ok := ResourceSaver.save(packed, path_for_save) == OK
	var reloaded: Node3D = ResourceLoader.load(path_for_save, "PackedScene", ResourceLoader.CACHE_MODE_IGNORE).instantiate() if save_ok else null
	check(reloaded != null and reloaded.get_node("Box").mesh_edit == block.mesh_edit and reloaded.get_node("Box").validate().is_empty(), "saving and reopening preserves all cut lines as valid mesh data")
	if reloaded != null: reloaded.free()
	if save_ok: DirAccess.remove_absolute(ProjectSettings.globalize_path(path_for_save))
	block.apply_face_state(once)
	tool.set_mode("face")
	tool._select_hit({"block": block, "triangle": top_triangle(block, 1, 0), "kind": "face"}, camera)
	cutter.button.button_pressed = true
	var cancellation_before := EDIT.capture(block)
	var esc := InputEventKey.new()
	esc.pressed = true
	esc.keycode = KEY_ESCAPE
	editor._forward_3d_gui_input(camera, esc)
	check(not cutter.button.button_pressed and EDIT.capture(block) == cancellation_before, "Escape leaves the mesh untouched and exits cut mode")
	block.apply_face_state(original)

func normal_axis_checks(editor: EditorPlugin, block: Node3D, view: SubViewport, window: Window, before: Dictionary) -> void:
	var tree := editor.get_tree()
	var tool: RefCounted = editor.push_pull
	var button: Button = editor.normal_axes_button
	var camera := view.get_camera_3d()
	check(button.text == "法线轴" and button.get_index() + 1 == editor.selection_buttons.face[0].get_index(), "normal axis toggle sits immediately left of face selection")
	block.apply_face_state(before)
	var faces: PackedVector3Array = block.geometry().get_faces()
	var top := {}
	for triangle in faces.size() / 3:
		var candidate := EDIT.planar_face(faces, triangle)
		if candidate.normal.is_equal_approx(Vector3.UP):
			top = candidate
			break
	var tilt := Basis(Vector3.RIGHT, deg_to_rad(20))
	var angled := EDIT.transformed_state(block, faces, top, before, Transform3D(tilt, top.center - tilt * top.center))
	block.apply_face_state(angled)
	block.basis = Basis.from_euler(Vector3(0.13, 0.45, 0.24)).scaled_local(Vector3(1.2, 0.7, 1.4))
	var tilted := EDIT.capture(block)
	var native: Button = tool._find_native_local_button()
	check(native != null, "the actual Godot local-space control is available")
	if native == null: return
	native.button_pressed = false
	button.button_pressed = true
	check(not native.button_pressed, "arming face normal mode leaves object axes alone")
	var hit := {}
	for triangle in faces.size() / 3:
		var face := EDIT.planar_face(block.geometry().get_faces(), triangle)
		if face.normal.dot(Vector3.UP) > 0.8 and absf(face.normal.z) > 0.2:
			hit = {"block": block, "triangle": triangle, "kind": "face"}
			break
	if hit.is_empty():
		check(false, "a slanted face exists in the fixture")
		return
	tool._select_hit(hit, camera)
	await frames(tree)
	var id: int = tool.selection_id()
	var frame: Transform3D = tool.element_frame(block, id)
	var face_basis := block.global_basis * frame.basis
	var expected_normal: Vector3 = (block.global_basis.inverse().transposed() * tool.face.normal).normalized()
	check(native.button_pressed and tool.normal_axes_active and face_basis.z.is_equal_approx(expected_normal) and face_basis.is_equal_approx(face_basis.orthonormalized()), "blue Z is the world-space normal of a rotated, nonuniformly scaled slanted face")
	var pivot := block.to_global(frame.origin)
	var world_arrow := pivot + face_basis.z * gizmo_scale(camera, pivot) * 1.575
	var view_origin: Transform2D = view.get_parent().get_global_transform()
	var arrow_pos := view_origin * camera.unproject_position(world_arrow)
	var end_pos := view_origin * camera.unproject_position(world_arrow + face_basis.z * 0.4)
	var motion := InputEventMouseMotion.new()
	motion.position = arrow_pos
	motion.global_position = arrow_pos
	window.push_input(motion, true)
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	press.position = arrow_pos
	press.global_position = arrow_pos
	window.push_input(press, true)
	motion.relative = end_pos - arrow_pos
	motion.position = end_pos
	motion.global_position = end_pos
	motion.button_mask = MOUSE_BUTTON_MASK_LEFT
	window.push_input(motion, true)
	await frames(tree)
	var moved_center: Vector3 = block.to_global(tool.face.center)
	var moved_along_normal := (moved_center - pivot).distance_to(face_basis.z * 0.4) < 0.0002
	press.pressed = false
	press.position = end_pos
	press.global_position = end_pos
	window.push_input(press, true)
	await frames(tree)
	check(moved_along_normal and not tool.dragging and EDIT.capture(block) != tilted, "real Godot blue-arrow drag moves the face exactly 0.4 m along its normal")
	if not moved_along_normal:
		print("NORMAL DRAG position=", arrow_pos, " move=", end_pos, " expected=", face_basis.z * 0.4, " actual=", moved_center - pivot, " camera=", camera.global_position)
	var manager := editor.get_undo_redo()
	var root := EditorInterface.get_edited_scene_root()
	var history := manager.get_history_undo_redo(manager.get_object_history_id(root))
	if EDIT.capture(block) != tilted: history.undo()
	tool.refresh()
	check(EDIT.capture(block) == tilted and native.button_pressed, "undo restores the original face and keeps normal mode active")
	frame = tool.element_frame(block, id)
	face_basis = block.global_basis * frame.basis
	pivot = block.to_global(frame.origin)
	var vertex: Vector3 = tool.face.faces[0]
	var world_vertex := block.to_global(vertex)
	var scale_target := Transform3D(frame.basis.scaled_local(Vector3(1.2, 0.9, 1.0)), frame.origin)
	var expected_scaled := pivot + face_basis * ((face_basis.inverse() * (world_vertex - pivot)) * Vector3(1.2, 0.9, 1.0))
	check(tool.preview_transform(scale_target) and block.to_global(tool.face.faces[0]).distance_to(expected_scaled) < 0.0002, "tangent scaling preserves the world-space face plane and scales along its axes")
	tool.finish(true)
	var angle := deg_to_rad(13)
	var rotate_target := Transform3D(Basis(frame.basis.z.normalized(), angle) * frame.basis, frame.origin)
	var expected_rotated := pivot + (world_vertex - pivot).rotated(face_basis.z, angle)
	check(tool.preview_transform(rotate_target) and block.to_global(tool.face.faces[0]).distance_to(expected_rotated) < 0.0002, "rotation follows the visible world-space axis despite nonuniform scale")
	tool.finish(true)
	if OS.get_cmdline_user_args().has("--capture-normal-axis"):
		await frames(tree, 10)
		RenderingServer.force_draw()
		window.get_texture().get_image().save_png("user://normal-axis.png")
	button.button_pressed = false
	check(not native.button_pressed and not tool.normal_axes_active and tool.selection_id() == id, "turning the option off restores the previous native space without clearing the face")
	button.button_pressed = true
	tool.clear()
	check(not native.button_pressed and button.button_pressed, "clearing the face restores object axes while keeping the option armed")
	native.button_pressed = true
	tool._select_hit(hit, camera)
	tool.set_mode("edge")
	check(native.button_pressed and not tool.normal_axes_active, "edge selection restores the user's existing local-space preference")
	button.button_pressed = false
	native.button_pressed = false

func measure_checks(editor: EditorPlugin, block: Node3D, camera: Camera3D, history: UndoRedo) -> void:
	var tree := editor.get_tree()
	var selection := EditorInterface.get_selection()
	selection.clear()
	selection.add_node(block)
	await frames(tree)
	var measure: RefCounted = editor.measurement
	var original := block.transform
	block.scale = Vector3(1.5, 0.5, 2)
	block.rotate_y(PI / 2.0)
	check(measure.dimensions().is_equal_approx(Vector3(6, 1, 8)), "dimensions include actual scale and stay in block axes when rotated")
	block.transform = original
	var original_version := history.get_version()
	measure.button.button_pressed = true
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = true
	for pos in [Vector3(-0.5, 2, 0), Vector3(1.5, 2, 0), Vector3(0, 2, 1)]:
		event.position = camera.unproject_position(pos)
		check(editor._forward_3d_gui_input(camera, event) == EditorPlugin.AFTER_GUI_INPUT_STOP and measure.points[-1].distance_to(pos) < 0.002, "measurement picks the clicked visible surface without grid rounding")
	check(measure.points.size() == 1, "the next click after a completed measurement starts a new pair")
	event.alt_pressed = true
	check(editor._forward_3d_gui_input(camera, event) == EditorPlugin.AFTER_GUI_INPUT_PASS, "measurement leaves Alt viewport navigation available")
	event.alt_pressed = false
	event.position = camera.unproject_position(Vector3(30, 0, 0))
	editor._forward_3d_gui_input(camera, event)
	check(measure.points.size() == 1 and measure.hover == null, "an empty-space click does not invent an endpoint on the editor ground plane")
	var escape := InputEventKey.new()
	escape.keycode = KEY_ESCAPE
	escape.pressed = true
	var stopped: bool = editor._forward_3d_gui_input(camera, escape) == EditorPlugin.AFTER_GUI_INPUT_STOP
	check(stopped and not measure.button.button_pressed and measure.points.is_empty() and selection.get_selected_nodes() == [block] and history.get_version() == original_version, "Escape dismisses measurement without changing scene selection or history")

func component_checks(editor: EditorPlugin, block: Node3D, camera: Camera3D, history: UndoRedo, original: Dictionary) -> void:
	var tool: RefCounted = editor.push_pull
	var tree := editor.get_tree()
	for mode in ["edge", "point"]:
		block.apply_face_state(original)
		editor.selection_buttons[mode][0].button_pressed = true
		check(tool.enabled and tool.mode == mode and not editor.selection_buttons.face[0].button_pressed, "%s mode is active exclusively through its toolbar button" % mode)
		var point := Vector3(2 if mode == "point" else 0, 2, 2)
		var selected: bool = tool.select_face(camera, camera.unproject_position(point))
		check(selected and tool.picked.get("block") == block and tool.face.points.size() == (2 if mode == "edge" else 1), "screen picking resolves the requested %s on the visible whitebox surface" % mode)
		if not selected: continue
		await frames(tree)
		var gizmo: EditorNode3DGizmo = tool.gizmo_for(block)
		var id: int = tool.selection_id()
		var frame: Transform3D = editor.gizmos._get_subgizmo_transform(gizmo, id)
		var centered := block.to_global(frame.origin).distance_to(point) < 0.0001 and gizmo.is_subgizmo_selected(id)
		if not centered: print("COMPONENT PIVOT ", mode, " id=", id, " expected=", point, " actual=", block.to_global(frame.origin), " vertices=", tool.face.get("vertices"), " selection=", gizmo.get_subgizmo_selection())
		check(centered, "%s manipulator uses the element center instead of the object center" % mode)
		var faces: PackedVector3Array = block.geometry().get_faces()
		var element: Dictionary = tool.face.duplicate(true)
		var old_global := block.global_transform
		var target := frame; target.origin += Vector3(0, 0.3, 0)
		editor.gizmos._set_subgizmo_transform(gizmo, id, target)
		var live: PackedVector3Array = block.geometry().get_faces()
		var matches := true
		for i in faces.size():
			var expected: Vector3 = old_global * faces[i] + (Vector3(0, 0.3, 0) if element.points.has(EDIT.point_key(faces[i])) else Vector3.ZERO)
			matches = matches and block.to_global(live[i]).distance_to(expected) < 0.0001
		check(matches and tool.dragging, "native %s translation moves only its welded vertices" % mode)
		var restores: Array[Transform3D] = [frame]
		editor.gizmos._commit_subgizmos(gizmo, PackedInt32Array([id]), restores, false)
		var moved := EDIT.capture(block)
		history.undo(); await frames(tree)
		check(EDIT.capture(block) == original, "%s undo restores all geometry and the anchored transform" % mode)
		history.redo(); await frames(tree)
		check(EDIT.capture(block) == moved, "%s redo restores the exact edited vertices" % mode)
		frame = editor.gizmos._get_subgizmo_transform(gizmo, id)
		target = Transform3D(Basis(Vector3.UP, deg_to_rad(15)) * frame.basis, frame.origin)
		var version := history.get_version()
		editor.gizmos._set_subgizmo_transform(gizmo, id, target)
		editor.gizmos._commit_subgizmos(gizmo, PackedInt32Array([id]), restores, false)
		if mode == "edge":
			check(EDIT.capture(block) != moved and history.get_version() != version, "edge rotation changes both endpoints around the midpoint and is undoable")
		else:
			check(EDIT.capture(block) == moved and history.get_version() == version, "rotating a single point around itself changes neither geometry nor history")
		tool.clear(); await frames(tree)
		check(not gizmo.is_subgizmo_selected(id) and EditorInterface.get_selection().get_selected_nodes().has(block), "clearing %s selection restores the original object axes" % mode)
	tool.set_mode("face")

func frame_selection(view: SubViewport, window: Window, tree: SceneTree) -> void:
	EditorInterface.set_main_screen_editor("3D")
	await frames(tree)
	var surface: Control = view.get_parent()
	while surface.get_parent() is Control and surface.get_class() != "Node3DEditorViewport": surface = surface.get_parent()
	var transform_key := InputEventKey.new(); transform_key.keycode = KEY_Q
	var editor_3d: Node = surface.get_parent()
	while editor_3d != null and editor_3d.get_class() != "Node3DEditor": editor_3d = editor_3d.get_parent()
	if editor_3d != null:
		for button in editor_3d.find_children("*", "Button", true, false):
			if button.shortcut != null and button.shortcut.matches_event(transform_key):
				button.button_pressed = true; button.pressed.emit(); break
	for candidate in surface.find_children("*", "Control", true, false):
		if candidate.is_visible_in_tree() and candidate.focus_mode == Control.FOCUS_ALL and candidate.size.x > surface.size.x * 0.9 and candidate.size.y > surface.size.y * 0.9:
			candidate.grab_focus(); break
	for modified in [false, true]:
		var key := InputEventKey.new(); key.keycode = KEY_F; key.pressed = true; key.meta_pressed = modified
		window.push_input(key, true); key.pressed = false; window.push_input(key, true)
	await tree.create_timer(0.3, true).timeout
	await frames(tree, 10)
