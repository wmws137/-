extends Node3D
## Static terrain and matching stone colliders. Interactive counters belong to the gameplay scene.

const Layout = preload("res://first_shift/yard_layout.gd")
const BEDROCK := Color("858985")
const DRY_GRASS := Color("a3a268")
const GRASS_SHADE := Color("60734e")
const WOOD := Color("79543d")
const WOOD_LIGHT := Color("b8875a")
const IRON := Color("3d5052")
const NEEDLES := Color("44685a")
const CANVAS_RED := Color("b64f35")
const BRASS := Color("d6a756")
const PITCH := Color("293b39")

var _section := Transform3D.IDENTITY
var _structures := StaticBody3D.new()
var _roof_faces := PackedVector3Array()
var _record_roof := false
var _surface := SurfaceTool.new()
var _stone_faces := PackedVector3Array()
var _capture_rock := false
var _faceted_pass := false
var _rng := RandomNumberGenerator.new()
var _wood_materials: Dictionary = {}

# World-space grain blends the edge of the excavatable soil with the surrounding rock.
const CLIFF_SHADER := """
shader_type spatial;
render_mode cull_disabled;
varying vec3 rock_position;
void vertex() { rock_position = VERTEX; }

float hash_rock(vec3 p) {
	p = fract(p * 0.1031);
	p += dot(p, p.yzx + 33.33);
	return fract((p.x + p.y) * p.z);
}

float weather(vec3 p) {
	vec3 cell = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float z0 = mix(mix(hash_rock(cell), hash_rock(cell + vec3(1,0,0)), f.x),
		mix(hash_rock(cell + vec3(0,1,0)), hash_rock(cell + vec3(1,1,0)), f.x), f.y);
	float z1 = mix(mix(hash_rock(cell + vec3(0,0,1)), hash_rock(cell + vec3(1,0,1)), f.x),
		mix(hash_rock(cell + vec3(0,1,1)), hash_rock(cell + vec3(1,1,1)), f.x), f.y);
	return mix(z0, z1, f.z);
}

void fragment() {
	vec3 base = COLOR.rgb;
	if (UV.x > 0.5) {
		vec3 p = rock_position;
		float age = weather(p * vec3(1.55,2.05,1.55));
		float grain = weather(p * vec3(27.0,30.0,27.0));
		float layers = weather(p * vec3(1.80,8.0,1.8));
		float relief = 1.0 - smoothstep(10.0,25.0,length(VERTEX));
		float warm = smoothstep(0.28, 0.82, age);
		vec3 strata = mix(vec3(0.42,0.49,0.50), vec3(0.50,0.46,0.38), warm);
		base = mix(base, strata, 0.16 + warm * 0.10);
		float vein = smoothstep(0.44,0.50,abs(fract(p.y*1.25 + p.x*0.19 + age*0.55)-0.5));
		base *= 0.88 + (age - 0.5)*0.10 + ((grain - 0.5)*0.14 + (layers - 0.5)*0.10)*relief;
		base = mix(base, base * vec3(0.78,0.86,0.84), vein * 0.22 * relief);
	}
	if (!OUTPUT_IS_SRGB) { base = pow(base,vec3(2.2)); }
	ALBEDO = base;
	ROUGHNESS = 0.94;
}
"""

const GROUND_SHADER := """
shader_type spatial;
render_mode cull_disabled;
varying vec2 ground_position;
void vertex() {
	ground_position = VERTEX.xz;
}

float cell_hash(vec2 p) {
	vec3 v = fract(vec3(p.xyx) * 0.1031);
	v += dot(v, v.yzx + 33.33);
	return fract((v.x + v.y) * v.z);
}

float grit(vec2 p) {
	vec2 cell = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(cell_hash(cell), cell_hash(cell + vec2(1.0, 0.0)), f.x),
		mix(cell_hash(cell + vec2(0.0, 1.0)), cell_hash(cell + 1.0), f.x), f.y);
}

void fragment() {
	float distance_from_soil = distance(ground_position, clamp(ground_position, vec2(-5.0, -8.0), vec2(5.0, 1.0)));
	float mix_edge = 1.0 - smoothstep(0.0, 2.8, distance_from_soil);
	float coarse = grit(ground_position * vec2(2.1, 1.8));
	float flow = grit(ground_position * vec2(0.48,0.31) + vec2(4.2,8.7));
	float fine = grit(ground_position * 24.0);
	float pebble = smoothstep(0.76,0.96,grit(ground_position * 7.5 + vec2(2.3,1.1)));
	vec3 base = COLOR.rgb * (1.0 + (coarse - 0.5) * 0.17 + (flow - 0.5) * 0.13 + (fine - 0.5) * mix(0.05, 0.14, mix_edge));
	base += pebble * mix(vec3(0.02,0.018,0.012),vec3(0.075,0.067,0.052),mix_edge);
	if (!OUTPUT_IS_SRGB) { base = pow(base, vec3(2.2)); }
	ALBEDO = base;
	ROUGHNESS = mix(0.94,0.89,mix_edge);
}
"""

