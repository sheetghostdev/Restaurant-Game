class_name ResultsScreen
extends Control
## The end of the day, as an occasion. In order: the stars fill half a star
## at a time to where the day left them, the takings count up, the day's
## goals tick, the best moment of the day gets its line, milestones and
## medals land with a flourish, and then the buttons appear. One press (or a
## click) skips to the end; while the story plays the only button is Skip, so
## focus is never empty. Also on the card: the till (rent and loan
## included), the guests (desserts served and missed), the kitchen, what
## tomorrow looks like and why, any warning from the bank and the Tour's
## verdict. The card scrolls if it can't fit.

var hud: HUD
var _card: PanelContainer
var _scroll: ScrollContainer
var _body: VBoxContainer
var _continue: Button
var _loan_btn: Button
var _loan_line: Label
var _meter: StarMeter
var _rep_label: Label
var _chips: Array[Control] = []
var _r := {}
var _tours_recorded := {}
var _anim: Tween
var _counts: Array = []        ## [Label, final value]
var _goal_boxes: Array = []    ## [UIArt.Glyph, done]
var _best: Control             ## the best moment's line
var _buttons_row: HBoxContainer
var _skip: Button
var _animating := false
var _star_seen := 0

const CARD_W := 1180.0


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	visible = false
	add_child(UITheme.shade(0.6))
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	_card = UITheme.panel()
	center.add_child(_card)
	_scroll = ScrollContainer.new()
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.follow_focus = true
	_card.add_child(_scroll)
	_body = VBoxContainer.new()
	_body.add_theme_constant_override("separation", 10)
	_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.add_child(_body)
	get_viewport().size_changed.connect(_fit)
	# Wrapped text only knows its height once laid out: refit whenever it changes.
	_body.minimum_size_changed.connect(_fit)


func _career() -> Career:
	return hud.world.career if hud and hud.world else null


func show_results(r: Dictionary) -> void:
	_r = r
	Profile.on_results(r)
	if _anim and _anim.is_valid():
		_anim.kill()   # its callbacks point at the cards being replaced
	for c in _body.get_children():
		_body.remove_child(c)
		c.queue_free()
	_chips.clear()
	_counts.clear()
	_goal_boxes.clear()
	_best = null
	_loan_btn = null
	_loan_line = null
	var cr: Dictionary = r.get("career", {})
	var trouble: Dictionary = cr.get("trouble", {})
	var closed := String(trouble.get("state", "")) == "closed"
	_header(r, closed)
	_best_line(r)
	_moments(r)
	_goals(r)
	_columns(r)
	_tomorrow(r, closed)
	if not trouble.is_empty() and String(trouble.get("state", "")) != "":
		_trouble(trouble)
	var tour: Dictionary = r.get("tour", {})
	if not tour.is_empty():
		_tour_banner(tour)
	_buttons(r, closed)
	visible = true
	_fit()
	_fit.call_deferred()
	_card.pivot_offset = _card.size * 0.5
	if not Settings.reduce_flashing():
		_card.scale = Vector2(0.92, 0.92)
		create_tween().tween_property(_card, "scale", Vector2.ONE, 0.3).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_animate(r)
	Audio.play_ui(&"day_end")
	var c := _career()
	if c and not c.changed.is_connected(_on_career_changed):
		c.changed.connect(_on_career_changed)


## Width to the screen, height to the content (scrolling only if it must).
func _fit() -> void:
	if not is_inside_tree():
		return
	var vp := get_viewport_rect().size
	var w := minf(CARD_W, vp.x - 48.0)
	_body.custom_minimum_size.x = w - 8.0
	var h := _body.get_combined_minimum_size().y
	_scroll.custom_minimum_size = Vector2(w, minf(h, vp.y - 72.0))


# -----------------------------------------------------------------------------
# Parts
# -----------------------------------------------------------------------------

