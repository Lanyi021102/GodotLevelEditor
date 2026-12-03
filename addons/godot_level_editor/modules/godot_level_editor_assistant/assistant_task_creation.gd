@tool
extends RefCounted

const CATALOG := preload("res://addons/godot_level_editor/modules/godot_level_editor_suite/runtime/event_catalog.gd")
const WORLD := preload("res://addons/godot_level_editor/modules/godot_level_editor/runtime/world.gd")
const TASK := preload("res://addons/godot_level_editor/modules/godot_level_editor_narrative/runtime/task_definition.gd")

static func available_events(suite: EditorPlugin) -> Array[Dictionary]:
	var catalog := _read_catalog(suite)
	var events: Array[Dictionary] = []
	if catalog != null:
		for row: Dictionary in catalog.events:
			events.append({"event_id": str(row.event_id), "name": str(row.display_name)})
	return events

static func preview(suite: EditorPlugin, root: Node, operation: Dictionary) -> Dictionary:
	var result := _prepare(suite, root, operation)
	result.erase("draft")
	return result

static func apply(suite: EditorPlugin, root: Node, operation: Dictionary, expected_revision: String) -> Dictionary:
	var result := _prepare(suite, root, operation)
	if not result.ok:
		return result
	if str(result.revision) != expected_revision:
		return _fail("当前关卡或事件列表已经改变，请重新确认任务。")

	suite._ensure_page("事件与任务")
	suite._ensure_page("任务图")
	var event_panel: Control = suite.event_panel
	var task_panel: Control = suite.task_graph
	if not is_instance_valid(event_panel) or not is_instance_valid(task_panel):
		return _fail("无法打开事件与任务编辑器。")
	if task_panel.dirty:
		return _fail("请处理当前任务图的未保存修改，再打开新任务。")
	if not is_instance_valid(event_panel.catalog) or _revision(root, event_panel.catalog) != expected_revision:
		return _fail("事件列表已经改变，请重新确认任务。")

	var task: Dictionary = result.task
	var path := str(task.graph_path)
	if _reserved_path(event_panel.catalog, path):
		return _fail("任务图的预留路径已被使用，请重新确认任务。")
	var error := DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(path.get_base_dir()))
	if error != OK:
		return _fail("无法建立任务图目录：" + error_string(error))

	var graph := TASK.new()
	graph.graph_id = "task_" + str(task.task_id)
	graph.nodes = [
		{"id": "start", "kind": "start", "params": {}},
		{"id": "complete", "kind": "task_complete", "params": {"task": str(task.task_id)}},
	]
	graph.positions = {"start": Vector2(80, 100), "complete": Vector2(700, 100)}
	graph.take_over_path(path)

	var catalog: Resource = event_panel.catalog
	var draft: Resource = result.draft
	var before: Dictionary = catalog.snapshot()
	catalog.apply_snapshot(draft.snapshot())
	catalog.next_event_id = draft.next_event_id
	catalog.next_task_ids = draft.next_task_ids.duplicate(true)
	event_panel.selected_id = str(task.task_id)
	event_panel.selected_kind = "task"
	var previous: Resource = task_panel.graph
	var previous_task := str(task_panel.bound_task_id)
	# The native catalog undo also releases the associated unsaved scaffold if
	# it has stayed untouched. Authored graph changes remain open for editing.
	event_panel.undo.create_action("新建任务")
	event_panel.undo.add_do_method(event_panel._apply.bind(catalog.snapshot()))
	event_panel.undo.add_undo_method(event_panel._apply.bind(before))
	event_panel.undo.add_undo_method(_restore_pristine_draft.bind(weakref(task_panel), weakref(graph), weakref(previous), previous_task, graph.semantic_hash()))
	event_panel.undo.commit_action()

	task_panel.bound_task_id = str(task.task_id)
	task_panel.open_graph(graph)
	task_panel.dirty = true
	task_panel.use_current_world()
	suite.open_tab("任务图")
	return {"ok": true, "error": "", "summary": "已建立「%s」的任务草稿。" % task.display_name, "task_id": task.task_id}