func _ready() -> void:
	_structures.name = "TimberAndCounters"
	_structures.collision_layer = 1
	_structures.collision_mask = 6
	_structures.add_to_group("yard_fixture")
	add_child(_structures)
	_rng.seed = 48723
	_add_daylight()
	_surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	_build_ground()
	var floor_mesh := MeshInstance3D.new()
	floor_mesh.name = "WeatheredGround"
	var floor_shader := Shader.new()
	floor_shader.code = GROUND_SHADER
	var floor_material := ShaderMaterial.new()
	floor_material.shader = floor_shader
	_surface.set_material(floor_material)
	floor_mesh.mesh = _surface.commit()
	add_child(floor_mesh)
	_surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	_faceted_pass = true
	_build_skyline()
	_capture_rock = true
	_build_workings()
	_build_boundary()
	_capture_rock = false
	_make_rock_collisions()
	_buyer_wayfinding()
	_section = Transform3D(Basis.IDENTITY,Layout.BUYER_OFFSET)
	_build_buyer_shelter()
	var rotation_basis := Basis(Vector3.UP,Layout.STALL_YAW)
	_section = Transform3D(rotation_basis,Layout.STALL_ORIGIN - rotation_basis * Layout.STALL_BASE)
	_build_equipment_stall()
	_section = Transform3D.IDENTITY
	var roof_shape := ConcavePolygonShape3D.new()
	roof_shape.backface_collision = true
	roof_shape.set_faces(_roof_faces)
	var roof := CollisionShape3D.new()
	roof.shape = roof_shape
	_structures.add_child(roof)
	_roof_faces.clear()
	var terrain := MeshInstance3D.new()
	terrain.name = "FacetedTerrain"
	var shader := Shader.new()
	shader.code = CLIFF_SHADER
	var painted := ShaderMaterial.new()
	painted.shader = shader
	_surface.set_material(painted)
	terrain.mesh = _surface.commit()
	add_child(terrain)

func _add_daylight() -> void:
	var sky_material := ProceduralSkyMaterial.new()
	sky_material.sky_top_color = Color("3f82b5")
	sky_material.sky_horizon_color = Color("f4d9b8")
	sky_material.sky_curve = 0.12
	sky_material.ground_horizon_color = sky_material.sky_horizon_color
	sky_material.ground_bottom_color = Color("596568")
	sky_material.sun_angle_max = 18.0
	sky_material.sun_curve = 0.08
	var sky := Sky.new()
	sky.sky_material = sky_material
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("9cc5dc")
	env.ambient_light_energy = 0.54
	env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 1.02
	env.tonemap_white = 1.36
	env.glow_enabled = true
	env.glow_intensity = 0.20
	env.glow_bloom = 0.06
	env.glow_hdr_threshold = 1.25
	env.fog_enabled = true
	env.fog_light_color = Color("b9d0d8")
	env.fog_density = 0.0038
	env.fog_sky_affect = 0.72
	var atmosphere := WorldEnvironment.new()
	atmosphere.environment = env
	add_child(atmosphere)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-40, -48, 0)
	sun.light_color = Color("ffd9a5")
	sun.light_energy = 1.16
	sun.light_indirect_energy = 0.35
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 44.0
	add_child(sun)
	var fill := DirectionalLight3D.new()
	fill.name = "SkyFill"
	fill.rotation_degrees = Vector3(-58, 132, 0)
	fill.light_color = Color("79a9c8")
	fill.light_energy = 0.19
	fill.shadow_enabled = false
	add_child(fill)

func _make_rock_collisions() -> void:
	var shape := ConcavePolygonShape3D.new()
	shape.backface_collision = true
	shape.set_faces(_stone_faces)
	var collider := CollisionShape3D.new()
	collider.shape = shape
	var rock := StaticBody3D.new()
	rock.name = "CliffAndBoulderCollision"
	rock.collision_layer = 1
	rock.collision_mask = 6
	rock.add_to_group("yard_stone")
	rock.add_child(collider)
	add_child(rock)
	_stone_faces.clear()

func _tri(a: Vector3, b: Vector3, c: Vector3, color: Color, outward: Vector3) -> void:
	var normal := (b-a).cross(c-a).normalized()
	if normal.dot(outward) < 0:
		normal = -normal
	else:
		# Godot mesh faces are clockwise when viewed from outside.
		var swap := b
		b = c
		c = swap
	for point: Vector3 in [a, b, c]:
		if _capture_rock:
			_stone_faces.append(_section * point)
		if _record_roof:
			_roof_faces.append(_section * point)
		if _faceted_pass:
			_surface.set_uv(Vector2(1.0 if _capture_rock else 0.0,0.0))
		_surface.set_color(color)
		_surface.set_normal(_section.basis * normal)
		_surface.add_vertex(_section * point)

