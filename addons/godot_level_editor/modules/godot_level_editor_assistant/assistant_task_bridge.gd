@tool
extends RefCounted

const GRAPH := preload("res://addons/godot_level_editor/modules/godot_level_editor/runtime/level_graph.gd")
const WORLD := preload("res://addons/godot_level_editor/modules/godot_level_editor/runtime/world.gd")
const REFERENCES := preload("res://addons/godot_level_editor/modules/godot_level_editor/scene_reference.gd")
const TASK := preload("res://addons/godot_level_editor/modules/godot_level_editor_narrative/runtime/task_definition.gd")
const TASK_BINDINGS := preload("res://addons/godot_level_editor/modules/godot_level_editor_narrative/runtime/task_bindings.gd")
const MECHANISMS := preload("res://addons/godot_level_editor/modules/godot_level_editor_mechanisms/state_access.gd")
const MECHANISM_NODES := preload("res://addons/godot_level_editor/modules/godot_level_editor_mechanisms/task_nodes.gd")
const PERFORMANCE := preload("res://addons/godot_level_editor/modules/godot_level_editor_performance/sequence.gd")
const NPC := preload("res://addons/godot_level_editor/modules/godot_level_editor_narrative/runtime/npc.gd")
const CATALOG := preload("res://addons/godot_level_editor/modules/godot_level_editor_suite/runtime/event_catalog.gd")

## Read the same draft that the node canvas currently presents.
static func snapshot(task_panel: Control) -> Dictionary:
	var graph := _graph(task_panel)
	if graph == null:
		return {}
	var bound_task := _text(task_panel.get("bound_task_id"))
	var opened := _resolve_world(task_panel)
	var world: Node = opened.world
	var resources := _available_resources(graph, world)
	var result := {
		"revision": _revision(task_panel, graph, resources),
		"graph_kind": "level_logic" if graph.is_level_logic() else "task",
		"task_id": bound_task,
		"task_name": _text(task_panel.get("_task_title")),
		"level_name": _text(task_panel.get("_owner_title")),
		"scene_path": opened.path,
		"scene_id": str(world.level_id) if world != null else "",
		"graph_id": graph.graph_id,
		"graph_path": graph.resource_path,
		"dialogue_path": graph.table_file(),
		"dirty": bool(task_panel.dirty),
		"nodes": graph.nodes.duplicate(true),
		"edges": graph.edges.duplicate(true),
		"selected_node": task_panel.selected_id,
		"node_kinds": _node_catalog(task_panel, graph),
		"resources": resources,
		"validation": Array(_validate(graph, world, bound_task)),
	}
	result.merge(_runtime(task_panel, graph, world))
	if opened.temporary != null:
		opened.temporary.free()
	return result

static func locate(task_panel: Control, id: String) -> bool:
	var graph := _graph(task_panel)
	if graph == null or not id.is_valid_identifier() or graph.node_by_id(id).is_empty():
		return false
	var canvas: GraphEdit = task_panel.canvas
	if not is_instance_valid(canvas):
		return false
	var node := canvas.get_node_or_null(NodePath(id)) as GraphNode
	if node == null:
		return false
	canvas.set_selected(node)
	task_panel._select_graph_node(node)
	canvas.scroll_offset = node.position_offset * canvas.zoom - canvas.size * 0.35
	return true

static func preview(task_panel: Control, operations: Array) -> Dictionary:
	var result := _prepare(task_panel, operations)
	result.erase("before")
	result.erase("after")
	return result

static func apply(task_panel: Control, operations: Array) -> Dictionary:
	var result := _prepare(task_panel, operations)
	if not result.ok:
		return result
	task_panel._commit("应用制作助手改动", result.before, result.after)
	result.erase("before")
	result.erase("after")
	return result

static func _graph(panel: Control) -> GodotLevelEditorLevelGraph:
	if not is_instance_valid(panel) or not panel.has_method("_default_node_params"):
		return null
	var graph := panel.get("graph") as GodotLevelEditorLevelGraph
	return graph if graph != null and graph.has_method("allowed_kinds") and graph.has_method("load_dialogue") else null

static func _text(value: Variant) -> String:
	return str(value) if value is String or value is StringName else ""

static func _revision(panel: Control, graph: GodotLevelEditorLevelGraph, resources: Dictionary) -> String:
	return JSON.stringify([
		graph.get_instance_id(), graph.semantic_hash(), graph.resource_path, graph.table_file(),
		_text(panel.get("bound_task_id")), _text(panel.get("_owner_path")), _scene_path(panel.world), resources,
	]).sha256_text()

