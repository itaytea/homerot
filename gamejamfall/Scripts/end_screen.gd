extends Control
## YOU WIN / GAME OVER. First the reckoning: everyone who lived in the house this run,
## whether they were really possessed, and how they left. There's no test in the cult,
## so this is the first time the player sees the truth. A click (or Enter) shows the
## picture; another goes back to the title screen, through Main's fade.

const TEXTBOX_TEX := preload("res://Sprites/base_name_textbox.png")
const HEADING_FONT := preload("res://Ithaca-LVB75.ttf")
const BOX := Rect2(4, 3, 232, 129)
const ROW_H := 9
const COLOR_TEXT := Color(0.14, 0.12, 0.12)
const COLOR_FAINT := Color(0.14, 0.12, 0.12, 0.55)
const COLOR_POSSESSED := Color(0.62, 0.16, 0.14)

var _ledger: Control


func _ready() -> void:
	_ledger = _build_ledger()
	add_child(_ledger)


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		_next()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_accept"):
		_next()


func _next() -> void:
	if _ledger.visible:
		Sfx.click()
		_ledger.hide()
		return
	_leave()


func _leave() -> void:
	var main := get_tree().current_scene
	if main.has_method("go_to_menu"):
		Sfx.click()
		main.go_to_menu()


## [name, possessed?, how they left] for you and everyone who lived in the house.
func _rows() -> Array:
	var won := GameState.is_won
	var you_fate := "survived"
	if not won:
		match GameState.lose_reason:
			"It took you.": you_fate = "died of it"
			"You starved.": you_fate = "starved"
			_: you_fate = "taken"
	var rows := [["You", GameState.player.was_possessed, you_fate]]
	for r: Resident in GameState.members:
		var fate := r.fate
		if fate == "":
			fate = "survived" if won else "taken"
		rows.append([r.name, r.was_possessed, fate])
	return rows


func _build_ledger() -> Control:
	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.05, 0.07)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(bg)
	var box := NinePatchRect.new()
	box.texture = TEXTBOX_TEX
	for side in ["left", "top", "right", "bottom"]:
		box.set("patch_margin_" + side, 6)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(box)
	box.position = BOX.position
	box.size = BOX.size
	var title := _label(box, "THE RECKONING", Vector2(6, 2), BOX.size.x - 12)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_override("font", HEADING_FONT)
	title.add_theme_font_size_override("font_size", 16)
	title.size.y = 14

	var rows := _rows()
	var two_cols := rows.size() > 9           # Past 9, two columns (and the possessed are marked by a red name)
	var per_col := ceili(rows.size() / 2.0) if two_cols else rows.size()
	var col_w := (BOX.size.x - 12) / (2.0 if two_cols else 1.0)
	var name_w := 46.0 if two_cols else 60.0
	if two_cols:
		var key := _label(box, "red: possessed", Vector2(BOX.size.x - 76, 5), 70)
		key.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		key.add_theme_color_override("font_color", COLOR_POSSESSED)
	var mark_w := 0.0 if two_cols else 52.0
	for i in rows.size():
		var row: Array = rows[i]
		var x := 6.0 + floorf(float(i) / per_col) * col_w
		var y := 19.0 + (i % per_col) * ROW_H
		var who := _label(box, str(row[0]), Vector2(x, y), name_w - 2)
		if row[1]:
			who.add_theme_color_override("font_color", COLOR_POSSESSED)
			if not two_cols:
				var p := _label(box, "possessed", Vector2(x + name_w, y), mark_w - 2)
				p.add_theme_color_override("font_color", COLOR_POSSESSED)
		var fate := _label(box, str(row[2]), Vector2(x + name_w + mark_w, y), col_w - name_w - mark_w - 2)
		fate.add_theme_color_override("font_color", COLOR_FAINT)

	var bottom := BOX.size.y - 13
	var shot := GameState.members.filter(func(r): return r.fate == "shot")
	if not shot.is_empty():
		var innocent := shot.filter(func(r): return not r.was_possessed).size()
		_label(box, "You shot %d. %d of them had done nothing." % [shot.size(), innocent], Vector2(6, bottom), BOX.size.x - 12)
	return root


func _label(parent: Control, text: String, at: Vector2, width: float) -> Label:
	var l := Label.new()
	l.text = text
	l.clip_text = true
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.add_theme_font_size_override("font_size", 8)
	l.add_theme_color_override("font_color", COLOR_TEXT)
	parent.add_child(l)                       # Into the tree first, then size it
	l.position = at
	l.size = Vector2(width, 9)
	return l
