class_name UITheme
## The game's UI look: warm paper cards with thick ink outlines, a chunky slab
## serif for headings (Alfa Slab One) and a friendly sans for text (Rubik).
## Built in code so every screen shares one source of truth; the rules are
## written down in docs/dev/INTERFACE.md (palette, type scale, spacing,
## components). New screens use these helpers rather than their own colours.

# -----------------------------------------------------------------------------
# Tokens
# -----------------------------------------------------------------------------

## Palette. Everything on screen is drawn from these (plus Pal.UI_*, which
## they mirror, for older callers).
const PAPER := Color("f6eedf")        ## panel background
const CARD := Color("fffaf0")         ## a card inside a panel, toasts, tickets
const PAPER_DEEP := Color("e8dcc6")   ## pressed, tracks, inactive tabs
const INK := Color("2e2622")          ## outlines and text
const INK_SOFT := Color("6b5d52")     ## secondary text (still 6:1 on CARD)
const ACCENT := Color("2f7f7a")       ## teal: headings, primary buttons, focus
const ACCENT_TINT := Color("e3f1ec")  ## teal-tinted card (tips, hints)
const GOLD := Color("f2b630")         ## stars, focus glow, "new"
const GOOD := Color("3e9c5a")
const WARN := Color("e39b2c")
const BAD := Color("d24a3c")
const BAD_TINT := Color("fde3d9")
const WARN_TINT := Color("fdf0d2")
const GOOD_TINT := Color("eaf5ea")
const LOCKED_TINT := Color("f1ece4")
const FOCUS_BG := Color("fff0c4")
const SHADE := Color(0.09, 0.07, 0.08, 0.62)   ## behind a modal panel

## Type scale (font sizes in interface pixels at 100%; the root's
## content_scale_factor applies Interface size and Text size on top).
const TITLE := 44      ## a screen's title (display face)
const H1 := 32         ## a panel's title
const H2 := 24         ## a section
const H3 := 20         ## a column or a card's name
const BODY_L := 20
const BODY := 18
const SMALL := 16
const CAPTION := 15    ## the smallest text anywhere (readable on a 7" 1280×800)

## Spacing: multiples of 4.
const GAP_XS := 4
const GAP_S := 8
const GAP_M := 12
const GAP_L := 18
const GAP_XL := 28
const RADIUS := 14
const RADIUS_S := 10
const OUTLINE := 3

static var _theme: Theme
static var _fonts := {}


static func font(kind := "body") -> Font:
	if _fonts.has(kind):
		return _fonts[kind]
	var path := "res://art/fonts/Rubik-Medium.ttf"
	match kind:
		"display": path = "res://art/fonts/AlfaSlabOne-Regular.ttf"
		"bold": path = "res://art/fonts/Rubik-Bold.ttf"
		"regular": path = "res://art/fonts/Rubik-Regular.ttf"
	var f: Font = load(path)
	_fonts[kind] = f
	return f


## The one panel style: paper, an ink outline and a hard drop shadow.
static func card(bg := Pal.UI_PAPER, border := Pal.UI_INK, radius := 14, border_w := 3, shadow := true) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(border_w)
	s.set_corner_radius_all(radius)
	s.content_margin_left = 14
	s.content_margin_right = 14
	s.content_margin_top = 10
	s.content_margin_bottom = 10
	if shadow:
		s.shadow_color = Color(0.1, 0.07, 0.05, 0.28)
		s.shadow_size = 0
		s.shadow_offset = Vector2(0, 5)
	s.anti_aliasing = true
	return s


