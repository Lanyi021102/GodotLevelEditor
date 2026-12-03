@tool
extends Node

const EVENTS := preload("res://addons/godot_level_editor/modules/godot_level_editor_suite/runtime/event_catalog.gd")
const ASSETS := preload("res://addons/godot_level_editor/modules/godot_level_editor_assistant/assistant_scene_bridge.gd")
const NPC := "res://addons/godot_level_editor/scenes/npcs/v1_human_medium_male.tscn"
const BUTTON := "res://addons/godot_level_editor/scenes/mechanisms/button.tscn"
var checks := 0
var failures := 0


class ModelFixture extends Node:
	signal completed(result: Dictionary)
	signal failed(message: String)
	var answer: Dictionary
	var snapshot: Dictionary

	func request(context: Dictionary, _history: Array, _prompt: String, _settings: Dictionary) -> void:
		snapshot = context
		completed.emit.call_deferred(answer)

	func cancel() -> void:
		pass


func check(condition: bool, label: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error("ASSISTANT SMOKE: " + label)


func frames(count: int = 4) -> void:
	for index in count: await get_tree().process_frame


func run(plugin: EditorPlugin) -> void:
	if not str(ProjectSettings.get_setting("application/config/name")).begins_with("GodotLevelEditor Assistant QA"):
		push_error("Assistant smoke requires an isolated project copy.")
		get_tree().quit(2)
		return
	var assistant: Node = plugin._assistant
	assistant.open()
	await frames()
	var suite: EditorPlugin = assistant.suite
	check(is_instance_valid(assistant.panel), "assistant opens from the installed plugin")
	var panel: Control = assistant.panel
	check(is_instance_valid(assistant._settings_link), "settings appear in the workbench preferences")
	var task_book := EVENTS.load_book()
	var task: Dictionary = task_book.catalog.task_by_id("1004002")
	if task.is_empty():
		push_error("Assistant smoke requires the existing mechanism-flow task fixture.")
		get_tree().quit(2)
		return
	await suite.edit_task(task)
	await frames()
	var task_panel: Control = suite.task_graph
	check(task_panel.bound_task_id == "1004002", "the actual task is active")
	var graph: Resource = task_panel.graph
	var original_hash: String = graph.semantic_hash()
	var original_count: int = graph.nodes.size()
	var root := EditorInterface.get_edited_scene_root()
	var model := ModelFixture.new()
	assistant.provider.queue_free()
	assistant.provider = model
	assistant.add_child(model)
	model.completed.connect(assistant._receive)
	model.failed.connect(assistant._failed)
	var old_edge: Dictionary = graph.edges.filter(func(item: Dictionary): return item.from == "count" and item.to == "open")[0]
	model.answer = {"message": "按钮触发计数后先等三秒，再开门。", "operations": [
		{"type": "add_node", "kind": "delay", "alias": "before_open", "params": {"seconds": 3.0}},
		{"type": "disconnect", "edge_id": old_edge.id},
		{"type": "connect", "from": "count", "from_port": "reached", "to": "before_open", "to_port": "run"},
		{"type": "connect", "from": "before_open", "from_port": "then", "to": "open", "to_port": "run"},
	], "focus_node": ""}
	panel.submitted.emit("加一个三秒等待节点")
	await frames()
	check(model.snapshot.task.task_id == "1004002" and model.snapshot.task.nodes.size() == original_count, "provider receives the active task draft")
	check(not model.snapshot.scene.mechanisms.is_empty(), "existing mechanisms and their capabilities are included")
	check(graph.semantic_hash() == original_hash and not assistant._proposal.is_empty(), "proposal stays read-only")
	if DisplayServer.get_name() != "headless":
		await get_tree().create_timer(0.4).timeout
		RenderingServer.force_draw(false)
		var image: Image = suite.window.get_texture().get_image()
		if image != null and not image.is_empty():
			image.save_png("res://assistant-editor-check.png")
	panel.confirmed.emit()
	check(graph.nodes.size() == original_count + 1 and task_panel.dirty, "confirmation edits the native draft")
	var inserted: String = assistant._find_node
	check(not inserted.is_empty() and graph.node_by_id(inserted).params.seconds == 3.0, "the new node has the reviewed duration")
	check(graph.edges.any(func(item: Dictionary): return item.from == "count" and item.to == inserted) and graph.edges.any(func(item: Dictionary): return item.from == inserted and item.to == "open") and not graph.edges.any(func(item: Dictionary): return item.id == old_edge.id), "one proposal inserts the delay into the existing door connection")
	panel.locate_requested.emit()
	check(task_panel.selected_id == inserted, "location selects the original GraphNode")
	task_panel.undo.undo()
	check(graph.semantic_hash() == original_hash, "one undo restores the original graph")

	panel.submitted.emit("再加一个等待节点")
	await frames()
	suite.open_tab("机关")
	panel.confirmed.emit()
	check(graph.semantic_hash() == original_hash, "a change of editor blocks a stale graph proposal")
	check(assistant.panel == panel, "switching editors preserves the floating conversation")

	model.answer = {"message": "放置一个可以交谈的巡查员和一个按钮。", "operations": [
		{"type": "add_npc", "preset": NPC, "name": "巡查员", "position": [2.0, 0.0, -2.0], "allow_conversation": true},
		{"type": "add_mechanism", "preset": BUTTON, "name": "巡查按钮", "position": [3.0, 0.0, -2.0]},
	], "focus_node": ""}
	var scene_hash := JSON.stringify(ASSETS.snapshot(root))
	panel.submitted.emit("放置巡查员和巡查按钮")
	await frames()
	check(JSON.stringify(ASSETS.snapshot(root)) == scene_hash and not assistant._proposal.is_empty(), "scene proposal does not place assets early")
	panel.confirmed.emit()
	await frames()
	var npc := root.find_child("巡查员", true, false) as Node3D
	var button := root.find_child("巡查按钮", true, false) as Node3D
	check(npc != null and npc.owner == root and npc.get("allow_conversation") == true and npc.global_position.is_equal_approx(Vector3(2, 0, -2)), "NPC uses native placement, ownership and interaction")
	check(button != null and button.owner == root and button.global_position.is_equal_approx(Vector3(3, 0, -2)), "mechanism uses native placement and ownership")
	if DisplayServer.get_name() != "headless":
		model.answer = {"message": "在视口选择巡逻按钮的位置。", "operations": [{"type": "add_mechanism", "preset": BUTTON, "name": "巡逻按钮"}], "focus_node": ""}
		panel.submitted.emit("放置一个巡逻按钮，位置我来选")
		await frames()
		panel.confirmed.emit()
		await frames(10)
		var radial: RefCounted = suite.modules.level.radial_tool
		check(is_instance_valid(radial.ghost) and root.find_child("巡逻按钮", true, false) == null, "placement without coordinates enters the native preview")
		if is_instance_valid(radial.ghost):
			radial.placement_transform = Transform3D(Basis.IDENTITY, Vector3(4, 0, -2))
			radial.placement_valid = true
			var clicked: Node3D = radial.place()
			check(clicked != null and clicked.owner == root and clicked.name == &"巡逻按钮", "native placement click preserves the reviewed name")
		else:
			check(false, "native placement click requires an active preview")
		radial.cancel()

	task_panel.dirty = false
	await suite.edit_task(task)
	suite._ensure_page("事件与任务")
	model.answer = {"message": "为这个关卡建一个巡查任务草稿。", "operations": [{"type": "create_task", "name": "巡查任务草稿"}], "focus_node": ""}
	var event_count: int = suite.event_panel.catalog.events.size()
	panel.submitted.emit("新建一个巡查任务草稿")
	await frames()
	check(suite.event_panel.catalog.events.size() == event_count and not assistant._proposal.is_empty(), "new task remains a proposal before confirmation")
	panel.confirmed.emit()
	await frames()
	var new_task: Dictionary = suite.event_panel.catalog.task_by_id(task_panel.bound_task_id)
	check(new_task.get("display_name") == "巡查任务草稿" and task_panel.dirty and task_panel.graph.nodes.size() == 2, "confirmation opens a native task draft")
	check(not new_task.is_empty() and not FileAccess.file_exists(str(new_task.get("graph_path"))), "task creation leaves saving to the native editor")
	model.answer = {"message": "", "operations": [], "focus_node": ""}
	panel.submitted.emit("检查配置")
	await frames()
	check(not panel._reply_label.visible and not panel._approve.visible, "an empty diagnosis stays quiet")
	assistant._save_settings({"provider": "api", "api_url": "https://example.test/v1", "api_model": "demo", "api_key": "test-only"})
	var settings: Dictionary = EditorInterface.get_editor_settings().get_project_metadata(assistant.META, "connection", {})
	check(settings.provider == "api" and not settings.has("api_key") and assistant.settings.api_key == "test-only", "connection preferences persist without the session key")
	print("ASSISTANT_EDITOR_SMOKE: %d checks, %d failures" % [checks, failures])
	get_tree().quit(1 if failures else 0)
