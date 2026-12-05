extends Node3D
class_name DaiDaiTerrain

## Stage terrain built from a DaiDaiStages layout: solid lotus leaves and rocks
## (lethal like shed skin, and they stop lasers), waterweed that slows the worm,
## currents that push and speed it along, paired whirlpools that carry the head
## to the partner, and bridges through rock walls. Every query is torus-aware so
## terrain agrees with the worm's edge wrapping. Inactive in the classic pond.

const HIT_RADIUS := DaiDaiSnake.HEAD_RADIUS + DaiDaiSnake.BODY_RADIUS
## Beans, drops and pushed beans keep this far from a rock's centre.
const SPAWN_CLEARANCE := 0.95
const WHIRLPOOL_RADIUS := 0.5
const WHIRLPOOL_SPAWN_CLEARANCE := 1.6
const PROJECTILE_RADIUS := 0.6
## Tick interval multiplier while the head is in waterweed.
const WEED_SLOWDOWN := 1.6
## How far one tick in a current bends the heading toward the flow.
const CURRENT_PUSH := 0.3
## Tick interval shrinks by this share going with the flow and grows against it.
const CURRENT_SPEED := 0.3
const PAIR_COLORS: Array[Color] = [Color(0.35, 0.85, 1.0), Color(1.0, 0.55, 0.9)]

var active := false
var cols := 40
var rows := 30
var solid := {}
var weed := {}
var current := {}
var bridges := {}
var unreachable := {}
var whirlpools: Array[Dictionary] = []
var reduced_quality := false
var visuals: Node3D


func _ready() -> void:
	reduced_quality = DaiDaiWebQuality.use_reduced_quality()


func apply(layout: Dictionary) -> void:
	clear()
	active = true
	cols = int(layout["cols"])
	rows = int(layout["rows"])
	solid = (layout["solid"] as Dictionary).duplicate()
	weed = (layout["weed"] as Dictionary).duplicate()
	current = (layout["current"] as Dictionary).duplicate()
	bridges = (layout["bridges"] as Dictionary).duplicate()
	unreachable = (layout["unreachable"] as Dictionary).duplicate()
	for whirlpool in layout["whirlpools"]:
		whirlpools.append((whirlpool as Dictionary).duplicate())
	_build_visuals()


func clear() -> void:
	active = false
	solid.clear()
	weed.clear()
	current.clear()
	bridges.clear()
	unreachable.clear()
	whirlpools.clear()
	if visuals != null:
		visuals.free()
		visuals = null


func cell_of(point: Vector2) -> Vector2i:
	return Vector2i(posmod(roundi(point.x), cols), posmod(roundi(point.y), rows))


## True when a worm head sweeping from `from` to `to` touches a rock or lotus leaf.
func blocks_path(from: Vector2, to: Vector2) -> bool:
	if not active or solid.is_empty():
		return false
	var middle := cell_of(from + DaiDaiRules.wrapped_delta(from, to, cols, rows) * 0.5)
	for dx in range(-2, 3):
		for dy in range(-2, 3):
			var cell := Vector2i(posmod(middle.x + dx, cols), posmod(middle.y + dy, rows))
			if solid.has(cell) and DaiDaiRules.movement_hits(
				from, to, Vector2(cell), HIT_RADIUS, cols, rows,
			):
				return true
	return false


func solid_near(point: Vector2, radius: float) -> bool:
	if not active or solid.is_empty():
		return false
	var center := cell_of(point)
	for dx in range(-1, 2):
		for dy in range(-1, 2):
			var cell := Vector2i(posmod(center.x + dx, cols), posmod(center.y + dy, rows))
			if (
				solid.has(cell)
				and DaiDaiRules.wrapped_delta(point, Vector2(cell), cols, rows).length() < radius
			):
				return true
	return false


## Beans, drops, mushrooms and pushed beans never land here.
func blocks_spawn(cell: Vector2) -> bool:
	if not active:
		return false
	if solid_near(cell, SPAWN_CLEARANCE) or unreachable.has(cell_of(cell)):
		return true
	for whirlpool in whirlpools:
		var offset := DaiDaiRules.wrapped_delta(cell, Vector2(whirlpool["cell"]), cols, rows)
		if offset.length() < WHIRLPOOL_SPAWN_CLEARANCE:
			return true
	return false