## The button states. Each differs in more than colour: focus is a thicker
## teal outline on a warm fill (and the focus ring around it), pressed sits
## lower without a shadow, disabled is flat and faded.
static func button_boxes(fill := CARD, edge := INK, radius := 12) -> Dictionary:
	var normal := card(fill, edge, radius, 3)
	normal.shadow_offset = Vector2(0, 4)
	var hover := card(fill.lightened(0.35) if fill != CARD else Color("fffdf6"), edge, radius, 3)
	hover.shadow_offset = Vector2(0, 5)
	var pressed := card(fill.darkened(0.08) if fill != CARD else PAPER_DEEP, edge, radius, 3, false)
	var focus := card(FOCUS_BG if fill == CARD else fill.lightened(0.12), ACCENT if fill == CARD else INK, radius, 4)
	focus.shadow_offset = Vector2(0, 5)
	var disabled := card(Color("ece4d6"), Color("b3a696"), radius, 2, false)
	for s in [normal, hover, pressed, focus, disabled]:
		s.content_margin_top = 8
		s.content_margin_bottom = 8
		s.content_margin_left = 16
		s.content_margin_right = 16
	# Pressed: the face moves down by the shadow's height.
	pressed.content_margin_top = 11
	pressed.content_margin_bottom = 5
	return {"normal": normal, "hover": hover, "pressed": pressed, "focus": focus, "disabled": disabled,
		"hover_pressed": pressed}


static func get_theme() -> Theme:
	if _theme:
		return _theme
	var t := Theme.new()
	t.default_font = font("body")
	t.default_font_size = BODY
	# Labels
	t.set_color("font_color", "Label", INK)
	# Buttons
	var bx := button_boxes()
	for k in bx:
		t.set_stylebox(k, "Button", bx[k])
	t.set_color("font_color", "Button", INK)
	t.set_color("font_hover_color", "Button", INK)
	t.set_color("font_pressed_color", "Button", INK)
	t.set_color("font_hover_pressed_color", "Button", INK)
	t.set_color("font_focus_color", "Button", INK)
	t.set_color("font_disabled_color", "Button", Color("8f8273"))
	t.set_font("font", "Button", font("bold"))
	t.set_font_size("font_size", "Button", BODY_L)
	# Panels
	t.set_stylebox("panel", "PanelContainer", card())
	t.set_stylebox("panel", "Panel", card())
	# LineEdit
	var le := card(CARD, INK, 10, 3, false)
	le.content_margin_top = 6
	le.content_margin_bottom = 6
	t.set_stylebox("normal", "LineEdit", le)
	var lef := card(FOCUS_BG, ACCENT, 10, 4, false)
	lef.content_margin_top = 6
	lef.content_margin_bottom = 6
	t.set_stylebox("focus", "LineEdit", lef)
	t.set_color("font_color", "LineEdit", INK)
	t.set_color("caret_color", "LineEdit", INK)
	t.set_color("font_placeholder_color", "LineEdit", INK_SOFT)
	t.set_font_size("font_size", "LineEdit", BODY)
	# Sliders / progress
	var track := StyleBoxFlat.new()
	track.bg_color = PAPER_DEEP
	track.border_color = INK_SOFT
	track.set_border_width_all(2)
	track.set_corner_radius_all(6)
	track.content_margin_top = 4
	track.content_margin_bottom = 4
	t.set_stylebox("slider", "HSlider", track)
	var fill := StyleBoxFlat.new()
	fill.bg_color = ACCENT
	fill.set_corner_radius_all(6)
	t.set_stylebox("grabber_area", "HSlider", fill)
	t.set_stylebox("grabber_area_highlight", "HSlider", fill)
	t.set_icon("grabber", "HSlider", _knob(false))
	t.set_icon("grabber_highlight", "HSlider", _knob(true))
	var pb_bg := StyleBoxFlat.new()
	pb_bg.bg_color = Color(0, 0, 0, 0.15)
	pb_bg.set_corner_radius_all(5)
	var pb_fg := StyleBoxFlat.new()
	pb_fg.bg_color = GOOD
	pb_fg.set_corner_radius_all(5)
	t.set_stylebox("background", "ProgressBar", pb_bg)
	t.set_stylebox("fill", "ProgressBar", pb_fg)
	t.set_font_size("font_size", "ProgressBar", 1)
	# Tabs
	t.set_stylebox("tab_selected", "TabBar", card(PAPER, INK, 10, 3, false))
	t.set_stylebox("tab_unselected", "TabBar", card(PAPER_DEEP, INK_SOFT, 10, 2, false))
	t.set_stylebox("tab_hovered", "TabBar", card(Color("fff7e6"), INK, 10, 3, false))
	t.set_stylebox("tab_focus", "TabBar", card(FOCUS_BG, ACCENT, 10, 3, false))
	t.set_color("font_selected_color", "TabBar", INK)
	t.set_color("font_unselected_color", "TabBar", INK_SOFT)
	t.set_color("font_hovered_color", "TabBar", INK)
	t.set_font("font", "TabBar", font("bold"))
	# Check boxes / option buttons share the button look
	for cls in ["CheckBox", "OptionButton", "CheckButton"]:
		for k in bx:
			t.set_stylebox(k, cls, bx[k])
		t.set_color("font_color", cls, INK)
		t.set_color("font_hover_color", cls, INK)
		t.set_color("font_pressed_color", cls, INK)
		t.set_color("font_hover_pressed_color", cls, INK)
		t.set_color("font_focus_color", cls, INK)
		t.set_font("font", cls, font("bold"))
	# A tick box that says "on" with a tick, not only a colour.
	t.set_icon("checked", "CheckBox", _tick_box(true))
	t.set_icon("unchecked", "CheckBox", _tick_box(false))
	# Scrollbars
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0, 0, 0, 0.08)
	sb.set_corner_radius_all(6)
	sb.content_margin_left = 5
	sb.content_margin_right = 5
	var grab := StyleBoxFlat.new()
	grab.bg_color = INK_SOFT
	grab.set_corner_radius_all(6)
	var grab_hi := grab.duplicate() as StyleBoxFlat
	grab_hi.bg_color = ACCENT
	t.set_stylebox("scroll", "VScrollBar", sb)
	t.set_stylebox("grabber", "VScrollBar", grab)
	t.set_stylebox("grabber_highlight", "VScrollBar", grab_hi)
	t.set_stylebox("grabber_pressed", "VScrollBar", grab_hi)
	t.set_color("font_color", "RichTextLabel", INK)
	t.set_color("default_color", "RichTextLabel", INK)
	# Tooltips: the same card, small.
	var tip := card(CARD, INK, 8, 2, false)
	tip.content_margin_left = 10
	tip.content_margin_right = 10
	tip.content_margin_top = 6
	tip.content_margin_bottom = 6
	t.set_stylebox("panel", "TooltipPanel", tip)
	t.set_color("font_color", "TooltipLabel", INK)
	t.set_font_size("font_size", "TooltipLabel", SMALL)
	_theme = t
	return t


