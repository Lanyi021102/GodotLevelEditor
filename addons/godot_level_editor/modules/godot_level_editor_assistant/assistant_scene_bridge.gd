@tool
extends RefCounted
## Read the native scene and place existing catalog assets through its undo history.
const CATALOG := preload("res://addons/godot_level_editor/modules/godot_level_editor/asset_catalog.gd")
const NPC := preload("res://addons/godot_level_editor/modules/godot_level_editor_narrative/runtime/npc.gd")
const STATE := preload("res://addons/godot_level_editor/modules/godot_level_editor_mechanisms/state_access.gd")
const PROFILE := preload("res://addons/godot_level_editor/modules/godot_level_editor/runtime/entity_profile.gd")
const WORLD := preload("res://addons/godot_level_editor/modules/godot_level_editor/runtime/world.gd")
const CATEGORIES := {"add_npc": "常驻 NPC", "add_mechanism": "常驻机关"}

static func find_world(path: String, fallback: Node = null) -> Node:
	if path.is_empty():
		return fallback if is_instance_valid(fallback) and fallback.get_script() == WORLD else null
	for candidate in EditorInterface.get_open_scene_roots():
		if is_instance_valid(candidate) and candidate.scene_file_path == path and candidate.get_script() == WORLD:
			return candidate
	return null

static func snapshot(world: Node, task_id: String = "") -> Dictionary:
	if not is_instance_valid(world) or world.get_script() != WORLD:
		return {}
	var result := {"path": world.scene_file_path, "level_id": str(world.level_id), "name": str(world.name), "npcs": [], "mechanisms": [], "rooms": []}
	for candidate in world.find_children("*", "Node3D", true, false):
		if not NPC.supports(candidate) and not candidate.get("enemy_instance_id") is String:
			continue
		if not _belongs_to(candidate, world) or not _available(candidate, task_id):
			continue
		var id := NPC.speaker_id(candidate)
		if not id.is_empty():
			result.npcs.append({"id": id, "name": NPC.speaker_name(candidate), "can_converse": NPC.supports(candidate)})
	for item in STATE.descriptions(world):
		var anchor: Node = world.object_by_id(str(item.reference).get_slice("::", 0))
		if is_instance_valid(anchor) and _available(anchor, task_id):
			result.mechanisms.append(item)
	for room in world.rooms():
		if _available(room, task_id):
			result.rooms.append({"id": str(room.room_id), "name": str(room.display_name)})
	return result

static func _belongs_to(node: Node, world: Node) -> bool:
	var parent := node.get_parent()
	while parent != null and parent.get_script() != WORLD:
		parent = parent.get_parent()
	return parent == world

static func _available(node: Node, task_id: String) -> bool:
	if not node.has_meta(PROFILE.META): return true
	var profile := node.get_meta(PROFILE.META) as Resource
	return profile == null or profile.get_script() != PROFILE or profile.lifetime != "task" or str(profile.task_id) == task_id

static func catalog() -> Dictionary:
	var result := {}
	for type in CATEGORIES:
		for asset in CATALOG.assets(CATEGORIES[type]):
			if type == "add_mechanism": asset.title = _mechanism_name(asset)
			result[asset.path] = {"type": type, "asset": asset}
	return result

static func _mechanism_name(asset: Dictionary) -> String:
	var scene := ResourceLoader.load(str(asset.path), "PackedScene") as PackedScene
	if scene != null:
		var state := scene.get_state()
		if state.get_node_count() > 0:
			for index in state.get_node_property_count(0):
				if state.get_node_property_name(0, index) != &"definition": continue
				var definition := state.get_node_property_value(0, index) as Resource
				if definition != null and definition.get("display_name") is String: return definition.get("display_name")
	return str(asset.title)

static func public_catalog(assets: Dictionary) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for id in assets:
		var entry: Dictionary = assets[id]
		result.append({"catalog_id": id, "type": entry.type, "name": str(entry.asset.title)})
	return result

static func preview(root: Node, operations: Array, assets: Dictionary) -> Dictionary:
	if operations.is_empty(): return {"ok": true, "items": [], "summary": ""}
	if not is_instance_valid(root) or not root is Node3D:
		return {"ok": false, "error": "请先打开要放置素材的关卡。"}
	var items: Array[Dictionary] = []
	var summaries := PackedStringArray()
	for item: Dictionary in operations:
		var entry: Dictionary = assets.get(str(item.get("preset", "")), {})
		if entry.is_empty() or entry.type != item.type:
			return {"ok": false, "error": "素材不在当前项目的可放置目录里。"}
		var title := str(item.get("name", "")).strip_edges()
		if title.length() > 80 or title.contains("\n") or title.contains("\r"):
			return {"ok": false, "error": "场景对象名称无效。"}
		var entry_asset: Dictionary = entry.asset.duplicate()
		if not title.is_empty(): entry_asset.instance_name = title
		if item.type == "add_npc" and item.get("allow_conversation") is bool:
			entry_asset.allow_conversation = item.allow_conversation
		var position: Variant = item.get("position")
		var point: Vector3
		if position != null:
			if not position is Array or position.size() != 3:
				return {"ok": false, "error": "放置位置应包含三个世界坐标。"}
			for coordinate in position:
				if not coordinate is int and not coordinate is float:
					return {"ok": false, "error": "放置坐标必须为有限数值。"}
			point = Vector3(float(position[0]), float(position[1]), float(position[2]))
			if not point.is_finite(): return {"ok": false, "error": "放置坐标必须为有限数值。"}
		elif operations.size() != 1:
			return {"ok": false, "error": "同时放置多个对象时，请为每个对象指定位置。"}
		items.append({"asset": entry_asset, "manual": position == null, "position": point})
		var label := title if not title.is_empty() else str(entry_asset.title)
		summaries.append("放置「%s」%s" % [label, "，在 3D 视口点选位置" if position == null else " 到 %s" % str(point)])
	return {"ok": true, "items": items, "summary": "\n".join(summaries), "manual": bool(items[0].manual)}

static func prepare_nodes(root: Node3D, radial: RefCounted, items: Array) -> Array[Node]:
	var result: Array[Node] = []
	for item: Dictionary in items:
		var node: Node3D = radial.placement_instance(item.asset, Transform3D(Basis.IDENTITY, item.position), root)
		if node == null:
			for prepared in result: prepared.free()
			return []
		result.append(node)
	return result
