extends Node3D
class_name DaiDaiSeasons

## Day/night and seasons for the pond.
##
## Cosmetic (every mode, never changes rules): the season follows the local
## calendar month — spring petals, summer fireflies, autumn leaves drifting on
## the water, winter snow and a thin frost — and a gentle day/night cycle
## follows the run's game clock (dusk after about two minutes, a short mild
## night with glowing beans and fireflies, then dawn).
##
## Daily-challenge rules (DaiDaiDailyChallenge.SEASON_RULES) make one of them
## matter: "night" keeps the pond dark all run, "autumn" drops leaves that hide
## beans until the worm swims by and pushes them away, and "winter" freezes the
## pond so the worm's heading turns at most ICE_MAX_TURN per tick.
##
## Darkness, glows and snow are one full-screen canvas shader under the HUD
## (no 3D lights), so it costs the same on the Compatibility renderer. Leaves
## are stepped on player one's ticks with a seeded RNG, and fireflies follow
## the game clock, so daily runs stay reproducible.

const SPRING := "spring"
const SUMMER := "summer"
const AUTUMN := "autumn"
const WINTER := "winter"
const RULE_NIGHT := "night"
const DAY_CYCLE_MS := 180000.0
const DUSK_START_MS := 110000.0
const NIGHT_START_MS := 125000.0
const DAWN_START_MS := 165000.0
const COSMETIC_NIGHT_DARKNESS := 0.42
const RULE_NIGHT_DARKNESS := 0.78
const ICE_MAX_TURN := PI / 6.0
const COSMETIC_FROST := 0.3
const RULE_FROST := 0.85
const MAX_LIGHTS := 32
const REDUCED_MAX_LIGHTS := 16
const HAZARD_LIGHTS := 8
const REDUCED_HAZARD_LIGHTS := 4
const FIREFLY_COUNT := 8
const REDUCED_FIREFLY_COUNT := 4
const HEAD_LIGHT_RADIUS := 6.0
const BEAN_LIGHT_RADIUS := 1.4
const HAZARD_LIGHT_RADIUS := 1.2
const FIREFLY_LIGHT_RADIUS := 2.2
const BEAN_Y := 0.4
const LEAF_Y := 4.8
const LEAF_COVER_RADIUS := 0.95
const LEAF_PUSH_RADIUS := 1.5
const LEAF_PUSH_SPEED := 0.45
const LEAF_DRAG := 0.82
const WIND_SPEED := 0.012
const RULE_START_LEAVES := 8
const RULE_MAX_LEAVES := 12
const COSMETIC_START_LEAVES := 3
const COSMETIC_MAX_LEAVES := 5
const LEAF_FALL_EVERY_TICKS := 40
const LEAF_FALL_SECONDS := 1.2
const LEAF_COLORS: Array[Color] = [
	Color(0.86, 0.38, 0.1), Color(0.78, 0.2, 0.12), Color(0.9, 0.62, 0.16), Color(0.55, 0.32, 0.14),
]

## Cosmetic seasons and day/night. Headless tests start with it off.
var cosmetic := OS.get_environment("DAIDAI_TEST") != "1"
## Calendar month override for the cosmetic season (0 = system date).
var calendar_month := 0
var rule := ""
var season := ""
var darkness := 0.0
var leaves: Array[Dictionary] = []
var leaf_ticks := 0
var wind := Vector2.ZERO
var leaf_rng := RandomNumberGenerator.new()
var firefly_phases: Array[Vector4] = []
var reduced_quality := false
var game
var camera: Camera3D
var overlay_layer: CanvasLayer
var overlay: ColorRect
var overlay_material: ShaderMaterial
var leaf_root: Node3D
var leaf_mesh: ArrayMesh
var leaf_materials: Array[StandardMaterial3D] = []
var cosmetic_leaf_materials: Array[StandardMaterial3D] = []
var light_data := PackedVector4Array()
var glow_data := PackedVector4Array()


