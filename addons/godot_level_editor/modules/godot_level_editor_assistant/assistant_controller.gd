@tool
extends Node

const PANEL := preload("assistant_panel.gd")
const PROVIDER := preload("assistant_provider.gd")
const TASK := preload("assistant_task_bridge.gd")
const CREATE_TASK := preload("assistant_task_creation.gd")
const SCENE := preload("assistant_scene_bridge.gd")
const MOTION := preload("res://addons/godot_level_editor/modules/godot_level_editor_suite/ui_motion.gd")
const META := "godot_level_editor_assistant"
const TASK_OPERATIONS := ["add_node", "set_node_params", "connect", "disconnect"]
const DEFAULTS := {"provider": "codex", "codex_path": "", "model": "gpt-6.1-sol", "effort": "medium", "api_url": "https://api.openai.com/v1", "api_model": ""}

var suite: EditorPlugin
var panel: Control
var provider: Node
var settings: Dictionary = {}
var _attached_window: Window
var _settings_link: Button
var _request: Dictionary = {}
var _proposal: Dictionary = {}
var _find_node := ""
var _find_graph: Control
var _find_resource: WeakRef
var _history: Array[Dictionary] = []
var _last_animations := true


func _ready() -> void:
	settings = DEFAULTS.duplicate()
	var saved: Variant = EditorInterface.get_editor_settings().get_project_metadata(META, "connection", {})
	if saved is Dictionary:
		for key in DEFAULTS:
			if saved.get(key) is String: settings[key] = saved[key]
	provider = PROVIDER.new()
	add_child(provider)
	provider.completed.connect(_receive)
	provider.failed.connect(_failed)
	get_tree().node_added.connect(_window_added)
	_find_suite.call_deferred()


func open() -> void:
	_find_suite()
	if not is_instance_valid(suite): return
	suite.show_window()
	_attach()
	if is_instance_valid(panel): panel.set_open(true)


func _find_suite() -> void:
	suite = get_tree().get_first_node_in_group("godot_level_editor_editor_suite") as EditorPlugin
	_attach()


func _window_added(node: Node) -> void:
	if node is Window and node.name == &"GodotLevelEditorWorkspace": _find_suite.call_deferred()


func _attach() -> void:
	if not is_instance_valid(suite) or not is_instance_valid(suite.window) or not is_instance_valid(suite.tabs): return
	if is_instance_valid(panel) and _attached_window == suite.window: return
	_attached_window = suite.window
	_last_animations = MOTION.enabled
	panel = PANEL.new()
	panel.name = &"GodotLevelEditorAssistant"
	panel.setup(settings, _last_animations)
	_attached_window.add_child(panel)
	panel.submitted.connect(_submit)
	panel.confirmed.connect(_confirm)
	panel.locate_requested.connect(_locate)
	panel.settings_saved.connect(_save_settings)
	if is_instance_valid(suite.home_panel) and is_instance_valid(suite.home_panel.animation_toggle):
		var motion_setting: CheckBox = suite.home_panel.animation_toggle
		_settings_link = Button.new()
		_settings_link.name = &"AssistantSettings"
		_settings_link.text = "制作助手设置"
		_settings_link.custom_minimum_size.y = 42
		_settings_link.alignment = HORIZONTAL_ALIGNMENT_LEFT
		_settings_link.pressed.connect(panel.open_settings)
		motion_setting.get_parent().add_child(_settings_link)
		motion_setting.get_parent().move_child(_settings_link, motion_setting.get_index() + 1)


func open_settings() -> void:
	open()
	if is_instance_valid(panel): panel.open_settings()


func _process(_delta: float) -> void:
	if is_instance_valid(panel) and _last_animations != MOTION.enabled:
		_last_animations = MOTION.enabled
		panel.set_animations_enabled(_last_animations)


func _save_settings(value: Dictionary) -> void:
	var persistent := DEFAULTS.duplicate()
	for key in DEFAULTS:
		if value.get(key) is String: persistent[key] = value[key]
	settings = persistent.duplicate()
	settings.api_key = str(value.get("api_key", ""))
	EditorInterface.get_editor_settings().set_project_metadata(META, "connection", persistent)


func _page() -> String:
	return String(suite.tabs.get_tab_title(suite.tabs.current_tab)) if is_instance_valid(suite.tabs) and suite.tabs.current_tab >= 0 else ""