func _build_ground() -> void:
	# Irregular stone faces share a level top with the walkable perimeter.
	# Keep this random stream separate so the saved yard's boulders stay in place.
	var rock_rng := RandomNumberGenerator.new()
	rock_rng.seed = 604
	var points := {}
	var weathering := FastNoiseLite.new()
	weathering.seed = 393
	weathering.frequency = 0.20
	weathering.fractal_octaves = 2
	var colors := {}
	var meadow := FastNoiseLite.new()
	meadow.seed = 1821
	meadow.frequency = 0.33
	meadow.fractal_octaves = 2
	var left := floori(Layout.WEST) - 3
	var right := ceili(Layout.EAST) + 3
	var back := floori(Layout.NORTH) - 3
	var front := ceili(Layout.SOUTH) + 3
	var bin := Vector3(5, 0, 0) + Layout.BUYER_OFFSET
	var stall_front := Layout.STALL_ORIGIN + Layout.STALL_FRONT * 1.65 + Layout.STALL_ALONG * 1.5
	var trail_start := Vector3(4.6, 0, -2.9)
	var trail_turn := bin + Vector3.LEFT * 1.35
	for x in range(left, right + 1):
		for z in range(back, front + 1):
			var p := Vector3(x,0,z)
			if x != -5 and x != 5:
				p.x += rock_rng.randf_range(-0.29,0.29)
			if z != -8 and z != 1:
				p.z += rock_rng.randf_range(-0.29,0.29)
			var key := Vector2i(x,z)
			points[key] = p
			var blend := clampf(0.52 + weathering.get_noise_2d(p.x,p.z),0.0,1.0)
			var bedrock := BEDROCK.lerp(Color("666f79"),blend)
			var trail_distance := minf(_distance_to_segment(p, trail_start, trail_turn),
				_distance_to_segment(p, trail_turn, stall_front))
			var dust := 1.0 - smoothstep(0.55, 1.35 + blend * 0.38, trail_distance)
			var cover := _grass_cover(p, meadow, trail_distance)
			var grass := GRASS_SHADE.lerp(DRY_GRASS, blend)
			colors[key] = bedrock.lerp(grass, cover).lerp(Color("bd9a72"), dust * 0.60)
	for x in range(left, right):
		for z in range(back, front):
			if x >= -5 and x < 5 and z >= -8 and z < 1:
				continue
			var key := Vector2i(x,z)
			var a: Vector3 = points[key]
			var b: Vector3 = points[key + Vector2i.RIGHT]
			var c: Vector3 = points[key + Vector2i.ONE]
			var d: Vector3 = points[key + Vector2i.DOWN]
			var ca: Color = colors[key]
			var cb: Color = colors[key + Vector2i.RIGHT]
			var cc: Color = colors[key + Vector2i.ONE]
			var cd: Color = colors[key + Vector2i.DOWN]
			var grain := rock_rng.randf_range(0.0,0.035)
			_floor_facet(a,b,c,ca.darkened(grain),cb.darkened(grain),cc.darkened(grain))
			_floor_facet(a,c,d,ca.lightened(grain),cc.lightened(grain),cd.lightened(grain))
			var face := ca.lerp(cc,0.5)
			if rock_rng.randf() < 0.12:
				var tip := a.lerp(c,rock_rng.randf_range(0.45,0.88))+Vector3.UP*0.006
				var start := a.lerp(c,0.1)+Vector3.UP*0.006
				var mid := start.lerp(tip,0.53)+Vector3(0.11,0,0.02)
				var edge := mid+Vector3(0.017,0,-0.012)
				_tri(start,mid,edge,face.darkened(0.36),Vector3.UP)
				_tri(mid,tip,edge,face.darkened(0.32),Vector3.UP)
	_build_grass(meadow, trail_start, trail_turn, stall_front)

func _distance_to_segment(point: Vector3, start: Vector3, end: Vector3) -> float:
	return Geometry3D.get_closest_point_to_segment(point, start, end).distance_to(point)

func _grass_cover(point: Vector3, meadow: FastNoiseLite, trail_distance: float) -> float:
	# Keep the face of the mine and the paths free of vegetation. Allow grass near the pit's shoulders.
	var rim := Vector3(clampf(point.x, -5.0, 5.0), 0.0, clampf(point.z, -8.0, 1.0))
	var from_rim := point.distance_to(rim)
	var verge := (1.0 - smoothstep(2.0, 5.3, from_rim)) * smoothstep(0.05, 0.9, from_rim)
	var wall_distance := minf(minf(point.x - Layout.WEST, Layout.EAST - point.x),
		minf(point.z - Layout.NORTH, Layout.SOUTH - point.z))
	var wall_foot := 0.4 * (1.0 - smoothstep(1.0, 3.5, wall_distance))
	var grass_patch := smoothstep(-0.18, 0.26, meadow.get_noise_2d(point.x, point.z))
	var away_from_market := 1.0 - smoothstep(4.9, 5.6, point.x) * (1.0 - smoothstep(4.4, 5.6, absf(point.z - 0.7)))
	return clampf((verge + wall_foot) * grass_patch * smoothstep(1.2, 2.5, trail_distance) * away_from_market, 0.0, 0.87)