func setup(owner_game) -> void:
	game = owner_game
	camera = game.get_node("Camera3D") as Camera3D
	reduced_quality = DaiDaiWebQuality.use_reduced_quality()
	leaf_root = Node3D.new()
	leaf_root.name = "Leaves"
	add_child(leaf_root)
	leaf_mesh = _create_leaf_mesh()
	for color in LEAF_COLORS:
		leaf_materials.append(_leaf_material(color, 1.0))
		cosmetic_leaf_materials.append(_leaf_material(color, 0.6))
	_build_overlay()
	light_data.resize(MAX_LIGHTS)
	glow_data.resize(MAX_LIGHTS)


static func season_for_month(month: int) -> String:
	match month:
		3, 4, 5:
			return SPRING
		6, 7, 8:
			return SUMMER
		9, 10, 11:
			return AUTUMN
	return WINTER


## Cosmetic night strength (0 day .. 1 night) at a point on the run's clock.
static func cycle_night(clock_ms: float) -> float:
	var t := fposmod(clock_ms, DAY_CYCLE_MS)
	if t < DUSK_START_MS:
		return 0.0
	if t < NIGHT_START_MS:
		return smoothstep(DUSK_START_MS, NIGHT_START_MS, t)
	if t < DAWN_START_MS:
		return 1.0
	return 1.0 - smoothstep(DAWN_START_MS, DAY_CYCLE_MS, t)


## Applies the run's rule ("" for none) after the worms and beans are reset.
## `seed` makes the leaves reproducible (daily runs); 0 randomizes them.
func start_run(new_rule: String, seed: int = 0) -> void:
	rule = new_rule
	if rule == AUTUMN or rule == WINTER:
		season = rule
	elif cosmetic:
		var month := calendar_month
		if month <= 0:
			month = int(Time.get_date_dict_from_system()["month"])
		season = season_for_month(month)
	else:
		season = ""
	for player in game.players:
		(player.snake as DaiDaiSnake).max_turn = ICE_MAX_TURN if is_icy() else 0.0
	var frost := 0.0
	if season == WINTER:
		frost = RULE_FROST if rule == WINTER else COSMETIC_FROST
	(game.effects as DaiDaiEffects).set_water_frost(frost)

	_clear_leaves()
	leaf_ticks = 0
	if seed != 0:
		leaf_rng.seed = seed
	else:
		leaf_rng.randomize()
	wind = Vector2.from_angle(leaf_rng.randf() * TAU) * WIND_SPEED
	firefly_phases.clear()
	for _i in range(int(FIREFLY_COUNT * 1.5)):
		firefly_phases.append(
			Vector4(
				leaf_rng.randf() * TAU, leaf_rng.randf() * TAU,
				leaf_rng.randf_range(0.05, 0.12), leaf_rng.randf_range(0.04, 0.1),
			)
		)
	if season == AUTUMN:
		var count := RULE_START_LEAVES if rule == AUTUMN else COSMETIC_START_LEAVES
		for _i in range(count):
			_drop_leaf(false)
	darkness = night_darkness()
	_update_visuals(0.0)


func is_icy() -> bool:
	return rule == WINTER


func max_leaves() -> int:
	return RULE_MAX_LEAVES if rule == AUTUMN else COSMETIC_MAX_LEAVES


func night_darkness() -> float:
	if rule == RULE_NIGHT:
		return RULE_NIGHT_DARKNESS
	if cosmetic:
		return cycle_night(game.game_clock_ms) * COSMETIC_NIGHT_DARKNESS
	return 0.0


## True when a floating leaf hides `cell` from view.
func covers(cell: Vector2) -> bool:
	for leaf in leaves:
		var offset := DaiDaiRules.wrapped_delta(cell, leaf["pos"], game.cols, game.rows)
		if offset.length() < LEAF_COVER_RADIUS * float(leaf["size"]):
			return true
	return false


