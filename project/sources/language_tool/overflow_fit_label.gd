class_name OverflowFitLabel
extends Label
## A label that fits its text to its box (Godot 4.8's resize_font_to_fit) only when
## the text would overflow it at the design size. It draws what an always-fitted
## label draws, since a fitted label whose text fits keeps the design size, but a
## text that fits costs no fitting. That matters in a long list: the Word List's
## 2 413 rows of three always-fitted labels took 46 s to open instead of 35.
##
## The design size is the label's font size. A label that wraps in its scene (a
## sentence) is checked by height, wrapped at the design size; one that does not
## is checked by width, and wraps while fitting when `wrap_when_fitting` is on.

## The smallest the text may get before it is allowed to overflow.
@export var minimum_fit_size: int = 30
## Wrap between words while fitting, for a label that does not wrap otherwise.
@export var wrap_when_fitting: bool = false

var _design_size: int = 0
var _own_wrap: TextServer.AutowrapMode = TextServer.AUTOWRAP_OFF
var _pending: bool = false


func _ready() -> void:
	# Clipped, so its minimum width never follows its text: an unclipped label
	# widens its container instead, and then nothing ever overflows.
	clip_text = true
	_design_size = get_theme_font_size(&"font_size")
	_own_wrap = autowrap_mode
	maximum_font_size = _design_size
	minimum_font_size = mini(minimum_fit_size, _design_size)


func _notification(what: int) -> void:
	# The text has no change signal, but a change redraws the label: check then,
	# and after a resize. The switch waits for the end of the frame, since a
	# property change in the middle of a draw would not redraw.
	if (what == NOTIFICATION_DRAW or what == NOTIFICATION_RESIZED) and _design_size > 0 and not _pending:
		_pending = true
		_refit.call_deferred()


func _refit() -> void:
	_pending = false
	var fit: bool = _overflows()
	if fit == resize_font_to_fit:
		return
	resize_font_to_fit = fit
	if _own_wrap == TextServer.AUTOWRAP_OFF and wrap_when_fitting:
		autowrap_mode = TextServer.AUTOWRAP_WORD_SMART if fit else TextServer.AUTOWRAP_OFF


func _overflows() -> bool:
	if text.is_empty() or size.x <= 0.0:
		return false
	var font: Font = get_theme_font(&"font")
	var shown: String = tr(text) if auto_translate_mode != Node.AUTO_TRANSLATE_MODE_DISABLED else text
	if _own_wrap == TextServer.AUTOWRAP_OFF:
		return font.get_string_size(shown, HORIZONTAL_ALIGNMENT_LEFT, -1, _design_size).x > size.x
	return font.get_multiline_string_size(shown, HORIZONTAL_ALIGNMENT_LEFT, size.x, _design_size).y > size.y