func _build_grass(meadow: FastNoiseLite, trail_start: Vector3, trail_turn: Vector3, stall_front: Vector3) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 31283
	for i in 380:
		var base := Vector3(rng.randf_range(Layout.WEST+0.85, Layout.EAST-0.85), 0.012,
			rng.randf_range(Layout.NORTH+0.85, Layout.SOUTH-0.85))
		if base.x > -5.06 and base.x < 5.06 and base.z > -8.06 and base.z < 1.06:
			continue
		var trail_distance := minf(_distance_to_segment(base, trail_start, trail_turn),
			_distance_to_segment(base, trail_turn, stall_front))
		var cover := _grass_cover(base, meadow, trail_distance)
		if cover < 0.28:
			continue
		var shade := GRASS_SHADE.lerp(DRY_GRASS, cover * 0.54)
		for j in 3:
			var angle := rng.randf_range(0.0, TAU)
			var heading := Vector3(cos(angle), 0.0, sin(angle))
			var side := Vector3.UP.cross(heading) * rng.randf_range(0.018, 0.031)
			var tip := base + heading * rng.randf_range(0.05, 0.14) + Vector3.UP * rng.randf_range(0.10, 0.20)
			_tri(base - side, base + side, tip, shade.lightened(j * 0.055), Vector3.UP)
func _floor_facet(a: Vector3, b: Vector3, c: Vector3, ca: Color, cb: Color, cc: Color) -> void:
	_surface.set_normal(Vector3.UP)
	_surface.set_color(ca)
	_surface.add_vertex(a)
	_surface.set_color(cb)
	_surface.add_vertex(b)
	_surface.set_color(cc)
	_surface.add_vertex(c)

func _build_skyline() -> void:
	# Overlapping silhouettes have progressively cooler and lighter faces.
	for layer in 2:
		var count := 38 if layer == 0 else 26
		var distance := 74.0 if layer == 0 else 41.0
		var color := Color("a6b7ae") if layer == 0 else Color("708b83")
		var peaks := PackedVector3Array()
		var feet := PackedVector3Array()
		for i in count:
			var angle := TAU*i/count
			var r := distance*_rng.randf_range(0.92,1.08)
			var height := _rng.randf_range(9,23) if layer == 0 else _rng.randf_range(4,10)
			peaks.append(Vector3(r*cos(angle),height,r*sin(angle)))
			feet.append(Vector3((r-6)*cos(angle),-1.0,(r-6)*sin(angle)))
		for i in count:
			var j := (i+1)%count
			var shade := color.darkened(_rng.randf()*0.09)
			_tri(feet[i],peaks[i],peaks[j],shade,-peaks[i])
			_tri(feet[i],peaks[j],feet[j],shade.darkened(0.04),-peaks[j])
	for i in 56:
		var angle := TAU*i/56.0+_rng.randf_range(-0.035,0.035)
		var r := _rng.randf_range(27,38)
		_pine(Vector3(r*cos(angle),0,r*sin(angle)),_rng.randf_range(2.1,5.6))
	for i in 18:
		var angle := TAU*i/18.0
		var r := _rng.randf_range(23.5,27.5)
		_boulder(Vector3(r*cos(angle),0,r*sin(angle)),Vector3(1.4,1.1,1.3)*_rng.randf_range(0.4,1.15),Color("798278"))

func _pine(base: Vector3, height: float) -> void:
	var shade := NEEDLES.lightened(_rng.randf()*0.22)
	_cone(base, height*0.05, height*0.45, WOOD, 5)
	for i in 3:
		var start := height*(0.22+i*0.19)
		_cone(base+Vector3.UP*start,height*(0.235-i*0.045),height*(0.42-i*0.025),shade.lightened(0.055*i),6)

func _cone(base: Vector3, radius: float, height: float, color: Color, sides: int) -> void:
	for i in sides:
		var a := TAU*i/sides
		var b := TAU*(i+1)/sides
		var edge := Vector3(cos(a),0,sin(a))
		_tri(base+radius*edge, base+radius*Vector3(cos(b),0,sin(b)), base+Vector3.UP*height,color,edge)

func _boulder(base: Vector3, extents: Vector3, color: Color) -> void:
	var outline := PackedVector3Array()
	var shoulder := PackedVector3Array()
	var peak := base+Vector3(0.12,1.0,0.04)*extents
	for i in 7:
		var a := TAU*i/7
		var v := Vector3(cos(a),0,sin(a))*_rng.randf_range(0.86,1.0)
		outline.append(base+(v+Vector3.DOWN*0.09)*extents)
		shoulder.append(base+(0.75*v+Vector3.UP*_rng.randf_range(0.43,0.76))*extents)
	for i in 7:
		var j := (i+1)%7
		var shade := color.darkened(_rng.randf()*0.1)
		var out := shoulder[i]-base
		_tri(outline[i],shoulder[i],shoulder[j],shade,out)
		_tri(outline[i],shoulder[j],outline[j],shade.darkened(0.08),out)
		_tri(shoulder[i],peak,shoulder[j],shade.lightened(0.045),Vector3.UP)