## Called after a worm head moves. Leaves near the head are pushed aside;
## `drift` (player one's ticks) also advances wind drift and falling leaves.
func on_worm_moved(previous_head: Vector2, head: Vector2, drift: bool) -> void:
	if leaves.is_empty() and season != AUTUMN:
		return
	var heading := DaiDaiRules.wrapped_delta(previous_head, head, game.cols, game.rows).normalized()
	for leaf in leaves:
		var offset := DaiDaiRules.wrapped_delta(head, leaf["pos"], game.cols, game.rows)
		if offset.length() >= LEAF_PUSH_RADIUS:
			continue
		var away := offset.normalized() if offset.length() > 0.05 else heading.orthogonal()
		leaf["velocity"] = (away + heading * 0.35).normalized() * LEAF_PUSH_SPEED
	if not drift:
		return
	for leaf in leaves:
		var velocity: Vector2 = leaf["velocity"]
		leaf["pos"] = DaiDaiRules.wrap_position(
			(leaf["pos"] as Vector2) + velocity + wind, game.cols, game.rows,
		)
		leaf["velocity"] = velocity * LEAF_DRAG
		leaf["spin"] = float(leaf["spin"]) + velocity.length() * float(leaf["spin_dir"])
	if season != AUTUMN:
		return
	leaf_ticks += 1
	if leaf_ticks % LEAF_FALL_EVERY_TICKS == 0:
		if leaves.size() >= max_leaves():
			# The oldest leaf sinks to make room for the new one.
			var oldest: Dictionary = leaves.pop_front()
			(oldest["node"] as Node).queue_free()
		_drop_leaf(true)


## Adds a leaf. Rule leaves land on a seeded bean that no leaf hides yet.
func _drop_leaf(animate: bool) -> void:
	var spawner := game.bean_spawner as DaiDaiBeanSpawner
	var cell := Vector2(
		leaf_rng.randi_range(0, game.cols - 1), leaf_rng.randi_range(0, game.rows - 1),
	)
	if rule == AUTUMN:
		var open: Array[Vector2] = []
		for bean in spawner.beans:
			var bean_cell := Vector2(bean["x"], bean["y"])
			if not covers(bean_cell):
				open.append(bean_cell)
		if not open.is_empty():
			cell = open[leaf_rng.randi_range(0, open.size() - 1)]
	else:
		# Cosmetic leaves are decoration only, so they do not land on beans.
		for _attempt in range(8):
			if not spawner.has_cell(cell):
				break
			cell = Vector2(
				leaf_rng.randi_range(0, game.cols - 1), leaf_rng.randi_range(0, game.rows - 1),
			)
	var full_size := rule == AUTUMN
	var node := MeshInstance3D.new()
	node.mesh = leaf_mesh
	var colors := leaf_materials if full_size else cosmetic_leaf_materials
	node.material_override = colors[leaf_rng.randi_range(0, colors.size() - 1)]
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	leaf_root.add_child(node)
	leaves.append(
		{
			"pos": cell,
			"visual": cell,
			"velocity": Vector2.ZERO,
			"size": 1.0 if full_size else 0.55,
			"spin": leaf_rng.randf() * TAU,
			"spin_dir": 1.0 if leaf_rng.randf() < 0.5 else -1.0,
			"fall": 1.0 if animate else 0.0,
			"node": node,
		},
	)


func _clear_leaves() -> void:
	for leaf in leaves:
		(leaf["node"] as Node).free()
	leaves.clear()


func _process(delta: float) -> void:
	if game == null:
		return
	darkness = night_darkness()
	_update_visuals(delta)


func _update_visuals(delta: float) -> void:
	_update_leaves(delta)
	_update_overlay()