func _header(r: Dictionary, closed: bool) -> void:
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 18)
	_body.add_child(top)
	var left := VBoxContainer.new()
	left.add_theme_constant_override("separation", 0)
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(left)
	var title := "Day %d — %s" % [int(r.get("day", 1)), "The bank calls time" if closed else "Closed!"]
	left.add_child(UITheme.heading(title, 40, Pal.UI_BAD if closed else Pal.UI_INK))
	var verdict := UITheme.label(_verdict(r), 18, "bold", Pal.UI_INK_SOFT)
	verdict.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	left.add_child(verdict)
	# The rating, moving from this morning's to tonight's.
	var stars := VBoxContainer.new()
	stars.add_theme_constant_override("separation", 0)
	top.add_child(stars)
	_meter = StarMeter.new()
	_meter.star_size = 40.0
	_meter.custom_minimum_size = Vector2(40.0 * 5.6, 40.0 * 1.2)
	_meter.value = float(r.get("rep_start", r.get("reputation", 0.0)))
	stars.add_child(_meter)
	_rep_label = UITheme.label("", 20, "bold", Pal.UI_INK)
	_rep_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	stars.add_child(_rep_label)
	_set_rep_label(_meter.value, r)


func _set_rep_label(v: float, r: Dictionary) -> void:
	var start := float(r.get("rep_start", v))
	var d := v - start
	_rep_label.text = "%.2f★  (%s%.2f)" % [v, "+" if d >= 0 else "−", absf(d)]
	_rep_label.add_theme_color_override("font_color", Pal.UI_GOOD if d > 0.004 else (Pal.UI_BAD if d < -0.004 else Pal.UI_INK))


## The best moment of the day, in one line.
func _best_line(r: Dictionary) -> void:
	var text := best_moment(r)
	if text == "":
		return
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", UITheme.GAP_S)
	row.add_child(UIArt.Glyph.make("new", 24))
	row.add_child(UITheme.label("Best moment: " + text, 19, "bold", Pal.UI_ACCENT))
	_body.add_child(row)
	_best = row


static func best_moment(r: Dictionary) -> String:
	var cr: Dictionary = r.get("career", {})
	if String((cr.get("review", {}) as Dictionary).get("state", "")) == "passed":
		return "the Grand Review, passed."
	var streak := int(r.get("best_streak", 0))
	var perfect := int(r.get("perfect", 0))
	var desserts := int(r.get("desserts", 0))
	var sat := float(r.get("satisfaction", 0.0))
	var served := int(r.get("people_served", 0))
	if streak >= 5:
		return "%d happy tables in a row." % streak
	if int(r.get("fires", 0)) > 0 and sat > 0.7:
		return "a fire, and the guests still loved it."
	if perfect >= 3:
		return "%d dishes served just right." % perfect
	if streak >= 3:
		return "%d happy tables in a row." % streak
	if desserts >= 2:
		return "%d desserts went out." % desserts
	if int(r.get("groups_lost", 0)) == 0 and served >= 4:
		return "%d guests fed and nobody walked out." % served
	if served > 0:
		return "%d guest%s fed." % [served, "" if served == 1 else "s"]
	return ""