func stops_projectile(point: Vector2) -> bool:
	if (
		not active
		or point.x < -0.5 or point.y < -0.5
		or point.x > cols - 0.5 or point.y > rows - 0.5
	):
		return false
	return solid_near(point, PROJECTILE_RADIUS)


func in_weed(point: Vector2) -> bool:
	return active and weed.has(cell_of(point))


func current_at(point: Vector2) -> Vector2:
	if not active:
		return Vector2.ZERO
	return current.get(cell_of(point), Vector2.ZERO)


## Multiplier for the worm's tick interval with its head at `head`.
func tick_factor(head: Vector2, direction: Vector2) -> float:
	if not active:
		return 1.0
	var cell := cell_of(head)
	var factor := 1.0
	if weed.has(cell):
		factor *= WEED_SLOWDOWN
	if current.has(cell):
		factor *= 1.0 - CURRENT_SPEED * direction.normalized().dot(current[cell])
	return factor


## Bends `direction` toward the current under `head`. The flow is weaker than
## the heading, so the result always stays within 90 degrees of it and can never
## turn the worm into its own neck.
func drift(head: Vector2, direction: Vector2) -> Vector2:
	var flow := current_at(head)
	if flow == Vector2.ZERO:
		return direction
	return (direction + flow * CURRENT_PUSH).normalized()


## When the step from `from` to `to` enters a whirlpool, returns the entry
## centre and the step to take out of its partner: {"entry", "from", "to"}.
func warp(from: Vector2, to: Vector2, direction: Vector2) -> Dictionary:
	if not active:
		return {}
	for whirlpool in whirlpools:
		var center := Vector2(whirlpool["cell"])
		if not DaiDaiRules.movement_hits(from, to, center, WHIRLPOOL_RADIUS, cols, rows):
			continue
		var exit := Vector2(whirlpools[int(whirlpool["partner"])]["cell"])
		return {
			"entry": center,
			"from": exit,
			"to": DaiDaiRules.wrap_position(exit + direction.normalized(), cols, rows),
		}
	return {}


# ── Visuals ──────────────────────────────────────────────────────────────────

func _build_visuals() -> void:
	visuals = Node3D.new()
	visuals.name = "TerrainVisuals"
	add_child(visuals)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([cols, rows, solid.size(), weed.size()])
	_build_rocks(rng)
	_build_lotus(rng)
	_build_weeds()
	_build_currents()
	_build_whirlpools()
	_build_bridges(rng)


func _cells_of_kind(kind: int) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	for cell in solid:
		if int(solid[cell]) == kind:
			cells.append(cell)
	return cells


func _multimesh(mesh: Mesh, count: int, colors: bool = false) -> MultiMeshInstance3D:
	var instance := MultiMeshInstance3D.new()
	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_colors = colors
	multimesh.mesh = mesh
	multimesh.instance_count = count
	instance.multimesh = multimesh
	instance.cast_shadow = (
		GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if reduced_quality
		else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	)
	visuals.add_child(instance)
	return instance


func _build_rocks(rng: RandomNumberGenerator) -> void:
	var cells := _cells_of_kind(DaiDaiStages.SOLID_ROCK)
	if cells.is_empty():
		return
	var rock := SphereMesh.new()
	rock.radius = 0.55
	rock.height = 0.9
	rock.radial_segments = 8 if reduced_quality else 14
	rock.rings = 5 if reduced_quality else 8
	var material := StandardMaterial3D.new()
	material.vertex_color_use_as_albedo = true
	material.roughness = 0.92
	rock.material = material
	var instance := _multimesh(rock, cells.size(), true)
	instance.name = "Rocks"
	for i in range(cells.size()):
		var basis := Basis(Vector3.UP, rng.randf_range(0.0, TAU)).scaled(
			Vector3(rng.randf_range(0.85, 1.05), rng.randf_range(0.8, 1.1), rng.randf_range(0.85, 1.05))
		)
		var cell := cells[i]
		instance.multimesh.set_instance_transform(
			i, Transform3D(basis, Vector3(cell.x, 0.18, cell.y))
		)
		var shade := rng.randf_range(0.8, 1.15)
		instance.multimesh.set_instance_color(i, Color(0.26, 0.25, 0.22) * shade)