## A text label. Sizes below CAPTION are raised to it: the smallest text in
## the game still reads on a handheld screen.
static func label(text: String, size := 20, kind := "body", color := Pal.UI_INK) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_override("font", font(kind))
	l.add_theme_font_size_override("font_size", maxi(size, CAPTION))
	l.add_theme_color_override("font_color", color)
	return l


static func heading(text: String, size := 34, color := Pal.UI_INK) -> Label:
	return label(text, size, "display", color)


## A label that wraps at the width its container gives it.
static func para(text: String, size := BODY, kind := "regular", color := INK_SOFT, min_w := 0.0) -> Label:
	var l := label(text, size, kind, color)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	if min_w > 0.0:
		l.custom_minimum_size = Vector2(min_w, 0)
	return l


## Text drawn straight over the 3D scene: always with an ink outline, so it
## reads on any background.
static func over_scene(l: Label, outline := 8) -> Label:
	l.add_theme_constant_override("outline_size", outline)
	l.add_theme_color_override("font_outline_color", INK)
	return l


static func button(text: String, cb: Callable, size := 20) -> Button:
	var b := Button.new()
	b.text = text
	b.add_theme_font_size_override("font_size", maxi(size, SMALL))
	b.pressed.connect(func():
		Audio.play_ui(&"ui_click")
		cb.call())
	b.focus_entered.connect(func(): Audio.play_ui(&"ui_move", -6.0))  # hook: W1
	b.mouse_entered.connect(func(): Audio.play_ui(&"ui_hover", -8.0))
	return b