static func _scene_path(world: Node) -> String:
	var path := ""
	var node := world
	while is_instance_valid(node):
		if not node.scene_file_path.is_empty():
			path = node.scene_file_path
		node = node.get_parent()
	return path

static func _resolve_world(panel: Control) -> Dictionary:
	var owner_path := _text(panel.get("_owner_path"))
	var world: Node = panel.world
	var opened_path := _scene_path(world)
	if owner_path.is_empty() or opened_path == owner_path:
		return {"world": world if is_instance_valid(world) else null, "path": opened_path, "temporary": null}
	# A task keeps its owning scene even if the native 3D tab changes.
	if not ResourceLoader.exists(owner_path, "PackedScene"):
		return {"world": null, "path": owner_path, "temporary": null}
	var scene := ResourceLoader.load(owner_path, "PackedScene", ResourceLoader.CACHE_MODE_IGNORE) as PackedScene
	if scene == null:
		return {"world": null, "path": owner_path, "temporary": null}
	var root := scene.instantiate()
	if root.get_script() == WORLD:
		return {"world": root, "path": owner_path, "temporary": root}
	for child in root.find_children("*", "Node3D", true, false):
		if child.get_script() == WORLD:
			return {"world": child, "path": owner_path, "temporary": root}
	root.free()
	return {"world": null, "path": owner_path, "temporary": null}

static func _node_catalog(panel: Control, graph: GodotLevelEditorLevelGraph) -> Dictionary:
	var labels := GRAPH.labels()
	var result := {}
	for kind in graph.allowed_kinds():
		result[kind] = {"label": labels.get(kind, kind), "params": panel._default_node_params(kind), "ports": GRAPH.ports(kind)}
	return result

static func _available_resources(graph: GodotLevelEditorLevelGraph, world: Node) -> Dictionary:
	var result := {"scene_available": is_instance_valid(world), "npcs": [], "rooms": [], "objects": [], "mechanisms": [], "performances": {}, "dialogues": []}
	if is_instance_valid(world):
		var objects: Dictionary = world.objects()
		for id: String in objects:
			var object: Node = objects[id]
			result.objects.append({"id": id, "name": _display_name(object)})
		for room: Node in world.rooms():
			result.rooms.append({"id": str(room.room_id), "name": _display_name(room)})
		var npcs := REFERENCES.choices(world, graph, {}, "npc")
		for id: String in npcs:
			result.npcs.append({"id": id, "name": NPC.speaker_name(npcs[id])})
		result.mechanisms = MECHANISMS.descriptions(world)
		result.performances = PERFORMANCE.choices(world)
		if graph.is_level_logic():
			var book := CATALOG.load_book(graph.events_xlsx)
			var first_tasks: Array[Dictionary] = []
			if book.catalog != null:
				for event: Dictionary in book.catalog.events:
					var tasks: Array = book.catalog.event_tasks(str(event.event_id))
					if not tasks.is_empty() and str(tasks[0].level_id) == str(world.level_id):
						first_tasks.append({"id": str(tasks[0].task_id), "name": str(tasks[0].display_name)})
			result.tasks = first_tasks
	var dialogue: Resource = graph.load_dialogue().get("library")
	if dialogue != null:
		for group: Dictionary in dialogue.groups:
			for comment: Dictionary in group.get("comments", []):
				result.dialogues.append({"id": str(comment.id), "name": str(comment.name), "group": str(group.name)})
	return result

static func _display_name(node: Node) -> String:
	var label := _text(node.get("display_name"))
	return str(node.name) if label.is_empty() else label

static func _runtime(panel: Control, graph: GodotLevelEditorLevelGraph, world: Node) -> Dictionary:
	var packet: Dictionary = panel._packets.get(panel._active_key, {})
	var world_id := str(world.world_id) if is_instance_valid(world) else ""
	if packet.get("graph_id") == graph.graph_id and (world_id.is_empty() or packet.get("world_id") == world_id):
		return {
			"runtime_source": "live" if packet.get("event_revision") == graph.semantic_hash() else "earlier_revision",
			"waiting": packet.get("waiting", []).duplicate(true),
			"trace": packet.get("trace", []).duplicate(true),
			"runtime_reasons": packet.get("reasons", {}).duplicate(true),
		}
	if panel.get("_previous_graph") == graph.graph_id and (world_id.is_empty() or panel.get("_previous_world") == world_id):
		return {"runtime_source": "last_play", "trace": panel.get("_previous_steps").duplicate(true)}
	return {}