func _build_lotus(rng: RandomNumberGenerator) -> void:
	var cells := _cells_of_kind(DaiDaiStages.SOLID_LOTUS)
	if cells.is_empty():
		return
	var pad_material := StandardMaterial3D.new()
	pad_material.albedo_color = Color(0.22, 0.58, 0.3)
	pad_material.roughness = 0.55
	pad_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	var pad := _lotus_pad_mesh()
	pad.surface_set_material(0, pad_material)
	var pads := _multimesh(pad, cells.size())
	pads.name = "LotusPads"
	# A short stem under each leaf reads as "rooted", not floating debris.
	var stem := CylinderMesh.new()
	stem.top_radius = 0.07
	stem.bottom_radius = 0.1
	stem.height = 0.7
	stem.radial_segments = 6
	var stem_material := StandardMaterial3D.new()
	stem_material.albedo_color = Color(0.16, 0.42, 0.22)
	stem.material = stem_material
	var stems := _multimesh(stem, cells.size())
	stems.name = "LotusStems"
	var flower_cells: Array[Vector2i] = []
	for i in range(cells.size()):
		var cell := cells[i]
		var scale := rng.randf_range(0.95, 1.12)
		pads.multimesh.set_instance_transform(
			i,
			Transform3D(
				Basis(Vector3.UP, rng.randf_range(0.0, TAU)).scaled(Vector3.ONE * scale),
				Vector3(cell.x, 0.66, cell.y),
			),
		)
		stems.multimesh.set_instance_transform(
			i, Transform3D(Basis.IDENTITY, Vector3(cell.x, 0.3, cell.y))
		)
		if not reduced_quality and rng.randf() < 0.35:
			flower_cells.append(cell)
	if flower_cells.is_empty():
		return
	var petal := SphereMesh.new()
	petal.radius = 0.11
	petal.height = 0.22
	petal.radial_segments = 8
	petal.rings = 4
	var petal_material := StandardMaterial3D.new()
	petal_material.albedo_color = Color(1.0, 0.62, 0.78)
	petal_material.emission_enabled = true
	petal_material.emission = Color(0.4, 0.12, 0.2)
	petal.material = petal_material
	const PETALS := 6
	var flowers := _multimesh(petal, flower_cells.size() * PETALS)
	flowers.name = "LotusFlowers"
	for i in range(flower_cells.size()):
		var cell := flower_cells[i]
		for k in range(PETALS):
			var angle := TAU * k / PETALS
			var basis := Basis(Vector3.UP, angle) * Basis(Vector3.RIGHT, -0.5)
			basis = basis.scaled(Vector3(0.8, 1.0, 1.7))
			flowers.multimesh.set_instance_transform(
				i * PETALS + k,
				Transform3D(
					basis,
					Vector3(cell.x + sin(angle) * 0.12, 0.8, cell.y + cos(angle) * 0.12),
				),
			)


func _lotus_pad_mesh() -> ArrayMesh:
	const SEGMENTS := 24
	const RADIUS := 0.62
	const NOTCH := 0.5
	var vertices := PackedVector3Array([Vector3(0.0, 0.03, 0.0)])
	var normals := PackedVector3Array([Vector3.UP])
	var indices := PackedInt32Array()
	for i in range(SEGMENTS + 1):
		var angle := NOTCH / 2.0 + (TAU - NOTCH) * i / float(SEGMENTS)
		vertices.append(Vector3(sin(angle) * RADIUS, -0.02, cos(angle) * RADIUS))
		normals.append(Vector3.UP)
	for i in range(SEGMENTS):
		indices.append_array(PackedInt32Array([0, i + 1, i + 2]))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


