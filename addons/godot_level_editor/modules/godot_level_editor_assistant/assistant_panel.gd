@tool
extends Control
## The floating conversation is owned by the editor window, outside its tab stack.
signal submitted(text: String)
signal confirmed
signal locate_requested
signal settings_saved(settings: Dictionary)

const STYLE := preload("res://addons/godot_level_editor/modules/godot_level_editor_suite/editor_style.gd")
const MOTION := preload("res://addons/godot_level_editor/modules/godot_level_editor_suite/ui_motion.gd")
const GLASS_PATH := "res://addons/godot_level_editor/modules/godot_level_editor_suite/liquid_glass.gd"
const ROBOT_PATH := "M5 6h14a2 2 0 0 1 2 2v10a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V8a2 2 0 0 1 2-2Zm7 0V3m-5 9h.1m9.9 0h.1M8 16h8"
const CHAT_WIDTH := 314.0
const EDGE := 16.0
const DEFAULTS := {"provider": "codex", "codex_path": "", "model": "gpt-6.1-sol", "effort": "medium", "api_url": "https://api.openai.com/v1", "api_key": "", "api_model": ""}

var _settings := DEFAULTS.duplicate()
var _animations := true
var _open := false
var _busy := false
var _user_text := ""
var _reply_text := ""
var _confirmation := ""
var _can_focus := false
var _manual_position := false
var _dragging := false
var _drag_offset := Vector2.ZERO
var _transition: Tween
var _relayout_pending := false

var _chat: PanelContainer
var _launcher: Button
var _back_buffer: BackBufferCopy
var _transcript_scroll: ScrollContainer
var _transcript: VBoxContainer
var _user_bubble: PanelContainer
var _user_label: Label
var _reply_label: Label
var _actions: HBoxContainer
var _approve: Button
var _locate: Button
var _input_line: LineEdit
var _send: Button

var _dialog: ConfirmationDialog
var _provider: OptionButton
var _model: OptionButton
var _effort: OptionButton
var _codex_fields: VBoxContainer
var _api_fields: VBoxContainer
var _codex_path: LineEdit
var _api_url: LineEdit
var _api_key: LineEdit
var _api_model: LineEdit

func setup(initial_settings: Dictionary, animations_enabled: bool = true) -> void:
	_settings = DEFAULTS.duplicate()
	_settings.merge(initial_settings, true)
	set_animations_enabled(animations_enabled)

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	z_index = 12
	_back_buffer = BackBufferCopy.new()
	_back_buffer.name = "AssistantGlassCapture"
	_back_buffer.copy_mode = BackBufferCopy.COPY_MODE_DISABLED
	add_child(_back_buffer)
	_make_chat()
	_make_launcher()
	resized.connect(_layout)
	_refresh_message()
	_settle()

