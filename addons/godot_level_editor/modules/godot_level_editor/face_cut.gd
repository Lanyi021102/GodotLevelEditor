@tool
extends RefCounted

const EDIT := preload("face_edit.gd")
const EPS := EDIT.EPS * 4.0

static func _on_segment(point: Vector3, a: Vector3, b: Vector3) -> bool:
	return point.distance_squared_to(Geometry3D.get_closest_point_to_segment(point, a, b)) <= EPS * EPS

static func _sign(distance: float) -> int:
	return int(signf(distance)) if absf(distance) > EPS else 0

static func _inside_face(point: Vector3, face: Dictionary) -> bool:
	var triangles: PackedVector3Array = face.faces
	var normal: Vector3 = face.normal
	for at in range(0, triangles.size(), 3):
		var inside := true
		for k in 3:
			var a := triangles[at + k]
			var edge := triangles[at + (k + 1) % 3] - a
			if edge.cross(point - a).dot(normal) > EPS * edge.length():
				inside = false
				break
		if inside: return true
	return false

## A single straight cut must stay within the picked surface, including on
## concave faces or faces with holes.
static func can_cut(face: Dictionary, boundary: Array[PackedVector3Array], a: Vector3, b: Vector3) -> bool:
	if face.is_empty() or a.distance_to(b) <= EPS * 2: return false
	var axis := (b - a).normalized()
	var length := a.distance_to(b)
	var normal: Vector3 = face.normal
	var divider := Plane(normal.cross(axis).normalized(), a)
	var start_on_boundary := false
	var end_on_boundary := false
	for edge in boundary:
		var p := edge[0]
		var q := edge[1]
		start_on_boundary = start_on_boundary or _on_segment(a, p, q)
		end_on_boundary = end_on_boundary or _on_segment(b, p, q)
		var dp := divider.distance_to(p)
		var dq := divider.distance_to(q)
		var sp := _sign(dp)
		var sq := _sign(dq)
		if sp == 0 and sq == 0:
			var u := axis.dot(p - a)
			var v := axis.dot(q - a)
			if minf(maxf(u, v), length) - maxf(minf(u, v), 0.0) > EPS: return false
		elif sp * sq <= 0:
			var point := p if sp == 0 else q if sq == 0 else p.lerp(q, dp / (dp - dq))
			var offset := axis.dot(point - a)
			if offset > EPS and offset < length - EPS: return false
	return start_on_boundary and end_on_boundary and _inside_face(a.lerp(b, 0.5), face)

## Tessellate convex pieces without discarding collinear edge vertices. They
## weld the split to the neighboring triangle and keep collision watertight.
static func _append_polygon(result: PackedVector3Array, polygon: Array[Vector3]) -> bool:
	while polygon.size() > 3:
		var removed := false
		for i in polygon.size():
			var prev := posmod(i - 1, polygon.size())
			var next := (i + 1) % polygon.size()
			var a := polygon[prev]
			var b := polygon[i]
			var c := polygon[next]
			if (b - a).cross(c - a).length() <= EPS * EPS: continue
			var skips_point := false
			for j in polygon.size():
				if j != prev and j != i and j != next and _on_segment(polygon[j], a, c):
					skips_point = true
					break
			if skips_point: continue
			result.append_array(PackedVector3Array([a, b, c]))
			polygon.remove_at(i)
			removed = true
			break
		if not removed: return false
	if polygon.size() != 3 or (polygon[1] - polygon[0]).cross(polygon[2] - polygon[0]).length() <= EPS * EPS:
		return false
	result.append_array(PackedVector3Array(polygon))
	return true

static func _between(point: Vector3, axis: Vector3, start: Vector3, length: float) -> bool:
	var offset := axis.dot(point - start)
	return offset >= -EPS and offset <= length + EPS

static func _canonical_point(point: Vector3, a: Vector3, b: Vector3) -> Vector3:
	if point.distance_squared_to(a) <= EPS * EPS: return a
	if point.distance_squared_to(b) <= EPS * EPS: return b
	return point

