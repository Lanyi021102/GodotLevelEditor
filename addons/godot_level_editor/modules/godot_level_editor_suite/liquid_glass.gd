@tool
extends RefCounted
## Editor-only backing canvas. Never insert children into a GraphNode or change
## a Control's material (which would also filter its text, icons and ports).
const SHADER := preload("res://addons/godot_level_editor/modules/godot_level_editor_suite/liquid_glass.gdshader")
const BACKDROP := preload("res://addons/godot_level_editor/modules/godot_level_editor_suite/glass_backdrop.gdshader")
const META := "godot_level_editor_glass"
var reference: WeakRef
var canvas: RID
var material: ShaderMaterial
var observed: StyleBoxFlat
var explicit_surface: StyleBoxFlat
var originals: Dictionary = {}

static func background(window: Window) -> void:
	if window.has_node("GlassBackdrop"): return
	var color := ColorRect.new()
	color.name = "GlassBackdrop"
	color.mouse_filter = Control.MOUSE_FILTER_IGNORE
	color.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var shader := ShaderMaterial.new()
	shader.shader = BACKDROP
	color.material = shader
	window.add_child(color)
	window.move_child(color, 0)

static func bind(control: Control, force := false) -> void:
	if not control.is_inside_tree(): return
	if control.has_meta(META) or control.get_meta("glass_skip", false): return
	if control.get_viewport() is SubViewport: return # Asset/3D previews retain their own rendering.
	# Native popup viewports clear before their outer panel is painted. Keep
	# that first panel opaque, so sampling cannot reintroduce dark corners.
	if control.get_parent() is Popup or control.get_parent() is AcceptDialog: return
	if control is CheckBox or control is CheckButton: return
	if not force and not (control is Button or control is PanelContainer or control is Panel or control is Tree or control is ItemList or control is GraphEdit or control is GraphNode or control is LineEdit or control is TextEdit or control is TabContainer): return
	var layer = load("res://addons/godot_level_editor/modules/godot_level_editor_suite/liquid_glass.gd").new()
	control.set_meta(META, layer)
	layer.attach(control)

static func paint(control: Control, surface: StyleBoxFlat) -> void:
	bind(control, true)
	if not control.has_meta(META): return
	var layer = control.get_meta(META)
	layer.explicit_surface = surface
	layer._draw()

func attach(control: Control) -> void:
	reference = weakref(control)
	material = ShaderMaterial.new()
	material.shader = SHADER
	canvas = RenderingServer.canvas_item_create()
	RenderingServer.canvas_item_set_parent(canvas, control.get_canvas_item())
	RenderingServer.canvas_item_set_draw_behind_parent(canvas, true)
	RenderingServer.canvas_item_set_material(canvas, material.get_rid())
	control.draw.connect(_draw)
	control.tree_exiting.connect(dispose, CONNECT_ONE_SHOT)
	control.queue_redraw()

func _style_key(control: Control) -> String:
	if control is Button:
		return "disabled" if control.disabled else "normal" # Motion owns the shared state surface.
	if control is LineEdit or control is TextEdit: return "read_only" if not control.editable else "normal"
	if control is GraphNode: return "panel_selected" if control.selected else "panel"
	return "panel"

func _draw() -> void:
	var control := reference.get_ref() as Control
	if control == null or not canvas.is_valid(): return
	var key := _style_key(control)
	var surface := explicit_surface if explicit_surface != null else control.get_theme_stylebox(key) as StyleBoxFlat
	RenderingServer.canvas_item_clear(canvas)
	if surface == null or not surface.draw_center and not surface.has_meta("glass_owner"): return
	if surface.get_meta("glass_owner", 0) != control.get_instance_id():
		# Motion surfaces already belong to their button. Keep that exact resource
		# so hover/press tweens continue to update its fill and highlight.
		var motion = control.get_meta("godot_level_editor_button_motion") if control.has_meta("godot_level_editor_button_motion") else null
		var private_motion: bool = motion != null and motion.surface == surface
		if explicit_surface == null:
			if not originals.has(key): originals[key] = {"style": surface if control.has_theme_stylebox_override(key) else null, "private": surface if private_motion else null}
			if not private_motion: surface = surface.duplicate() as StyleBoxFlat
		surface.set_meta("glass_owner", control.get_instance_id())
		surface.draw_center = false
		if explicit_surface == null: control.add_theme_stylebox_override(key, surface)
	if observed != surface:
		if observed != null and observed.changed.is_connected(_changed): observed.changed.disconnect(_changed)
		observed = surface
		observed.changed.connect(_changed)
	_sync()
	if surface.bg_color.a <= 0.001: return
	RenderingServer.canvas_item_add_rect(canvas, Rect2(Vector2.ZERO, control.size), Color.WHITE)

func _sync() -> void:
	var control := reference.get_ref() as Control
	if control == null or observed == null: return
	var tint := observed.bg_color
	# Retain denser surfaces for reading and deep primary-action colors.
	var dark := tint.get_luminance() < 0.45
	tint.a *= 0.94 if dark else 0.72 if control is Tree or control is TextEdit or control is GraphNode else 0.54
	material.set_shader_parameter("tint", tint)
	material.set_shader_parameter("surface_size", control.size)
	material.set_shader_parameter("corners", Vector4(observed.corner_radius_top_left, observed.corner_radius_top_right, observed.corner_radius_bottom_right, observed.corner_radius_bottom_left))

func _changed() -> void:
	_sync()
	var control := reference.get_ref() as Control
	if control != null: control.queue_redraw()

func dispose() -> void:
	if observed != null and observed.changed.is_connected(_changed): observed.changed.disconnect(_changed)
	observed = null
	var control := reference.get_ref() as Control
	if control != null:
		if control.draw.is_connected(_draw): control.draw.disconnect(_draw)
		for key in originals:
			var record: Dictionary = originals[key]
			if record.private != null: record.private.draw_center = true
			elif control.get_theme_stylebox(key).get_meta("glass_owner", 0) == control.get_instance_id():
				if record.style != null: control.add_theme_stylebox_override(key, record.style)
				else: control.remove_theme_stylebox_override(key)
		if control.has_meta(META) and control.get_meta(META) == self: control.remove_meta(META)
	originals.clear()
	if canvas.is_valid(): RenderingServer.free_rid(canvas)
	canvas = RID()
	material = null