func _build_workings() -> void:
	for i in 13:
		var x := -10.0+i*1.65
		var z := -10.15-_rng.randf_range(0.0,0.30)
		var height := 1.35+0.11*absf(x)+_rng.randf_range(0.1,1.35)
		_boulder(Vector3(x,0,z),Vector3(2.7,height,2.0),Color("757a72"))
	for x: float in [-3.55,3.55]:
		_box(Vector3(x,1.45,-8.24),Vector3(0.29,2.9,0.33),WOOD)
		_box(Vector3(x,0.34,-8.24),Vector3(0.32,0.14,0.36),IRON)
		_box(Vector3(x,2.4,-8.24),Vector3(0.29,0.95,0.25),WOOD_LIGHT,Vector3(0,0,-signf(x)*0.62))
	_box(Vector3(0,2.99,-8.24),Vector3(7.62,0.34,0.37),WOOD_LIGHT,Vector3(0,0,-0.012))
	_build_workings_dressing()
	# Small amber work light under the left end of the lintel.
	_box(Vector3(-2.91,2.69,-8.03),Vector3(0.08,0.28,0.08),IRON)
	_box(Vector3(-2.91,2.42,-8.03),Vector3(0.31,0.35,0.27),Color("ffcb66"))
	_box(Vector3(-2.91,2.22,-8.03),Vector3(0.37,0.075,0.32),IRON)
	# Keep the walk between the western rim and the valley wall open.
	for i in 5:
		var pos := Vector3(Layout.WEST + 1.45,0,-6.2+float(i)*1.35)
		_boulder(pos,Vector3(0.52,0.35,0.42)*_rng.randf_range(0.78,1.26),Color("707972"))

