extends Control
## The Booklets screen: what each chapter of the printed reading booklets
## contains (Kalulu-Languages SCHEMA.md, "The reading booklets").
##
## Chapters are listed on the left in the app's lesson order; the right side
## edits the one selected, or the language's settings. Nothing is written until
## Save, which writes everything in one transaction. The controls are built here
## rather than in the scene: the chapter editor is a long form whose rows depend
## on the chapter, which a scene could only describe once.

const MENU_SCENE: String = "res://sources/language_tool/prof_tool_menu.tscn"
const WARNING_COLOR: Color = Color(1.0, 0.6, 0.1)
const TEXT_SIZE: int = 36
const HEADING_SIZE: int = 48
## The side of a picture's thumbnail, in the list of pictures and in a chapter.
const THUMBNAIL_SIZE: int = 160

## Most matches a search box lists; typing more narrows them.
const MATCHES_SHOWN: int = 60
const BREAK_NAMES: Dictionary[int, String] = {
	BookletData.Break.NEW_PARAGRAPH: "New paragraph",
	BookletData.Break.NEW_LINE: "New line",
	BookletData.Break.SAME_LINE: "Same line",
}

var data: BookletData = BookletData.new()
var _chapter: BookletData.Chapter = null
var _dirty: bool = false

var _chapter_list: ItemList
var _lesson_picker: OptionButton
var _up_button: Button
var _down_button: Button
var _delete_button: Button
var _editor: VBoxContainer
var _status: Label
var _problems_label: Label
## Part -> the label above its picks that says when they are not the count,
## and the one that says when one is picked more than once.
var _count_warnings: Dictionary[int, Label] = {}
var _repeat_infos: Dictionary[int, Label] = {}
var _problems_timer: Timer
var _font_dialog: FileDialog
## The lists choosing each role's font, whose items are the fonts' names.
var _font_options: Array[OptionButton] = []
## Font file path -> the font loaded from it for a preview, null when it cannot be.
var _loaded_fonts: Dictionary[String, FontFile] = {}
var _image_dialog: FileDialog
var _preview: BookletPreview
## The preview is redrawn with the "To check" list, after an edit settles. An
## edit inside a chapter works that chapter out again; anything else (the
## language settings, the chapters' order) works every chapter out again.
var _preview_forgets: bool = false
var _build_dialog: FileDialog
## Picture file path -> its thumbnail, null when it cannot be read.
var _thumbnails: Dictionary[String, Texture2D] = {}


func _ready() -> void:
	_build_layout()
	data.load_from_database()
	_preview.checkout_fonts = _fonts_folder()
	_fill_chapter_list()
	_show_settings()
	if not data.made_chapters_for.is_empty():
		_changed()
		if data.made_chapters_for.size() == data.lesson_ids.size():
			_status.text = "This pack had no chapter: here is one per lesson, from its GPs, with the language's settings. Save to keep them."
		else:
			var numbers: PackedStringArray = []
			for number: int in data.made_chapters_for:
				numbers.append(str(number))
			_status.text = "Every lesson has a chapter: lesson %s had none, and now has one made from its GPs. Save to keep it." % ", ".join(numbers) if numbers.size() == 1 \
					else "Every lesson has a chapter: lessons %s had none, and now have one made from their GPs. Save to keep them." % ", ".join(numbers)


#region Layout

func _build_layout() -> void:
	var background: Panel = Panel.new()
	background.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(background)

	var margin: MarginContainer = MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side: String in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 30)
	add_child(margin)
	var root: VBoxContainer = VBoxContainer.new()
	root.add_theme_constant_override("separation", 20)
	margin.add_child(root)

	var top: HBoxContainer = HBoxContainer.new()
	top.add_theme_constant_override("separation", 30)
	root.add_child(top)
	top.add_child(_button("Back", _on_back_pressed))
	var title: Label = Label.new()
	title.text = "Booklets"
	title.add_theme_font_size_override("font_size", 80)
	top.add_child(title)
	_status = Label.new()
	_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.add_theme_font_size_override("font_size", TEXT_SIZE)
	_fit(_status, 20)
	top.add_child(_status)
	top.add_child(_button("Build booklets…", _on_build_pressed))
	top.add_child(_button("Save", _on_save_pressed))

	var split: HSplitContainer = HSplitContainer.new()
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(split)

	var left: VBoxContainer = VBoxContainer.new()
	left.custom_minimum_size.x = 640
	left.add_theme_constant_override("separation", 15)
	split.add_child(left)
	left.add_child(_button("Language settings", _show_settings))
	_chapter_list = ItemList.new()
	_chapter_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_chapter_list.add_theme_font_size_override("font_size", TEXT_SIZE)
	_chapter_list.item_selected.connect(_on_chapter_selected)
	left.add_child(_chapter_list)
	var add_row: HBoxContainer = HBoxContainer.new()
	left.add_child(add_row)
	# An optional chapter goes after its lesson's forced one and those already
	# there, so before the next lesson's.
	add_row.add_child(_button("Add chapter", _on_add_chapter_pressed))
	_lesson_picker = _option_button()
	for lesson_nb: int in data_lesson_numbers():
		_lesson_picker.add_item("after lesson %d" % lesson_nb, lesson_nb)
	add_row.add_child(_lesson_picker)
	var move_row: HBoxContainer = HBoxContainer.new()
	left.add_child(move_row)
	_up_button = _button("Up", _on_move_pressed.bind(-1))
	move_row.add_child(_up_button)
	_down_button = _button("Down", _on_move_pressed.bind(1))
	move_row.add_child(_down_button)
	_delete_button = _button("Delete chapter", _on_delete_chapter_pressed)
	move_row.add_child(_delete_button)
	_update_chapter_buttons()

	# The editor and, beside it, the preview of the selected chapter's pages.
	var work: HSplitContainer = HSplitContainer.new()
	work.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	split.add_child(work)
	var right: VBoxContainer = VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.size_flags_stretch_ratio = 1.4
	work.add_child(right)
	_preview = BookletPreview.new()
	_preview.data = data
	_preview.custom_minimum_size.x = 560
	_preview.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	work.add_child(_preview)
	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	right.add_child(scroll)
	_editor = VBoxContainer.new()
	_editor.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_editor.add_theme_constant_override("separation", 12)
	scroll.add_child(_editor)

	_problems_timer = Timer.new()
	_problems_timer.one_shot = true
	_problems_timer.wait_time = 0.6
	_problems_timer.timeout.connect(_show_problems)
	_problems_timer.timeout.connect(_update_preview)
	add_child(_problems_timer)


# The lesson numbers of the pack, read before data is loaded.
func data_lesson_numbers() -> Array[int]:
	var numbers: Array[int] = []
	Database.db.query("SELECT LessonNb FROM Lessons ORDER BY LessonNb")
	for row: Dictionary in Database.db.query_result:
		numbers.append(int(row.LessonNb))
	return numbers


func _button(text: String, callback: Callable) -> Button:
	var button: Button = Button.new()
	button.text = text
	button.add_theme_font_size_override("font_size", TEXT_SIZE)
	button.pressed.connect(callback)
	return button


# Wrapped only where it has the editor's width to itself: a wrapped label in a
# row or a grid cell has no minimum width, and is squeezed to one letter a line.
func _label(text: String, size: int = TEXT_SIZE, wrapped: bool = true) -> Label:
	var label: Label = Label.new()
	label.text = text
	if wrapped:
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_size_override("font_size", size)
	return label


## Fits the label's text to its box (Godot 4.8's resize_font_to_fit), from its
## font size down to `minimum`. The fitted label's own minimum height collapses,
## so it keeps one line at its font size.
func _fit(label: Label, minimum: int) -> void:
	var size: int = label.get_theme_font_size(&"font_size")
	label.resize_font_to_fit = true
	label.maximum_font_size = size
	label.minimum_font_size = mini(minimum, size)
	label.custom_minimum_size.y = maxf(label.custom_minimum_size.y,
			label.get_theme_font(&"font").get_height(size))


func _warning_label(text: String) -> Label:
	var label: Label = _label(text)
	label.add_theme_color_override("font_color", WARNING_COLOR)
	return label


# An OptionButton sized by its row, not by its longest item, which would widen
# the whole editor past the screen. Its choice shrinks to fit the button rather
# than being cut off (FittedOptionButton, Godot 4.8's resize_font_to_fit).
func _option_button() -> OptionButton:
	var option: OptionButton = FittedOptionButton.new()
	option.fit_to_longest_item = false
	option.clip_text = true
	option.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	option.add_theme_font_size_override("font_size", TEXT_SIZE)
	return option


func _heading(text: String) -> void:
	var label: Label = _label(text, HEADING_SIZE)
	_editor.add_child(HSeparator.new())
	_editor.add_child(label)


func _clear_editor() -> void:
	for child: Node in _editor.get_children():
		_editor.remove_child(child)
		child.queue_free()
	_problems_label = null
	_count_warnings.clear()
	_repeat_infos.clear()