func _update_leaves(delta: float) -> void:
	if leaves.is_empty():
		return
	# Orthographic camera: lift each leaf along the view ray so it sits on the
	# water exactly over the grid cell it hides.
	var toward_camera := camera.global_transform.basis.z.normalized()
	var lift := toward_camera * ((LEAF_Y - BEAN_Y) / maxf(0.1, toward_camera.y))
	var follow := 1.0 - exp(-10.0 * delta) if delta > 0.0 else 1.0
	var seconds := Time.get_ticks_msec() * 0.001
	for i in range(leaves.size()):
		var leaf := leaves[i]
		var target: Vector2 = leaf["pos"]
		var visual: Vector2 = leaf["visual"]
		if visual.distance_to(target) > 3.0:
			visual = target
		else:
			visual = visual.lerp(target, follow)
		leaf["visual"] = visual
		var fall := maxf(0.0, float(leaf["fall"]) - delta / LEAF_FALL_SECONDS)
		leaf["fall"] = fall
		var node := leaf["node"] as MeshInstance3D
		var bob := sin(seconds * 1.3 + i * 1.7) * 0.05
		node.position = Vector3(visual.x, BEAN_Y, visual.y) + lift
		node.position += Vector3(sin(seconds * 4.0 + i) * fall * 1.2, fall * fall * 9.0 + bob, 0.0)
		node.rotation = Vector3(
			sin(seconds * 1.1 + i) * 0.05 + fall * 0.6, float(leaf["spin"]), fall * 0.4,
		)
		node.scale = Vector3.ONE * float(leaf["size"])


func _update_overlay() -> void:
	var snow := 0.0
	var petals := 0.0
	if season == WINTER:
		snow = 1.0 if rule == WINTER else 0.55
	elif season == SPRING:
		petals = 0.6
	var visible_now := darkness > 0.001 or snow > 0.0 or petals > 0.0
	overlay_layer.visible = visible_now
	if not visible_now:
		return
	var size := overlay.size
	overlay_material.set_shader_parameter("rect_size", size)
	overlay_material.set_shader_parameter("darkness", darkness)
	overlay_material.set_shader_parameter("snow", snow)
	overlay_material.set_shader_parameter("petals", petals)
	overlay_material.set_shader_parameter("unit", (game.hud as DaiDaiHUD).ui_scale)
	overlay_material.set_shader_parameter("layers", 1 if reduced_quality else 2)
	var count := 0
	if darkness > 0.001:
		count = _collect_lights()
	overlay_material.set_shader_parameter("light_count", count)
	overlay_material.set_shader_parameter("lights", light_data)
	overlay_material.set_shader_parameter("glows", glow_data)


## Fills light_data (screen xy, radius px, reveal) and glow_data (rgb, glow)
## in priority order: worm heads, nearby hazards (shed skin and crawling
## turtles stay faintly visible so the dark is never unfair), fireflies, then
## the beans nearest player one.
func _collect_lights() -> int:
	var budget := REDUCED_MAX_LIGHTS if reduced_quality else MAX_LIGHTS
	var origin := camera.unproject_position(Vector3.ZERO)
	var px_per_unit := origin.distance_to(camera.unproject_position(Vector3(1.0, 0.0, 0.0)))
	var night := clampf(darkness / RULE_NIGHT_DARKNESS, 0.0, 1.0)
	var count := 0
	for player in game.players:
		var worm := player.snake as DaiDaiSnake
		var forward := worm.direction.normalized()
		var lamp := worm.head_node.global_position + Vector3(forward.x, 0.0, forward.y) * 1.2
		count = _add_light(
			count, lamp, HEAD_LIGHT_RADIUS * px_per_unit, 1.0, Color(1.0, 0.85, 0.55), 0.05,
		)
	var lead := (game.player_one.snake as DaiDaiSnake).head_node.global_position

	var hazards: Array[Vector3] = []
	for skin in game.shed_skin:
		hazards.append(Vector3(skin["x"], BEAN_Y, skin["y"]))
	for creature in (game.creatures as DaiDaiPondCreatures).creatures:
		if (
			int(creature["kind"]) == DaiDaiPondCreatures.Kind.TURTLE
			and creature["state"] == "crawl"
		):
			var cell := creature["pos"] as Vector2
			hazards.append(Vector3(cell.x, BEAN_Y, cell.y))
	_sort_nearest(hazards, lead)
	var hazard_budget := REDUCED_HAZARD_LIGHTS if reduced_quality else HAZARD_LIGHTS
	for i in range(mini(hazards.size(), hazard_budget)):
		count = _add_light(
			count, hazards[i], HAZARD_LIGHT_RADIUS * px_per_unit, 0.7, Color(0.6, 0.8, 1.0), 0.12,
		)

	var flies := REDUCED_FIREFLY_COUNT if reduced_quality else FIREFLY_COUNT
	if season == SUMMER and rule != RULE_NIGHT:
		flies = int(flies * 1.5)
	var clock := float(game.game_clock_ms) * 0.001
	var real := Time.get_ticks_msec() * 0.001
	for i in range(mini(flies, firefly_phases.size())):
		var phase := firefly_phases[i]
		var position := Vector3(
			game.cols * (0.5 + 0.45 * sin(clock * phase.z + phase.x)),
			2.2 + sin(clock * 0.7 + phase.y) * 0.6,
			game.rows * (0.5 + 0.45 * sin(clock * phase.w + phase.y)),
		)
		var blink := 0.55 + 0.45 * sin(real * 2.3 + phase.x * 3.0)
		count = _add_light(
			count, position, FIREFLY_LIGHT_RADIUS * px_per_unit, 0.6 * night,
			Color(0.85, 1.0, 0.45), -1.6 * blink,
		)

	var beans: Array[Vector4] = []
	for bean in (game.bean_spawner as DaiDaiBeanSpawner).beans:
		var position := (bean["node"] as Node3D).global_position
		beans.append(Vector4(position.x, position.y, position.z, int(bean["color"])))
	if beans.size() > budget - count:
		var center := Vector4(lead.x, lead.y, lead.z, 0.0)
		beans.sort_custom(
			func(a: Vector4, b: Vector4) -> bool:
				return (
					Vector4(a.x, a.y, a.z, 0.0).distance_squared_to(center)
					< Vector4(b.x, b.y, b.z, 0.0).distance_squared_to(center)
				)
		)
	for bean in beans:
		if count >= budget:
			break
		count = _add_light(
			count, Vector3(bean.x, bean.y, bean.z), BEAN_LIGHT_RADIUS * px_per_unit, 0.85,
			DaiDaiRules.COLORS[int(bean.w)], 0.55,
		)
	return count