func _build_workings_dressing() -> void:
	# Warm canvas and timber bring the mine head from bare rock into a lived-in worksite.
	var tally := [Color("e6d7b4"),Color("c65b3d")]
	for x: float in [-2.72,2.72]:
		_box(Vector3(x,2.34,-8.03),Vector3(1.18,0.60,0.055),Color("6d3e2d"))
		for stripe in 4:
			_box(Vector3(x-0.44+stripe*0.29,2.34,-7.995),Vector3(0.145,0.53,0.016),tally[stripe%2],Vector3.ZERO,false)
		_box(Vector3(x,2.61,-7.98),Vector3(1.30,0.055,0.05),BRASS,Vector3.ZERO,false)
		_box(Vector3(x,2.07,-7.98),Vector3(1.30,0.055,0.05),BRASS,Vector3.ZERO,false)
		_box(Vector3(x,1.34,-8.10),Vector3(0.13,0.84,0.13),WOOD)
		_box(Vector3(x,1.64,-7.94),Vector3(0.46,0.07,0.07),WOOD,Vector3(0,0,signf(x)*0.36))
		_box(Vector3(x,1.90,-7.96),Vector3(0.055,0.56,0.055),IRON,Vector3(0,0,signf(x)*-0.08),false)
		_box(Vector3(x,1.63,-7.75),Vector3(0.25,0.30,0.24),Color("ffc568"),Vector3.ZERO,false)
		_box(Vector3(x,1.49,-7.73),Vector3(0.31,0.07,0.28),IRON,Vector3.ZERO,false)
	# Stacked ore haulage and a leaning cart fill the west-working silhouette without blocking the path.
	var cart_pos := Vector3(-4.12,0.30,-7.15)
	_box(cart_pos,Vector3(1.18,0.39,0.72),Color("536568"))
	_box(cart_pos+Vector3(0,0.21,0),Vector3(1.26,0.06,0.78),Color("b98c55"))
	_box(cart_pos+Vector3(0,-0.25,0),Vector3(0.95,0.09,0.60),Color("3a4b50"),Vector3.ZERO,false)
	for side: float in [-0.50,0.50]:
		for z: float in [-0.32,0.32]:
			var wheel := MeshInstance3D.new()
			var disc := CylinderMesh.new()
			disc.top_radius = 0.175
			disc.bottom_radius = 0.175
			disc.height = 0.095
			disc.radial_segments = 12
			wheel.mesh = disc
			wheel.material_override = _box_material(IRON.darkened(0.20),0.86)
			wheel.position = cart_pos+Vector3(side,-0.34,z)
			wheel.rotation.z = PI*0.5
			add_child(wheel)
	for idx: int in 5:
		var ox := -0.40+float(idx%3)*0.36
		var levels_y := 0.50+float(idx/3)*0.27
		_box(cart_pos+Vector3(ox,levels_y,0.06*(idx%2)),Vector3(0.34,0.28,0.38),Color("77816f").darkened(float(idx%2)*0.10),Vector3(0.08*idx,0.2*idx,0.07*idx),false)
	# Brass-banded supply crates and a timber signpost make the working platform read at a glance.
	for i in 3:
		var crate := Vector3(-1.25+float(i)*0.58,0.25,-9.15+float(i%2)*0.20)
		_box(crate,Vector3(0.48,0.44,0.44),WOOD_LIGHT.darkened(0.04),Vector3(0,0.16*i,0),false)
		_box(crate+Vector3(0,0.22,0),Vector3(0.51,0.045,0.47),Color("d7ad68"),Vector3(0,0.16*i,0),false)
		_box(crate+Vector3(0,0.02,-0.228),Vector3(0.07,0.40,0.025),IRON,Vector3.ZERO,false)
	for side: float in [-1.0,1.0]:
		var post := Vector3(7.30,0.72,1.72+side*1.54)
		_box(post,Vector3(0.12,1.28,0.12),WOOD,Vector3.ZERO,false)
	_box(Vector3(7.30,1.22,1.72),Vector3(0.11,0.15,3.18),WOOD_LIGHT,Vector3.ZERO,false)
	_box(Vector3(7.23,0.98,1.72),Vector3(0.065,0.42,0.66),Color("492f2b"),Vector3.ZERO,false)
	var waystation := Label3D.new()
	waystation.font = preload("res://first_shift/shift_hud.gd").make_font()
	waystation.text = "距  ·  收 购"
	waystation.font_size = 31
	waystation.pixel_size = 0.0046
	waystation.modulate = Color("ffe1a3")
	waystation.outline_size = 2
	waystation.position = Vector3(7.18,0.98,1.72)
	waystation.rotation_degrees = Vector3(0,90,0)
	add_child(waystation)
	# Pebble clusters and broken slate sit along the rock foot instead of scattering evenly on the stage.
	for i in 16:
		var side := -1.0 if i%2==0 else 1.0
		var t := float(i)/16.0
		var p := Vector3(Layout.WEST+1.55+t*(Layout.EAST-Layout.WEST-2.1),0.07,-8.55-0.15*sin(float(i)*1.8))
		_boulder(p,Vector3(0.28+0.04*(i%4),0.12+0.025*(i%3),0.30+0.04*((i+1)%3)),Color("727b76").lightened(0.06*(i%3)))
	# Rail sleepers and tool racks continue the mine-head motif toward the eastern edge.
	for i in 6:
		var z := -9.3+float(i)*0.63
		_box(Vector3(1.16,0.055,z),Vector3(0.055,0.045,0.36),Color("6b4b36"),Vector3.ZERO,false)
		_box(Vector3(1.54,0.055,z),Vector3(0.055,0.045,0.36),Color("6b4b36"),Vector3.ZERO,false)
	for rail_x: float in [1.16,1.54]:
		_box(Vector3(rail_x,0.100,-7.72),Vector3(0.075,0.055,3.55),Color("98a8a7"),Vector3.ZERO,false)
	# Small arrival pennant landmarks the mine entrance from the spawn view.
	_box(Vector3(-3.55,2.42,-8.24),Vector3(0.045,1.45,0.045),BRASS,Vector3.ZERO,false)
	for j in 3:
		var y := 3.02-float(j)*0.25
		var left := Vector3(-3.52,y,-8.22)
		_tri(left,left+Vector3(0.82,-0.14,0),left+Vector3(0,0.30,0),CANVAS_RED.lightened(float(j)*0.04),Vector3.BACK)
	# Vines and ochre splash break up the large shaded western wall beside the entrance.
	for i in 7:
		var vx := Layout.WEST+0.72+float(i%3)*0.48
		var vz := -6.3+float(i)*0.72
		var h := 2.8+float(i%3)*0.75
		_boulder(Vector3(Layout.WEST-0.15,h-0.4,vz),Vector3(0.40,0.45,0.55),Color("737e67"))

func _box_material(tint: Color, roughness: float) -> StandardMaterial3D:
	var key := "mat_%s_%.2f" % [tint.to_html(),roughness]
	if not _wood_materials.has(key):
		var mat := StandardMaterial3D.new()
		mat.albedo_color = tint
		mat.roughness = roughness
		_wood_materials[key] = mat
	return _wood_materials[key]

func _buyer_wayfinding() -> void:
	var plank := Vector3(2.80,2.48,-8.01)
	_box(plank,Vector3(1.48,0.38,0.09),WOOD)
	_box(plank + Vector3(-0.53,0.30,-0.04),Vector3(0.04,0.48,0.04),IRON)
	_box(plank + Vector3(0.53,0.30,-0.04),Vector3(0.04,0.48,0.04),IRON)
	var sign_text := Label3D.new()
	sign_text.font = preload("res://first_shift/shift_hud.gd").make_font()
	sign_text.text = "收购 →"
	sign_text.font_size = 42
	sign_text.pixel_size = 0.0066
	sign_text.outline_size = 0
	sign_text.modulate = Color("ffe5ac")
	sign_text.position = plank + Vector3.BACK * 0.052
	add_child(sign_text)