func _spin_box(value: float, lowest: float, highest: float, real: bool, on_change: Callable) -> SpinBox:
	var spin_box: SpinBox = SpinBox.new()
	spin_box.min_value = lowest
	spin_box.max_value = highest
	spin_box.step = 0.01 if real else 1.0
	spin_box.value = value
	spin_box.custom_minimum_size.x = 260
	spin_box.get_line_edit().add_theme_font_size_override("font_size", TEXT_SIZE)
	spin_box.value_changed.connect(on_change)
	return spin_box


func _text_edit(text: String, height: float, on_change: Callable) -> TextEdit:
	var text_edit: TextEdit = TextEdit.new()
	text_edit.text = text
	text_edit.custom_minimum_size.y = height
	text_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text_edit.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	text_edit.add_theme_font_size_override("font_size", TEXT_SIZE)
	text_edit.text_changed.connect(func() -> void: on_change.call(text_edit.text))
	return text_edit


# A setting's editor: a choice list for the fonts, a number for the rest.
func _setting_control(column: String, value: float, on_change: Callable) -> Control:
	var spec: Array = BookletData.SETTINGS[column]
	if column == "SentenceFont" or column == "SentenceFirstFont":
		var names: PackedStringArray = BookletData.SENTENCE_FONTS if column == "SentenceFont" else BookletData.FIRST_FONTS
		var option: OptionButton = _option_button()
		option.custom_minimum_size.x = 360
		for index: int in range(names.size()):
			if not names[index].is_empty():
				option.add_item(names[index], index)
		option.select(option.get_item_index(int(value)))
		option.item_selected.connect(func(index: int) -> void: on_change.call(float(option.get_item_id(index))))
		return option
	return _spin_box(value, spec[1], spec[2], spec[3], on_change)


func _setting_text(column: String, value: float) -> String:
	if column == "SentenceFont":
		return BookletData.SENTENCE_FONTS[int(value)]
	if column == "SentenceFirstFont":
		return BookletData.FIRST_FONTS[int(value)]
	return str(value) if BookletData.SETTINGS[column][3] else str(int(value))

#endregion

#region Chapter list

func _fill_chapter_list() -> void:
	_chapter_list.clear()
	var booklet: int = 0
	for chapter: BookletData.Chapter in data.chapters:
		if chapter.booklet != booklet:
			booklet = chapter.booklet
			var separator: int = _chapter_list.add_item("— Booklet %d —" % booklet)
			_chapter_list.set_item_selectable(separator, false)
			_chapter_list.set_item_disabled(separator, true)
		var title: String = chapter.title.replace("\n", " / ")
		if title.is_empty():
			title = "(no title)"
		var label: String = "Lesson %d   %s" % [chapter.lesson_nb, title]
		if not BookletData.is_forced(chapter):
			label = "      + optional   %s" % title
		var index: int = _chapter_list.add_item(label)
		_chapter_list.set_item_metadata(index, chapter)
		if chapter == _chapter:
			_chapter_list.select(index)


func _on_chapter_selected(index: int) -> void:
	var chapter: Variant = _chapter_list.get_item_metadata(index)
	if chapter is BookletData.Chapter:
		_show_chapter(chapter as BookletData.Chapter)


func _on_add_chapter_pressed() -> void:
	if _lesson_picker.selected < 0:
		return
	var lesson_nb: int = _lesson_picker.get_item_id(_lesson_picker.selected)
	var chapter: BookletData.Chapter = data.add_chapter(data.lesson_ids[lesson_nb])
	_preview_forgets = true
	_changed()
	_chapter = chapter
	_fill_chapter_list()
	_show_chapter(chapter)


## Moves the selected optional chapter among the optional chapters of its
## lesson: chapters never leave their lesson's place in the order, and the
## lesson's forced chapter stays first.
func _on_move_pressed(direction: int) -> void:
	if _chapter == null or BookletData.is_forced(_chapter):
		return
	var target: int = _chapter.position + direction
	if target < 1:
		return
	for other: BookletData.Chapter in data.chapters:
		if other.lesson_id == _chapter.lesson_id and other.position == target:
			other.position = _chapter.position
			_chapter.position = target
			data.sort_chapters()
			_preview_forgets = true
			_changed()
			_fill_chapter_list()
			_show_chapter(_chapter)
			return


## Deletes the selected chapter if it is an optional one: a lesson's forced
## chapter goes only with its lesson, in the Lesson List.
func _on_delete_chapter_pressed() -> void:
	if _chapter == null or BookletData.is_forced(_chapter):
		return
	data.chapters.erase(_chapter)
	data.sort_chapters()
	_chapter = null
	_preview_forgets = true
	_preview.show_chapter(null)
	_changed()
	_fill_chapter_list()
	_show_settings()

## Up, Down and Delete act on optional chapters only, and Up and Down within
## their lesson.
func _update_chapter_buttons() -> void:
	var optional: bool = _chapter != null and not BookletData.is_forced(_chapter)
	var last: bool = true
	if optional:
		for other: BookletData.Chapter in data.chapters:
			if other.lesson_id == _chapter.lesson_id and other.position > _chapter.position:
				last = false
	_up_button.disabled = not optional or _chapter.position <= 1
	_down_button.disabled = not optional or last
	_delete_button.disabled = not optional
	_delete_button.tooltip_text = "" if optional or _chapter == null else "A lesson's first chapter is always printed: it goes only with its lesson, in the Lesson List."

#endregion

#region Editors

func _show_settings() -> void:
	_chapter = null
	_chapter_list.deselect_all()
	_update_chapter_buttons()
	_clear_editor()
	_editor.add_child(_label("Language settings", 60))
	_show_series_and_versions()
	_editor.add_child(_label("Every chapter uses these unless it sets its own."))
	var grid: GridContainer = GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 30)
	_editor.add_child(grid)
	for column: String in BookletData.SETTINGS:
		grid.add_child(_label(BookletData.SETTINGS[column][0], TEXT_SIZE, false))
		grid.add_child(_setting_control(column, data.settings.get(column, 0.0), func(value: float) -> void:
			data.settings[column] = value
			_changed()))
	_show_capitals()
	_show_fonts()
	_show_images()


## What the language's booklets print: its series, script and cursive, at least
## one, and the versions besides the base booklet, which always is. Short boxes
## and a wrapped label under them: a CheckBox's text never wraps, and a long one
## widened the whole form past the screen, Save included.
func _show_series_and_versions() -> void:
	var series_boxes: Array[CheckBox] = []
	var series_flow: HFlowContainer = _settings_row("Series:")
	for column: String in BookletData.SERIES:
		var box: CheckBox = _check_box(BookletData.SERIES[column][0], BookletData.SERIES[column][2], data.prints_series(column))
		series_boxes.append(box)
		series_flow.add_child(box)
	# The last series ticked cannot be unticked: a language prints at least one.
	var lock_last_series: Callable = func() -> void:
		var ticked: int = series_boxes.filter(func(box: CheckBox) -> bool: return box.button_pressed).size()
		for index: int in range(series_boxes.size()):
			var box: CheckBox = series_boxes[index]
			var last: bool = ticked == 1 and box.button_pressed
			box.disabled = last
			box.tooltip_text = str(BookletData.SERIES.values()[index][2]) \
					+ ("\nThe language prints at least one series: tick the other one first." if last else "")
	for index: int in range(series_boxes.size()):
		var column: String = BookletData.SERIES.keys()[index]
		series_boxes[index].toggled.connect(func(pressed: bool) -> void:
			data.settings[column] = float(pressed)
			lock_last_series.call()
			_changed())
	lock_last_series.call()

	var versions_flow: HFlowContainer = _settings_row("Versions:")
	var base: CheckBox = _check_box("Base", "The booklet itself: always printed.", true)
	base.disabled = true
	versions_flow.add_child(base)
	for column: String in BookletData.VERSIONS:
		var box: CheckBox = _check_box(BookletData.VERSIONS[column][0], BookletData.VERSIONS[column][1], data.prints_version(column))
		box.toggled.connect(func(pressed: bool) -> void:
			data.settings[column] = float(pressed)
			_changed())
		versions_flow.add_child(box)
	_editor.add_child(_label("Script: everything in script, with the capitals; the sentence fonts below do not apply to it. Cursive: titles, sentences and writing pages in cursive too, without capitals. The base booklet is always printed, and each version ticked besides it, in every series."))


## A row of the language settings: a label, then a flow of controls the caller
## fills, which wraps rather than widen the form.
func _settings_row(text: String) -> HFlowContainer:
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 30)
	_editor.add_child(row)
	var label: Label = _label(text, TEXT_SIZE, false)
	label.custom_minimum_size.x = 220
	# Level with the first line of controls when the flow wraps.
	label.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	row.add_child(label)
	var flow: HFlowContainer = HFlowContainer.new()
	flow.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	flow.add_theme_constant_override("h_separation", 30)
	row.add_child(flow)
	return flow