## Chips for the day's big moments: milestones, a new medal, bouncing back,
## the review, the best streak.
func _moments(r: Dictionary) -> void:
	var cr: Dictionary = r.get("career", {})
	var items := []
	for m in cr.get("milestones", []):
		var t := "%s  +%s" % [String(m.get("title", "")), GameConst.money(float(m.get("reward", 0.0)))]
		var cos := String(m.get("cosmetic", ""))
		if cos != "" and Profile.COSMETICS.has(StringName(cos)):
			t += "  · %s" % Profile.cosmetic_name(StringName(cos))
		items.push_back([t, Pal.UI_STAR.darkened(0.15)])
	var mn := String(r.get("medal_new", ""))
	if mn != "":
		items.push_back(["%s medal: %s" % [mn.capitalize(), _place_type()], _medal_color(mn)])
	if cr.has("bounced"):
		items.push_back(["Bounced back  +%.2f★" % float(cr["bounced"]), Pal.UI_GOOD])
	var rv: Dictionary = cr.get("review", {})
	if not rv.is_empty():
		if String(rv.get("state", "")) == "passed":
			items.push_back(["The Grand Review: passed. Legendary!", Pal.UI_STAR.darkened(0.2)])
		else:
			items.push_back(["The Grand Review: not this time (%d walked out, %d%% happy)" % [int(rv.get("lost", 0)), roundi(float(rv.get("sat", 0.0)) * 100.0)], Pal.UI_BAD])
	var best := int(r.get("best_streak", 0))
	if best >= 3:
		items.push_back(["Best streak ×%d" % best, Pal.UI_GOOD])
	if items.is_empty():
		return
	var flow := HFlowContainer.new()
	flow.add_theme_constant_override("h_separation", 10)
	flow.add_theme_constant_override("v_separation", 8)
	_body.add_child(flow)
	for it in items:
		var chip := PanelContainer.new()
		chip.add_theme_stylebox_override("panel", UITheme.card(Color("fff6dc"), it[1], 12, 4))
		var ch := HBoxContainer.new()
		ch.add_theme_constant_override("separation", UITheme.GAP_S)
		chip.add_child(ch)
		ch.add_child(UIArt.Glyph.make("new", 24))
		ch.add_child(UITheme.label(String(it[0]), 18, "bold", Pal.UI_INK))
		flow.add_child(chip)
		chip.modulate.a = 0.0
		_chips.push_back(chip)


## Today's goals: a box each that ticks (or crosses) as the day is told.
func _goals(r: Dictionary) -> void:
	var gl: Array = r.get("goals", [])
	if gl.is_empty():
		return
	var row := HFlowContainer.new()
	row.add_theme_constant_override("h_separation", UITheme.GAP_L)
	row.add_theme_constant_override("v_separation", 4)
	_body.add_child(row)
	row.add_child(UITheme.label("Today's goals", 18, "bold", Pal.UI_ACCENT))
	for g in gl:
		var done: bool = g.get("done", false)
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 6)
		var box := UIArt.Glyph.make("box", 22)
		h.add_child(box)
		h.add_child(UITheme.label("%s  +%s" % [String(g["text"]), GameConst.money(g["reward"])], 17, "bold", Pal.UI_INK if done else Pal.UI_INK_SOFT))
		row.add_child(h)
		_goal_boxes.push_back([box, done])


func _columns(r: Dictionary) -> void:
	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 26)
	_body.add_child(cols)
	var till := _column(cols, "The Till")
	var cr: Dictionary = r.get("career", {})
	_count_row(till, "Takings (with tips)", float(r.get("revenue", 0.0)), Pal.UI_MONEY)
	_row(till, "Costs", GameConst.money(-float(r.get("expenses", 0.0))), Pal.UI_BAD)
	var rent: Dictionary = cr.get("rent", {})
	if not rent.is_empty():
		_row(till, "   of which rent", GameConst.money(-float(rent.get("paid", 0.0))), Pal.UI_BAD)
	var lp: Dictionary = cr.get("loan_paid", {})
	if not lp.is_empty():
		_row(till, "   of which loan (%d left)" % int(lp.get("left", 0)), GameConst.money(-float(lp.get("amount", 0.0))), Pal.UI_BAD)
	var profit: float = r.get("profit", 0.0)
	_count_row(till, "Profit", profit, Pal.UI_MONEY if profit >= 0 else Pal.UI_BAD, true)
	var rewards := float(r.get("milestone_cash", 0.0))
	for g in r.get("goals", []):
		if g.get("done", false):
			rewards += float(g["reward"])
	if rewards > 0.0:
		_row(till, "Rewards", "+" + GameConst.money(rewards), Pal.UI_MONEY)
	var cash := float(r.get("money", 0.0))
	_count_row(till, "Cash on hand", cash, Pal.UI_INK if cash >= 0 else Pal.UI_BAD, true)
	var guests := _column(cols, "The Guests")
	_row(guests, "Guests served", str(r.get("people_served", 0)))
	_row(guests, "Tables that walked out", str(r.get("groups_lost", 0)), Pal.UI_BAD if r.get("groups_lost", 0) > 0 else Pal.UI_INK)
	_row(guests, "Turned away by the line", str(r.get("balked", 0)))
	_row(guests, "Dishes sent back", str(r.get("refused", 0)), Pal.UI_BAD if r.get("refused", 0) > 0 else Pal.UI_INK)
	var ds := int(r.get("desserts", 0))
	var dm := int(r.get("desserts_missed", 0))
	if ds > 0 or dm > 0 or RecipeManager.has_course("dessert"):
		_row(guests, "Desserts served · missed", "%d · %d" % [ds, dm], Pal.UI_BAD if dm > ds else Pal.UI_INK)
	_row(guests, "Happiness", "%d%%" % roundi(r.get("satisfaction", 0.0) * 100.0))
	var lost := int(r.get("groups_lost", 0))
	if lost > 0:
		_row(guests, "Walkouts cost", "−%.2f★  %s" % [float(r.get("rep_walkouts", 0.0)), GameConst.money(-float(r.get("lost_sales", 0.0)))], Pal.UI_BAD)
	var kitchen := _column(cols, "The Kitchen")
	var ing: Array = r.get("ingredients", [])
	if ing.is_empty():
		kitchen.add_child(UITheme.label("No ingredients used.", 16, "regular", Pal.UI_INK_SOFT))
	for i in mini(ing.size(), 3):
		_row(kitchen, String(ing[i]["name"]), "×%d" % int(ing[i]["n"]))
	_row(kitchen, "Food wasted", "%d (%s)" % [int(r.get("waste", 0)), GameConst.money(r.get("waste_cost", 0.0))], Pal.UI_BAD if r.get("waste", 0) > 0 else Pal.UI_INK)
	_row(kitchen, "Dishes washed", str(r.get("dishes_washed", 0)))
	_row(kitchen, "Fires · repairs", "%d · %d" % [int(r.get("fires", 0)), int(r.get("repairs", 0))], Pal.UI_BAD if r.get("fires", 0) > 0 else Pal.UI_INK)