func _build_boundary() -> void:
	# A single stitched ridge follows the four limits. The rock foot overlaps the physical perimeter.
	var corners := [Vector3(Layout.WEST,0,Layout.NORTH),Vector3(Layout.EAST,0,Layout.NORTH),
		Vector3(Layout.EAST,0,Layout.SOUTH),Vector3(Layout.WEST,0,Layout.SOUTH)]
	var center := Vector3((Layout.WEST+Layout.EAST)*0.5,0,(Layout.NORTH+Layout.SOUTH)*0.5)
	var sections: Array[PackedVector3Array] = []
	var trees: Array[Vector3] = []
	for i in corners.size():
		var a: Vector3 = corners[i]
		var b: Vector3 = corners[(i+1)%corners.size()]
		var count := ceili(a.distance_to(b) / 2.6)
		for j in count:
			var point := a.lerp(b,float(j)/count)
			var outward := (point-center).normalized()
			var along := (b-a).normalized()
			# The south stays low so the entrance sees sky; the far rock face gives the site its silhouette.
			var wall_height := 3.0 + 0.45*sin(point.x*0.53 + point.z*0.39)
			if i == 0 or i == 3:
				wall_height += 0.85
			var inset := _rng.randf_range(1.05,1.68) if i != 1 else _rng.randf_range(0.65,1.12)
			var foot := point-outward*inset-Vector3.UP*0.70
			var ledge := point-outward*_rng.randf_range(0.52,0.79)+Vector3.UP*wall_height
			var shelf := ledge+outward*_rng.randf_range(0.85,2.3)+Vector3.UP*_rng.randf_range(0.2,0.8)
			var crest := shelf+outward*_rng.randf_range(1.0,3.4)+along*_rng.randf_range(-0.8,0.8)
			crest.y = wall_height + 3.05 + sin(0.76*sections.size())*1.5 + _rng.randf_range(-0.35,1.1)
			var peak := crest + outward*4.2+Vector3.UP*_rng.randf_range(1.2,4.4)
			var lower := foot.lerp(ledge,0.36 + 0.09*sin(float(sections.size())*1.6))
			lower -= outward*(0.25 + 0.16*cos(float(sections.size())*1.2))
			var upper := ledge.lerp(foot,0.35 + 0.08*sin(float(sections.size())*1.7))
			upper += outward*0.25
			sections.append(PackedVector3Array([foot,lower,upper,ledge,shelf,crest,peak]))
			var grove := sin(point.x*0.40 + point.z*0.58)
			if grove > 0.15 and (j%2 == 0 or _rng.randf()<0.27):
				trees.append(ledge.lerp(shelf,0.34)-Vector3.UP*0.18)
	var bands := [Color("626b6d"),Color("6c7677"),Color("5e6a70"),Color("7c896a"),Color("768689"),Color("99acab")]
	for i in sections.size():
		var start := sections[i]
		var end := sections[(i+1)%sections.size()]
		for level in bands.size():
			var exposure := 0.5 + 0.5 * sin(float(i)*0.42 + float(level)*2.4)
			var bed: Color = bands[level]
			var shade := bed.lerp(Color("a39a82"),exposure*0.28).darkened(_rng.randf_range(0.0,0.12))
			var normal := Vector3.UP if level == 3 else (center-start[0]).normalized()+Vector3.UP*0.3
			_tri(start[level],end[level],start[level+1],shade,normal)
			_tri(end[level],end[level+1],start[level+1],shade.lightened(0.035 + exposure*0.045),normal)
	_capture_rock = false
	for tree in trees:
		_pine(tree,_rng.randf_range(1.8,3.4))
		_boulder(tree + Vector3(0.62,-0.02,0.16),Vector3(0.59,0.36,0.39),Color("788177"))