func _check_box(text: String, tooltip: String, pressed: bool) -> CheckBox:
	var box: CheckBox = CheckBox.new()
	box.text = text
	box.tooltip_text = tooltip
	box.add_theme_font_size_override("font_size", TEXT_SIZE)
	box.button_pressed = pressed
	return box


## The language's share in capitals, "N in M", and Apply, which draws them.
## The share is stored as N / M; changing it draws nothing until Apply.
func _show_capitals() -> void:
	_heading("Capitals")
	_editor.add_child(_label("The share of syllables, words and sentences the booklets print in CAPITALS. Above 0, each entry of the Syllable, Word and Sentence Lists has a CAPS box. Changing the share changes no box: Apply draws them again at random at this share, which replaces every box ticked or unticked by hand, and is written at once. At 0 in 1 nothing is printed in capitals and the boxes are hidden."))
	var fraction: Vector2i = BookletData.capitals_fraction(data.settings.get(BookletData.CAPITALS_COLUMN, 0.0))
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 30)
	_editor.add_child(row)
	row.add_child(_label("Capitals:", TEXT_SIZE, false))
	var count: SpinBox = _spin_box(fraction.x, 0, fraction.y, false, func(_value: float) -> void: pass)
	row.add_child(count)
	row.add_child(_label("in", TEXT_SIZE, false))
	var in_count: SpinBox = _spin_box(fraction.y, 1, BookletData.CAPITALS_MAX_IN, false, func(_value: float) -> void: pass)
	row.add_child(in_count)
	var store: Callable = func(_value: float) -> void:
		count.max_value = in_count.value
		data.settings[BookletData.CAPITALS_COLUMN] = count.value / in_count.value
		_changed()
	count.value_changed.connect(store)
	in_count.value_changed.connect(store)
	row.add_child(_button("Apply", func() -> void: _confirm_apply_capitals(int(count.value), int(in_count.value))))


func _confirm_apply_capitals(count: int, in_count: int) -> void:
	var dialog: ConfirmationDialog = ConfirmationDialog.new()
	dialog.title = "Draw the capitals again?"
	if count == 0:
		dialog.dialog_text = "No syllable, word or sentence will be in capitals: every CAPS box is unticked, those ticked by hand included. This is written at once. Continue?"
	else:
		dialog.dialog_text = "%d in %d of the syllables, words and sentences are drawn at random to be printed in capitals. This replaces every CAPS box ticked or unticked by hand, and is written at once. Continue?" % [count, in_count]
	dialog.ok_button_text = "Apply"
	dialog.confirmed.connect(func() -> void: _apply_capitals(float(count) / in_count))
	add_child(dialog)
	dialog.popup_centered()


func _apply_capitals(share: float) -> void:
	var error: String = BookletData.apply_capitals(Database.db, share)
	if not error.is_empty():
		_status.text = error
		return
	data.settings[BookletData.CAPITALS_COLUMN] = share
	var parts: PackedStringArray = []
	var counts: Dictionary[String, Array] = BookletData.capitals_counts(Database.db)
	for table: String in counts:
		parts.append("%d of %d %s" % [counts[table][0], counts[table][1], table.to_lower()])
	_status.text = "Capitals drawn and written: %s.%s" % [", ".join(parts), " Save keeps the screen's other changes." if _dirty else ""]


func _show_chapter(chapter: BookletData.Chapter) -> void:
	_chapter = chapter
	_preview.show_chapter(chapter)
	_update_chapter_buttons()
	_clear_editor()
	if BookletData.is_forced(chapter):
		_editor.add_child(_label("Lesson %d" % chapter.lesson_nb, 60))
		_editor.add_child(_label("The lesson's chapter: every lesson has one, always printed. It goes only with its lesson, in the Lesson List."))
	else:
		_editor.add_child(_label("Lesson %d, optional chapter %d" % [chapter.lesson_nb, chapter.position], 60))
		_editor.add_child(_label("Printed after the lesson's chapter, before the next lesson's. Delete it if it is not wanted."))

	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 30)
	_editor.add_child(row)
	row.add_child(_label("Booklet", TEXT_SIZE, false))
	row.add_child(_spin_box(chapter.booklet, 1, 99, false, func(value: float) -> void:
		chapter.booklet = int(value)
		_changed()
		_fill_chapter_list()))
	var grey: CheckBox = CheckBox.new()
	grey.text = "Silent letters in grey"
	grey.add_theme_font_size_override("font_size", TEXT_SIZE)
	grey.button_pressed = chapter.grey_silent
	grey.toggled.connect(func(pressed: bool) -> void:
		chapter.grey_silent = pressed
		_changed())
	row.add_child(grey)

	_heading("Title")
	_editor.add_child(_label("Printed in script, and in cursive beside it in the cursive series. One line per line of the title; empty for no title."))
	var title_edit: TextEdit = _text_edit(chapter.title, 150, func(text: String) -> void:
		chapter.title = text.strip_edges()
		_changed()
		_fill_chapter_list())
	_editor.add_child(title_edit)
	_editor.add_child(_button("Title from the chapter's GPs", func() -> void:
		title_edit.text = data.title_for(chapter.gp_ids)
		title_edit.text_changed.emit()))

	_heading("What the chapter teaches")
	_editor.add_child(_label("Its automatic syllables and words contain at least one of these GPs."))
	_editor.add_child(_gp_checkboxes(chapter))
	_editor.add_child(_label("Teacher's booklet picture: the Look & Learn image of one of its GPs, or one of the pack's own pictures (Language settings > Booklet images), for a sound that has no image of its own."))
	_add_image_picker(chapter)

	_heading("Own settings")
	_editor.add_child(_label("Ticked: this chapter's own value. Unticked: the language's."))
	# Two columns, the language's value under each name: a third column made
	# the form too wide to leave the preview any room beside it.
	var grid: GridContainer = GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 30)
	_editor.add_child(grid)
	for column: String in BookletData.SETTINGS:
		_add_override_row(grid, chapter, column)

	_heading("Syllables")
	_editor.add_child(_label("Picked from the Syllable List, in order. The chapter prints \"Syllables printed\" of them: past that number the last ones are left out; short of it, the rest is chosen from the syllables the lesson can read that hold one of its GPs, booklet-only ones first, then in the pack's order, repeated if there are still too few."))
	_add_picker(chapter, BookletData.Part.SYLLABLES)
	_heading("Words")
	_editor.add_child(_label("Picked from the Word List, in order, and printed as the box says: add an article or a capital there (\"la Lune\" for \"lune\"), as long as the word stays. \"Words printed\" works as for syllables."))
	_add_picker(chapter, BookletData.Part.WORDS)
	_heading("Sentences")
	_editor.add_child(_label("Picked from the Sentence List, in order, each after a new paragraph, a new line, or on the same line as the one before (%s is a line break inside a sentence). Alternating: script and cursive take turns, paragraph by paragraph. \"Sentence pages\": -1 prints none, 0 only what fits on the chapter page, 1 or more that many pages more. Nothing picked: as many sentences as fit are chosen, each whole and a paragraph of its own, from those the lesson can read, the ones holding the chapter's GPs first, booklet-only ones first, then in the pack's order." % BookletData.LINE_BREAK))
	_add_sentence_picker(chapter)
	_heading("Penguin tables")
	_editor.add_child(_label("Rows of two cells, each a grapheme, syllable, word or sentence picked from the pack, and printed as its box says as long as it still holds it. A pick goes into the right cell of the last row when the box below is ticked, which it is after a left cell: untick it for a row of one cell. A bold row begins a new table."))
	_add_pack_picker(chapter, BookletData.Part.TABLES)
	_heading("Writing page")
	_editor.add_child(_label("Models picked from the pack, in order: a grapheme, a syllable, a word or a sentence, printed as its box says as long as it still holds it (\"un vélo\" for \"vélo\"). None: no writing page."))
	_add_pack_picker(chapter, BookletData.Part.WRITING)
	_heading("Fluency test")
	_editor.add_child(_label("Items picked from the pack, in order, printed as their box says as long as they still hold them; each should have been printed in an earlier chapter. None: no fluency test."))
	_add_pack_picker(chapter, BookletData.Part.FLUENCY)
	_heading("Stories")
	_editor.add_child(_label("Free text, paragraphs separated by an empty line. Words not studied yet are pointed out below."))
	for story: Dictionary in chapter.stories:
		_add_story_editor(chapter, story)
	_editor.add_child(_button("Add a story", func() -> void:
		chapter.stories.append({title = "", text = ""})
		_changed()
		_show_chapter(chapter)))

	_heading("To check")
	_problems_label = _label("")
	_problems_label.add_theme_color_override("font_color", WARNING_COLOR)
	_editor.add_child(_problems_label)
	_show_problems()