func _column(parent: Control, title: String) -> VBoxContainer:
	var box := PanelContainer.new()
	var st := UITheme.card(UITheme.CARD, UITheme.PAPER_DEEP, 12, 2, false)
	box.add_theme_stylebox_override("panel", st)
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(box)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 1)
	box.add_child(v)
	v.add_child(UITheme.heading(title, 22, Pal.UI_ACCENT))
	return v


## What tomorrow looks like, and why.
func _tomorrow(r: Dictionary, closed: bool) -> void:
	if closed:
		return
	var t: Dictionary = r.get("tomorrow", {})
	var n := int(t.get("groups", r.get("groups_tomorrow", 0)))
	if n <= 0:
		return
	var box := PanelContainer.new()
	box.add_theme_stylebox_override("panel", UITheme.card(Color("fff7e6"), Pal.UI_INK_SOFT, 10, 2, false))
	_body.add_child(box)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 1)
	box.add_child(v)
	var why: Array = t.get("why", [])
	var line := "Tomorrow: about %d groups (today %d)" % [n, int(r.get("groups_planned", 0))]
	if not why.is_empty():
		line += ", because " + _join(why)
	var head := UITheme.label(line + ".", 18, "bold", Pal.UI_INK)
	head.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(head)
	var hl: Dictionary = r.get("headline", {})
	if not hl.is_empty():
		var s := "Today's story: %s" % String(hl.get("title", ""))
		if String(hl.get("line", "")) != "":
			s += ". " + String(hl["line"])
		var sl := UITheme.label("• " + s, 16, "bold", Pal.UI_GOOD if hl.get("good", true) else Pal.UI_BAD)
		sl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		v.add_child(sl)
	var notes: Array = (t.get("notes", []) as Array).filter(func(nn): return not (nn is Array and String(nn[1]) == "bad"))
	CareerNotes.add_to(v, notes, 16, 0.0)