func _make_chat() -> void:
	_chat = PanelContainer.new()
	_chat.name = "AssistantChat"
	_chat.mouse_filter = Control.MOUSE_FILTER_STOP
	_chat.add_theme_stylebox_override("panel", _glass_style(14, 0.93))
	add_child(_chat)
	_bind_glass(_chat)
	_chat.resized.connect(_refresh_glass_copy)

	var content := VBoxContainer.new()
	content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	content.add_theme_constant_override("separation", 0)
	_chat.add_child(content)
	var header := HBoxContainer.new()
	header.name = "AssistantHeader"
	header.custom_minimum_size.y = 30
	header.mouse_filter = Control.MOUSE_FILTER_STOP
	header.mouse_default_cursor_shape = Control.CURSOR_DRAG
	header.add_theme_constant_override("separation", 5)
	header.gui_input.connect(_on_header_input)
	content.add_child(_inset(header, Vector4i(10, 2, 7, 2)))
	var mark := TextureRect.new()
	mark.custom_minimum_size = Vector2(14, 14)
	mark.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	mark.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	mark.mouse_filter = Control.MOUSE_FILTER_IGNORE
	mark.texture = _icon(ROBOT_PATH)
	header.add_child(mark)
	var title := Label.new()
	title.text = "制作助手"
	title.add_theme_font_size_override("font_size", 13)
	title.add_theme_color_override("font_color", STYLE.INK)
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)
	var collapse := _button("", _icon("M5 12h14", STYLE.MUTED))
	collapse.name = "AssistantCollapse"
	collapse.tooltip_text = "收起制作助手"
	collapse.accessibility_name = collapse.tooltip_text
	collapse.custom_minimum_size = Vector2(22, 22)
	collapse.add_theme_constant_override("icon_max_width", 14)
	for state in ["normal", "hover", "pressed", "hover_pressed"]:
		collapse.add_theme_stylebox_override(state, STYLE.box(Color("d5e7fb9e") if state != "normal" else Color.TRANSPARENT, 5, 2))
	collapse.pressed.connect(set_open.bind(false))
	header.add_child(collapse)
	var divider := HSeparator.new()
	divider.mouse_filter = Control.MOUSE_FILTER_IGNORE
	divider.add_theme_stylebox_override("separator", _rule())
	content.add_child(divider)

	var body := VBoxContainer.new()
	body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	body.add_theme_constant_override("separation", 7)
	content.add_child(_inset(body, Vector4i(9, 8, 9, 9)))
	_transcript_scroll = ScrollContainer.new()
	_transcript_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_transcript_scroll.follow_focus = true
	_transcript_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_child(_transcript_scroll)
	_transcript = VBoxContainer.new()
	_transcript.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_transcript.add_theme_constant_override("separation", 7)
	_transcript_scroll.add_child(_transcript)
	_transcript.minimum_size_changed.connect(_schedule_layout)
	_user_bubble = PanelContainer.new()
	_user_bubble.add_theme_stylebox_override("panel", STYLE.bordered(Color("e8f1fda8"), Color("accdf03d"), 9, 7))
	_transcript.add_child(_user_bubble)
	_user_label = _conversation_label()
	_user_bubble.add_child(_user_label)
	_reply_label = _conversation_label()
	_transcript.add_child(_reply_label)

	_actions = HBoxContainer.new()
	_actions.add_theme_constant_override("separation", 6)
	body.add_child(_actions)
	_approve = _button("确认添加")
	_approve.name = "AssistantApprove"
	_approve.pressed.connect(func(): confirmed.emit())
	_actions.add_child(_approve)
	_locate = _button("定位")
	_locate.name = "AssistantLocate"
	_locate.pressed.connect(func(): locate_requested.emit())
	_actions.add_child(_locate)

	var compose := HBoxContainer.new()
	compose.add_theme_constant_override("separation", 5)
	body.add_child(compose)
	_input_line = LineEdit.new()
	_input_line.name = "AssistantCompose"
	_input_line.placeholder_text = "输入消息…"
	_input_line.accessibility_name = "制作助手消息"
	_input_line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_input_line.add_theme_font_size_override("font_size", 14)
	_input_line.add_theme_color_override("font_placeholder_color", STYLE.MUTED)
	_input_line.add_theme_stylebox_override("normal", STYLE.bordered(Color("f8fbffe0"), Color("cad9ebc9"), 7, 6))
	_input_line.text_changed.connect(func(_text: String): _refresh_send())
	_input_line.text_submitted.connect(_submit)
	compose.add_child(_input_line)
	_send = _button("", _icon("M12 20V5m-6 6 6-6 6 6", Color.WHITE))
	_send.name = "AssistantSend"
	_send.tooltip_text = "发送"
	_send.accessibility_name = _send.tooltip_text
	_send.add_theme_stylebox_override("normal", STYLE.box(STYLE.BLUE, 7, 4))
	_send.add_theme_stylebox_override("hover", STYLE.box(STYLE.NAVY, 7, 4))
	_send.add_theme_stylebox_override("pressed", STYLE.box(STYLE.NAVY, 7, 4))
	_send.add_theme_stylebox_override("disabled", STYLE.box(Color("91acd3"), 7, 4))
	_send.pressed.connect(func(): _submit(_input_line.text))
	compose.add_child(_send)

func _make_launcher() -> void:
	_launcher = _button("", _icon(ROBOT_PATH))
	_launcher.name = "AssistantLauncher"
	_launcher.tooltip_text = "打开制作助手"
	_launcher.accessibility_name = _launcher.tooltip_text
	_launcher.custom_minimum_size = Vector2(38, 38)
	for state in ["normal", "hover", "pressed", "hover_pressed"]:
		var style := _glass_style(11, 0.92)
		if state != "normal": style.bg_color = Color("dfebfbec")
		_launcher.add_theme_stylebox_override(state, style)
	_launcher.pressed.connect(set_open.bind(true))
	add_child(_launcher)
	_bind_glass(_launcher)