func _graph_for_page(page: String) -> Control:
	if page == "任务图": return suite.task_graph
	if page == "关卡" and is_instance_valid(suite.level_panel) and is_instance_valid(suite.level_panel.logic_panel) and suite.level_panel.logic_panel.is_visible_in_tree():
		return suite.level_panel.logic_panel
	return null


func _editor_details(page: String) -> Dictionary:
	if page == "任务图" or page == "关卡": return {}
	if page == "事件与任务" and is_instance_valid(suite.event_panel):
		var event_panel: Control = suite.event_panel
		if not is_instance_valid(event_panel.catalog): return {}
		var id := str(event_panel.selected_id)
		var record: Dictionary = event_panel.catalog.event_by_id(id) if event_panel.selected_kind == "event" else event_panel.catalog.task_by_id(id)
		return record.duplicate(true)
	var workspace: Control = suite.asset_panels.get(page)
	if not is_instance_valid(workspace): return {}
	var visible_path := str(workspace.editing_path) if workspace.mode_stack.current_tab == 1 else str(workspace.selected_path)
	var result := {"asset": visible_path}
	if workspace.mode_stack.current_tab != 1 or not is_instance_valid(workspace.editor): return result
	var editor: Control = workspace.editor
	var definition: Resource
	if page == "机关" and is_instance_valid(editor.assembly): definition = editor.assembly.definition
	elif page == "敌人" and "definition" in editor: definition = editor.definition
	if definition == null: return result
	result["selected_node"] = str(editor.get("selected_id")) if "selected_id" in editor else ""
	for field in ["display_name", "nodes", "edges", "states", "transitions"]:
		if field in definition: result[field] = _json_value(definition.get(field))
	if definition.has_method("validate"): result.validation = Array(definition.validate())
	return result


func _json_value(value: Variant) -> Variant:
	if value is Dictionary:
		var out := {}
		for key in value: out[str(key)] = _json_value(value[key])
		return out
	if value is Array:
		var out := []
		for item in value: out.append(_json_value(item))
		return out
	if value is bool or value == null or value is float or value is int: return value
	return str(value)


func _submit(text: String) -> void:
	var prompt := text.strip_edges()
	if prompt.is_empty() or not _request.is_empty(): return
	var consent := prompt.trim_suffix("。").trim_suffix("！").trim_suffix("!").strip_edges()
	if not _proposal.is_empty() and consent in ["确认", "同意", "可以", "好", "好的", "就这样", "确认添加", "确认修改", "加吧"]:
		_confirm()
		return
	if not _proposal.is_empty() and consent in ["取消", "先不加", "不用加", "先不改", "不同意"]:
		_proposal.clear()
		panel.show_message("好，先不改。")
		return
	var page := _page()
	var graph := _graph_for_page(page)
	var graph_data: Dictionary = TASK.snapshot(graph) if is_instance_valid(graph) else {}
	var root := EditorInterface.get_edited_scene_root()
	var world := SCENE.find_world(str(graph_data.get("scene_path", "")), root)
	var assets := SCENE.catalog()
	var context := {
		"editor": "NPC" if page == "敌人" else page,
		"task": graph_data,
		"scene": SCENE.snapshot(world, str(graph_data.get("task_id", ""))),
		"placeable_assets": SCENE.public_catalog(assets),
		"events": CREATE_TASK.available_events(suite),
		"selected_scene_objects": _scene_selection(root),
		"active_asset_editor": _editor_details(page),
		"pending_proposal": {"message": _proposal.get("message", ""), "operations": _proposal.get("operations", [])} if not _proposal.is_empty() else {},
	}
	_proposal.clear()
	_find_node = ""
	_find_graph = null
	_find_resource = null
	_request = {"prompt": prompt, "graph": graph, "resource": weakref(graph.graph) if not graph_data.is_empty() else null, "revision": graph_data.get("revision", ""), "root": root, "assets": assets}
	panel.set_busy(true)
	provider.request(context, _history, prompt, settings)


func _scene_selection(root: Node) -> Array[Dictionary]:
	var selected: Array[Dictionary] = []
	if not is_instance_valid(root): return selected
	for node in EditorInterface.get_selection().get_selected_nodes():
		if node == root or root.is_ancestor_of(node):
			var item := {"name": str(node.name), "path": str(root.get_path_to(node))}
			if node is Node3D: item.position = [node.global_position.x, node.global_position.y, node.global_position.z]
			selected.append(item)
	return selected