## The bank: a warning, the final notice (with the loan) or the closure.
func _trouble(t: Dictionary) -> void:
	var state := String(t.get("state", ""))
	var reason := String(t.get("reason", ""))
	var what := "you're %s in debt" % GameConst.money(absf(float(t.get("money", 0.0)))) if reason == "debt" else "your rating is down to %.1f★" % float(t.get("rep", 0.0))
	var fix := "get above %s" % GameConst.money(Career.DEBT_LIMIT) if reason == "debt" else "get the rating above %.2f★" % Career.ZERO_RATING
	var title := ""
	var line := ""
	match state:
		"warning":
			title = "A letter from the bank"
			line = "The bank is worried: %s. %s within %d days, or the restaurant closes." % [what, _cap(fix), int(t.get("days_left", 0))]
		"final":
			title = "FINAL NOTICE"
			line = "Still in trouble: %s. %s by the end of tomorrow, or the doors close for good." % [what, _cap(fix)]
		"closed":
			title = "The restaurant has to close"
			line = "%s for %d days in a row. Try today again from this morning, or close the restaurant: your profile keeps how far it got (best %.1f★)." % [_cap(what), int(t.get("days", 0)), float((_r.get("career", {}) as Dictionary).get("best", 0.0))]
	var box := PanelContainer.new()
	box.add_theme_stylebox_override("panel", UITheme.card(UITheme.BAD_TINT, Pal.UI_BAD, 10, 3, false))
	_body.add_child(box)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 4)
	box.add_child(v)
	var hrow := HBoxContainer.new()
	hrow.add_theme_constant_override("separation", UITheme.GAP_S)
	hrow.add_child(UIArt.Glyph.make("warn", 26))
	hrow.add_child(UITheme.heading(title, 24, Pal.UI_BAD))
	v.add_child(hrow)
	var l := UITheme.label(line, 17, "bold", Pal.UI_INK)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(l)
	if state == "final":
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 12)
		v.add_child(row)
		_loan_line = UITheme.label("", 16, "bold", Pal.UI_INK_SOFT)
		_loan_line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_loan_line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_loan_btn = UITheme.button("Take the bank loan: +%s" % GameConst.money(Career.LOAN_CASH), func(): Net.request("career_loan"), 18)
		row.add_child(_loan_btn)
		row.add_child(_loan_line)
		_on_career_changed()


func _on_career_changed() -> void:
	if not is_instance_valid(_loan_btn) or not is_instance_valid(_loan_line):
		return
	var c := _career()
	var taken := c != null and c.loan_taken
	_loan_btn.disabled = taken
	_loan_btn.visible = not taken or c.loan_left > 0
	if taken:
		_loan_btn.text = "Loan taken"
		_loan_line.text = "+%s and a fresh start. %s a night for %d nights." % [GameConst.money(Career.LOAN_CASH), GameConst.money(Career.LOAN_PER_DAY), Career.LOAN_DAYS]
		_loan_line.add_theme_color_override("font_color", Pal.UI_GOOD)
	else:
		_loan_line.text = "Once only. Lifts the rating to %.1f★ if it's lower; costs %s a night for %d nights (%s in all)." % [Career.LOAN_RATING, GameConst.money(Career.LOAN_PER_DAY), Career.LOAN_DAYS, GameConst.money(Career.LOAN_PER_DAY * Career.LOAN_DAYS)]


func _buttons(r: Dictionary, closed: bool) -> void:
	var row := HBoxContainer.new()
	_buttons_row = row
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 14)
	_body.add_child(row)
	var tour: Dictionary = r.get("tour", {})
	var v := String(tour.get("verdict", ""))
	if closed:
		_continue = UITheme.button("Try today again  ↺", func(): Net.request("career_retry"), 22)
		row.add_child(_continue)
		row.add_child(UITheme.button("Close the restaurant", func(): Net.request("career_close"), 20))
	elif v == "franchised":
		_continue = UITheme.button("Franchise to %s  ▸" % String(tour.get("next", "")), func(): Net.request("tour_next"), 22)
		row.add_child(_continue)
	elif v == "complete":
		_continue = UITheme.button("Keep touring (endless)  ▸", func(): Net.request("tour_loop"), 22)
		row.add_child(_continue)
		row.add_child(UITheme.button("Finish the run", func(): Net.request("tour_end"), 20))
	elif Tour.is_over(v):
		_continue = UITheme.button("Back to the title", func(): Net.request("tour_end"), 22)
		row.add_child(_continue)
	else:
		_continue = UITheme.button("Continue to the evening  ▸", func(): Net.request("continue_results"), 22)
		row.add_child(_continue)
	# hook: N2. The host decides where the tour goes and whether the restaurant closes.
	if (closed or v == "franchised" or Tour.is_over(v)) and not Net.is_authority():
		for c in row.get_children():
			(c as Button).disabled = true
		_continue.text = "Waiting for the host…"
	else:
		UITheme.primary(_continue)
	# While the day is told, the only button is Skip.
	var skip_row := HBoxContainer.new()
	skip_row.alignment = BoxContainer.ALIGNMENT_CENTER
	skip_row.add_theme_constant_override("separation", 14)
	_skip = UITheme.button("Skip  ▸▸", _finish_anim, 18)
	_skip.custom_minimum_size = Vector2(160, 0)
	skip_row.add_child(_skip)
	_body.add_child(skip_row)


