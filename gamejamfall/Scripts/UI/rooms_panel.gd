class_name RoomsPanel
extends Control
## The ROOMS window on the Command screen:
## - who sleeps in which room. Click a bed, then another, to swap who sleeps in them.
##   Someone contagious infects whoever shares their room, so this is the big decision.
## - the signs of the rot confirmed so far (the radio names one; research finds the others).
##   The full list of possible signs is never shown.
## Click outside it, or press Esc, to close it.

signal closed

const TEXTBOX_TEX := preload("res://Sprites/base_name_textbox.png")
const HEADING_FONT := preload("res://Ithaca-LVB75.ttf")
const BOX := Rect2(24, 6, 192, 123)
const SLOT := Vector2(74, 11)
const SLOT_X := 30
const ROW_Y := 21
const ROW_STEP := 13
const COLOR_TEXT := Color(0.14, 0.12, 0.12)
const COLOR_FAINT := Color(0.14, 0.12, 0.12, 0.5)
const COLOR_CONFIRMED := Color(0.62, 0.16, 0.14)
const COLOR_PICKED := Color(0.86, 0.74, 0.4)

var _box: NinePatchRect
var _content: Control
var _picked := Vector2i(-1, -1)


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP          # A click outside the window closes it
	gui_input.connect(func(e: InputEvent):
		if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
			close())
	_box = NinePatchRect.new()
	_box.texture = TEXTBOX_TEX
	for side in ["left", "top", "right", "bottom"]:
		_box.set("patch_margin_" + side, 6)
	_box.position = BOX.position
	_box.size = BOX.size
	_box.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_box)
	var title := Label.new()
	title.text = "ROOMS"
	title.position = Vector2(8, 3)
	title.size = Vector2(BOX.size.x - 16, 13)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 16)
	title.add_theme_font_override("font", HEADING_FONT)
	title.add_theme_color_override("font_color", COLOR_TEXT)
	_box.add_child(title)
	_content = Control.new()
	_content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_box.add_child(_content)
	hide()


func _input(event: InputEvent) -> void:
	if visible and event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		if _picked.x >= 0:
			_picked = Vector2i(-1, -1)
			_build()
		else:
			close()


func open() -> void:
	_picked = Vector2i(-1, -1)
	_build()
	show()
	_focus_first()


func close() -> void:
	if not visible:
		return
	hide()
	closed.emit()


func refresh() -> void:
	if visible:
		_build()


func _build() -> void:
	for c in _content.get_children():
		_content.remove_child(c)
		c.queue_free()
	# The rooms: a row each, two beds
	for room in Balance.ROOMS:
		var y := ROW_Y + room * ROW_STEP
		_label("%d" % (room + 1), Vector2(14, y + 1), 10)
		for bed in Balance.BEDS_PER_ROOM:
			var who: Resident = GameState.rooms[room][bed]
			var at := Vector2i(room, bed)
			var text := "empty"
			if who != null:
				text = who.name + (" (away)" if who.is_away else "")
			var b := _button(text, Vector2(SLOT_X + bed * (SLOT.x + 4), y), SLOT)
			b.set_meta("bed", at)
			if who != null and not who.is_player:
				for c in ["font_color", "font_hover_color", "font_focus_color", "font_pressed_color"]:
					b.add_theme_color_override(c, ResidentRows.status_color(who))
			elif who == null:
				b.add_theme_color_override("font_color", COLOR_FAINT)
			if at == _picked:
				var st := StyleBoxFlat.new()
				st.bg_color = COLOR_PICKED
				for s in ["normal", "hover", "focus", "pressed"]:
					b.add_theme_stylebox_override(s, st)
			b.pressed.connect(_on_bed.bind(at))
	var hint := "Pick another bed to swap." if _picked.x >= 0 else "Pick two beds to swap who sleeps there."
	_label(hint, Vector2(8, ROW_Y + Balance.ROOMS * ROW_STEP), BOX.size.x - 16).add_theme_color_override("font_color", COLOR_FAINT)
	# The signs
	var top := ROW_Y + Balance.ROOMS * ROW_STEP + 13
	_label("KNOWN SIGNS", Vector2(8, top), BOX.size.x - 16)
	for i in Rot.confirmed.size():
		var l := _label(Rot.SYMPTOM_NAMES[Rot.confirmed[i]], Vector2(8, top + 10 + i * 9), BOX.size.x - 16)
		l.add_theme_color_override("font_color", COLOR_CONFIRMED)
	if Rot.confirmed.size() < Rot.strain.size():
		var more := _label("Study may reveal more.", Vector2(8, top + 10 + Rot.confirmed.size() * 9), BOX.size.x - 16)
		more.add_theme_color_override("font_color", COLOR_FAINT)


func _on_bed(at: Vector2i) -> void:
	if _picked.x < 0:
		_picked = at
	elif _picked == at:
		_picked = Vector2i(-1, -1)
	else:
		var a: Resident = GameState.rooms[_picked.x][_picked.y]
		var b: Resident = GameState.rooms[at.x][at.y]
		var from := _picked
		_picked = Vector2i(-1, -1)
		if a != null or b != null:
			GameState.swap_beds(from, at)
	_build()
	_focus_bed(at)


func _label(text: String, at: Vector2, width: float) -> Label:
	var l := Label.new()
	l.text = text
	l.clip_text = true
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.add_theme_font_size_override("font_size", 8)
	l.add_theme_color_override("font_color", COLOR_TEXT)
	_content.add_child(l)                     # Into the (themed) tree first, then size it
	l.position = at
	l.size = Vector2(width, 9)
	return l


func _button(text: String, at: Vector2, size_px: Vector2) -> Button:
	var b := Button.new()
	b.text = text
	b.clip_text = true
	b.focus_mode = Control.FOCUS_ALL
	b.add_theme_font_size_override("font_size", 8)
	_content.add_child(b)                     # Into the (themed) tree first, then size it
	b.position = at
	b.size = size_px
	return b


func _focus_first() -> void:
	await get_tree().process_frame
	for b in _content.get_children():
		if b is Button and b.has_meta("bed"):
			b.grab_focus()
			return


func _focus_bed(at: Vector2i) -> void:
	if not Cursor.pad_mode:
		return
	await get_tree().process_frame
	for b in _content.get_children():
		if b is Button and b.get_meta("bed", Vector2i(-9, -9)) == at:
			b.grab_focus()
			return