func _build_weeds() -> void:
	if weed.is_empty():
		return
	var blade := _blade_mesh()
	var shader := Shader.new()
	shader.code = """
shader_type spatial;
render_mode blend_mix, cull_disabled, depth_draw_opaque;
varying float height;
void vertex() {
	height = UV.y;
	float phase = float(INSTANCE_ID) * 1.731;
	float bend = UV.y * UV.y;
	VERTEX.x += sin(TIME * 1.3 + phase) * 0.16 * bend;
	VERTEX.z += cos(TIME * 1.1 + phase * 0.7) * 0.1 * bend;
}
void fragment() {
	ALBEDO = mix(vec3(0.05, 0.28, 0.14), vec3(0.32, 0.72, 0.3), height);
	EMISSION = ALBEDO * 0.12;
	ROUGHNESS = 0.7;
	ALPHA = 0.85;
}
"""
	var material := ShaderMaterial.new()
	material.shader = shader
	blade.surface_set_material(0, material)
	var per_cell := 1 if reduced_quality else 3
	var cells := weed.keys()
	var instance := _multimesh(blade, cells.size() * per_cell)
	instance.name = "Waterweed"
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var rng := RandomNumberGenerator.new()
	rng.seed = cells.size()
	for i in range(cells.size()):
		var cell: Vector2i = cells[i]
		for k in range(per_cell):
			var offset := Vector2(rng.randf_range(-0.4, 0.4), rng.randf_range(-0.4, 0.4))
			var basis := Basis(Vector3.UP, rng.randf_range(0.0, TAU)).scaled(
				Vector3(1.0, rng.randf_range(0.75, 1.2), 1.0)
			)
			instance.multimesh.set_instance_transform(
				i * per_cell + k,
				Transform3D(basis, Vector3(cell.x + offset.x, -0.05, cell.y + offset.y)),
			)
	# A soft dark bed under the weed marks the slow zone even when blades thin out.
	_add_zone_tiles(cells, Color(0.02, 0.16, 0.08, 0.5), "WeedBed")


func _blade_mesh() -> ArrayMesh:
	const SEGMENTS := 5
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()
	for i in range(SEGMENTS + 1):
		var t := i / float(SEGMENTS)
		var width := lerpf(0.09, 0.015, t)
		vertices.append(Vector3(-width, t * 1.05, 0.0))
		vertices.append(Vector3(width, t * 1.05, 0.0))
		normals.append(Vector3.BACK)
		normals.append(Vector3.BACK)
		uvs.append(Vector2(0.0, t))
		uvs.append(Vector2(1.0, t))
	for i in range(SEGMENTS):
		var base := i * 2
		indices.append_array(PackedInt32Array([base, base + 2, base + 1, base + 1, base + 2, base + 3]))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


func _add_zone_tiles(cells: Array, color: Color, node_name: String) -> void:
	# Overlapping round blobs read as a natural patch instead of square tiles.
	var tile := PlaneMesh.new()
	tile.size = Vector2.ONE * 1.8
	var shader := Shader.new()
	shader.code = """
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, shadows_disabled;
uniform vec4 tint : source_color;
void fragment() {
	float r = length(UV - vec2(0.5)) * 2.0;
	ALBEDO = tint.rgb;
	ALPHA = tint.a * (1.0 - smoothstep(0.35, 1.0, r)) * 0.7;
}
"""
	var material := ShaderMaterial.new()
	material.shader = shader
	material.set_shader_parameter("tint", color)
	tile.material = material
	var instance := _multimesh(tile, cells.size())
	instance.name = node_name
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for i in range(cells.size()):
		var cell: Vector2i = cells[i]
		instance.multimesh.set_instance_transform(
			i, Transform3D(Basis.IDENTITY, Vector3(cell.x, 0.02, cell.y))
		)


func _build_currents() -> void:
	var by_direction := {}
	for cell in current:
		var direction: Vector2 = current[cell]
		if not by_direction.has(direction):
			by_direction[direction] = []
		(by_direction[direction] as Array).append(cell)
	for direction in by_direction:
		var cells: Array = by_direction[direction]
		var tile := PlaneMesh.new()
		tile.size = Vector2.ONE
		var shader := Shader.new()
		shader.code = """
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled;
uniform vec2 flow = vec2(1.0, 0.0);
uniform float strength = 1.0;
varying vec3 world;
void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}
void fragment() {
	vec2 p = world.xz;
	float along = dot(p, flow) - TIME * 1.6;
	float across = dot(p, vec2(-flow.y, flow.x));
	float chevron = fract(along * 0.5 - abs(fract(across * 0.5) - 0.5) * 0.8);
	float stripe = smoothstep(0.0, 0.12, chevron) * (1.0 - smoothstep(0.2, 0.34, chevron));
	ALBEDO = mix(vec3(0.3, 0.75, 0.85), vec3(0.85, 1.0, 1.0), stripe);
	ALPHA = (0.14 + stripe * 0.4) * strength;
}
"""
		var material := ShaderMaterial.new()
		material.shader = shader
		material.set_shader_parameter("flow", direction)
		material.set_shader_parameter("strength", 0.75 if reduced_quality else 1.0)
		tile.material = material
		var instance := _multimesh(tile, cells.size())
		instance.name = "Current"
		instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		for i in range(cells.size()):
			var cell: Vector2i = cells[i]
			instance.multimesh.set_instance_transform(
				i, Transform3D(Basis.IDENTITY, Vector3(cell.x, 0.03, cell.y))
			)