static func _restore_pristine_draft(panel_ref: WeakRef, created_ref: WeakRef, previous_ref: WeakRef, previous_task: String, original_hash: String) -> void:
	var panel := panel_ref.get_ref() as Control
	var created := created_ref.get_ref() as GodotLevelEditorLevelGraph
	if not is_instance_valid(panel) or created == null or panel.graph != created:
		return
	if FileAccess.file_exists(created.resource_path) or created.semantic_hash() != original_hash:
		return
	var previous := previous_ref.get_ref() as GodotLevelEditorLevelGraph if previous_ref != null else null
	panel.dirty = false
	panel.bound_task_id = previous_task if previous != null else ""
	panel.open_graph(previous if previous != null else TASK.new())

static func _prepare(suite: EditorPlugin, root: Node, operation: Dictionary) -> Dictionary:
	if not is_instance_valid(suite) or not is_instance_valid(root) or root.get_script() != WORLD:
		return _fail("请先打开要编排任务的关卡。")
	var title: Variant = operation.get("name", "")
	if not title is String or title.strip_edges().is_empty() or title.contains("\n") or title.contains("\r"):
		return _fail("请填写一行任务名称。")
	var task_panel: Control = suite.task_graph
	if is_instance_valid(task_panel) and task_panel.dirty:
		return _fail("请处理当前任务图的未保存修改，再打开新任务。")
	var levels := CATALOG.LEVELS.load_book(CATALOG.LEVELS.PATH, true, false)
	var level: Dictionary = levels.catalog.for_world(root) if levels.catalog != null else {}
	if level.is_empty() or str(level.scene_path) != root.scene_file_path:
		return _fail("请先保存当前关卡，让它登记到关卡列表。")
	var live := _read_catalog(suite)
	if live == null:
		return _fail("当前事件与任务配表无法读取。")

	var draft := CATALOG.new()
	draft.apply_snapshot(live.snapshot())
	draft.next_event_id = live.next_event_id
	draft.next_task_ids = live.next_task_ids.duplicate(true)
	var event_id: Variant = operation.get("event_id", "")
	if event_id == null: event_id = ""
	if not event_id is String:
		return _fail("请指定事件的稳定 ID。")
	var event: Dictionary
	var new_event: bool = event_id.strip_edges().is_empty()
	if new_event:
		event = draft.add_event()
		event.display_name = title.strip_edges()
	else:
		event = draft.event_by_id(event_id.strip_edges())
		if event.is_empty():
			return _fail("找不到要使用的事件。")

	# Deleted task rows can leave their files behind. Never allocate their paths again.
	var id: String = draft.next_task_id(str(event.event_id))
	var path := "res://content/resources/task_graphs/" + id + ".tres"
	while _reserved_path(draft, path):
		draft.next_task_ids[event.event_id] = int(id.trim_prefix(str(event.event_id))) + 1
		id = draft.next_task_id(str(event.event_id))
		path = "res://content/resources/task_graphs/" + id + ".tres"
	var task := draft.add_task(str(event.event_id), str(level.level_id))
	task.display_name = title.strip_edges()
	var errors := draft.validate()
	if not errors.is_empty():
		return _fail("\n".join(errors))
	var placement := "创建一个手动接取的事件" if new_event else "编入已有事件「%s」" % event.display_name
	return {
		"ok": true, "error": "", "revision": _revision(root, live), "draft": draft,
		"summary": "给「%s」创建任务「%s」，%s，并打开带开始和完成节点的任务图。" % [level.display_name, task.display_name, placement],
		"task": task.duplicate(true),
	}

static func _read_catalog(suite: EditorPlugin) -> Resource:
	if not is_instance_valid(suite):
		return null
	var panel: Control = suite.event_panel
	if is_instance_valid(panel) and is_instance_valid(panel.catalog):
		return panel.catalog
	return CATALOG.load_book(CATALOG.PATH, false).catalog

static func _reserved_path(catalog: Resource, path: String) -> bool:
	return ResourceLoader.has_cached(path) or FileAccess.file_exists(path) or catalog.tasks.any(func(task: Dictionary): return str(task.graph_path) == path)

static func _revision(root: Node, catalog: Resource) -> String:
	return JSON.stringify([root.get_instance_id(), root.scene_file_path, str(root.level_id), catalog.sheets()]).sha256_text()

static func _fail(error: String) -> Dictionary:
	return {"ok": false, "error": error, "summary": "", "revision": ""}
