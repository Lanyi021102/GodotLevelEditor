@tool
extends RefCounted
const GLASS := preload("res://addons/godot_level_editor/modules/godot_level_editor_suite/liquid_glass.gd")
const GRAPH := preload("res://addons/godot_level_editor/modules/godot_level_editor_narrative/runtime/task_definition.gd")
var checks := 0
var failures := 0
func check(value: bool, label: String) -> void:
	checks += 1
	if not value: failures += 1
	print("[PASS] " if value else "[FAIL] ", label)
func settle(tree: SceneTree) -> void:
	await tree.create_timer(0.4).timeout
func capture(window: Window, path: String) -> void:
	if DisplayServer.get_name() == "headless": return
	RenderingServer.force_draw(false)
	window.get_texture().get_image().save_png(path)
func run(suite: EditorPlugin) -> void:
	var tree := suite.get_tree()
	tree.create_timer(90).timeout.connect(func(): tree.quit(2))
	suite.show_window()
	var window: Window = suite.window
	var adapter: Node = suite.display_adapter
	adapter.set_process(false)
	window.dpi_changed.disconnect(adapter.refresh)
	window.focus_entered.disconnect(adapter.refresh)
	adapter.apply_scale(1.5)
	window.size = Vector2i(2400, 1500)
	var output := "res://docs/godot_level_editor_suite/liquid_glass_2026-12-02"
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--capture-dir="): output = arg.trim_prefix("--capture-dir=")
	DirAccess.make_dir_recursive_absolute(output)
	await settle(tree)
	check(window.has_node("GlassBackdrop") and window.get_node("GlassBackdrop").mouse_filter == Control.MOUSE_FILTER_IGNORE, "decorative backdrop does not intercept input")
	check(window.theme.default_font_size == 16 and window.theme.default_font.get_font_weight() == 400, "font size and regular Songti weight remain unchanged")
	var button: Button = suite.navigation_buttons["关卡"]
	var bounds := button.get_rect()
	check(button.has_meta(GLASS.META) and button.material == null, "glass backs the navigation without filtering its text or icon")
	button.mouse_entered.emit()
	await settle(tree)
	button.mouse_exited.emit()
	await settle(tree)
	check(button.get_rect() == bounds and button.scale == Vector2.ONE, "hover highlights preserve the navigation's exact input rectangle")
	for title in ["关卡", "机关", "敌人", "任务", "台本", "玩家", "天空", "工作台"]:
		suite.navigation_buttons[title].pressed.emit()
		await settle(tree)
		check(suite.navigation_buttons[title].button_pressed, "navigation still selects " + title)
		capture(window, output + "/" + {"关卡":"levels", "机关":"mechanisms", "敌人":"npcs", "任务":"events", "台本":"dialogue", "玩家":"player", "天空":"sky", "工作台":"workspace"}[title] + ".png")
	suite.open_tab("台本")
	await settle(tree)
	var dialogue: Control = suite.modules.narrative.dialogue_panel
	check(dialogue.table.has_meta(GLASS.META) and dialogue.table.material == null, "lower table uses a glass backing while text stays on its native drawing canvas")
	var row: TreeItem = dialogue.table.get_root().get_first_child()
	check(row != null and row.get_custom_draw_callback(1).is_valid(), "filled NPC identity labels remain enabled")
	suite.open_tab("任务图")
	var panel: Control = suite.task_graph
	var original: Resource = panel.graph
	var was_dirty: bool = panel.dirty
	var graph := GRAPH.new()
	graph.graph_id = "glass_qa"
	graph.nodes = [{"id":"start", "kind":"start", "params":{}}, {"id":"goal", "kind":"objective", "params":{"text":"打开庭院大门"}}]
	graph.positions = {"start": Vector2(100, 130), "goal": Vector2(520, 130)}
	graph.edges = [{"id":"edge", "from":"start", "from_port":"then", "to":"goal", "to_port":"run"}]
	panel.dirty = false
	panel.open_graph(graph)
	var before := []
	for child in panel.canvas.get_children():
		if child is GraphNode: before.append([child.name, child.get_child_count(), child.get_input_port_count(), child.get_output_port_count()])
	var snapshot := graph.snapshot()
	await settle(tree)
	for record in before:
		var node: GraphNode = panel.canvas.get_node(NodePath(record[0]))
		check(node.has_meta(GLASS.META) and record.slice(1) == [node.get_child_count(), node.get_input_port_count(), node.get_output_port_count()], "glass adds no node children or ports: " + str(node.name))
	panel.canvas.zoom = 1.3
	panel.canvas.scroll_offset = Vector2.ZERO
	await settle(tree)
	check(graph.nodes == snapshot.nodes and graph.positions == snapshot.positions and graph.edges == snapshot.edges and panel.canvas.show_grid, "graph data, node positions, links and grid remain intact")
	capture(window, output + "/task_graph.png")
	panel.dirty = false
	panel.open_graph(original)
	panel.dirty = was_dirty
	for title in ["任务图", "关卡", "台本", "任务图"]: suite.open_tab(title)
	await settle(tree)
	check(suite.navigation_buttons["任务"].button_pressed and button.get_rect() == bounds, "rapid switching settles with the original navigation layout")
	# No application geometry or document writes are used by this check.
	var disposable := Button.new()
	window.add_child(disposable)
	await settle(tree)
	var layer = disposable.get_meta(GLASS.META)
	disposable.free()
	check(not layer.canvas.is_valid(), "transient controls release their backing canvas")
	var moved := PanelContainer.new()
	var original_surface := StyleBoxFlat.new()
	moved.add_theme_stylebox_override("panel", original_surface)
	window.add_child(moved)
	await settle(tree)
	moved.reparent(EditorInterface.get_base_control())
	check(not moved.has_meta(GLASS.META) and moved.get_theme_stylebox("panel") == original_surface and original_surface.draw_center, "moving a panel out of the workspace restores its native style")
	moved.reparent(window)
	await settle(tree)
	check(moved.has_meta(GLASS.META) and moved.get_meta(GLASS.META).canvas.is_valid(), "returning a panel installs a fresh glass canvas")
	moved.free()
	var popup := PopupPanel.new()
	popup.theme_type_variation = "TooltipPanel"
	popup.unfocusable = true
	popup.popup_window = false
	var label := Label.new()
	label.text = "玻璃界面提示"
	popup.add_child(label)
	window.add_child(popup)
	popup.popup_centered(Vector2i(300, 100))
	await settle(tree)
	var popup_style: StyleBoxFlat = popup.get_theme_stylebox("panel")
	check(popup_style.draw_center and popup_style.corner_radius_top_left == 0, "native popup outer surface remains opaque without black corners")
	if DisplayServer.get_name() != "headless":
		RenderingServer.force_draw(false)
		var corner := popup.get_texture().get_image().get_pixel(0, 0)
		check(corner.a > 0.99 and corner.get_luminance() > 0.65, "rendered popup corners remain light after the glass update")
	popup.free()
	var preview := SubViewport.new()
	window.add_child(preview)
	var asset_ui := Button.new()
	preview.add_child(asset_ui)
	await settle(tree)
	check(not asset_ui.has_meta(GLASS.META), "asset preview UI keeps its own rendering")
	preview.free()
	print("LIQUID GLASS: %d checks, %d failures" % [checks, failures])
	tree.quit(1 if failures else 0)