## Franchise Tour: where the run stands, and the verdict on a leg's last day.
func _tour_banner(t: Dictionary) -> void:
	var v := String(t.get("verdict", ""))
	var rep := float(t.get("rep", 0.0))
	var target := float(t.get("target", 0.0))
	var place := String(t.get("place", ""))
	var title := ""
	var line := ""
	var col := Pal.UI_ACCENT
	match v:
		"franchised":
			title = "Franchised!"
			line = "%.1f★ in %s (goal %.1f★). %s is next (goal %.1f★), busier than ever, and your money and name come with you." % [rep, place, target, String(t.get("next", "")), float(t.get("next_target", 0.0))]
			col = Pal.UI_GOOD
		"complete":
			title = "Tour complete!"
			line = "All three places conquered, finishing on %.1f★. Stop here with your score, or keep touring: the places come round again, busier, with a higher goal (%.1f★ next)." % [rep, float(t.get("next_target", 0.0))]
			col = Pal.UI_GOOD
		"missed":
			title = "The tour ends here"
			line = "%.1f★ in %s, short of the %.1f★ goal." % [rep, place, target]
			col = Pal.UI_BAD
		"struck":
			title = "One strike, you're out"
			line = "A table walked out, so the tour ends tonight."
			col = Pal.UI_BAD
		_:
			title = ("Endless tour · %s" if bool(t.get("loop", false)) else "Franchise Tour · %s") % place
			var left := int(t.get("days", 0)) - int(t.get("day", 0))
			line = "%.1f★ now; reach %.1f★ by the end of day %d (%d day%s to go)." % [rep, target, int(t.get("days", 0)), left, "" if left == 1 else "s"]
	var box := PanelContainer.new()
	box.add_theme_stylebox_override("panel", UITheme.card(UITheme.CARD, col, 10, 3, false))
	var vb := VBoxContainer.new()
	box.add_child(vb)
	var h := UITheme.heading(title, 26, col)
	h.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(h)
	var l := UITheme.label(line, 17, "bold", Pal.UI_INK)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vb.add_child(l)
	if Tour.is_over(v) or v == "franchised":
		var score := int(t.get("score", 0))
		var best := false
		if Tour.is_over(v):
			# Counted once per run's end, however often this screen is shown.
			var key := "%d|%d|%s" % [int(t.get("leg", 0)), int(t.get("day", 0)), v]
			if not _tours_recorded.has(key):
				_tours_recorded[key] = Tour.record(score, int(t.get("leg", 0)) + 1)
			best = bool(_tours_recorded[key])
			if v == "complete":
				Profile.unlock_cosmetic(&"hat_captain")
		var sl := UITheme.label("Score %d%s" % [score, "  ·  new best!" if best else "  ·  best %d" % Tour.best_score()], 19, "bold", Pal.UI_MONEY)
		sl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		vb.add_child(sl)
	_body.add_child(box)


# -----------------------------------------------------------------------------
# Animation
# -----------------------------------------------------------------------------

