class_name GuideText
extends RefCounted
## The guide's words carry button tokens ("{grab}", "{use}", "{alt}",
## "{dash}", "{move}", "{pause}") instead of key names, so every screen shows
## the real binding of whoever reads it (Inputs.glyph), and the tips log can
## show them again later for a different device.

const ACTIONS := ["grab", "use", "alt", "dash", "move", "pause", "back", "recipe_book"]

const KEY_BG := "2e2622"
const KEY_FG := "fffaf0"


## The devices of this screen's players (several local players with
## different devices see "Space / A").
static func local_devices(w: GameWorld) -> Array:
	var out := []
	if w:
		for p in w.players():
			if p.is_local() and not out.has(p.device):
				out.push_back(p.device)
	if out.is_empty():
		out.push_back(Inputs.p1_device if Inputs.p1_device >= 0 else Inputs.KB_A)
	return out


static func glyphs(action: String, devices: Array) -> String:
	var seen := []
	for d in devices:
		var g := Inputs.glyph(int(d), action)
		if not seen.has(g):
			seen.push_back(g)
	return " / ".join(seen)


## Plain text with every token replaced by its button name in brackets.
static func plain(text: String, devices: Array) -> String:
	var out := text
	for a in ACTIONS:
		var tok := "{%s}" % a
		if out.contains(tok):
			out = out.replace(tok, "[%s]" % glyphs(a, devices))
	return out


## RichTextLabel text: tokens become little ink keycaps.
static func bbcode(text: String, devices: Array) -> String:
	var out := text.replace("[", "[lb]")
	for a in ACTIONS:
		var tok := "{%s}" % a
		if out.contains(tok):
			var g := glyphs(a, devices).replace("[", "(").replace("]", ")")
			out = out.replace(tok, "[bgcolor=#%s][color=#%s][b] %s [/b][/color][/bgcolor]" % [KEY_BG, KEY_FG, g])
	return out


## A RichTextLabel set up for guide text (fits its content, wraps).
static func rich(size := 20, color := Pal.UI_INK) -> RichTextLabel:
	var r := RichTextLabel.new()
	r.bbcode_enabled = true
	r.fit_content = true
	r.scroll_active = false
	r.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	r.add_theme_font_override("normal_font", UITheme.font("bold"))
	r.add_theme_font_override("bold_font", UITheme.font("bold"))
	r.add_theme_font_size_override("normal_font_size", size)
	r.add_theme_font_size_override("bold_font_size", size - 2)
	r.add_theme_color_override("default_color", color)
	return r
