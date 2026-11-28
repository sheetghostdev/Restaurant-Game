class_name BlueprintDef
extends Resource
## Plans for one or more machine parts. A fixture whose `blueprint` names
## this is hidden from the catalog (and can't be ordered) until the plans are
## bought in the Workshop. Plans form a tree through `requires`.

@export var id: StringName
@export var display_name := ""
@export var price := 100.0
@export var requires: Array[StringName] = []      ## Plans that must be owned first.
@export var unlock_stars := 0.0
@export var unlock_day := 1
@export var only_theme := ""                      ## Only offered at places with this theme ("space").
@export var unlocks: Array[StringName] = []       ## Fixture ids these plans let you buy.
@export var icon := ""                            ## Workshop icon key; the first unlocked fixture if empty.
## Which branch of the Workshop it sits on: moving, feeding, deciding,
## making, serving. Plans for a part only one place has are "place".
@export_enum("moving", "feeding", "deciding", "making", "serving", "place") var branch := "moving"
@export_multiline var description := ""


func icon_key() -> String:
	if icon != "":
		return icon
	return "fixture:%s" % unlocks[0] if not unlocks.is_empty() else "model:flatpack"