static func _split_triangles(faces: PackedVector3Array, face: Dictionary, boundary: Array[PackedVector3Array], a: Vector3, b: Vector3) -> Dictionary:
	var normal: Vector3 = face.normal
	var axis := (b - a).normalized()
	var length := a.distance_to(b)
	var divider := Plane(normal.cross(axis).normalized(), a)
	var splits := {}
	var sliced := {}
	var points := {EDIT.point_key(a): a, EDIT.point_key(b): b}
	for edge in boundary:
		for endpoint in [a, b]:
			if not endpoint.is_equal_approx(edge[0]) and not endpoint.is_equal_approx(edge[1]) and _on_segment(endpoint, edge[0], edge[1]):
				splits[EDIT.edge_key(edge[0], edge[1])] = endpoint
	for triangle in face.triangles:
		var at: int = triangle * 3
		var crossings := {}
		var positive := false
		var negative := false
		var inside_chord := true
		for k in 3:
			var p := faces[at + k]
			var q := faces[at + (k + 1) % 3]
			var dp := divider.distance_to(p)
			var dq := divider.distance_to(q)
			var sp := _sign(dp)
			var sq := _sign(dq)
			positive = positive or sp > 0
			negative = negative or sp < 0
			if sp == 0:
				if _between(p, axis, a, length):
					var canonical := _canonical_point(p, a, b)
					points[EDIT.point_key(canonical)] = canonical
				else: inside_chord = false
			elif sp * sq < 0:
				var key := EDIT.edge_key(p, q)
				var crossing: Vector3 = splits.get(key, _canonical_point(p.lerp(q, dp / (dp - dq)), a, b))
				if _between(crossing, axis, a, length): crossings[key] = crossing
				else: inside_chord = false
		if positive and negative and inside_chord:
			sliced[triangle] = true
			for key in crossings:
				splits[key] = crossings[key]
				points[EDIT.point_key(crossings[key])] = crossings[key]
	var result := PackedVector3Array()
	for at in range(0, faces.size(), 3):
		var polygon: Array[Vector3] = []
		for k in 3:
			var p := faces[at + k]
			var q := faces[at + (k + 1) % 3]
			polygon.append(p)
			var key := EDIT.edge_key(p, q)
			if splits.has(key): polygon.append(splits[key])
		if sliced.has(at / 3):
			var left: Array[Vector3] = []
			var right: Array[Vector3] = []
			for point in polygon:
				var side := _sign(divider.distance_to(point))
				if side <= 0: left.append(point)
				if side >= 0: right.append(point)
			if not _append_polygon(result, left) or not _append_polygon(result, right): return {}
		elif polygon.size() == 3:
			result.append_array(PackedVector3Array(polygon))
		elif not _append_polygon(result, polygon):
			return {}
	var ordered: Array[Vector3] = []
	ordered.assign(points.values())
	ordered.sort_custom(func(p: Vector3, q: Vector3): return axis.dot(p - a) < axis.dot(q - a))
	return {"faces": result, "points": PackedVector3Array(ordered)}

static func _add_path(paths: Array, points: PackedVector3Array, indices: Dictionary, edges: Dictionary) -> bool:
	if points.size() < 2: return false
	var path := PackedInt32Array()
	for i in points.size():
		var key := EDIT.point_key(points[i])
		if not indices.has(key): return false
		if i > 0 and not edges.has(EDIT.edge_key(points[i - 1], points[i])): return false
		path.append(indices[key])
	paths.append(path)
	return true

static func _transfer_path(paths: Array, points: PackedVector3Array, ends: PackedVector3Array, indices: Dictionary, edges: Dictionary) -> bool:
	if points.size() < 2: return false
	var part := PackedVector3Array([points[0]])
	for i in range(1, points.size()):
		var a := points[i - 1]
		var b := points[i]
		var junctions: Array[Vector3] = []
		for end in ends:
			if not end.is_equal_approx(a) and not end.is_equal_approx(b) and _on_segment(end, a, b):
				junctions.append(end)
		junctions.sort_custom(func(p: Vector3, q: Vector3): return a.distance_squared_to(p) < a.distance_squared_to(q))
		for junction in junctions:
			part.append(junction)
			if not _add_path(paths, part, indices, edges): return false
			part = PackedVector3Array([junction])
		part.append(b)
		if i < points.size() - 1 and (b.is_equal_approx(ends[0]) or b.is_equal_approx(ends[1])):
			if not _add_path(paths, part, indices, edges): return false
			part = PackedVector3Array([b])
	return _add_path(paths, part, indices, edges)

static func split(block: Node3D, triangle: int, a: Vector3, b: Vector3) -> Dictionary:
	var faces: PackedVector3Array = block.geometry().get_faces()
	var previous: Array = block.cut_paths()
	var face := EDIT.planar_face(faces, triangle, EDIT.cut_edges(faces, previous))
	if face.is_empty(): return {}
	var boundary := EDIT.boundary_edges(face.faces)
	if not can_cut(face, boundary, a, b): return {}
	var result := _split_triangles(faces, face, boundary, a, b)
	if result.is_empty(): return {}
	var changed: PackedVector3Array = result.faces
	var indices := {}
	var edges := {}
	for i in changed.size():
		indices[EDIT.point_key(changed[i])] = i
		var next := (i / 3) * 3 + (i + 1) % 3
		edges[EDIT.edge_key(changed[i], changed[next])] = true
	var paths := []
	var ends := PackedVector3Array([a, b])
	for path in previous:
		if not path is PackedInt32Array or not _transfer_path(paths, EDIT.path_points(faces, path), ends, indices, edges):
			return {}
	if not _add_path(paths, result.points, indices, edges): return {}
	var size: Vector3 = block.size
	for i in changed.size(): changed[i] /= size
	return {"size": size, "transform": block.transform,
			"mesh_edit": {"version": 1, "signature": block.geometry_signature(), "vertices": changed, "cuts": paths}}