static func _sort_nearest(points: Array[Vector3], center: Vector3) -> void:
	points.sort_custom(
		func(a: Vector3, b: Vector3) -> bool:
			return a.distance_squared_to(center) < b.distance_squared_to(center)
	)


func _add_light(
	index: int, world: Vector3, radius: float, reveal: float, color: Color, glow: float,
) -> int:
	var screen := camera.unproject_position(world)
	light_data[index] = Vector4(screen.x, screen.y, maxf(1.0, radius), reveal)
	glow_data[index] = Vector4(color.r, color.g, color.b, glow)
	return index + 1


func _build_overlay() -> void:
	overlay_layer = CanvasLayer.new()
	overlay_layer.name = "SeasonOverlay"
	# Above the 3D pond, below the HUD (layer 20) and its gold overlays.
	overlay_layer.layer = 15
	add_child(overlay_layer)
	overlay = ColorRect.new()
	overlay.name = "Sky"
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	var shader := Shader.new()
	shader.code = """
shader_type canvas_item;
render_mode blend_premul_alpha, unshaded;
const int MAX_LIGHTS = 32;
uniform float darkness = 0.0;
uniform vec3 night_tint = vec3(0.01, 0.025, 0.08);
uniform vec2 rect_size = vec2(1.0);
uniform float unit = 1.0;
uniform int light_count = 0;
uniform vec4 lights[32];
uniform vec4 glows[32];
uniform float snow = 0.0;
uniform float petals = 0.0;
uniform int layers = 2;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

// One layer of drifting flakes on a jittered grid; returns coverage 0..1.
float flakes(vec2 p, float cell_size, float speed, float radius, float density) {
	vec2 q = p / cell_size;
	q.y -= TIME * speed;
	q.x += sin(TIME * 0.5 + q.y * 0.4) * 0.3;
	vec2 cell = floor(q);
	if (hash(cell) > density) {
		return 0.0;
	}
	vec2 center = vec2(hash(cell + 3.1), hash(cell + 7.7)) * 0.6 + 0.2;
	return smoothstep(radius, radius * 0.3, length(fract(q) - center));
}

void fragment() {
	vec2 p = UV * rect_size;
	vec3 rgb = vec3(0.0);
	float alpha = 0.0;
	if (darkness > 0.001) {
		float reveal = 0.0;
		vec3 glow = vec3(0.0);
		for (int i = 0; i < MAX_LIGHTS; i++) {
			if (i >= light_count) {
				break;
			}
			vec4 light = lights[i];
			float f = clamp(1.0 - distance(p, light.xy) / light.z, 0.0, 1.0);
			f = f * f * (3.0 - 2.0 * f);
			reveal = max(reveal, f * light.w);
			// A negative glow amount marks a firefly: a small bright core.
			float amount = glows[i].a;
			float shape = amount < 0.0 ? pow(f, 10.0) : f * f;
			glow += glows[i].rgb * abs(amount) * shape;
		}
		alpha = darkness * (1.0 - reveal);
		rgb = night_tint * alpha + glow * darkness;
	}
	if (snow > 0.001) {
		float s = flakes(p, 44.0 * unit, 0.9, 0.13, 0.5);
		if (layers > 1) {
			s = max(s, flakes(p + vec2(17.0), 24.0 * unit, 1.5, 0.11, 0.35) * 0.65);
		}
		s *= snow * 0.8;
		rgb = rgb * (1.0 - s) + vec3(0.95, 0.97, 1.0) * s;
		alpha += s * (1.0 - alpha);
	}
	if (petals > 0.001) {
		float s = flakes(p * vec2(1.0, 1.6), 64.0 * unit, 0.35, 0.2, 0.3) * petals * 0.8;
		rgb = rgb * (1.0 - s) + vec3(1.0, 0.6, 0.78) * s;
		alpha += s * (1.0 - alpha);
	}
	COLOR = vec4(rgb, alpha);
}
"""
	overlay_material = ShaderMaterial.new()
	overlay_material.shader = shader
	overlay.material = overlay_material
	overlay_layer.add_child(overlay)
	overlay_layer.visible = false


