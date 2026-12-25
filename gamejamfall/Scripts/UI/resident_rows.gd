class_name ResidentRows
extends RefCounted
## Shared bits for the little resident lists (the night's ration picker and the
## folder roster at the door): status colours and a row of fixed-width columns.

const COLOR_TEXT := Color(0.14, 0.12, 0.12)
const COLOR_UNKNOWN := Color(0.35, 0.32, 0.30)
const COLOR_CLEAR := Color(0.18, 0.42, 0.22)
const COLOR_INFECTED := Color(0.62, 0.16, 0.14)
const COLOR_INCONCLUSIVE := Color(0.62, 0.45, 0.10)
const COLOR_OLD_CLEAR := Color(0.33, 0.42, 0.34)

const DRIP_LABEL := preload("res://Scripts/UI/drip_label.gd")
const ROW_HEIGHT := 11
const FONT_SIZE := 8

# Resident list rows (the folder at the door and "Who goes without?"): head icon, then
# NAME | INFECTED? | a third column, each centred. Both lists use roster_columns(), so they match.
const ROSTER_ICON := 14         # 12px head, a pixel of air each side...
const ROSTER_ICON_GAP := 4      # ...and a little more before the name
const ROSTER_ROW := 13          # A little taller than other rows, to fit the heads
const ROSTER_GAP := 2           # Space between rows
const ROSTER_COLS := [44, 48, 52]


## Head icon tint: how stressed they are (calm, tense at STRESS_TENSE, breaking at STRESS_BREAKING).
## You have no stress: your head stays its own colour.
static func stress_tint(r: Resident) -> Color:
	if r.is_player:
		return Color.WHITE
	if r.stress >= PersonalityData.STRESS_BREAKING:
		return Color(1.0, 0.45, 0.45)
	if r.stress >= PersonalityData.STRESS_TENSE:
		return Color(1.0, 0.78, 0.55)
	return Color.WHITE


static func _starving(r: Resident) -> bool:
	return r.hunger >= Balance.HUNGER_DEATH - 1


## A resident's head icon, `width` pixels wide: tinted orange when tense, red and
## shaking when breaking. Used by every resident list, so they all look the same.
static func head_icon(r: Resident, width: int) -> Control:
	var holder := Control.new()                  # Containers place the holder; the icon shakes inside it
	holder.custom_minimum_size = Vector2(width, HeadIcon.ICON_SIZE.y)   # Keeps rows as tall as the face
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var icon := TextureRect.new()
	icon.texture = HeadIcon.for_resident(r)
	icon.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	icon.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	icon.modulate = stress_tint(r)
	if not r.is_player and r.stress >= PersonalityData.STRESS_BREAKING:
		icon.set_script(Shake)
	holder.add_child(icon)
	return holder


static func status_color(r: Resident) -> Color:
	if r.clear_is_old():
		return COLOR_OLD_CLEAR                   # Clear once, but they may have caught it since
	match r.known_status:
		Resident.Status.POSITIVE: return COLOR_INFECTED
		Resident.Status.NEGATIVE: return COLOR_CLEAR
		Resident.Status.INCONCLUSIVE: return COLOR_INCONCLUSIVE
	return COLOR_UNKNOWN


## Labels side by side, each `widths[i]` pixels wide. Fills its parent and
## ignores the mouse, so it can sit inside a Button or a Panel.
static func columns(texts: Array, widths: Array) -> HBoxContainer:
	var cols := HBoxContainer.new()
	cols.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	cols.offset_left = 4
	cols.add_theme_constant_override("separation", 0)
	cols.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for i in texts.size():
		var l := Label.new()
		if i == 1:
			l.set_script(DRIP_LABEL)                # Status column: "Infected" drips
		l.text = texts[i]
		l.custom_minimum_size.x = widths[i]
		l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		l.add_theme_font_size_override("font_size", FONT_SIZE)
		l.add_theme_color_override("font_color", COLOR_TEXT)
		cols.add_child(l)
	return cols


## A resident list row's contents (see ROSTER_*): head icon, gap, then name, status and
## `third` centred in their columns, coloured. Put it inside a Panel or a Button.
## A roster row with any three texts: head, gap, then the labels (centred).
static func columns_with_head(r: Resident, texts: Array) -> HBoxContainer:
	var cols := columns(texts, ROSTER_COLS)
	for l: Label in cols.get_children():
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.add_theme_color_override("font_color", COLOR_TEXT)
	var gap := Control.new()
	gap.custom_minimum_size.x = ROSTER_ICON_GAP
	gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cols.add_child(gap)
	cols.move_child(gap, 0)
	var icon := head_icon(r, ROSTER_ICON)
	cols.add_child(icon)
	cols.move_child(icon, 0)
	return cols


static func roster_columns(r: Resident, third: String) -> HBoxContainer:
	var cols := columns([r.name, r.status_text(), third], ROSTER_COLS)
	color_row(cols, r)
	for l: Label in cols.get_children():
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var gap := Control.new()
	gap.custom_minimum_size.x = ROSTER_ICON_GAP
	gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cols.add_child(gap)
	cols.move_child(gap, 0)
	var icon := head_icon(r, ROSTER_ICON)       # Orange when hungry, red and shaking when starving
	cols.add_child(icon)
	cols.move_child(icon, 0)
	return cols


## Colours a row made by columns(): the status column (the 2nd label) gets its
## infection colour, the rest plain text. Pass `override` to colour it all.
## Anything that isn't a label (a head icon, a gap) is skipped.
static func color_row(cols: Control, r: Resident, override: Variant = null) -> void:
	var labels := cols.get_children().filter(func(n): return n is Label)
	for i in labels.size():
		var c: Color = override if override != null else (status_color(r) if i == 1 else COLOR_TEXT)
		labels[i].add_theme_color_override("font_color", c)
