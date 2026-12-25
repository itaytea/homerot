class_name LogView
extends ScrollContainer
## The event log (GameState.event_log) as a scrolling list. Each day is one block:
## "Week x:" in grey, then that day's events in order, one per line. Newest day at the top.
## Used by the Command screen's log pop-up and the LOG tab of the folder at the door.
## Call refresh() whenever it's shown.

const COLOR_TEXT := Color(0.14, 0.12, 0.12)
const COLOR_DAY := Color(0.48, 0.45, 0.42)        # "Week x:" in grey
const COLOR_EMPTY := Color(0.35, 0.32, 0.30)
const SCROLL_STEP := 10

var _list := VBoxContainer.new()


func _ready() -> void:
	horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	mouse_filter = Control.MOUSE_FILTER_STOP
	_list.add_theme_constant_override("separation", 1)
	_list.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_list)
	# A thin, quiet scrollbar that fits the pixel UI
	var bar := get_v_scroll_bar()
	bar.custom_minimum_size.x = 3
	var empty := StyleBoxEmpty.new()
	var grab := StyleBoxFlat.new()
	grab.bg_color = Color(COLOR_TEXT, 0.55)
	bar.add_theme_stylebox_override("scroll", empty)
	bar.add_theme_stylebox_override("scroll_focus", empty)
	for s in ["grabber", "grabber_highlight", "grabber_pressed"]:
		bar.add_theme_stylebox_override(s, grab)


## Rebuilds the list from the log.
func refresh() -> void:
	for child in _list.get_children():
		_list.remove_child(child)
		child.queue_free()
	var width := int(size.x) - 5                      # Leave room for the scrollbar
	if GameState.event_log.is_empty():
		_list.add_child(_label("Nothing has happened yet.", 8, COLOR_EMPTY, width))
	for k in range(GameState.event_log.size() - 1, -1, -1):
		var entry: Dictionary = GameState.event_log[k]
		if k < GameState.event_log.size() - 1:
			_list.add_child(_gap())
		_list.add_child(_day_block(entry, width))
	scroll_vertical = 0


## One day: "Day x:" in grey on the same line as its first event, the rest below.
## Every name gets that person's little head icon to its left.
func _day_block(entry: Dictionary, width: int) -> RichTextLabel:
	var t := RichTextLabel.new()
	t.fit_content = true
	t.scroll_active = false
	t.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	t.custom_minimum_size.x = width
	t.mouse_filter = Control.MOUSE_FILTER_IGNORE
	t.add_theme_font_size_override("normal_font_size", 8)
	t.add_theme_color_override("default_color", COLOR_TEXT)
	t.add_theme_constant_override("line_separation", 1)
	t.push_color(COLOR_DAY)
	t.add_text("Week %d: " % entry.day)
	t.pop()
	var names := _names_regex()
	for i in entry.lines.size():
		if i > 0:
			t.add_text("\n")
		_add_line(t, entry.lines[i], names)
	return t


## Adds one line, with a head icon before each name it mentions.
func _add_line(t: RichTextLabel, text: String, names: RegEx) -> void:
	var at := 0
	if names:
		for m in names.search_all(text):
			var who: Resident = GameState.people_by_name.get(m.get_string(), null)
			t.add_text(text.substr(at, m.get_start() - at))
			if who:
				t.add_image(HeadIcon.for_resident(who))
				t.add_text(" ")
			t.add_text(m.get_string())
			at = m.get_end()
	t.add_text(text.substr(at))


## Matches any name met this run as a whole word (longest first, so "Anabel" beats "Ana").
func _names_regex() -> RegEx:
	var names: Array = GameState.people_by_name.keys()
	if names.is_empty():
		return null
	names.sort_custom(func(a: String, b: String): return a.length() > b.length())
	var escaped := names.map(func(n: String): return n.replace("\\", "\\\\").replace(".", "\\.").replace("(", "\\(").replace(")", "\\)"))
	return RegEx.create_from_string("\\b(%s)\\b" % "|".join(PackedStringArray(escaped)))


## Keyboard / gamepad scrolling (the owner calls this for ui_up / ui_down).
func scroll_by(steps: int) -> void:
	scroll_vertical += steps * SCROLL_STEP


func _label(text: String, font_size: int, color: Color, width: int) -> Label:
	var l := Label.new()
	l.text = text
	l.custom_minimum_size.x = width
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_constant_override("line_spacing", 0)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


func _gap() -> Control:
	var c := Control.new()
	c.custom_minimum_size.y = 3
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c