func _gp_checkboxes(chapter: BookletData.Chapter) -> HFlowContainer:
	var flow: HFlowContainer = HFlowContainer.new()
	var shown: Array[int] = data.lesson_gp_ids(chapter.lesson_id)
	for gp_id: int in chapter.gp_ids:
		if not gp_id in shown:
			shown.append(gp_id)
	for gp_id: int in shown:
		var check_box: CheckBox = CheckBox.new()
		check_box.text = data.gp_name(gp_id)
		check_box.add_theme_font_size_override("font_size", TEXT_SIZE)
		check_box.button_pressed = gp_id in chapter.gp_ids
		check_box.toggled.connect(func(pressed: bool) -> void:
			if pressed and not gp_id in chapter.gp_ids:
				chapter.gp_ids.append(gp_id)
			elif not pressed:
				chapter.gp_ids.erase(gp_id)
			_changed())
		flow.add_child(check_box)
	# A GP an earlier lesson taught, for a chapter such as "ui", whose u-8 is one
	# of lesson 7's exceptions.
	var earlier: OptionButton = _option_button()
	earlier.size_flags_horizontal = Control.SIZE_FILL
	earlier.custom_minimum_size.x = 700
	earlier.add_item("Add a GP of an earlier lesson…", -1)
	for gp_id: int in data.gps:
		var lesson: int = data.gps[gp_id].lesson
		if lesson >= 1 and lesson < chapter.lesson_nb and not gp_id in shown:
			earlier.add_item("%s (lesson %d)" % [data.gp_name(gp_id), lesson], gp_id)
	earlier.item_selected.connect(func(index: int) -> void:
		var gp_id: int = earlier.get_item_id(index)
		if gp_id >= 0:
			chapter.gp_ids.append(gp_id)
			_changed()
			_show_chapter(chapter))
	flow.add_child(earlier)
	return flow


## The chapter's picture in the teacher's booklet: none, the Look & Learn image
## of a GP, or one of the pack's own pictures. One list for both, so choosing one
## clears the other and a chapter never names two (rule 8); below it, the
## picture in use.
func _add_image_picker(chapter: BookletData.Chapter) -> void:
	var picker: OptionButton = _option_button()
	picker.add_item("No teacher page")
	picker.set_item_metadata(0, {})
	var candidates: Array[int] = chapter.gp_ids.duplicate()
	if chapter.image_gp_id >= 0 and not chapter.image_gp_id in candidates:
		candidates.append(chapter.image_gp_id)
	var selected: int = 0
	for gp_id: int in candidates:
		var name: String = "Look & Learn image of " + data.gp_name(gp_id)
		if not data.has_image(gp_id):
			name += " (missing from the pack)"
		picker.add_item(name)
		picker.set_item_metadata(picker.item_count - 1, {gp = gp_id})
		if chapter.image == null and gp_id == chapter.image_gp_id:
			selected = picker.item_count - 1
	for image: BookletData.BookletImage in data.images:
		picker.add_item("Booklet image \"%s\" (%s/%s)" % [image.name, BookletData.IMAGES_FOLDER, image.file])
		picker.set_item_metadata(picker.item_count - 1, {image = image})
		if image == chapter.image:
			selected = picker.item_count - 1
	picker.select(selected)
	_editor.add_child(picker)
	var in_use: HBoxContainer = HBoxContainer.new()
	in_use.add_theme_constant_override("separation", 20)
	_editor.add_child(in_use)
	_show_picture_in_use(chapter, in_use)
	picker.item_selected.connect(func(index: int) -> void:
		var choice: Dictionary = picker.get_item_metadata(index)
		chapter.image_gp_id = int(choice.get("gp", -1))
		chapter.image = choice.get("image", null)
		_changed()
		_show_picture_in_use(chapter, in_use))


## What the teacher's booklet shows before a chapter, with its thumbnail.
func _show_picture_in_use(chapter: BookletData.Chapter, row: HBoxContainer) -> void:
	_clear_children(row)
	var path: String = ""
	var text: String = "No picture: this chapter has no page in the teacher's booklet."
	if chapter.image != null:
		path = BookletData.image_path(chapter.image)
		text = "Shows the booklet image \"%s\", %s/%s." % [chapter.image.name, BookletData.IMAGES_FOLDER, chapter.image.file]
	elif chapter.image_gp_id >= 0:
		path = data.gp_image_path(chapter.image_gp_id)
		text = "Shows the Look & Learn image of %s." % data.gp_name(chapter.image_gp_id)
		if path.is_empty():
			text += " The pack has no such image: nothing is printed."
	if data.images.is_empty():
		text += " The pack has no picture of its own: add one in Language settings > Booklet images."
	if not path.is_empty():
		row.add_child(_thumbnail(path))
	var label: Label = _label(text)
	# Wrapped beside the thumbnail, so given the rest of the row.
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(label)


func _add_override_row(grid: GridContainer, chapter: BookletData.Chapter, column: String) -> void:
	var own: CheckBox = CheckBox.new()
	own.text = BookletData.SETTINGS[column][0]
	own.add_theme_font_size_override("font_size", TEXT_SIZE)
	own.button_pressed = chapter.overrides.has(column)
	var name_cell: VBoxContainer = VBoxContainer.new()
	name_cell.add_theme_constant_override("separation", 0)
	name_cell.add_child(own)
	var language: Label = _label("language: " + _setting_text(column, data.settings.get(column, 0.0)), 28, false)
	language.modulate = Color(1.0, 1.0, 1.0, 0.7)
	name_cell.add_child(language)
	grid.add_child(name_cell)
	var control: Control = _setting_control(column, data.value_of(chapter, column), func(value: float) -> void:
		chapter.overrides[column] = value
		own.set_pressed_no_signal(true)
		_changed())
	control.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	grid.add_child(control)
	# Ticked again, the chapter's value is what the control shows, not the
	# language's, which value_of() returns once the override is gone.
	own.toggled.connect(func(pressed: bool) -> void:
		if pressed:
			chapter.overrides[column] = _control_value(control)
		else:
			chapter.overrides.erase(column)
		_changed())


func _control_value(control: Control) -> float:
	if control is SpinBox:
		return (control as SpinBox).value
	var option: OptionButton = control as OptionButton
	return float(option.get_item_id(option.selected))


func _add_story_editor(chapter: BookletData.Chapter, story: Dictionary) -> void:
	var row: HBoxContainer = HBoxContainer.new()
	_editor.add_child(row)
	var title: LineEdit = LineEdit.new()
	title.text = story.title
	title.placeholder_text = "Title"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.add_theme_font_size_override("font_size", TEXT_SIZE)
	title.text_changed.connect(func(text: String) -> void:
		story.title = text.strip_edges()
		_changed())
	row.add_child(title)
	row.add_child(_button("Delete story", func() -> void:
		chapter.stories.erase(story)
		_changed()
		_show_chapter(chapter)))
	_editor.add_child(_text_edit(story.text, 300, func(text: String) -> void:
		story.text = text.strip_edges()
		_changed()))


func _show_problems() -> void:
	if _chapter == null or _problems_label == null:
		return
	var found: PackedStringArray = data.save_errors()
	found.append_array(data.problems(_chapter))
	# A count changed under "Own settings" changes the warnings too.
	for part: int in _count_warnings:
		_show_count_warning(_chapter, part)
	_problems_label.text = "\n".join(found) if not found.is_empty() else "Nothing to check."

#endregion

#region Fonts

## The Fonts part of the language settings: the fonts added to the language, and
## which of them replaces each default one, each with a preview of the pack's
## text in it and the characters it lacks.
func _show_fonts() -> void:
	_heading("Fonts")
	_editor.add_child(_label("The booklets print with Mulish (script) and Marelle (cursive). Another font can replace any of the four below, everywhere in this language's booklets: put it in Kalulu-Languages' fonts folder first, with its license in fonts/LICENSE.md, then add it here and choose what it replaces."))
	if _fonts_folder().is_empty():
		_editor.add_child(_warning_label("No preview: open this language from its language.db in a Kalulu-Languages checkout, and the Prof Tool finds the fonts folder beside it."))

	_font_options.clear()
	for font: BookletData.BookletFont in data.fonts:
		var row: HBoxContainer = HBoxContainer.new()
		row.add_theme_constant_override("separation", 20)
		_editor.add_child(row)
		var font_name: LineEdit = LineEdit.new()
		font_name.text = font.name
		font_name.custom_minimum_size.x = 600
		font_name.add_theme_font_size_override("font_size", TEXT_SIZE)
		font_name.text_changed.connect(func(text: String) -> void:
			font.name = text.strip_edges()
			for option: OptionButton in _font_options:
				option.set_item_text(option.get_item_index(data.fonts.find(font) + 1), font.name)
			_changed())
		row.add_child(font_name)
		var file: Label = _label("fonts/" + font.file, TEXT_SIZE, false)
		file.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		file.clip_text = true
		row.add_child(file)
		row.add_child(_button("Remove", func() -> void:
			data.remove_font(font)
			_changed()
			_show_settings()))
	_editor.add_child(_button("Add custom font...", _on_add_font_pressed))

	for column: String in BookletData.FONT_ROLES:
		var role: Array = BookletData.FONT_ROLES[column]
		var row: HBoxContainer = HBoxContainer.new()
		row.add_theme_constant_override("separation", 30)
		_editor.add_child(row)
		var role_label: Label = _label(role[0], TEXT_SIZE, false)
		role_label.custom_minimum_size.x = 300
		row.add_child(role_label)
		var option: OptionButton = _option_button()
		option.add_item("Default: " + str(role[1]), 0)
		for index: int in range(data.fonts.size()):
			option.add_item(data.fonts[index].name, index + 1)
		var chosen: BookletData.BookletFont = data.font_choices.get(column, null)
		option.select(0 if chosen == null else data.fonts.find(chosen) + 1)
		row.add_child(option)
		_font_options.append(option)
		var preview: Label = _label("")
		var missing: Label = _warning_label("")
		_editor.add_child(preview)
		_editor.add_child(missing)
		_show_font_preview(column, preview, missing)
		option.item_selected.connect(func(index: int) -> void:
			var id: int = option.get_item_id(index)
			if id == 0:
				data.font_choices.erase(column)
			else:
				data.font_choices[column] = data.fonts[id - 1]
			_changed()
			_show_font_preview(column, preview, missing))


