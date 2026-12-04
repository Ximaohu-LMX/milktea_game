extends Control

signal action_requested(action: String)
signal modal_changed(open: bool)

const GAME_FONT = preload("res://assets/fonts/GroveSans.otf")

var frame: Control
var status: Label
var target_label: Label
var notice: Label
var modal: ColorRect
var modal_title: Label
var body: VBoxContainer
var scroll: ScrollContainer
var buttons: Dictionary = {}
var touches: Dictionary = {}
var mouse_left = false
var mouse_right = false
var notice_time = 0.0
var save_warning: Label


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	theme = _make_theme()
	frame = Control.new()
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.size = Vector2(960, 540)
	add_child(frame)
	_panel(frame, Rect2(12, 10, 936, 48))
	_panel(frame, Rect2(12, 438, 936, 92))
	status = _label(frame, Rect2(26, 19, 615, 28), "")
	_button("save", "保存", Rect2(654, 16, 82, 36))
	_button("inventory", "背包 B", Rect2(744, 16, 88, 36))
	_button("manual", "手册", Rect2(840, 16, 96, 36))
	_button("left", "<", Rect2(24, 454, 72, 62))
	_button("right", ">", Rect2(104, 454, 72, 62))
	buttons.left.button_down.connect(func(): mouse_left = true)
	buttons.left.button_up.connect(func(): mouse_left = false)
	buttons.right.button_down.connect(func(): mouse_right = true)
	buttons.right.button_up.connect(func(): mouse_right = false)
	target_label = _label(frame, Rect2(194, 446, 482, 40), "左右移动，走近目标")
	target_label.add_theme_font_size_override("font_size", 16)
	target_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_button("plant", "选种", Rect2(194, 489, 90, 32))
	_button("details", "详情", Rect2(292, 489, 90, 32))
	_button("cancel", "取消预览", Rect2(390, 489, 110, 32))
	_button("interact", "种植 E", Rect2(690, 455, 116, 62))
	_button("advance", "推进 N", Rect2(818, 455, 118, 62))
	notice = _label(frame, Rect2(120, 68, 720, 62), "")
	notice.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	notice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	notice.add_theme_color_override("font_outline_color", Color("333b32"))
	notice.add_theme_constant_override("outline_size", 5)
	save_warning = _label(frame, Rect2(500, 406, 438, 24), "")
	save_warning.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	save_warning.add_theme_color_override("font_color", Color("ffdb9b"))
	_build_modal()
	get_viewport().size_changed.connect(_layout)
	_layout()


func _layout() -> void:
	frame.position = (get_viewport_rect().size - frame.size) * .5


func _process(delta: float) -> void:
	notice_time = maxf(0.0, notice_time - delta)
	notice.visible = notice_time > 0.0


func refresh(model, target: Dictionary, preview: Dictionary) -> void:
	var location = "平原果园" if model.state.scene == "farm" else "种子商店"
	status.text = (
		"%s · 第 %d 回合 · 生长暂停 · %d 金币" % [location, int(model.state.turn), int(model.state.money)]
	)
	save_warning.text = (
		"进度尚未保存：" + GameManager.last_save_error
		if not GameManager.last_save_error.is_empty()
		else ""
	)
	var planting = not preview.is_empty()
	target_label.text = target.get("label", "走近目标，或选种开始种植")
	buttons.interact.text = target.get("action", "种植") + " E"
	buttons.interact.disabled = false
	if planting:
		target_label.text = preview.message
		buttons.interact.text = "确认播种"
		buttons.interact.disabled = not preview.valid
	buttons.plant.visible = model.state.scene == "farm" and not planting
	buttons.details.visible = target.get("kind") == "tree" and not planting
	buttons.cancel.visible = planting
	buttons.advance.visible = model.state.scene == "farm"
	buttons.advance.disabled = planting
	if model.state.scene == "shop" and target.is_empty():
		buttons.interact.disabled = true
		buttons.interact.text = "请靠近"
	if is_modal_open():
		for button in buttons.values():
			button.disabled = true


func movement_axis() -> float:
	var left = mouse_left
	var right = mouse_right
	for entry in touches.values():
		if entry.button.get_global_rect().has_point(entry.position):
			left = left or entry.button == buttons.left
			right = right or entry.button == buttons.right
	return float(right) - float(left)


func clear_controls() -> void:
	touches.clear()
	mouse_left = false
	mouse_right = false
	for button in buttons.values():
		button.set_pressed_no_signal(false)