func set_open(open: bool) -> void:
	if _open == open: return
	_open = open
	_dragging = false
	if not is_instance_valid(_chat): return
	_stop_transition()
	_layout()
	if not _animations or not MOTION.enabled or not is_visible_in_tree():
		_settle()
	else:
		var entering: Control = _chat if open else _launcher
		var leaving: Control = _launcher if open else _chat
		if not entering.visible:
			entering.scale = Vector2.ONE * 0.96
			entering.modulate.a = 0.0
		entering.show()
		entering.mouse_filter = Control.MOUSE_FILTER_STOP
		leaving.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_transition = create_tween().set_parallel(true).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		_transition.tween_property(entering, "scale", Vector2.ONE, 0.15)
		_transition.tween_property(entering, "modulate:a", 1.0, 0.15)
		_transition.tween_property(leaving, "scale", Vector2.ONE * 0.96, 0.13)
		_transition.tween_property(leaving, "modulate:a", 0.0, 0.13)
		_transition.chain().tween_callback(_settle)
		_refresh_glass_copy()
	if open: _input_line.grab_focus()
	else: _launcher.grab_focus()

func set_animations_enabled(enabled: bool) -> void:
	_animations = enabled
	if not enabled and is_instance_valid(_chat):
		_stop_transition()
		_settle()

func _stop_transition() -> void:
	if _transition != null and _transition.is_valid(): _transition.kill()
	_transition = null

func _settle() -> void:
	_chat.visible = _open
	_launcher.visible = not _open
	_chat.mouse_filter = Control.MOUSE_FILTER_STOP
	_launcher.mouse_filter = Control.MOUSE_FILTER_STOP
	for control in [_chat, _launcher]:
		control.scale = Vector2.ONE
		control.modulate.a = 1.0
	_layout()

func _on_header_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		_dragging = event.pressed
		if _dragging: _drag_offset = get_local_mouse_position() - _chat.position
		_chat.accept_event()
	elif _dragging and event is InputEventMouseMotion:
		_manual_position = true
		_chat.position = _clamp_chat(get_local_mouse_position() - _drag_offset)
		_refresh_glass_copy()
		_chat.accept_event()

func _clamp_chat(point: Vector2) -> Vector2:
	var room := (size - _chat.size).max(Vector2.ZERO)
	return point.clamp(Vector2.ZERO, room)

func _schedule_layout() -> void:
	if _relayout_pending: return
	_relayout_pending = true
	_layout.call_deferred()

func _layout() -> void:
	_relayout_pending = false
	if not is_instance_valid(_chat): return
	var transcript_limit := clampf(size.y * 0.4, 96.0, 238.0)
	var transcript_height := minf(_transcript.get_combined_minimum_size().y, transcript_limit)
	_transcript_scroll.custom_minimum_size.y = transcript_height
	_chat.custom_minimum_size.x = minf(CHAT_WIDTH, maxf(120.0, size.x - EDGE * 2.0))
	_chat.size = _chat.get_combined_minimum_size()
	_launcher.size = _launcher.get_combined_minimum_size()
	_launcher.position = (size - _launcher.size - Vector2(EDGE, EDGE)).max(Vector2.ZERO)
	if _manual_position: _chat.position = _clamp_chat(_chat.position)
	else: _chat.position = (size - _chat.size - Vector2(EDGE, EDGE)).max(Vector2.ZERO)
	_chat.pivot_offset = _chat.size
	_launcher.pivot_offset = _launcher.size
	_refresh_glass_copy()

func _refresh_glass_copy() -> void:
	if not is_instance_valid(_back_buffer) or not is_instance_valid(_launcher): return
	var coverage := Rect2()
	for surface in [_chat, _launcher]:
		if surface.visible and surface.has_meta("godot_level_editor_glass"):
			var bounds: Rect2 = Rect2(surface.position, surface.size)
			coverage = coverage.merge(bounds) if coverage.has_area() else bounds
	_back_buffer.copy_mode = BackBufferCopy.COPY_MODE_RECT if coverage.has_area() else BackBufferCopy.COPY_MODE_DISABLED
	if coverage.has_area(): _back_buffer.rect = coverage.grow(24.0).intersection(Rect2(Vector2.ZERO, size))

