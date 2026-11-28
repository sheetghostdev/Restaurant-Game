extends RefCounted
## Seed module: upgrades.
## Run in name order by tools/dev/content_seed.gd; `s` is the seed tool,
## which offers the helpers (_item, _fixture, _recipe, ...).


static func run(s) -> void:
	s._upgrade("more_plates", "Six More Plates", 40.0, "extra_plates", 6, true, "Added to your plate rack. More plates, more buffer before washing up.")
	s._upgrade("more_mugs", "Four More Cups", 25.0, "extra_mugs", 4, true, "Four more mugs or glasses for your cup rack.")
