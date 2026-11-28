class_name CareerNotes
## The career's short notes ([text, tone] pairs from Career.notes: seats,
## easing, rent, the review, warnings) as labels, for the prep and evening
## panels and the results screen.

const TONES := {"good": Pal.UI_GOOD, "bad": Pal.UI_BAD, "warn": Pal.UI_WARN, "accent": Pal.UI_ACCENT, "soft": Pal.UI_INK_SOFT}


static func color(tone: String) -> Color:
	return TONES.get(tone, Pal.UI_INK)


static func add_to(parent: Control, notes: Array, size := 16, width := 270.0) -> void:
	for n in notes:
		var text := String(n[0]) if n is Array and not (n as Array).is_empty() else String(n)
		var tone := String(n[1]) if n is Array and (n as Array).size() > 1 else ""
		var l := UITheme.label(("! " if tone == "bad" else "• ") + text, size, "bold", color(tone))
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.custom_minimum_size = Vector2(width, 0)
		parent.add_child(l)
