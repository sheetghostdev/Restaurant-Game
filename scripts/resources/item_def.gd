class_name ItemDef
extends Resource
## A physical thing players can carry: ingredients, prepared food, dishware,
## containers, tools and packages. See docs/dev/MENUS.md for adding one.

@export var id: StringName
@export var display_name := ""
@export_enum("food", "dish", "crate", "tool", "package", "trash") var item_class := "food"
@export var model: StringName                     ## Models key.
@export var color := Color.WHITE                  ## Identity colour (labels, icons, alerts).
@export var tags: PackedStringArray = []          ## e.g. choppable, plateable, cold.
@export var heavy := false                        ## Two-handed: slows the carrier.
@export var blocks_when_dropped := false          ## Becomes an obstacle on the floor.
@export var unit_cost := 1.0                      ## Used for waste accounting.
@export_group("Preparation")
@export var chop_into: StringName                 ## Item produced on a cutting board.
@export var made_from: StringName                 ## Raw ingredient it comes from, when not chopped (menu board).
@export var chop_work := 2.0                      ## Seconds of chopping.
@export var cook_profile: CookProfile
@export var plate_layer := 0                      ## Stacking order when plated.
@export var grow_seconds := 0.0                   ## > 0: hydroponic planters can grow it (seconds per unit).
@export_group("Batches")
## Whisked in a mixing bowl from these ingredients (flour + egg = muffin
## batter). An id can appear twice for two of it.
@export var mixed_from: Array[StringName] = []
@export var mix_work := 2.5                       ## Seconds of whisking.
@export var portions := 0                         ## > 0: a batch (a tray of muffins) you USE to take one at a time.
@export var portion_item: StringName              ## What each portion is (a muffin), keeping the batch's cooking.
@export var base_model: StringName                ## Part of the model the cook colour doesn't tint (the tin).
## How a batch shows what is left: "spots" (muffins in a tin), "cake" (a
## whole pie, then its slices: cut_model_<n>), "level" (soup in a pot, the
## surface sinks as it is served).
@export_enum("spots", "cake", "level") var portion_style := "spots"
@export var cut_work := 0.0                       ## > 0: cut it into portions on a dessert stand first (seconds).
@export var cut_model: StringName                 ## "pie_cut": shown as pie_cut_<portions left> once cut.
@export var portion_work := 0.0                   ## > 0: each portion takes this long holding USE (scooping).
@export_group("Stations")
## Made at a menu station (soup pot, milk pan, blender) from these items.
## Repeats count. The station kind is made_at.
@export var made_of: Array[StringName] = []
@export var made_at: StringName                   ## "pot", "pan", "blender": which station makes it.
@export var made_work := 2.5                      ## Seconds of work at the station (blending).
## Filled by hand wherever it sits: put these on it (a pie shell takes
## two portions of sliced apple) and it becomes fill_into.
@export var fill_with: Array[StringName] = []
@export var fill_into: StringName
@export var becomes: StringName                   ## Put into its appliance it turns into this (batter -> waffle).
@export var melt_seconds := 0.0                   ## > 0: on a dish out of the cold it melts after this long.
@export_group("Plating")
## Plates lay out their food by the style of the leading item (highest
## plate_rank): "burger", "pizza", ... or "ring" when nothing leads.
@export var plate_style: StringName
@export var plate_rank := 0
## style -> how this item is drawn in that style: {"model", "pos" (Vector3),
## "yaw", "scale" (float or Vector3), "height" (raises what comes next),
## "order" (drawn bottom to top), "base" (untinted model under it), "cap"
## (model drawn on top of the stack, tinted like this item), "tint" (take
## the cook colour of this other item)}. "*" applies to every style.
@export var plating := {}
@export var mug_fill: StringName                  ## Drink surface when it is in a mug.
@export var mug_rank := 0                         ## Which content's surface shows.
@export var mug_tint := false                     ## Tint the surface with this item's cook colour.
@export var vessel: StringName                    ## Its own glass (beer_pint): replaces the mug.
@export var vessel_levels := false                ## The glass has _1.._3 variants as it is drunk.
@export_group("Freshness")
@export var perishable := false
@export var spoil_seconds := 300.0                ## Time out of cold storage before spoiling.
@export_multiline var description := ""


func has_tag(t: String) -> bool:
	return tags.has(t)


func is_food() -> bool:
	return item_class == "food"


## What it is made of, wherever that happens (mixing bowl or a station).
func ingredients() -> Array[StringName]:
	return mixed_from if not mixed_from.is_empty() else made_of


## The drawing spec for this item in plate `style` ({} if none).
func plate_spec(style: StringName) -> Dictionary:
	var s = plating.get(String(style), plating.get(style, plating.get("*", {})))
	return s if s is Dictionary else {}