func _receive(result: Dictionary) -> void:
	if _request.is_empty(): return
	var request := _request
	_request = {}
	panel.set_busy(false)
	var answer := str(result.get("message", "")).strip_edges()
	_record("user", request.prompt)
	var operations: Variant = result.get("operations", [])
	if not operations is Array:
		panel.show_message("制作助手返回的改动格式无效。")
		return
	if not answer.is_empty(): _record("assistant", answer)
	var focus_id := str(result.get("focus_node", ""))
	if is_instance_valid(request.graph) and request.resource != null and request.resource.get_ref() == request.graph.graph:
		_set_location(request.graph, focus_id)
	if operations.is_empty():
		panel.show_message(answer, not _find_node.is_empty())
		return
	if not _same_target(request):
		panel.show_message("编辑内容已变化，请按当前内容重新提出修改。")
		return
	var preview := _preview(request, operations)
	if not preview.ok:
		panel.show_message(preview.error, not _find_node.is_empty())
		return
	_proposal = {"request": request, "operations": operations.duplicate(true), "message": answer, "revision": preview.get("revision", "")}
	panel.show_message(_proposal_text(answer, preview), not _find_node.is_empty(), "确认添加" if preview.adding else "确认修改")


func _proposal_text(answer: String, preview: Dictionary) -> String:
	var changes := str(preview.get("summary", ""))
	if answer.is_empty(): return changes
	if preview.has("task"): return changes if not changes.is_empty() else answer
	var lines := PackedStringArray([answer])
	for line in changes.split("\n", false):
		if line.begins_with("放置") and not answer.contains(line):
			lines.append(line)
		elif line.begins_with("添加"):
			var title := line.get_slice("「", 1).get_slice("」", 0)
			if not title.is_empty() and not answer.contains(title): lines.append("添加「%s」。" % title)
	return "\n".join(lines)


func _same_target(request: Dictionary) -> bool:
	var expected: Variant = request.get("graph")
	if not str(request.revision).is_empty():
		if not is_instance_valid(expected) or _graph_for_page(_page()) != expected: return false
		if TASK.snapshot(expected).get("revision", "") != request.revision: return false
	return EditorInterface.get_edited_scene_root() == request.root


func _preview(request: Dictionary, operations: Array) -> Dictionary:
	if operations.size() == 1 and operations[0] is Dictionary and operations[0].get("type") == "create_task":
		var task := CREATE_TASK.preview(suite, request.root, operations[0])
		task.adding = true
		return task
	var task_ops: Array = []
	var scene_ops: Array = []
	var adding := false
	for operation in operations:
		if not operation is Dictionary: return {"ok": false, "error": "改动格式无效。"}
		var type := str(operation.get("type", ""))
		if type in TASK_OPERATIONS:
			task_ops.append(operation)
			adding = adding or type == "add_node"
		elif type in SCENE.CATEGORIES:
			scene_ops.append(operation)
			adding = true
		else:
			return {"ok": false, "error": "这个改动还没有对应的编辑器操作。"}
	var task_plan := {"ok": true, "summary": ""}
	if not task_ops.is_empty():
		if not is_instance_valid(request.graph): return {"ok": false, "error": "请先打开要修改的任务图或关卡图。"}
		task_plan = TASK.preview(request.graph, task_ops)
		if not task_plan.ok: return task_plan
	var level: EditorPlugin = suite.modules.get("level")
	if not scene_ops.is_empty() and (not is_instance_valid(level) or level.radial_tool.usable_root() != request.root or not is_instance_valid(request.root)):
		return {"ok": false, "error": "请先打开要放置素材的关卡。"}
	var scene_plan := SCENE.preview(request.root, scene_ops, request.assets)
	if not scene_plan.ok: return scene_plan
	if bool(scene_plan.get("manual", false)) and not task_ops.is_empty():
		return {"ok": false, "error": "请先放置新对象，再把它连进任务。"}
	var summaries := PackedStringArray([str(task_plan.get("summary", "")), str(scene_plan.get("summary", ""))])
	return {"ok": true, "summary": "\n".join(Array(summaries).filter(func(value: String): return not value.is_empty())), "adding": adding, "task_ops": task_ops, "scene_plan": scene_plan}


