class_name OverheadRail
extends Conveyor
## The Dining Car Express's overhead rail: a belt hung from the carriage
## roof, above head height. It carries things exactly like a belt (from
## behind or a side, out of its front, down onto whatever stands there), but
## people walk underneath it, so a line can cross the narrow galley's only
## aisle without closing it. It never bends into a corner: turn it with
## another rail fed from the side.


func shape() -> StringName:
	return &"straight"