static func _validate(graph: GodotLevelEditorLevelGraph, world: Node, task_id: String) -> PackedStringArray:
	if not is_instance_valid(world):
		return graph.validate()
	if graph.is_level_logic():
		var errors := graph.validate()
		errors.append_array(graph.validate_bindings(world))
		return errors
	var errors := TASK_BINDINGS.validate(world, graph, task_id)
	var targets: Dictionary = world.objects()
	for node: Dictionary in graph.nodes:
		if not node.get("params") is Dictionary:
			continue
		errors.append_array(MECHANISM_NODES.validate_bindings(world, node))
		for field in ["object", "actor"]:
			var id := _text(node.params.get(field))
			if not id.is_empty() and not targets.has(id):
				errors.append(str(node.get("id", "")) + "：场景引用不存在 " + id)
	return errors

static func _failure(error: String) -> Dictionary:
	return {"ok": false, "error": error, "summary": "", "node_id": ""}

static func _prepare(panel: Control, operations: Array) -> Dictionary:
	var graph := _graph(panel)
	if graph == null or graph.graph_id.is_empty():
		return _failure("请先打开要编辑的任务图或关卡图。")
	if operations.is_empty():
		return _failure("这个方案没有图编辑操作。")
	var before := graph.snapshot()
	if is_instance_valid(panel.canvas):
		before.view_scroll = panel.canvas.scroll_offset
		before.view_zoom = panel.canvas.zoom
	var after := before.duplicate(true)
	var nodes := {}
	var ids := {}
	for node: Dictionary in after.nodes:
		nodes[node.id] = node
		ids[node.id] = node.id
	var summary: Array[String] = []
	var node_id := ""
	var allowed: Array = graph.allowed_kinds()
	for operation in operations:
		if not operation is Dictionary:
			return _failure("图编辑操作的格式无效。")
		if operation.get("type") != "add_node":
			continue
		var kind := _text(operation.get("kind"))
		if not allowed.has(kind):
			return _failure("当前图不支持这个节点：" + kind)
		var alias := _text(operation.get("alias"))
		if not alias.is_empty() and ids.has(alias):
			return _failure("新增节点的临时名称重复：" + alias)
		var params: Dictionary = panel._default_node_params(kind)
		var error := _merge_parameters(params, operation.get("params", {}), _text(panel.get("bound_task_id")))
		if not error.is_empty():
			return _failure(error)
		var id := GRAPH.fresh_id()
		var node := {"id": id, "kind": kind, "label": GRAPH.labels().get(kind, kind), "params": params}
		nodes[id] = node
		ids[id] = id
		if not alias.is_empty():
			ids[alias] = id
		after.nodes.append(node)
		after.positions[id] = _available_position(after)
		summary.append("添加「%s」%s" % [GRAPH.display_label(node), _parameter_summary(params, operation.get("params", {}))])
		node_id = id
	for operation: Dictionary in operations:
		match _text(operation.get("type")):
			"add_node":
				continue
			"set_node_params":
				var id := _text(ids.get(operation.get("node_id")))
				if id.is_empty():
					return _failure("要修改的节点已经找不到了。")
				var node: Dictionary = nodes[id]
				var known: Dictionary = panel._default_node_params(str(node.kind))
				known.merge(node.params, true)
				var patch: Variant = operation.get("params")
				var error := _merge_parameters(known, patch, _text(panel.get("bound_task_id")))
				if not error.is_empty():
					return _failure(error)
				for key in patch:
					node.params[key] = known[key]
				summary.append("调整「%s」%s" % [GRAPH.display_label(node), _parameter_summary(known, patch)])
				node_id = id
			"connect":
				var from := _text(ids.get(operation.get("from")))
				var to := _text(ids.get(operation.get("to")))
				var from_port := _text(operation.get("from_port"))
				var to_port := _text(operation.get("to_port"))
				if from.is_empty() or to.is_empty():
					return _failure("连线引用了找不到的节点。")
				var outputs: Dictionary = GRAPH.ports(str(nodes[from].kind)).get("out", {})
				var inputs: Dictionary = GRAPH.ports(str(nodes[to].kind)).get("in", {})
				if not outputs.has(from_port) or not inputs.has(to_port) or outputs[from_port] != inputs[to_port]:
					return _failure("这条连线的端口不存在或类型不匹配。")
				if not after.edges.any(func(e: Dictionary): return e.from == from and e.from_port == from_port and e.to == to and e.to_port == to_port):
					after.edges.append({"id": GRAPH.fresh_id("edge"), "from": from, "from_port": from_port, "to": to, "to_port": to_port})
					summary.append(_edge_summary(nodes, from, from_port, to, to_port, "连接"))
			"disconnect":
				var edge_id := _text(operation.get("edge_id"))
				var index: int = after.edges.find_custom(func(e: Dictionary): return e.id == edge_id)
				if index < 0:
					return _failure("要断开的连线已经找不到了。")
				var edge: Dictionary = after.edges.pop_at(index)
				summary.append(_edge_summary(nodes, edge.from, edge.from_port, edge.to, edge.to_port, "断开"))
			_:
				return _failure("当前图不支持这项编辑操作。")
	if before == after:
		return _failure("当前图已经符合这个方案。")
	var trial := graph.duplicate(true) as GodotLevelEditorLevelGraph
	trial.apply_snapshot(after)
	var opened := _resolve_world(panel)
	var world: Node = opened.world
	var bound_task := _text(panel.get("bound_task_id"))
	var existing_errors := {}
	for error in _validate(graph, world, bound_task):
		existing_errors[error] = int(existing_errors.get(error, 0)) + 1
	var introduced: Array[String] = []
	for error in _validate(trial, world, bound_task):
		if int(existing_errors.get(error, 0)) > 0:
			existing_errors[error] -= 1
		elif not introduced.has(error):
			introduced.append(error)
	if opened.temporary != null:
		opened.temporary.free()
	if not introduced.is_empty():
		return _failure("\n".join(introduced))
	return {"ok": true, "error": "", "summary": "\n".join(summary), "node_id": node_id, "before": before, "after": after}