func _confirm() -> void:
	if _proposal.is_empty(): return
	var proposal := _proposal
	_proposal = {}
	var request: Dictionary = proposal.request
	if not _same_target(request):
		panel.show_message("任务或关卡已变化，请根据现在的编辑内容重新提出修改。")
		return
	if proposal.operations.size() == 1 and proposal.operations[0].get("type") == "create_task":
		var created_task := CREATE_TASK.apply(suite, request.root, proposal.operations[0], str(proposal.revision))
		var response := str(created_task.summary if created_task.ok else created_task.error)
		if created_task.ok: _record("assistant", response)
		panel.show_message(response)
		return
	var plan := _preview(request, proposal.operations)
	if not plan.ok:
		panel.show_message(plan.error)
		return
	var level: EditorPlugin = suite.modules.get("level")
	var scene_plan: Dictionary = plan.scene_plan
	var prepared: Array[Node] = []
	if not scene_plan.get("items", []).is_empty():
		if bool(scene_plan.get("manual", false)):
			_begin_placement(level, scene_plan.items[0].asset, request.root)
			return
		prepared = SCENE.prepare_nodes(request.root, level.radial_tool, scene_plan.items)
		if prepared.is_empty():
			panel.show_message("素材已移动或无法加载，请重新选择素材。")
			return
	var summary := PackedStringArray()
	if not plan.task_ops.is_empty():
		var applied: Dictionary = TASK.apply(request.graph, plan.task_ops)
		if not applied.ok:
			for node in prepared: node.free()
			panel.show_message(applied.error)
			return
		var new_nodes := PackedStringArray()
		for line in str(applied.get("summary", "")).split("\n", false):
			if line.begins_with("添加"): new_nodes.append(line.get_slice("「", 1).get_slice("」", 0))
		summary.append("已添加「%s」。" % "、".join(new_nodes) if not new_nodes.is_empty() else "已更新当前图。")
		_set_location(request.graph, str(applied.get("node_id", "")))
	if not prepared.is_empty():
		level._add_nodes_undoable(request.root, prepared, request.root, "制作助手放置素材")
		var names := PackedStringArray()
		for node in prepared: names.append(str(node.name))
		summary.append("已放置「%s」。" % "、".join(names))
	var output := "\n".join(summary)
	_record("assistant", output)
	panel.show_message(output, not _find_node.is_empty())


func _begin_placement(level: EditorPlugin, asset: Dictionary, root: Node) -> void:
	suite.focus_native_3d()
	await get_tree().process_frame
	if not is_instance_valid(panel) or not is_instance_valid(level) or EditorInterface.get_edited_scene_root() != root: return
	var viewport := EditorInterface.get_editor_viewport_3d(0)
	if viewport == null or viewport.get_camera_3d() == null:
		panel.show_message("请打开 Godot 的 3D 视口后重新放置素材。")
		return
	level.radial_tool.camera = viewport.get_camera_3d()
	if level.radial_tool.begin_asset(asset):
		panel.show_message("在 3D 视口点一下放置位置。")
		_record("assistant", "已打开原生摆放工具，等待选点。")
	else:
		panel.show_message("无法载入要放置的素材。")


func _locate() -> void:
	if not is_instance_valid(_find_graph) or _find_resource == null or _find_node.is_empty(): return
	if _find_resource.get_ref() != _find_graph.graph:
		panel.show_message("原节点在另一张任务图，请打开那张图再定位。")
		return
	if _find_graph == suite.task_graph: suite.open_tab("任务图")
	else: suite.open_tab("关卡图")
	if not TASK.locate(_find_graph, _find_node): panel.show_message("找不到这个节点。")


func _set_location(target: Control, id: String) -> void:
	if not is_instance_valid(target) or target.graph == null or target.graph.node_by_id(id).is_empty(): return
	_find_graph = target
	_find_node = id
	_find_resource = weakref(target.graph)


func _failed(error: String) -> void:
	_request.clear()
	if is_instance_valid(panel):
		panel.set_busy(false)
		panel.show_message(error)


func _record(role: String, content: String) -> void:
	if content.is_empty(): return
	_history.append({"role": role, "content": content})
	while _history.size() > 16: _history.pop_front()


func _exit_tree() -> void:
	if is_instance_valid(provider): provider.cancel()
	if is_instance_valid(panel): panel.queue_free()
	if is_instance_valid(_settings_link): _settings_link.queue_free()
