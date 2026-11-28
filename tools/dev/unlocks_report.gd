extends Node
## Dev tool: prints every upgrade and every plan as markdown tables (family,
## levels, prices, gates, effect), so docs/dev/UNLOCKS.md can be checked
## against the real content. Run:
##   tools/dev/gd.sh run res://tools/dev/unlocks_report.tscn


func _ready() -> void:
	print("## Upgrades")
	print("| id | name | family | place | prices | gates | effect (all levels) |")
	print("|---|---|---|---|---|---|---|")
	var ups: Array = Content.sorted_values(Content.upgrades)
	ups.sort_custom(func(a, b): return a.category < b.category or (a.category == b.category and a.price_for(1) < b.price_for(1)))
	var total := 0.0
	for u in ups:
		var ud := u as UpgradeDef
		var prices: Array[String] = []
		for l in range(1, maxi(ud.max_level, 1) + 1):
			prices.push_back(str(int(ud.price_for(l))))
			total += ud.price_for(l) if not ud.unlimited() else 0.0
		var fx: Array[String] = []
		for l in range(1, maxi(ud.max_level, 1) + 1):
			fx.push_back(ud.describe_level(l))
		print("| %s | %s | %s | %s | %s%s | %s | %s |" % [ud.id, ud.display_name, ud.category, ud.only_theme if ud.only_theme != "" else "all",
			"/".join(prices), " each" if ud.unlimited() else "", _gates(ud), " → ".join(fx) if not ud.unlimited() else ud.describe_level(1)])
	print("\n%d upgrades, $%d for every level" % [ups.size(), int(total)])
	print("\n## Plans")
	print("| id | name | branch | place | price | day | stars | needs | unlocks |")
	print("|---|---|---|---|---|---|---|---|---|")
	var bps: Array = Content.sorted_values(Content.blueprints)
	bps.sort_custom(func(a, b): return a.branch < b.branch or (a.branch == b.branch and a.price < b.price))
	var ptotal := 0.0
	for b in bps:
		var bd := b as BlueprintDef
		ptotal += bd.price
		print("| %s | %s | %s | %s | %d | %d | %s | %s | %s |" % [bd.id, bd.display_name, bd.branch, bd.only_theme if bd.only_theme != "" else "all", int(bd.price), bd.unlock_day,
			("%.1f" % bd.unlock_stars) if bd.unlock_stars > 0.0 else "-", ", ".join(bd.requires), ", ".join(bd.unlocks)])
	print("\n%d plans, $%d for all" % [bps.size(), int(ptotal)])
	get_tree().quit()


func _gates(u: UpgradeDef) -> String:
	var g: Array[String] = []
	if u.unlock_day > 1:
		g.push_back("day %d" % u.unlock_day)
	if u.unlock_stars > 0.0:
		g.push_back("%s★" % ("%.1f" % u.unlock_stars))
	if u.requires != &"":
		g.push_back("needs %s%s" % [u.requires, " L%d" % u.requires_level if u.requires_level > 1 else ""])
	if u.requires_blueprint != &"":
		g.push_back("plans %s" % u.requires_blueprint)
	return ", ".join(g) if not g.is_empty() else "-"