func _leaf_material(color: Color, alpha: float) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(color, alpha)
	material.roughness = 0.85
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.vertex_color_use_as_albedo = true
	if alpha < 1.0:
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return material


## A flat pointed leaf in the XZ plane with a lighter midrib, about 2.6 x 2.0
## (broad enough to hide a bean despite the camera's foreshortening).
func _create_leaf_mesh() -> ArrayMesh:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	surface.set_normal(Vector3.UP)
	var segments := 18
	var outline: Array[Vector3] = []
	for i in range(segments + 1):
		var t := float(i) / segments
		var along := lerpf(-1.3, 1.3, t)
		var half_width := pow(sin(t * PI), 0.8) * 1.05 * (1.0 - t * 0.3)
		outline.append(Vector3(along, 0.0, half_width))
	for i in range(segments):
		var a := outline[i]
		var b := outline[i + 1]
		var mirrored_a := Vector3(a.x, 0.0, -a.z)
		var mirrored_b := Vector3(b.x, 0.0, -b.z)
		var rib_a := Vector3(a.x, 0.0, 0.0)
		var rib_b := Vector3(b.x, 0.0, 0.0)
		# Both halves wind the same way so the leaf is lit evenly.
		for vertex in [
			rib_a, b, a, rib_a, rib_b, b,
			rib_a, mirrored_a, mirrored_b, rib_a, mirrored_b, rib_b,
		]:
			var shade: float = 1.0 - absf((vertex as Vector3).z) * 0.25
			surface.set_color(Color(shade + 0.1, shade + 0.05, shade))
			surface.add_vertex(vertex)
	# A short stem past the base.
	for vertex in [
		Vector3(-1.3, 0.0, -0.05), Vector3(-1.65, 0.0, -0.03), Vector3(-1.65, 0.0, 0.03),
		Vector3(-1.3, 0.0, -0.05), Vector3(-1.65, 0.0, 0.03), Vector3(-1.3, 0.0, 0.05),
	]:
		surface.set_color(Color(0.7, 0.6, 0.45))
		surface.add_vertex(vertex)
	return surface.commit()