## Shows the pack's text in the font a role prints with, and the characters of
## the pack it lacks, which the booklets could not print.
func _show_font_preview(column: String, preview: Label, missing: Label) -> void:
	var chosen: BookletData.BookletFont = data.font_choices.get(column, null)
	var file: String = BookletData.FONT_ROLES[column][2] if chosen == null else chosen.file
	missing.text = ""
	var folder: String = _fonts_folder()
	if folder.is_empty():
		preview.visible = false
		return
	var font: FontFile = _load_font(folder.path_join(file))
	preview.visible = true
	if font == null:
		preview.remove_theme_font_override("font")
		preview.text = "fonts/%s cannot be read here: it is not in %s, or it is not a font." % [file, folder]
		preview.add_theme_color_override("font_color", WARNING_COLOR)
		return
	preview.remove_theme_color_override("font_color")
	preview.add_theme_font_override("font", font)
	preview.add_theme_font_size_override("font_size", HEADING_SIZE)
	var characters: PackedStringArray = data.pack_characters()
	# Spaced, so that the line wraps: unbroken, it would widen the whole form.
	preview.text = _font_sample() + "\n" + " ".join(characters)
	var lacking: PackedStringArray = []
	for character: String in characters:
		if _lacks(font, character):
			lacking.append(character)
	if not lacking.is_empty():
		missing.text = "This font has no %s: the booklets cannot print %s." % [
				" ".join(lacking), "it" if lacking.size() == 1 else "them"]
	if column == "CursiveFontID" and not data.prints_series("CursiveSeries"):
		missing.text = ("%s\n" % missing.text if not missing.text.is_empty() else "") + "Not printed: this language prints no cursive series (see Series above)."


## A sentence of the pack, the first one the booklets could start with.
func _font_sample() -> String:
	var first: int = -1
	for sentence_id: int in data.sentences:
		if first < 0 or sentence_id < first:
			first = sentence_id
	return str(data.sentences[first].text).replace("\n", " ") if first >= 0 else ""


## Whether a font cannot print a character. Shaped rather than looked up: a
## shaping engine, the generator's included, prints a letter the font has no
## glyph for from its parts when it has those ("á" as "a" and a combining acute,
## which is how Marelle prints Spanish), so only a glyph no font gives is lacking.
func _lacks(font: FontFile, character: String) -> bool:
	var text_server: TextServer = TextServerManager.get_primary_interface()
	var shaped: RID = text_server.create_shaped_text()
	text_server.shaped_text_add_string(shaped, character, font.get_rids(), TEXT_SIZE)
	var lacking: bool = false
	for glyph: Dictionary in text_server.shaped_text_get_glyphs(shaped):
		if not (glyph.font_rid as RID).is_valid():
			lacking = true
	text_server.free_rid(shaped)
	return lacking


## A font for the previews, without the system's fonts behind it: a character it
## lacks shows as a box, as it would be missing on paper.
func _load_font(path: String) -> FontFile:
	if not _loaded_fonts.has(path):
		var font: FontFile = null
		if FileAccess.file_exists(path):
			font = FontFile.new()
			if font.load_dynamic_font(path) != OK:
				font = null
			else:
				font.allow_system_fallback = false
		_loaded_fonts[path] = font
	return _loaded_fonts[path]


## The fonts folder of the Kalulu-Languages checkout this language was opened
## from, or "" when it was not opened from one.
func _fonts_folder() -> String:
	var pack_folder: String = ProfToolSave.load_or_create().pack_folders.get(Database.language, "")
	if pack_folder.is_empty():
		return ""
	var checkout: String = pack_folder.get_base_dir()
	if not FileAccess.file_exists(checkout.path_join("SCHEMA.md")) or not DirAccess.dir_exists_absolute(checkout.path_join("fonts")):
		return ""
	return checkout.path_join("fonts")


func _on_add_font_pressed() -> void:
	if _font_dialog == null:
		_font_dialog = FileDialog.new()
		_font_dialog.title = "Add a custom font"
		_font_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
		_font_dialog.access = FileDialog.ACCESS_FILESYSTEM
		_font_dialog.filters = PackedStringArray(["*.ttf, *.otf ; TrueType or OpenType fonts"])
		_font_dialog.size = Vector2i(1500, 1000)
		_font_dialog.file_selected.connect(_on_font_file_selected)
		add_child(_font_dialog)
	var folder: String = _fonts_folder()
	if not folder.is_empty():
		_font_dialog.current_dir = folder
	_font_dialog.popup_centered()


func _on_font_file_selected(path: String) -> void:
	var font: FontFile = FontFile.new()
	if font.load_dynamic_font(path) != OK:
		_status.text = "Not added: %s is not a font this Prof Tool can read." % path.get_file()
		return
	var display_name: String = ("%s %s" % [font.get_font_name(), font.get_font_style_name()]).strip_edges()
	var result: Dictionary = data.add_font(path, display_name)
	if result.font == null:
		_status.text = "Not added: " + str(result.error)
		return
	_changed()
	_show_settings()

#endregion

#region Booklet images

## The Booklet images part of the language settings: the pack's own pictures,
## each a file of its booklet_images/ folder, that a chapter can show in the
## teacher's booklet instead of a Look & Learn image.
func _show_images() -> void:
	_heading("Booklet images")
	_editor.add_child(_label("Pictures of the pack's own, for a chapter whose sound has no Look & Learn image (the French \"ui\" shows a well). Each is a PNG or JPEG file of the pack's %s folder; a chapter shows one when it is chosen as its teacher's booklet picture. Add copies the file you pick into that folder at once; Save copies the folder into the pack with the rest." % BookletData.IMAGES_FOLDER))
	_editor.add_child(_label("Where each picture comes from and under what licence goes in %s/%s, beside it: the language packs are public. Write it in the Prof Tool's copy (the button below opens it), since saving the pack copies that one over the pack's." % [BookletData.IMAGES_FOLDER, BookletData.IMAGES_LICENSE]))

	for image: BookletData.BookletImage in data.images:
		var row: HBoxContainer = HBoxContainer.new()
		row.add_theme_constant_override("separation", 20)
		_editor.add_child(row)
		row.add_child(_thumbnail(BookletData.image_path(image)))
		var image_name: LineEdit = LineEdit.new()
		image_name.text = image.name
		image_name.custom_minimum_size.x = 500
		image_name.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		image_name.add_theme_font_size_override("font_size", TEXT_SIZE)
		image_name.text_changed.connect(func(text: String) -> void:
			image.name = text.strip_edges()
			_changed())
		row.add_child(image_name)
		var file: Label = _label("%s/%s" % [BookletData.IMAGES_FOLDER, image.file], TEXT_SIZE, false)
		file.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		# The path shrinks to the room the row leaves it; clipped only past the floor.
		file.clip_text = true
		_fit(file, 20)
		row.add_child(file)
		var remove: Button = _button("Remove", func() -> void:
			data.remove_image(image)
			_changed()
			_show_settings())
		remove.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(remove)
		var notes: PackedStringArray = []
		var showing: Array[BookletData.Chapter] = data.chapters_showing(image)
		if showing.is_empty():
			notes.append("No chapter shows it.")
		else:
			notes.append("Shown by %s." % ", ".join(PackedStringArray(showing.map(
					func(chapter: BookletData.Chapter) -> String: return data.chapter_name(chapter)))))
		_editor.add_child(_label("    " + " ".join(notes)))
		if not FileAccess.file_exists(BookletData.image_path(image)):
			_editor.add_child(_warning_label("    %s/%s is missing from the pack: Save refuses it." % [BookletData.IMAGES_FOLDER, image.file]))
		elif not BookletData.image_has_license(image):
			_editor.add_child(_warning_label("    %s/%s does not list `%s`: say where it comes from and its licence there." % [
					BookletData.IMAGES_FOLDER, BookletData.IMAGES_LICENSE, image.file.get_file()]))

	var buttons: HBoxContainer = HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 20)
	_editor.add_child(buttons)
	buttons.add_child(_button("Add image...", _on_add_image_pressed))
	buttons.add_child(_button("Open %s/%s" % [BookletData.IMAGES_FOLDER, BookletData.IMAGES_LICENSE], _on_open_image_license_pressed))
	_editor.add_child(_label("Remove takes a picture off this list, and the chapters showing it lose their picture. Its file stays in %s, here and in the pack: nothing deletes files from a pack. Delete it from the Kalulu-Languages checkout by hand, with its line in %s, if no chapter needs it any more." % [BookletData.IMAGES_FOLDER, BookletData.IMAGES_LICENSE]))


