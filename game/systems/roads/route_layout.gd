class_name RouteLayout
extends Resource
## A hand-placed road graph: stops (shelters, junctions, salvage sites, bends) joined by
## straight road spans. RoadNetwork builds the road, shelters and sites from it, and the
## shelter map draws it. Edit game/data/routes/*.tres.

@export var stops: Array[RouteStop] = []
@export var spans: Array[RoadSpan] = []
## Road width and the height of its surface above the ground.
@export_range(3.0, 20.0, 0.5, "suffix:m") var road_width_m := 7.0


func stop(id: StringName) -> RouteStop:
	for s in stops:
		if s.id == id:
			return s
	return null


func stops_of(kind: RouteStop.Kind) -> Array[RouteStop]:
	var out: Array[RouteStop] = []
	for s in stops:
		if s.kind == kind:
			out.append(s)
	return out


## Stops joined to this one by a span.
func neighbours(id: StringName) -> Array[RouteStop]:
	var out: Array[RouteStop] = []
	for span in spans:
		if span.from == id:
			out.append(stop(span.to))
		elif span.to == id:
			out.append(stop(span.from))
	return out


func span_length(span: RoadSpan) -> float:
	return stop(span.from).position.distance_to(stop(span.to).position)


## Bounding box of every stop, on the ground plane (x, z).
func bounds() -> Rect2:
	var r := Rect2(stops[0].position, Vector2.ZERO)
	for s in stops:
		r = r.expand(s.position)
	return r