static func _merge_parameters(target: Dictionary, patch: Variant, bound_task: String) -> String:
	if not patch is Dictionary:
		return "节点参数的格式无效。"
	for key in patch:
		if not target.has(key):
			return "这个节点没有参数「%s」。" % str(key)
		if key == "task" and not bound_task.is_empty() and _text(patch[key]) != bound_task:
			return "这里的任务 ID 由当前任务决定。"
		var value: Variant = patch[key]
		var old: Variant = target[key]
		# JSON reads all numbers as float. Normalize the integral fields used by native validation.
		if old is int and value is float and is_finite(value) and value == floorf(value) and absf(value) <= 9007199254740991.0:
			value = int(value)
		elif old is float and value is int:
			value = float(value)
		if not (value is String or value is bool or value is int or value is float) or typeof(value) != typeof(old) or (value is float and not is_finite(value)):
			return "参数「%s」的类型或数值无效。" % str(key)
		target[key] = value
	return ""

static func _parameter_summary(values: Dictionary, patch: Dictionary) -> String:
	var parts: Array[String] = []
	for field in patch:
		if field == "task":
			continue
		var value: Variant = values[field]
		var label := str(GRAPH.TASK_NODES.FIELD_LABELS.get(field, REFERENCES.CAPTIONS.get(field, field)))
		var caption := ("是" if value else "否") if value is bool else str(value)
		parts.append("%s %s" % [label, caption])
	return "（%s）" % "、".join(parts) if not parts.is_empty() else ""

static func _available_position(state: Dictionary) -> Vector2:
	var origin: Vector2 = state.view_scroll / state.view_zoom + Vector2(70, 75)
	var rows: int = state.positions.size() + 1
	for row in rows:
		for column in 4:
			var candidate := origin + Vector2(column * 365, row * 170)
			var collision := false
			for point in state.positions.values():
				if point is Vector2 and absf(point.x - candidate.x) < 315 and absf(point.y - candidate.y) < 140:
					collision = true
					break
			if not collision:
				return candidate
	return origin

static func _edge_summary(nodes: Dictionary, from: String, from_port: String, to: String, to_port: String, verb: String) -> String:
	return "%s「%s」的%s端口和「%s」的%s端口" % [verb, GRAPH.display_label(nodes[from]), GRAPH.PORT_LABELS.get(from_port, from_port), GRAPH.display_label(nodes[to]), GRAPH.PORT_LABELS.get(to_port, to_port)]