## The story of the day, one beat at a time (see the class comment). Every
## beat's final state is also set by _finish_anim, so skipping is safe.
func _animate(r: Dictionary) -> void:
	var from := float(r.get("rep_start", r.get("reputation", 0.0)))
	var to := float(r.get("reputation", from))
	_meter.value = from
	_star_seen = int(floor(from * 2.0))
	_animating = true
	_buttons_row.visible = false
	_skip.get_parent().visible = true
	for c in _counts:
		(c[0] as Label).text = GameConst.money(0.0)
	if _best:
		_best.modulate.a = 0.0
	_skip.grab_focus.call_deferred()
	var calm := Settings.reduce_flashing()
	var tw := create_tween()
	_anim = tw
	tw.tween_interval(0.35)
	# The stars, half a star at a time: each one lands with a ding.
	tw.tween_method(func(x: float):
		_meter.value = x
		_set_rep_label(x, r)
		var half := int(floor(x * 2.0))
		if half != _star_seen:
			_star_seen = half
			Audio.play_ui(&"ding", -8.0)
			if not calm:
				_pop(_meter, 1.08), from, to, clampf(absf(to - from) * 3.0, 0.6, 1.8)).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tw.tween_callback(func():
		if to > from + 0.004:
			Audio.play_ui(&"level_up")
		if not calm:
			_pop(_meter, 1.12))
	# The till counts up.
	if not _counts.is_empty():
		tw.tween_method(func(k: float):
			for c in _counts:
				if is_instance_valid(c[0]):
					(c[0] as Label).text = GameConst.money(roundf(float(c[1]) * k)), 0.0, 1.0, 0.9).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		tw.tween_callback(func():
			for c in _counts:
				if is_instance_valid(c[0]):
					(c[0] as Label).text = GameConst.money(float(c[1]))
			Audio.play_ui(&"cash_register", -6.0))
	# The goals tick (or cross), one by one.
	for g in _goal_boxes:
		var box: UIArt.Glyph = g[0]
		var done: bool = g[1]
		tw.tween_interval(0.22)
		tw.tween_callback(func():
			if is_instance_valid(box):
				box.kind = "tick" if done else "no"
				if done:
					Audio.play_ui(&"ding", -4.0)
				if not calm:
					_pop(box, 1.4))
	# The best moment.
	if _best:
		tw.tween_interval(0.2)
		tw.tween_property(_best, "modulate:a", 1.0, 0.3)
	# Milestones and medals land with a flourish.
	for i in _chips.size():
		var chip := _chips[i]
		tw.tween_interval(0.25)
		tw.tween_callback(func():
			if not is_instance_valid(chip):
				return
			chip.pivot_offset = chip.size * 0.5
			Audio.play_ui(&"level_up" if i == 0 else &"ding", -4.0)
			if calm:
				chip.modulate.a = 1.0
				return
			chip.scale = Vector2(1.6, 1.6)
			chip.rotation = deg_to_rad(-6.0)
			var ct := create_tween()
			ct.tween_property(chip, "modulate:a", 1.0, 0.12)
			ct.parallel().tween_property(chip, "scale", Vector2.ONE, 0.35).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
			ct.parallel().tween_property(chip, "rotation", 0.0, 0.35).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT))
	tw.tween_interval(0.3)
	tw.tween_callback(_finish_anim)


## Everything in its final place, the buttons out, focus on the main one.
func _finish_anim() -> void:
	if not _animating:
		return
	_animating = false
	if _anim and _anim.is_valid():
		_anim.kill()
	var to := float(_r.get("reputation", 0.0))
	_meter.value = to
	_meter.scale = Vector2.ONE
	_set_rep_label(to, _r)
	for c in _counts:
		if is_instance_valid(c[0]):
			(c[0] as Label).text = GameConst.money(float(c[1]))
	for g in _goal_boxes:
		if is_instance_valid(g[0]):
			(g[0] as UIArt.Glyph).kind = "tick" if g[1] else "no"
			(g[0] as Control).scale = Vector2.ONE
	if _best:
		_best.modulate.a = 1.0
	for chip in _chips:
		if is_instance_valid(chip):
			chip.modulate.a = 1.0
			chip.scale = Vector2.ONE
			chip.rotation = 0.0
	var had_focus := is_instance_valid(_skip) and _skip.has_focus()
	if is_instance_valid(_skip):
		_skip.get_parent().visible = false
	_buttons_row.visible = true
	if not Settings.reduce_flashing():
		_buttons_row.modulate.a = 0.0
		create_tween().tween_property(_buttons_row, "modulate:a", 1.0, 0.2)
	if had_focus or visible:
		_continue.grab_focus.call_deferred()