func _input(event: InputEvent) -> void:
	# Handle every touch index, so a thumb can move while another finger interacts.
	# Modal controls use Godot's normal GUI handling and touch scrolling.
	if is_modal_open():
		return
	if event is InputEventScreenTouch:
		if event.pressed and not event.canceled:
			for button in buttons.values():
				if (
					button.visible
					and not button.disabled
					and button.get_global_rect().has_point(event.position)
				):
					touches[event.index] = {"button": button, "position": event.position}
					button.set_pressed_no_signal(true)
					get_viewport().set_input_as_handled()
					return
		elif touches.has(event.index):
			var button: Button = touches[event.index].button
			touches.erase(event.index)
			button.set_pressed_no_signal(false)
			get_viewport().set_input_as_handled()
			if not event.canceled and button != buttons.left and button != buttons.right:
				if not button.disabled and button.get_global_rect().has_point(event.position):
					button.pressed.emit()
	elif event is InputEventScreenDrag and touches.has(event.index):
		touches[event.index].position = event.position
		get_viewport().set_input_as_handled()
	elif event is InputEventMouse and event.device == InputEvent.DEVICE_ID_EMULATION:
		for button in buttons.values():
			if button.visible and button.get_global_rect().has_point(event.position):
				get_viewport().set_input_as_handled()
				return


func toast(message: String) -> void:
	notice.text = message
	notice_time = 5.0


func is_modal_open() -> bool:
	return modal != null and modal.visible


func open_panel(title: String) -> VBoxContainer:
	clear_controls()
	for child in body.get_children():
		body.remove_child(child)
		child.queue_free()
	modal_title.text = title
	scroll.set_deferred("scroll_vertical", 0)
	modal.visible = true
	for button in buttons.values():
		button.disabled = true
	modal_changed.emit(true)
	return body


func close_panel() -> void:
	modal.visible = false
	clear_controls()
	for button in buttons.values():
		button.disabled = false
	modal_changed.emit(false)


func add_text(parent: Control, content: String, size_value: int = 18) -> Label:
	var label = Label.new()
	label.text = content
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.add_theme_font_size_override("font_size", size_value)
	parent.add_child(label)
	return label


func add_action(
	parent: Control, caption: String, callback: Callable, icon_path: String = ""
) -> Button:
	var button = Button.new()
	button.text = caption
	button.custom_minimum_size = Vector2(0, 46)
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.focus_mode = Control.FOCUS_NONE
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if not icon_path.is_empty():
		button.icon = load(icon_path)
		button.expand_icon = true
		button.add_theme_constant_override("icon_max_width", 30)
	button.pressed.connect(callback)
	parent.add_child(button)
	return button


func _button(id: String, caption: String, rect: Rect2) -> void:
	var button = Button.new()
	button.text = caption
	button.position = rect.position
	button.size = rect.size
	button.focus_mode = Control.FOCUS_NONE
	frame.add_child(button)
	buttons[id] = button
	if id not in ["left", "right"]:
		button.pressed.connect(func(): action_requested.emit(id))


func _build_modal() -> void:
	modal = ColorRect.new()
	modal.color = Color(.08, .12, .12, .74)
	modal.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(modal)
	var box = Panel.new()
	box.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	box.offset_left = -372
	box.offset_right = 372
	box.offset_top = -211
	box.offset_bottom = 211
	modal.add_child(box)
	modal_title = _label(box, Rect2(22, 18, 620, 32), "")
	modal_title.add_theme_font_size_override("font_size", 23)
	var close = Button.new()
	close.text = "关闭"
	close.position = Vector2(652, 14)
	close.size = Vector2(74, 42)
	close.pressed.connect(close_panel)
	box.add_child(close)
	scroll = ScrollContainer.new()
	scroll.position = Vector2(22, 68)
	scroll.size = Vector2(700, 333)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	box.add_child(scroll)
	body = VBoxContainer.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 12)
	scroll.add_child(body)
	modal.visible = false


func _panel(parent: Control, rect: Rect2) -> void:
	var panel = Panel.new()
	panel.position = rect.position
	panel.size = rect.size
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(panel)


func _label(parent: Control, rect: Rect2, content: String) -> Label:
	var label = Label.new()
	label.text = content
	label.position = rect.position
	label.size = rect.size
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(label)
	return label


func _make_theme() -> Theme:
	var result = Theme.new()
	result.default_font = GAME_FONT
	result.default_font_size = 18
	var panel = _style(Color("344536"), Color("87946b"))
	result.set_stylebox("panel", "Panel", panel)
	result.set_stylebox("normal", "Button", _style(Color("53643f"), Color("b7b982")))
	result.set_stylebox("hover", "Button", _style(Color("64784a"), Color("ead69a")))
	result.set_stylebox("pressed", "Button", _style(Color("8a723e"), Color("edcf82")))
	result.set_stylebox("disabled", "Button", _style(Color("414b3e"), Color("6a7359")))
	result.set_color("font_color", "Label", Color("f8efd2"))
	result.set_color("font_color", "Button", Color("fff1cb"))
	result.set_color("font_disabled_color", "Button", Color("9b9e83"))
	return result


func _style(fill: Color, border: Color) -> StyleBoxFlat:
	var style = StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = border
	style.set_border_width_all(2)
	style.set_corner_radius_all(3)
	style.content_margin_left = 12
	style.content_margin_right = 12
	style.content_margin_top = 6
	style.content_margin_bottom = 6
	return style
