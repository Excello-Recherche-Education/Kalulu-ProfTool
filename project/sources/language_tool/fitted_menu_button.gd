class_name FittedMenuButton
extends MenuButton
## A MenuButton whose text shrinks to fit the button instead of overflowing or
## stretching it: the GP a media row is for, the letter a tracing is copied
## from. The popup's items keep the theme's full size.
##
## The Prof Tool's own: FittedButton and FittedOptionButton come from the game
## (shared-files.txt), and FittedButtonText draws the text for all three.

## The smallest the text may get before it is allowed to overflow.
@export var minimum_font_size: int = 24

var _fitted: FittedButtonText


func _ready() -> void:
	_fitted = FittedButtonText.new(self, minimum_font_size)
	_fitted.place()


func _notification(what: int) -> void:
	if _fitted == null:
		return
	match what:
		NOTIFICATION_THEME_CHANGED:
			_fitted.restyle()
			_fitted.place()
		NOTIFICATION_RESIZED:
			_fitted.place()
		NOTIFICATION_DRAW:
			_fitted.sync()
