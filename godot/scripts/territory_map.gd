extends Node3D
class_name DaiDaiTerritoryMap

## Territory paint for the two-player territory mode: one owner per pond cell
## (-1 = unclaimed), drawn as tinted tiles on the pond bed. Painting wraps
## around the pond edges like the worms do, and newer paint overwrites older.

const TILE_SIZE := 1.0
const TILE_Y := -0.12
const TILE_ALPHA := 0.8
const POP_SECONDS := 0.35
const HIDDEN_SCALE := 0.001
## Saturated per-player paint so it reads against the teal pond bed.
const COLORS: Array[Color] = [Color(1.0, 0.9, 0.45), Color(1.0, 0.3, 0.58)]

var cols := 0
var rows := 0
var owners := PackedInt32Array()
var counts: Array[int] = [0, 0]
var palette: Array[Color] = COLORS.duplicate()
var reduced_quality := false
var tiles: MultiMeshInstance3D
## Tiles still growing in after being painted: tile index -> seconds elapsed.
var _popping: Dictionary = {}


func _ready() -> void:
	reduced_quality = DaiDaiWebQuality.use_reduced_quality()
	tiles = MultiMeshInstance3D.new()
	tiles.name = "Tiles"
	tiles.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mesh := PlaneMesh.new()
	mesh.size = Vector2(TILE_SIZE, TILE_SIZE)
	var material := ShaderMaterial.new()
	material.shader = Shader.new()
	# Unshaded and brightened so the paint still reads through the water tint and fog.
	material.shader.code = """
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never;
uniform float brightness = 1.6;
void fragment() {
	ALBEDO = COLOR.rgb * brightness;
	ALPHA = COLOR.a;
}
"""
	mesh.material = material
	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_colors = true
	multimesh.mesh = mesh
	tiles.multimesh = multimesh
	add_child(tiles)
	set_process(false)


func reset(new_cols: int, new_rows: int) -> void:
	cols = new_cols
	rows = new_rows
	owners.resize(cols * rows)
	owners.fill(-1)
	counts = [0, 0]
	_popping.clear()
	set_process(false)
	var multimesh := tiles.multimesh
	multimesh.instance_count = cols * rows
	# Unclaimed tiles are shrunk away so they cost no transparent fragments.
	for i in range(cols * rows):
		multimesh.set_instance_transform(i, _tile_transform(i, HIDDEN_SCALE))
		multimesh.set_instance_color(i, Color(0.0, 0.0, 0.0, 0.0))


func owner_at(cell: Vector2) -> int:
	if cols <= 0 or rows <= 0:
		return -1
	return owners[_index(roundi(cell.x), roundi(cell.y))]


## Share of the whole pond `owner` holds, in percent.
func percent(owner: int) -> float:
	if owners.is_empty() or owner < 0 or owner >= counts.size():
		return 0.0
	return 100.0 * counts[owner] / owners.size()


## Claims every cell within `radius` of `center` for `owner`; returns how many
## cells changed hands (unclaimed or taken from the other player).
func paint(center: Vector2, owner: int, radius: float) -> int:
	if owners.is_empty() or owner < 0 or owner >= counts.size():
		return 0
	var reach := ceili(radius)
	var radius_squared := radius * radius
	var cx := roundi(center.x)
	var cy := roundi(center.y)
	var claimed := 0
	for dy in range(-reach, reach + 1):
		for dx in range(-reach, reach + 1):
			if dx * dx + dy * dy > radius_squared:
				continue
			var index := _index(cx + dx, cy + dy)
			var previous := owners[index]
			if previous == owner:
				continue
			if previous >= 0:
				counts[previous] -= 1
			owners[index] = owner
			counts[owner] += 1
			claimed += 1
			_show_tile(index, owner)
	return claimed


func _index(x: int, y: int) -> int:
	return posmod(y, rows) * cols + posmod(x, cols)


func _tile_transform(index: int, scale: float) -> Transform3D:
	var basis := Basis.IDENTITY.scaled(Vector3(scale, 1.0, scale))
	return Transform3D(basis, Vector3(index % cols, TILE_Y, index / cols))


func _show_tile(index: int, owner: int) -> void:
	var color := palette[owner] if owner < palette.size() else Color.WHITE
	tiles.multimesh.set_instance_color(index, Color(color, TILE_ALPHA))
	# Reduced quality skips the grow-in animation.
	if reduced_quality:
		tiles.multimesh.set_instance_transform(index, _tile_transform(index, 1.0))
		return
	_popping[index] = 0.0
	tiles.multimesh.set_instance_transform(index, _tile_transform(index, 0.2))
	set_process(true)


func _process(delta: float) -> void:
	var multimesh := tiles.multimesh
	for index in _popping.keys():
		var elapsed := float(_popping[index]) + delta
		var t := minf(1.0, elapsed / POP_SECONDS)
		# Overshoot a little, like a paint splat landing.
		var scale := lerpf(0.2, 1.0, t) + sin(t * PI) * 0.18
		multimesh.set_instance_transform(index, _tile_transform(index, scale))
		if t >= 1.0:
			_popping.erase(index)
		else:
			_popping[index] = elapsed
	if _popping.is_empty():
		set_process(false)