## A picture shown small, keeping its proportions; an empty square when the
## file cannot be read.
func _thumbnail(path: String) -> TextureRect:
	if not _thumbnails.has(path):
		var texture: Texture2D = null
		var image: Image = BookletData.load_picture(path) if FileAccess.file_exists(path) else null
		if image != null:
			texture = ImageTexture.create_from_image(image)
		_thumbnails[path] = texture
	var rect: TextureRect = TextureRect.new()
	rect.texture = _thumbnails[path]
	rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	rect.custom_minimum_size = Vector2(THUMBNAIL_SIZE, THUMBNAIL_SIZE)
	return rect


func _on_add_image_pressed() -> void:
	if _image_dialog == null:
		_image_dialog = FileDialog.new()
		_image_dialog.title = "Add a booklet image"
		_image_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
		_image_dialog.access = FileDialog.ACCESS_FILESYSTEM
		_image_dialog.filters = PackedStringArray(["*.png, *.jpg, *.jpeg ; PNG or JPEG pictures"])
		_image_dialog.size = Vector2i(1500, 1000)
		_image_dialog.file_selected.connect(_on_image_file_selected)
		add_child(_image_dialog)
	_image_dialog.popup_centered()


func _on_image_file_selected(path: String) -> void:
	var result: Dictionary = data.add_image(path)
	if result.image == null:
		_status.text = "Not added: " + str(result.error)
		return
	_changed()
	_show_settings()
	_status.text = "%s is in the pack's %s folder now; Save to list it. Then say where it comes from in %s." % [
			path.get_file(), BookletData.IMAGES_FOLDER, BookletData.IMAGES_LICENSE]


## Opens the local copy's booklet_images/LICENSE.md, the one Save copies into the
## pack; its folder when the pack has none yet.
func _on_open_image_license_pressed() -> void:
	var folder: String = ProjectSettings.globalize_path(BookletData.images_folder())
	var record: String = folder.path_join(BookletData.IMAGES_LICENSE)
	if FileAccess.file_exists(record):
		OS.shell_open(record)
	elif DirAccess.dir_exists_absolute(folder):
		_status.text = "This pack has no %s yet: create it in the folder just opened." % BookletData.IMAGES_LICENSE
		OS.shell_show_in_file_manager(folder)
	else:
		_status.text = "This pack has no %s folder yet: add a picture first." % BookletData.IMAGES_FOLDER

#endregion

#region Picking from the pack

## A search box over one of the pack's lists: typing lists the matches below it,
## and clicking one, or Enter for the first, picks it. matches(query) returns
## [label, value, available] arrays; one not available is shown in orange.
func _search_box(placeholder: String, matches: Callable, on_pick: Callable) -> VBoxContainer:
	var box: VBoxContainer = VBoxContainer.new()
	var search: LineEdit = LineEdit.new()
	search.placeholder_text = placeholder
	search.add_theme_font_size_override("font_size", TEXT_SIZE)
	box.add_child(search)
	var results: ItemList = ItemList.new()
	results.custom_minimum_size.y = 320
	results.add_theme_font_size_override("font_size", TEXT_SIZE)
	results.visible = false
	box.add_child(results)
	search.text_changed.connect(func(query: String) -> void:
		results.clear()
		if not query.strip_edges().is_empty():
			for found: Array in matches.call(query.strip_edges()):
				var index: int = results.add_item(found[0])
				results.set_item_metadata(index, found[1])
				if not found[2]:
					results.set_item_custom_fg_color(index, WARNING_COLOR)
		results.visible = results.item_count > 0)
	results.item_selected.connect(func(index: int) -> void:
		on_pick.call(results.get_item_metadata(index))
		results.deselect_all())
	search.text_submitted.connect(func(_text: String) -> void:
		if results.item_count > 0:
			on_pick.call(results.get_item_metadata(0)))
	return box


## The syllables or words matching a query: those the chapter can print first,
## then those starting with it, then the shortest.
func _item_matches(query: String, chapter: BookletData.Chapter, part: int) -> Array[Array]:
	var wanted: String = query.to_lower()
	var ranked: Array[Array] = []
	var list: Array[Dictionary] = data.syllable_list if part == BookletData.Part.SYLLABLES else data.word_list
	for index: int in range(list.size()):
		var item: Dictionary = list[index]
		var lowered: String = str(item.text).to_lower()
		if not wanted in lowered:
			continue
		var notes: PackedStringArray = _readability_notes(int(item.lesson), chapter)
		if item.exception:
			notes.append("exception")
		if item.booklet_only:
			notes.append("booklet only")
		var available: bool = notes.is_empty() or notes == PackedStringArray(["booklet only"])
		var label: String = item.text if notes.is_empty() else "%s   (%s)" % [item.text, ", ".join(notes)]
		ranked.append([[int(not available), int(not lowered.begins_with(wanted)), lowered.length(), index], label, item.text, available])
	ranked.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	var found: Array[Array] = []
	for entry: Array in ranked.slice(0, MATCHES_SHOWN):
		found.append(entry.slice(1))
	return found


func _readability_notes(lesson: int, chapter: BookletData.Chapter) -> PackedStringArray:
	if lesson < 0:
		return PackedStringArray(["never readable"])
	if lesson > chapter.lesson_nb:
		return PackedStringArray(["readable from lesson %d" % lesson])
	return PackedStringArray()


func _add_picker(chapter: BookletData.Chapter, part: int) -> void:
	var warning: Label = _label("")
	warning.add_theme_color_override("font_color", WARNING_COLOR)
	_count_warnings[part] = warning
	_editor.add_child(warning)
	var info: Label = _label("")
	_repeat_infos[part] = info
	_editor.add_child(info)
	var rows: VBoxContainer = VBoxContainer.new()
	_editor.add_child(rows)
	_fill_entry_rows(rows, chapter, part)
	var placeholder: String = "Search the %s List to add…" % ("Syllable" if part == BookletData.Part.SYLLABLES else "Word")
	_editor.add_child(_search_box(placeholder, _item_matches.bind(chapter, part), func(text: String) -> void:
		var entry: Dictionary = {text = text, text2 = "", header = false}
		if part == BookletData.Part.WORDS:
			# What the printed text must keep holding; a list word that is cut
			# into several (an apostrophe) is not checked.
			var pieces: PackedStringArray = BookletData.words_of(text, data.word_ids)
			entry.base = pieces[0] if pieces.size() == 1 else ""
		chapter.get_entries(part).append(entry)
		_changed()
		_fill_entry_rows(rows, chapter, part)))
	_show_count_warning(chapter, part)


func _fill_entry_rows(rows: VBoxContainer, chapter: BookletData.Chapter, part: int) -> void:
	_clear_children(rows)
	var entries: Array = chapter.get_entries(part)
	for index: int in range(entries.size()):
		var entry: Dictionary = entries[index]
		var row: HBoxContainer = HBoxContainer.new()
		row.add_theme_constant_override("separation", 20)
		rows.add_child(row)
		row.add_child(_label("%d." % (index + 1), TEXT_SIZE, false))
		var list_lesson: int = -1
		if part == BookletData.Part.WORDS:
			var edit: LineEdit = LineEdit.new()
			edit.text = entry.text
			edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			edit.add_theme_font_size_override("font_size", TEXT_SIZE)
			row.add_child(edit)
			var problem: Label = _label(BookletData.word_entry_problem(entry))
			problem.add_theme_color_override("font_color", WARNING_COLOR)
			problem.visible = not problem.text.is_empty()
			edit.text_changed.connect(func(text: String) -> void:
				entry.text = text.strip_edges()
				problem.text = BookletData.word_entry_problem(entry)
				problem.visible = not problem.text.is_empty()
				_changed())
			list_lesson = data.word_lessons.get(str(entry.get("base", "")), -1)
			var base: String = entry.get("base", "")
			row.add_child(_label("from \"%s\"" % base if not base.is_empty() else "in no list", TEXT_SIZE, false))
			rows.add_child(problem)
		else:
			var text: Label = _label(entry.text, TEXT_SIZE, false)
			text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			row.add_child(text)
			list_lesson = data.syllable_lessons.get(str(entry.text).to_lower(), -1)
		var notes: Label = _label(", ".join(_readability_notes(list_lesson, chapter)), TEXT_SIZE, false)
		notes.add_theme_color_override("font_color", WARNING_COLOR)
		row.add_child(notes)
		row.add_child(_button("Up", _move_entry.bind(rows, chapter, part, index, -1)))
		row.add_child(_button("Down", _move_entry.bind(rows, chapter, part, index, 1)))
		row.add_child(_button("Remove", func() -> void:
			entries.remove_at(index)
			_changed()
			_fill_entry_rows(rows, chapter, part)))
	_show_count_warning(chapter, part)