## The screen's main action: the same button, filled teal with paper text.
static func primary(b: Button) -> Button:
	var bx := button_boxes(ACCENT, INK)
	for k in bx:
		if k != "disabled":
			b.add_theme_stylebox_override(k, bx[k])
	for c in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color", "font_focus_color"]:
		b.add_theme_color_override(c, CARD)
	b.add_theme_constant_override("outline_size", 4)
	b.add_theme_color_override("font_outline_color", Color(INK, 0.55))
	return b


## A tab in a row of tabs: the open one is filled teal (like a primary
## button) so it reads at a glance; the others are plain buttons.
static func tab_style(b: Button, active: bool) -> void:
	for k in ["normal", "hover", "pressed", "hover_pressed", "focus"]:
		b.remove_theme_stylebox_override(k)
	for c in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color", "font_focus_color"]:
		b.remove_theme_color_override(c)
	b.remove_theme_constant_override("outline_size")
	if active:
		primary(b)


## A destructive action (delete, let go): the same button with a tomato rim.
static func danger(b: Button) -> Button:
	var bx := button_boxes(CARD, BAD)
	for k in ["normal", "hover", "pressed", "hover_pressed"]:
		b.add_theme_stylebox_override(k, bx[k])
	b.add_theme_color_override("font_color", BAD.darkened(0.2))
	b.add_theme_color_override("font_hover_color", BAD.darkened(0.2))
	return b


static func panel(bg := Pal.UI_PAPER) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", card(bg))
	return p


## A small rounded tag ("NEW", "DEAL", "FREE", "LOCKED"): a word, so the
## meaning never rests on colour alone.
static func tag(text: String, bg := GOLD, fg := INK) -> PanelContainer:
	var p := PanelContainer.new()
	var s := card(bg, INK, 7, 2, false)
	s.content_margin_left = 7
	s.content_margin_right = 7
	s.content_margin_top = 1
	s.content_margin_bottom = 1
	p.add_theme_stylebox_override("panel", s)
	p.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var l := label(text, CAPTION, "bold", fg)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_child(l)
	return p


## A full-screen shade behind a modal panel.
static func shade(alpha := 0.62) -> ColorRect:
	var dim := ColorRect.new()
	dim.color = Color(SHADE, alpha)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	return dim


static func stars_text(rep: float) -> String:
	var full := int(floor(rep))
	var half := (rep - full) >= 0.5
	var s := ""
	for i in 5:
		if i < full:
			s += "★"
		elif i == full and half:
			s += "☆"
		else:
			s += "·"
	return s


# -----------------------------------------------------------------------------
# Small drawn icons for the theme
# -----------------------------------------------------------------------------

static func _knob(hot: bool) -> Texture2D:
	var n := 26
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var c := Vector2(n, n) * 0.5
	for y in n:
		for x in n:
			var d := Vector2(x + 0.5, y + 0.5).distance_to(c)
			var r := n * 0.5 - 1.0
			if d < r - 3.0:
				img.set_pixel(x, y, FOCUS_BG if hot else CARD)
			elif d < r:
				img.set_pixel(x, y, ACCENT if hot else INK)
			elif d < r + 1.0:
				var a := 1.0 - (d - r)
				var col := ACCENT if hot else INK
				img.set_pixel(x, y, Color(col.r, col.g, col.b, a))
	return ImageTexture.create_from_image(img)


static func _tick_box(on: bool) -> Texture2D:
	var n := 24
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	for y in n:
		for x in n:
			var edge := x < 3 or y < 3 or x >= n - 3 or y >= n - 3
			img.set_pixel(x, y, INK if edge else (ACCENT if on else CARD))
	if on:
		# A tick: two thick strokes.
		var pts := [Vector2(5, 12), Vector2(10, 17), Vector2(19, 6)]
		for i in 2:
			var a: Vector2 = pts[i]
			var b: Vector2 = pts[i + 1]
			for k in 40:
				var p := a.lerp(b, k / 39.0)
				for dy in range(-1, 2):
					for dx in range(-1, 2):
						var q := Vector2i(int(p.x) + dx, int(p.y) + dy)
						if q.x >= 0 and q.y >= 0 and q.x < n and q.y < n:
							img.set_pixelv(q, CARD)
	return ImageTexture.create_from_image(img)