func show_message(text: String, can_focus: bool = false, confirmation: String = "") -> void:
	_reply_text = text.strip_edges()
	_can_focus = can_focus
	_confirmation = confirmation.strip_edges()
	if is_instance_valid(_reply_label): _refresh_message()

func set_busy(busy: bool) -> void:
	_busy = busy
	if is_instance_valid(_input_line): _refresh_message()

func _refresh_message() -> void:
	_user_label.text = _user_text
	_user_bubble.visible = not _user_text.is_empty()
	_reply_label.text = "正在处理…" if _busy else _reply_text
	_reply_label.visible = not _reply_label.text.is_empty()
	_transcript_scroll.visible = _user_bubble.visible or _reply_label.visible
	_approve.visible = not _busy and not _confirmation.is_empty()
	_approve.text = _confirmation
	_locate.visible = not _busy and _can_focus
	_actions.visible = _approve.visible or _locate.visible
	_input_line.editable = not _busy
	_transcript_scroll.set_deferred("scroll_vertical", 0)
	_refresh_send()
	_schedule_layout()

func _refresh_send() -> void:
	_send.disabled = _busy or _input_line.text.strip_edges().is_empty()

func _submit(value: String) -> void:
	var text := value.strip_edges()
	if _busy or text.is_empty(): return
	_user_text = text
	_input_line.clear()
	show_message("")
	submitted.emit(text)

func open_settings() -> void:
	if not is_inside_tree(): return
	if not is_instance_valid(_dialog): _make_settings()
	_select(_provider, str(_settings.provider))
	_select(_model, str(_settings.model))
	_select(_effort, str(_settings.effort))
	_codex_path.text = str(_settings.codex_path)
	_api_url.text = str(_settings.api_url)
	_api_key.text = str(_settings.api_key)
	_api_model.text = str(_settings.api_model)
	_show_provider_fields()
	_dialog.popup_centered(_settings_size())

func _make_settings() -> void:
	_dialog = ConfirmationDialog.new()
	_dialog.name = "AssistantSettings"
	_dialog.title = "制作助手设置"
	_dialog.ok_button_text = "保存"
	_dialog.cancel_button_text = "取消"
	_dialog.min_size = Vector2i(400, 0)
	_dialog.confirmed.connect(_save_settings)
	_dialog.visibility_changed.connect(_clear_secret_when_hidden.call_deferred)
	add_child(_dialog)

	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 8)
	_dialog.add_child(body)
	_provider = _choices(["本机 Codex", "模型 API"], ["codex", "api"])
	body.add_child(_field("连接方式", _provider))
	_provider.item_selected.connect(func(_index: int):
		_show_provider_fields()
		_dialog.size = _settings_size())

	_codex_fields = VBoxContainer.new()
	_codex_fields.add_theme_constant_override("separation", 7)
	body.add_child(_codex_fields)
	var local_note := Label.new()
	local_note.text = "使用本机 Codex 的登录状态。"
	local_note.add_theme_font_size_override("font_size", 13)
	local_note.add_theme_color_override("font_color", STYLE.MUTED)
	_codex_fields.add_child(local_note)
	_codex_path = _entry("自动查找")
	_codex_fields.add_child(_field("Codex 路径", _codex_path))
	_model = _choices(["GPT-6.1 Sol", "GPT-6.2 Sol"], ["gpt-6.1-sol", "gpt-6.2-sol"])
	_codex_fields.add_child(_field("模型", _model))

	_api_fields = VBoxContainer.new()
	_api_fields.add_theme_constant_override("separation", 7)
	body.add_child(_api_fields)
	_api_url = _entry("https://api.openai.com/v1")
	_api_fields.add_child(_field("API 地址", _api_url))
	_api_key = _entry("输入 API Key")
	_api_key.secret = true
	_api_fields.add_child(_field("API Key", _api_key))
	var key_note := Label.new()
	key_note.text = "本次会话内使用。OpenAI 接口可读取 OPENAI_API_KEY。"
	key_note.add_theme_font_size_override("font_size", 13)
	key_note.add_theme_color_override("font_color", STYLE.MUTED)
	_api_fields.add_child(key_note)
	_api_model = _entry("API 提供方的模型 ID")
	_api_fields.add_child(_field("模型 ID", _api_model))
	_effort = _choices(["中", "高"], ["medium", "high"])
	body.add_child(_field("推理强度", _effort))