func _build_whirlpools() -> void:
	if whirlpools.is_empty():
		return
	var shader := Shader.new()
	shader.code = """
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled;
uniform vec3 tint = vec3(0.35, 0.85, 1.0);
uniform float spin = 1.0;
void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	float angle = atan(p.y, p.x);
	float arms = sin(angle * 3.0 + r * 9.0 * spin - TIME * 4.0 * spin);
	float swirl = smoothstep(0.2, 0.9, arms * 0.5 + 0.5);
	float fade = 1.0 - smoothstep(0.55, 1.0, r);
	float eye = 1.0 - smoothstep(0.0, 0.25, r);
	ALBEDO = mix(tint * 0.5, vec3(0.92, 1.0, 1.0), swirl * 0.6) * (1.0 - eye * 0.7);
	ALPHA = clamp((0.4 + swirl * 0.55) * fade + eye * 0.7, 0.0, 1.0);
}
"""
	for i in range(whirlpools.size()):
		var whirlpool := whirlpools[i]
		var cell: Vector2i = whirlpool["cell"]
		var disc := MeshInstance3D.new()
		disc.name = "Whirlpool%d" % i
		var plane := PlaneMesh.new()
		plane.size = Vector2.ONE * 2.6
		disc.mesh = plane
		var material := ShaderMaterial.new()
		material.shader = shader
		var tint := PAIR_COLORS[int(whirlpool["pair"]) % PAIR_COLORS.size()]
		material.set_shader_parameter("tint", Vector3(tint.r, tint.g, tint.b))
		# Partners spin opposite ways: one swallows, the other spits out.
		material.set_shader_parameter("spin", 1.0 if i % 2 == 0 else -1.0)
		disc.material_override = material
		disc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		disc.position = Vector3(cell.x, 0.05, cell.y)
		visuals.add_child(disc)
		if reduced_quality:
			continue
		var ring := MeshInstance3D.new()
		var torus := TorusMesh.new()
		torus.inner_radius = 1.05
		torus.outer_radius = 1.2
		torus.rings = 24
		torus.ring_segments = 6
		ring.mesh = torus
		var ring_material := StandardMaterial3D.new()
		ring_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		ring_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		ring_material.albedo_color = Color(tint, 0.8)
		ring.material_override = ring_material
		ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		ring.position = Vector3(cell.x, 0.08, cell.y)
		visuals.add_child(ring)


func _build_bridges(rng: RandomNumberGenerator) -> void:
	if bridges.is_empty():
		return
	var plank := BoxMesh.new()
	plank.size = Vector3(0.26, 0.08, 2.4)
	var material := StandardMaterial3D.new()
	material.vertex_color_use_as_albedo = true
	material.roughness = 0.85
	plank.material = material
	var per_cell := 2 if reduced_quality else 3
	var cells := bridges.keys()
	var instance := _multimesh(plank, cells.size() * per_cell, true)
	instance.name = "Bridges"
	for i in range(cells.size()):
		var cell: Vector2i = cells[i]
		# Planks run across the wall so they read as a crossing.
		var across_wall := Basis.IDENTITY if bool(bridges[cell]) else Basis(Vector3.UP, PI / 2.0)
		for k in range(per_cell):
			var shift := (k - (per_cell - 1) / 2.0) * (0.9 / per_cell)
			var offset := across_wall * Vector3(shift, 0.0, 0.0)
			instance.multimesh.set_instance_transform(
				i * per_cell + k,
				Transform3D(across_wall, Vector3(cell.x + offset.x, 0.06, cell.y + offset.z)),
			)
			instance.multimesh.set_instance_color(
				i * per_cell + k, Color(0.55, 0.36, 0.2) * rng.randf_range(0.85, 1.1)
			)