func _move_entry(rows: VBoxContainer, chapter: BookletData.Chapter, part: int, index: int, direction: int) -> void:
	var entries: Array = chapter.get_entries(part)
	var target: int = index + direction
	if target < 0 or target >= entries.size():
		return
	var moved: Variant = entries[index]
	entries[index] = entries[target]
	entries[target] = moved
	_changed()
	_fill_entry_rows(rows, chapter, part)


## The warning sign above a chapter's syllables or words when the picks are not
## the count printed, nothing when they are or when nothing is picked; and the
## information that one is picked more than once.
func _show_count_warning(chapter: BookletData.Chapter, part: int) -> void:
	if not _count_warnings.has(part):
		return
	var warning: String = data.count_warning(chapter, part)
	_count_warnings[part].text = "⚠ " + warning if not warning.is_empty() else ""
	_count_warnings[part].visible = not warning.is_empty()
	var info: String = data.repeat_info(chapter, part)
	_repeat_infos[part].text = "ℹ " + info if not info.is_empty() else ""
	_repeat_infos[part].visible = not info.is_empty()


## The pack's graphemes, syllables, words and sentences matching a query, for
## the writing page, the tables and the fluency test: those the chapter can
## print first, then those starting with it, graphemes before syllables, words
## and sentences, then the shortest. A value is [text, kind].
func _pack_matches(query: String, chapter: BookletData.Chapter) -> Array[Array]:
	var wanted: String = query.to_lower()
	var kinds: PackedStringArray = ["GP", "syllable", "word", "sentence"]
	var ranked: Array[Array] = []
	for index: int in range(data.pack_items.size()):
		var item: Dictionary = data.pack_items[index]
		var lowered: String = str(item.text).to_lower()
		if not wanted in lowered:
			continue
		var notes: PackedStringArray = _readability_notes(int(item.lesson), chapter)
		if item.exception:
			notes.append("exception")
		if item.booklet_only:
			notes.append("booklet only")
		var available: bool = notes.is_empty() or notes == PackedStringArray(["booklet only"])
		var kind: String = "grapheme" if item.kind == "GP" else item.kind
		var label: String = "%s   (%s)" % [str(item.text).replace("\n", BookletData.LINE_BREAK), ", ".join(PackedStringArray([kind]) + notes)]
		ranked.append([[int(not available), int(not lowered.begins_with(wanted)), kinds.find(item.kind), lowered.length(), index],
				label, [item.text, item.kind], available])
	ranked.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	var found: Array[Array] = []
	for entry: Array in ranked.slice(0, MATCHES_SHOWN):
		found.append(entry.slice(1))
	return found


## A list of entries picked from the whole pack, for the writing page, the
## tables (rows of two cells) or the fluency test.
func _add_pack_picker(chapter: BookletData.Chapter, part: int) -> void:
	var rows: VBoxContainer = VBoxContainer.new()
	_editor.add_child(rows)
	var right_cell: CheckBox = null
	if part == BookletData.Part.TABLES:
		right_cell = CheckBox.new()
		right_cell.text = "Next pick goes into the right cell of the last row"
		right_cell.add_theme_font_size_override("font_size", TEXT_SIZE)
		var entries: Array = chapter.get_entries(part)
		right_cell.button_pressed = not entries.is_empty() and str(entries.back().text2).is_empty()
	_fill_pack_rows(rows, chapter, part)
	var kind_names: String = "graphemes, syllables, words and sentences"
	_editor.add_child(_search_box("Search the pack's %s to add…" % kind_names, _pack_matches.bind(chapter), func(value: Array) -> void:
		var entries: Array = chapter.get_entries(part)
		if right_cell != null and right_cell.button_pressed and not entries.is_empty() and str(entries.back().text2).is_empty():
			entries.back().text2 = value[0]
			entries.back().base2 = value[0]
			entries.back().kind2 = value[1]
			right_cell.button_pressed = false
		else:
			entries.append({text = value[0], text2 = "", header = false, base = value[0], kind = value[1]})
			if right_cell != null:
				right_cell.button_pressed = true
		_changed()
		_fill_pack_rows(rows, chapter, part)))
	if right_cell != null:
		_editor.add_child(right_cell)


func _fill_pack_rows(rows: VBoxContainer, chapter: BookletData.Chapter, part: int) -> void:
	_clear_children(rows)
	var entries: Array = chapter.get_entries(part)
	for index: int in range(entries.size()):
		var entry: Dictionary = entries[index]
		var row: HBoxContainer = HBoxContainer.new()
		row.add_theme_constant_override("separation", 20)
		rows.add_child(row)
		row.add_child(_label("%d." % (index + 1), TEXT_SIZE, false))
		# What each cell comes from goes on lines of their own, below the row,
		# where they can wrap: beside the boxes, a sentence widens the form.
		var origin: Label = _label("")
		var notes: Label = _warning_label("")
		var problem: Label = _warning_label("")
		var cells: Array[String] = ["text"]
		if part == BookletData.Part.TABLES:
			var bold: CheckBox = CheckBox.new()
			bold.text = "Bold"
			bold.tooltip_text = "A bold row begins a new table."
			bold.add_theme_font_size_override("font_size", TEXT_SIZE)
			bold.button_pressed = entry.header
			bold.toggled.connect(func(pressed: bool) -> void:
				entry.header = pressed
				_changed())
			row.add_child(bold)
			cells.append("text2")
		for cell: String in cells:
			var second: bool = cell == "text2"
			if second:
				row.add_child(_label("|", TEXT_SIZE, false))
			var edit: LineEdit = LineEdit.new()
			edit.text = str(entry[cell]).replace("\n", " ")
			edit.placeholder_text = "(no right cell)" if second else ""
			edit.editable = not second or not str(entry.text2).is_empty()
			edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			edit.add_theme_font_size_override("font_size", TEXT_SIZE)
			edit.text_changed.connect(func(text: String) -> void:
				entry[cell] = text.strip_edges()
				if second and entry.text2.is_empty():
					entry.erase("base2")
					entry.erase("kind2")
				_show_pack_entry_notes(entry, chapter, origin, notes, problem)
				_changed())
			row.add_child(edit)
		row.add_child(_button("Up", _move_pack_entry.bind(rows, chapter, part, index, -1)))
		row.add_child(_button("Down", _move_pack_entry.bind(rows, chapter, part, index, 1)))
		row.add_child(_button("Remove", func() -> void:
			entries.remove_at(index)
			_changed()
			_fill_pack_rows(rows, chapter, part)))
		for label: Label in [origin, notes, problem]:
			rows.add_child(label)
		_show_pack_entry_notes(entry, chapter, origin, notes, problem)


## Under a picked entry: what each cell was picked from, when it is readable,
## and why it cannot be saved.
func _show_pack_entry_notes(entry: Dictionary, chapter: BookletData.Chapter, origin: Label, notes: Label, problem: Label) -> void:
	var origins: PackedStringArray = []
	var lessons: PackedStringArray = []
	for keys: Array in [["text", "base", "kind"], ["text2", "base2", "kind2"]]:
		if str(entry.get(keys[0], "")).is_empty():
			continue
		var base: String = entry.get(keys[1], "")
		var kind: String = entry.get(keys[2], "")
		if base.is_empty():
			continue
		var name: String = "grapheme" if kind == "GP" else kind
		origins.append("from the %s \"%s\"" % [name, base.replace("\n", " ")])
		var readability: PackedStringArray = _readability_notes(_pick_lesson(base, kind), chapter)
		if not readability.is_empty():
			lessons.append("\"%s\": %s" % [base.replace("\n", " "), ", ".join(readability)])
	origin.text = "    " + "; ".join(origins) if not origins.is_empty() else ""
	origin.visible = not origins.is_empty()
	notes.text = "    " + "; ".join(lessons) if not lessons.is_empty() else ""
	notes.visible = not lessons.is_empty()
	problem.text = BookletData.picked_entry_problem(entry)
	problem.visible = not problem.text.is_empty()