func _build_buyer_shelter() -> void:
	# A suspended brass scale identifies the buyer even when the canopy overlaps the equipment stall.
	_box(Vector3(5.76,2.44,1.78), Vector3(1.03,0.1,0.18),WOOD_LIGHT)
	_box(Vector3(5.30,2.26,1.78), Vector3(0.055,0.32,0.055),IRON)
	_box(Vector3(5.30,2.09,1.78), Vector3(0.80,0.055,0.06),Color("bb9050"),Vector3(0,0,-0.045))
	for side: float in [-1.0,1.0]:
		var x := 5.30+side*0.32
		_box(Vector3(x,1.91,1.78),Vector3(0.021,0.31,0.021),IRON)
		_box(Vector3(x,1.74,1.78),Vector3(0.28,0.058,0.22),Color("d4a85e"))
	# The ordering desk is viewed from the west. Props remain outside the central delivery square.
	for x: float in [3.68,6.67]:
		for z: float in [-1.63,1.67]:
			_box(Vector3(x,1.38,z),Vector3(0.14,2.76,0.14),WOOD)
			_box(Vector3(x,0.23,z),Vector3(0.154,0.29,0.154),Color("616467"),Vector3.ZERO,false)
			_box(Vector3(x,2.67,z),Vector3(0.156,0.057,0.156),IRON,Vector3.ZERO,false)
	for z: float in [-1.63,1.67]:
		_box(Vector3(5.16,2.66,z),Vector3(3.35,0.16,0.18),WOOD_LIGHT)
	_record_roof = true
	var xs := PackedFloat32Array([3.46,4.25,4.96,5.87,6.91])
	var ys := PackedFloat32Array([2.82,3.05,3.21,3.02,2.79])
	for i in 14:
		var z := -1.95 + float(i)*0.275
		var z2 := z+0.275
		var cloth := Color("b15632") if i % 4 < 3 else Color("dfc294")
		var fold := 0.021 if i % 2 == 0 else -0.021
		for j in xs.size() - 1:
			var a := Vector3(xs[j],ys[j]+fold,z)
			var b := Vector3(xs[j+1],ys[j+1]+fold,z)
			var c := Vector3(xs[j+1],ys[j+1]-fold,z2)
			var d := Vector3(xs[j],ys[j]-fold,z2)
			_tri(a,b,c,cloth.lightened(0.03 if j == 1 else 0.0),Vector3.UP)
			_tri(a,c,d,cloth.darkened(0.032),Vector3.UP)
		var lip := Vector3(xs[0]-0.022,ys[0]-0.22,(z+z2)*0.5)
		_tri(Vector3(xs[0],ys[0]+fold,z),lip,Vector3(xs[0],ys[0]-fold,z2),cloth.darkened(0.09),Vector3.LEFT)
	_record_roof = false
	for i in 2:
		var base := Vector3(6.38,0,1.04-i*0.72)
		_box(base+Vector3.UP*0.3,Vector3(0.6,0.6,0.60),WOOD_LIGHT)
		for y: float in [0.10,0.50]:
			_box(base+Vector3(-0.31,y,0),Vector3(0.045,0.06,0.63),WOOD)

func _build_equipment_stall() -> void:
	var pine := Color("4b6c62")
	var canvas := Color("39786f")
	var trim := Color("d9b875")
	for x:float in [-0.75,4.35]:
		_box(Vector3(x,1.35,5.6),Vector3(0.14,2.7,0.14),WOOD)
		_box(Vector3(x,2.53,4.84),Vector3(0.12,0.13,1.69),WOOD_LIGHT,Vector3(-0.12,0,0))
		_box(Vector3(x,2.1,5.22),Vector3(0.09,0.08,1.03),WOOD,Vector3(0.58,0,0))
	_box(Vector3(1.80,2.66,5.56),Vector3(5.36,0.13,0.16),WOOD_LIGHT)
	_record_roof = true
	for n in 10:
		var x0 := -0.94 + n*0.548
		var x1 := x0+0.549
		var fold := 0.021 if n % 2 == 0 else -0.021
		var a := Vector3(x0,2.87 + fold,5.83)
		var b := Vector3(x1,2.87 - fold,5.83)
		var c := Vector3(x1,2.53 - fold,3.98)
		var d := Vector3(x0,2.53 + fold,3.98)
		var fabric := canvas if n%2==0 else canvas.lightened(0.08)
		_tri(a,b,c,fabric,Vector3.UP)
		_tri(a,c,d,fabric.darkened(0.055),Vector3.UP)
		var low_left := Vector3(x0+0.04,2.36,3.97)
		var low_right := Vector3(x1-0.04,2.36,3.97)
		_tri(d,c,low_right,fabric.darkened(0.08),Vector3.FORWARD)
		_tri(d,low_right,low_left,fabric.darkened(0.08),Vector3.FORWARD)
		_box(Vector3((x0+x1)/2,2.385,3.965),Vector3(0.41,0.032,0.015),trim)
	_record_roof = false
	for x:float in [0.0,1.2,2.4,3.6]:
		# Short painted pedestals leave a clear view of each item's silhouette.
		_box(Vector3(x,0.30,4.50),Vector3(1.12,0.60,0.82),pine)
		_box(Vector3(x,0.61,4.50),Vector3(1.24,0.08,0.94),WOOD_LIGHT)
		_box(Vector3(x,0.587,4.028),Vector3(1.20,0.020,0.014),Color("d7a166"),Vector3.ZERO,false)
		_box(Vector3(x,0.12,4.078),Vector3(1.11,0.06,0.018),Color("3c5248"),Vector3.ZERO,false)
		for offset:float in [-0.45,0.45]:
			_box(Vector3(x+offset,0.29,4.077),Vector3(0.055,0.52,0.033),WOOD)
	# Slatted cart-side rack behind the four displays.
	for i in 3:
		_box(Vector3(1.80,0.69+0.20*i,5.56),Vector3(5.12,0.11,0.10),WOOD_LIGHT)

func _box(position_in_yard: Vector3, dimensions: Vector3, tint: Color, tilt := Vector3.ZERO, physical := true) -> void:
	var mesh := BoxMesh.new()
	mesh.size = dimensions
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.material_override = _box_material(tint,0.94)
	instance.transform = _section * Transform3D(Basis.from_euler(tilt),position_in_yard)
	add_child(instance)
	if not physical:
		return
	var hit := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = dimensions
	hit.shape = box
	hit.transform = instance.transform
	_structures.add_child(hit)