func _show_provider_fields() -> void:
	var api := _choice(_provider) == "api"
	_codex_fields.visible = not api
	_api_fields.visible = api

func _settings_size() -> Vector2i:
	return Vector2i(422, 388 if _choice(_provider) == "api" else 318)

func _clear_secret_when_hidden() -> void:
	if is_instance_valid(_api_key) and not _dialog.visible: _api_key.clear()

func _save_settings() -> void:
	_settings = {
		"provider": _choice(_provider),
		"model": _choice(_model),
		"effort": _choice(_effort),
		"codex_path": _codex_path.text.strip_edges(),
		"api_url": _api_url.text.strip_edges(),
		"api_key": _api_key.text.strip_edges(),
		"api_model": _api_model.text.strip_edges(),
	}
	settings_saved.emit(_settings.duplicate())

func _choices(labels: Array[String], values: Array[String]) -> OptionButton:
	var options := OptionButton.new()
	for index in labels.size():
		options.add_item(labels[index])
		options.set_item_metadata(index, values[index])
	return options

func _choice(options: OptionButton) -> String:
	return str(options.get_item_metadata(maxi(options.selected, 0)))

func _select(options: OptionButton, value: String) -> void:
	for index in options.item_count:
		if str(options.get_item_metadata(index)) == value:
			options.select(index)
			return
	options.select(0)

func _field(title: String, field: Control) -> VBoxContainer:
	var group := VBoxContainer.new()
	group.add_theme_constant_override("separation", 3)
	var caption := Label.new()
	caption.text = title
	caption.add_theme_font_size_override("font_size", 13)
	group.add_child(caption)
	field.accessibility_name = title
	group.add_child(field)
	return group

func _entry(placeholder: String) -> LineEdit:
	var entry := LineEdit.new()
	entry.placeholder_text = placeholder
	return entry

func _conversation_label() -> Label:
	var label := Label.new()
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_size_override("font_size", 14)
	label.add_theme_color_override("font_color", STYLE.INK)
	return label

func _button(caption: String, texture: Texture2D = null) -> Button:
	var button := Button.new()
	button.text = caption
	button.icon = texture
	if texture != null and caption.is_empty():
		button.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		button.expand_icon = true
	button.add_theme_font_size_override("font_size", 13)
	button.add_theme_color_override("font_color", STYLE.NAVY)
	button.add_theme_constant_override("icon_max_width", 17 if not caption.is_empty() else 20)
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.custom_minimum_size = Vector2(25, 25)
	for state in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		button.add_theme_stylebox_override(state, STYLE.bordered(Color("e9f2ffed") if state == "hover" else Color("f7fbffd9"), Color("c9d9efd4"), 6, 4))
	return button

func _inset(child: Control, margins: Vector4i) -> MarginContainer:
	var holder := MarginContainer.new()
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	holder.add_theme_constant_override("margin_left", margins.x)
	holder.add_theme_constant_override("margin_top", margins.y)
	holder.add_theme_constant_override("margin_right", margins.z)
	holder.add_theme_constant_override("margin_bottom", margins.w)
	holder.add_child(child)
	return holder

func _glass_style(radius: int, alpha: float) -> StyleBoxFlat:
	var box := STYLE.bordered(Color(0.95, 0.98, 1.0, alpha), Color("d4e2f2cf"), radius, 0)
	box.shadow_color = Color("48689038")
	box.shadow_size = 10
	box.shadow_offset = Vector2(0, 3)
	return box

func _bind_glass(surface: Control) -> void:
	if DisplayServer.get_name() == "headless" or not ResourceLoader.exists(GLASS_PATH): return
	var glass: Variant = load(GLASS_PATH)
	if glass != null and glass.has_method("bind"): glass.bind(surface)

func _rule() -> StyleBoxFlat:
	var line := STYLE.box(Color("b6cbe25e"), 0, 0)
	line.content_margin_bottom = 1
	return line

func _icon(path: String, ink: Color = STYLE.BLUE) -> Texture2D:
	var image := Image.new()
	var svg := '<svg width="18" height="18" viewBox="0 0 24 24" xmlns="http://www.w3.org/2000/svg"><path d="%s" fill="none" stroke="#%s" stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round"/></svg>' % [path, ink.to_html(false)]
	if image.load_svg_from_string(svg, 2.0) != OK: return null
	return ImageTexture.create_from_image(image)