## The lesson a picked item becomes readable at, -1 when never or unknown.
func _pick_lesson(base: String, kind: String) -> int:
	for item: Dictionary in data.pack_items:
		if item.kind == kind and item.text == base:
			return int(item.lesson)
	return -1


func _move_pack_entry(rows: VBoxContainer, chapter: BookletData.Chapter, part: int, index: int, direction: int) -> void:
	var entries: Array = chapter.get_entries(part)
	var target: int = index + direction
	if target < 0 or target >= entries.size():
		return
	var moved: Variant = entries[index]
	entries[index] = entries[target]
	entries[target] = moved
	_changed()
	_fill_pack_rows(rows, chapter, part)


func _add_sentence_picker(chapter: BookletData.Chapter) -> void:
	var rows: VBoxContainer = VBoxContainer.new()
	_editor.add_child(rows)
	_fill_sentence_rows(rows, chapter)
	_editor.add_child(_search_box("Search the Sentence List to add…", _sentence_matches.bind(chapter), func(value: Variant) -> void:
		var sentence_id: int = int(value) if value is int else _add_new_sentence(str(value.new))
		if sentence_id < 0:
			return
		var brk: int = BookletData.Break.NEW_PARAGRAPH
		if not chapter.sentences.is_empty():
			brk = int(chapter.sentences[-1].brk)
		chapter.sentences.append({id = sentence_id, brk = brk})
		_changed()
		_fill_sentence_rows(rows, chapter)))


## The sentences matching a query, those the chapter can read first; and, when
## none is the query itself, the offer to add it as a booklet-only sentence.
func _sentence_matches(query: String, chapter: BookletData.Chapter) -> Array[Array]:
	var wanted: String = BookletData.normalize(query)
	var ranked: Array[Array] = []
	for sentence_id: int in data.sentences:
		var sentence: Dictionary = data.sentences[sentence_id]
		var lowered: String = BookletData.normalize(sentence.text)
		if not wanted in lowered:
			continue
		var notes: PackedStringArray = _readability_notes(int(sentence.lesson), chapter)
		var available: bool = notes.is_empty()
		if sentence.booklet_only:
			notes.append("booklet only")
		var text: String = str(sentence.text).replace("\n", BookletData.LINE_BREAK)
		var label: String = text if notes.is_empty() else "%s   (%s)" % [text, ", ".join(notes)]
		ranked.append([[int(not available), int(not lowered.begins_with(wanted)), lowered.length(), sentence_id], label, sentence_id, available])
	ranked.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	var found: Array[Array] = []
	for entry: Array in ranked.slice(0, MATCHES_SHOWN):
		found.append(entry.slice(1))
	if data.find_sentence(query) < 0:
		found.append(["Add \"%s\" to the Sentence List, booklet only" % query, {new = query}, true])
	return found


## Adds a sentence to the Sentence List, booklet-only, and returns its ID; -1,
## and why in the status line, when it cannot be.
func _add_new_sentence(text: String) -> int:
	var result: Dictionary = data.add_booklet_sentence(text)
	if not str(result.error).is_empty():
		_status.text = "Not added: " + str(result.error)
		return -1
	if not (result.missing as PackedStringArray).is_empty():
		_status.text = "Not added: add these words to the Word List first: " + ", ".join(result.missing)
		return -1
	_status.text = "Added to the Sentence List, booklet only. It is written now: it stays there even if you leave without saving."
	return data.find_sentence(text)


func _fill_sentence_rows(rows: VBoxContainer, chapter: BookletData.Chapter) -> void:
	_clear_children(rows)
	for index: int in range(chapter.sentences.size()):
		var item: Dictionary = chapter.sentences[index]
		var row: HBoxContainer = HBoxContainer.new()
		row.add_theme_constant_override("separation", 20)
		rows.add_child(row)
		var brk: OptionButton = _option_button()
		brk.size_flags_horizontal = Control.SIZE_FILL
		brk.custom_minimum_size.x = 420
		for value: int in BREAK_NAMES:
			brk.add_item(BREAK_NAMES[value], value)
		# The first sentence starts a paragraph, whatever it says.
		brk.select(brk.get_item_index(BookletData.Break.NEW_PARAGRAPH if index == 0 else int(item.brk)))
		brk.disabled = index == 0
		brk.item_selected.connect(func(selected: int) -> void:
			item.brk = brk.get_item_id(selected)
			_changed())
		row.add_child(brk)
		var sentence: Dictionary = data.sentences.get(item.id, {})
		var text: Label = _label(str(sentence.get("text", "?")).replace("\n", BookletData.LINE_BREAK), TEXT_SIZE, false)
		text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		text.clip_text = true
		text.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		text.tooltip_text = text.text
		text.mouse_filter = Control.MOUSE_FILTER_PASS
		row.add_child(text)
		var notes: PackedStringArray = _readability_notes(int(sentence.get("lesson", -1)), chapter)
		var notes_label: Label = _label(", ".join(notes), TEXT_SIZE, false)
		notes_label.add_theme_color_override("font_color", WARNING_COLOR)
		row.add_child(notes_label)
		row.add_child(_button("Up", _move_sentence.bind(rows, chapter, index, -1)))
		row.add_child(_button("Down", _move_sentence.bind(rows, chapter, index, 1)))
		row.add_child(_button("Remove", func() -> void:
			chapter.sentences.remove_at(index)
			_changed()
			_fill_sentence_rows(rows, chapter)))


func _move_sentence(rows: VBoxContainer, chapter: BookletData.Chapter, index: int, direction: int) -> void:
	var target: int = index + direction
	if target < 0 or target >= chapter.sentences.size():
		return
	var moved: Dictionary = chapter.sentences[index]
	chapter.sentences[index] = chapter.sentences[target]
	chapter.sentences[target] = moved
	_changed()
	_fill_sentence_rows(rows, chapter)


func _clear_children(node: Node) -> void:
	for child: Node in node.get_children():
		node.remove_child(child)
		child.queue_free()

#endregion


func _changed() -> void:
	_dirty = true
	_status.text = "Not saved."
	_problems_timer.start()


## After an edit settles: the preview, drawn again.
func _update_preview() -> void:
	if _chapter != null and not _preview_forgets:
		_preview.chapter_changed()
	else:
		_preview.forget()
	_preview_forgets = false


func _on_save_pressed() -> void:
	var error: String = data.save_to_database()
	if not error.is_empty():
		_status.text = error
		return
	_dirty = false
	_status.text = "Saved."
	# New chapters have their IDs now, and with them their random grids.
	_preview.forget()


#region Build booklets

## Writes the language's booklets as PDF files into a folder picked, from what
## is on screen, saved or not: what Kalulu-Booklets' command line would write
## once it is saved, so a change can be checked before saving it.
func _on_build_pressed() -> void:
	if _build_dialog == null:
		_build_dialog = FileDialog.new()
		_build_dialog.title = "Build the booklets into a folder"
		_build_dialog.file_mode = FileDialog.FILE_MODE_OPEN_DIR
		_build_dialog.access = FileDialog.ACCESS_FILESYSTEM
		_build_dialog.size = Vector2i(1500, 1000)
		_build_dialog.dir_selected.connect(_build_into)
		add_child(_build_dialog)
	_build_dialog.popup_centered()


func _build_into(folder: String) -> void:
	_status.text = "Building the booklets… (a minute at most)"
	await get_tree().process_frame
	await get_tree().process_frame
	var pack: BookletPack = data.to_booklet_pack()
	if pack == null:
		_status.text = "The booklets could not be built: %s" % data.pack_error
		return
	var fonts_folder: String = data.fonts_folder(_fonts_folder())
	var said: PackedStringArray = []
	var errors: PackedStringArray = []
	var code: int = BookletBuild.new(func(line: String) -> void: said.append(line),
			func(line: String) -> void: errors.append(line)).build_pack(pack, [], [], folder, "",
			fonts_folder if not fonts_folder.is_empty() else "res://fonts")
	var built: bool = code == 0
	_status.text = ("Booklets written to %s." % folder) if built else "The booklets could not be built: see the report."
	var report: AcceptDialog = AcceptDialog.new()
	report.title = "Booklets built" if built else "Booklets not built"
	report.size = Vector2i(1800, 1100)
	var text: TextEdit = TextEdit.new()
	text.editable = false
	text.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	text.add_theme_font_size_override("font_size", TEXT_SIZE)
	text.text = "\n".join(errors + said)
	report.add_child(text)
	report.confirmed.connect(report.queue_free)
	report.canceled.connect(report.queue_free)
	add_child(report)
	report.popup_centered()

#endregion


func _on_back_pressed() -> void:
	if _dirty:
		_status.text = "Not saved: press Save first, or Back again to leave without saving."
		_dirty = false
		return
	get_tree().change_scene_to_file(MENU_SCENE)