func is_animating() -> bool:
	return _animating


## One press skips the story: accept presses the focused Skip button, and
## anything else pressed (or a click) skips too. Pause is left alone.
func _unhandled_input(event: InputEvent) -> void:
	if not visible or not _animating:
		return
	var pressed := (event is InputEventKey or event is InputEventJoypadButton or event is InputEventMouseButton) and event.is_pressed() and not event.is_echo()
	if pressed and not event.is_action_pressed("pause"):
		_finish_anim()
		get_viewport().set_input_as_handled()


func _pop(c: Control, k: float) -> void:
	if not is_instance_valid(c):
		return
	c.pivot_offset = c.size * 0.5
	var p := create_tween()
	p.tween_property(c, "scale", Vector2.ONE * k, 0.08)
	p.tween_property(c, "scale", Vector2.ONE, 0.18)


# -----------------------------------------------------------------------------
# Helpers
# -----------------------------------------------------------------------------

## A row whose money value counts up from zero (wide enough for the final
## value from the start, so nothing jumps).
func _count_row(parent: Control, k: String, v: float, col := Pal.UI_INK, big := false) -> void:
	_row(parent, k, GameConst.money(v), col, big)
	var h := parent.get_child(parent.get_child_count() - 1)
	var val := h.get_child(1) as Label
	val.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	val.custom_minimum_size.x = val.get_combined_minimum_size().x + 6.0
	_counts.push_back([val, v])


func _row(parent: Control, k: String, v: String, col := Pal.UI_INK, big := false) -> void:
	var h := HBoxContainer.new()
	var a := UITheme.label(k, 17 if not big else 19, "body" if not big else "bold", Pal.UI_INK_SOFT if not big else Pal.UI_INK)
	a.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(a)
	h.add_child(UITheme.label(v, 17 if not big else 21, "bold" if not big else "display", col))
	parent.add_child(h)


static func _cap(s: String) -> String:
	return s if s == "" else s.substr(0, 1).to_upper() + s.substr(1)


func _join(parts: Array) -> String:
	if parts.size() <= 1:
		return "" if parts.is_empty() else String(parts[0])
	var head := parts.slice(0, parts.size() - 1).map(func(p): return String(p))
	return ", ".join(head) + " and " + String(parts[parts.size() - 1])


func _place_type() -> String:
	var w := hud.world if hud else null
	if w == null or w.format == null or w.location == null:
		return ""
	return "%s on %s" % [w.format.display_name, w.location.display_name]


static func _medal_color(tier: String) -> Color:
	match tier:
		"gold": return Pal.UI_STAR
		"silver": return Color("9aa3ad")
	return Color("c07a3e")


func _verdict(r: Dictionary) -> String:
	var sat: float = r.get("satisfaction", 0.0)
	var cr: Dictionary = r.get("career", {})
	if String((cr.get("review", {}) as Dictionary).get("state", "")) == "passed":
		return "The critics are unanimous. Legendary."
	if r.get("people_served", 0) == 0:
		return "A quiet day. Tomorrow will be busier."
	if r.get("fires", 0) > 0 and sat > 0.7:
		return "There was a fire and people still loved it."
	if sat > 0.85:
		return "Glowing reviews all round!"
	if sat > 0.65:
		return "Solid service. The regulars will be back."
	if r.get("groups_lost", 0) > 2:
		return "Too many people walked out. More hands, or more prep?"
	return "Rough day. Organise the kitchen and try again."


func _process(_delta: float) -> void:
	if visible and hud and hud.world and hud.world.day.phase != GameConst.Phase.RESULTS:
		visible = false
		_animating = false
