extends StaticBody3D
## First-shift open pit. The top mesh and its concave collider share the exact same triangles.

const MIN_X := -5.0
const MIN_Z := -8.0
const STEP := 0.5
const COLS := 21
const ROWS := 19
const LIP_Z := MIN_Z + (ROWS-1) * STEP
var hard_y := -0.75
var shovel_radius := 1.75
var shovel_bite := 0.32
const BEDROCK_Y := -4.2
# A sloped cut to the south lip provides a route back for a character with a 45 degree floor limit.
const RETURN_GRADE := 0.64

# The depth of each shallow pocket is fixed in this prototype. Terrain height is its extraction record.
const GEM_SITES := [Vector3(0, -1.53, -3.7), Vector3(-2.5, -1.85, -5.5), Vector3(2.5, -1.67, -4.5)]
var gem_sites := PackedVector3Array(GEM_SITES)
var collapse_seeded := false
var layout_uid := ""
var exposed_gems: Array[Vector3] = []

func seed_world(uid: String) -> void:
	layout_uid = uid
	var rng := RandomNumberGenerator.new()
	rng.seed = uid.hash()
	gem_sites.clear()
	for center_x: float in [-2.6, 0.0, 2.6]:
		gem_sites.append(Vector3(center_x+rng.randf_range(-0.45,0.45),rng.randf_range(-1.87,-1.49),rng.randf_range(-5.9,-3.6)))
	collapse_seeded = false
	_rebuild()

func seed_collapsed_face(at: Vector3) -> void:
	if collapse_seeded:
		return
	collapse_seeded = true
	# Only the freshly disturbed patch receives new pockets, just below the revealed face.
	for dx: float in [-0.9, 0.95]:
		var x := clampf(at.x+dx, -3.9, 3.9)
		var z := clampf(at.z+0.40, -6.6, -2.5)
		var limit := maxf(BEDROCK_Y, -RETURN_GRADE*(1.0-z))
		var y := minf(ground_height(x,z)-0.30,hard_y-0.10)
		if y>limit+0.06:
			gem_sites.append(Vector3(x,y,z))
	_rebuild()

func restore_pockets(data: Dictionary, uid: String) -> void:
	layout_uid=uid
	gem_sites = data.get("pockets",PackedVector3Array(GEM_SITES)).duplicate()
	collapse_seeded = data.get("collapse_seeded",false)

func gem_seed(pocket:Vector3) -> int:
	return (layout_uid + "/" + str(pocket)).hash() & 0x7fffffff

var levels := PackedFloat32Array()
var surface_dressing: Array[Vector2] = []
var visible_ground := MeshInstance3D.new()
var ground_shape := CollisionShape3D.new()
var material := ShaderMaterial.new()

# Pull the original terrain vertices down in successive chunks. Recompute each
# facet's lighting from its displaced edges so the cut reads from any angle.
const DAMAGE_SHADER := """
shader_type spatial;
uniform vec3 strike;
uniform float radius = 1.35;
uniform float bite = 0.28;
uniform float floor_y = -0.75;
uniform float hard_y = -0.75;
uniform float return_grade = 0.64;
uniform float lip_z = 1.0;
uniform float fraction = 0.0;
varying float removed;
varying vec3 material_position;
void vertex() {
	removed = 0.0;
	if (fraction > 0.0 && abs(VERTEX.x) < 4.99 && VERTEX.z > -7.99 && VERTEX.z < 0.99) {
		vec2 delta = VERTEX.xz - strike.xz;
		float dist = length(delta) / radius;
		float floor_limit = max(floor_y, -return_grade * (lip_z - VERTEX.z));
		float full_cut = min(bite * (1.0 - smoothstep(0.0,1.0,dist)),max(0.0,VERTEX.y-floor_limit));
		// Adjacent edges break loose at slightly different points in the stroke.
		float grain = sin(VERTEX.x * 11.7 + VERTEX.z * 7.3) * 0.5 + 0.5;
		float release = clamp(dist * 0.42 + grain * 0.16,0.0,0.64);
		float cut = smoothstep(release,release + 0.29,fraction);
		float finish = smoothstep(0.65,1.0,fraction);
		removed = full_cut * (0.8*cut + 0.2*finish);
		VERTEX.y -= removed;
	}
	material_position = VERTEX;
}

float grain_hash(vec3 cell) {
	vec3 p = fract(cell * 0.1031);
	p += dot(p, p.yzx + 33.33);
	return fract((p.x + p.y) * p.z);
}

float sediment_noise(vec3 p) {
	vec3 cell = floor(p);
	vec3 t = fract(p);
	t = t * t * (3.0 - 2.0 * t);
	float lo = mix(mix(grain_hash(cell), grain_hash(cell + vec3(1,0,0)),t.x),mix(grain_hash(cell+vec3(0,1,0)),grain_hash(cell+vec3(1,1,0)),t.x),t.y);
	float hi = mix(mix(grain_hash(cell+vec3(0,0,1)),grain_hash(cell+vec3(1,0,1)),t.x),mix(grain_hash(cell+vec3(0,1,1)),grain_hash(cell+vec3(1,1,1)),t.x),t.y);
	return mix(lo,hi,t.z);
}

void fragment() {
	vec3 base = COLOR.rgb;
	float rock_share = 0.0;
	// Paint sediment by actual depth, so a band crosses a face instead of filling a triangle.
	if (UV.x > 0.5) {
		vec3 p = material_position;
		float weathering = sediment_noise(vec3(p.x,0.0,p.z)*0.76);
		float mottles = sediment_noise(p*vec3(3.4,8.0,3.4));
		float detail = sediment_noise(p*vec3(30.0,38.0,30.0));
		float clod = sediment_noise(p*vec3(5.5,6.5,5.5) + vec3(4.2,0.0,8.1));
		float fleck = smoothstep(0.78,0.96,sediment_noise(p*vec3(38.0,30.0,38.0)));
		float depth = -p.y;
		rock_share = smoothstep(-hard_y-0.06,-hard_y+0.08,depth + (weathering-0.5)*0.13);
		vec3 dry = mix(vec3(0.43,0.27,0.16),vec3(0.69,0.46,0.25),weathering);
		dry = mix(dry,vec3(0.75,0.57,0.36),clod*0.20);
		vec3 clay = mix(dry,vec3(0.34,0.19,0.12),smoothstep(0.16,-hard_y*0.83,depth));
		float band = (depth + 0.065*sin(p.x*1.8+p.z*0.9))/(-hard_y);
		clay = mix(clay,vec3(0.68,0.40,0.23),0.58*smoothstep(0.42,0.50,band)*(1.0-smoothstep(0.65,0.76,band)));
		clay *= 0.86 + (clod-0.5)*0.24;
		vec3 slate = mix(vec3(0.37,0.45,0.50),vec3(0.13,0.20,0.27),smoothstep(-hard_y,3.25,depth));
		// Weathered breaks drift and fade across the rock instead of wrapping the pit in rings.
		float bedding = depth*1.48 + p.x*0.31 - p.z*0.13 + (weathering-0.5)*0.73;
		float seam = abs(fract(bedding)-0.5);
		float broken_edge = smoothstep(0.35,0.72,mottles);
		slate *= 1.0 - 0.34*broken_edge*(1.0-smoothstep(0.025,0.105,seam));
		slate += vec3(0.028,0.040,0.043)*broken_edge*(1.0-smoothstep(0.02,0.12,abs(seam-0.11)));
		slate = mix(slate,vec3(0.36,0.30,0.23),clod*0.16*(1.0-smoothstep(1.2,2.8,depth)));
		base = mix(clay,slate,rock_share);
		base += fleck * mix(vec3(0.14,0.09,0.05),vec3(0.12,0.16,0.18),rock_share) * 0.22;
		float edge = min(5.0-abs(p.x),min(p.z+8.0,lip_z-p.z));
		float rim = 0.48 + (weathering-0.5)*0.72 + (mottles-0.5)*0.22;
		vec3 weathered_rim = mix(vec3(0.35,0.41,0.43),vec3(0.34,0.39,0.29),weathering);
		float on_lip = 1.0-smoothstep(0.12,0.31,depth);
		base = mix(base,weathered_rim,on_lip*(1.0-smoothstep(0.04,rim+0.33,edge)));
		base *= COLOR.r * (1.0 + 0.28*(mottles-0.5) + 0.19*(detail-0.5) + 0.12*(clod-0.5));
	}
	{
		// Fallen soil around the active rim keeps the graded surface from ending as a clean polygon border.
		vec3 p = material_position;
		float edge_distance = min(5.0-abs(p.x),min(p.z+8.0,lip_z-p.z));
		float spill = (1.0-smoothstep(0.05,0.58,edge_distance)) * smoothstep(-0.26,-0.04,p.y) * step(UV.x,0.5);
		spill *= 0.45 + 0.55*sediment_noise(p*vec3(5.0,1.0,5.0));
		base = mix(base,vec3(0.54,0.35,0.20),spill*0.72);
	}
	if (!OUTPUT_IS_SRGB) { base = pow(base, vec3(2.2)); }
	vec3 face = cross(dFdx(VERTEX), dFdy(VERTEX));
	if (removed > 0.00001 && dot(face,face) > 1e-16) {
		NORMAL = normalize(face) * sign(dot(face,NORMAL));
	}
	ALBEDO = base;
	ROUGHNESS = mix(0.99,0.88,rock_share);
}
"""

func preview_dig(world_point: Vector3, pick: bool, shovel: bool, progress: float) -> void:
	var point := to_local(world_point)
	material.set_shader_parameter("strike",point)
	material.set_shader_parameter("radius",excavation_radius(pick,shovel))
	material.set_shader_parameter("bite",excavation_bite(pick,shovel))
	material.set_shader_parameter("floor_y", BEDROCK_Y if pick else hard_y)
	material.set_shader_parameter("fraction",clampf(progress,0.0,1.0))

func clear_preview() -> void:
	material.set_shader_parameter("fraction",0.0)

func _ready() -> void:
	var tuning := ConfigFile.new()
	if tuning.load("res://配置/经济数值.cfg") == OK:
		hard_y = -clampf(float(tuning.get_value("soil_layer", "depth", -hard_y)),0.3,1.3)
		shovel_radius = clampf(float(tuning.get_value("soil_layer", "shovel_radius",shovel_radius)),0.65,3.0)
		shovel_bite = clampf(float(tuning.get_value("soil_layer", "shovel_bite",shovel_bite)),0.05,0.6)
	add_to_group("dig_terrain")
	collision_layer = 1
	collision_mask = 6
	levels.resize(COLS * ROWS)
	for z in range(1, ROWS - 1):
		for x in range(1, COLS - 1):
			var spot := Vector2(MIN_X + x * STEP, MIN_Z + z * STEP)
			var bowl := clampf(1.0 - spot.distance_to(Vector2(0, -3.8)) / 3.6, 0.0, 1.0)
			levels[z * COLS + x] = -0.19 * bowl + 0.035 * bowl * sin(x * 1.7 + z * 1.3)
	# Deterministic plant and gravel sites are generated once. Excavated sites disappear with the topsoil.
	var dressing_rng := RandomNumberGenerator.new()
	dressing_rng.seed = 52881
	for i in 170:
		surface_dressing.append(Vector2(dressing_rng.randf_range(-4.83,4.83),dressing_rng.randf_range(-7.83,0.83)))
	var shader := Shader.new()
	shader.code = DAMAGE_SHADER
	material.shader = shader
	material.set_shader_parameter("hard_y",hard_y)
	material.set_shader_parameter("return_grade",RETURN_GRADE)
	material.set_shader_parameter("lip_z",LIP_Z)
	visible_ground.name = "ExcavationSurface"
	visible_ground.material_override = material
	add_child(visible_ground)
	add_child(ground_shape)
	_rebuild()

func is_hard(world_y: float) -> bool:
	return world_y - global_position.y <= hard_y + 0.02

func ground_height(world_x: float, world_z: float) -> float:
	var gx := clampf((world_x - global_position.x - MIN_X) / STEP, 0.0, COLS - 1.0)
	var gz := clampf((world_z - global_position.z - MIN_Z) / STEP, 0.0, ROWS - 1.0)
	var x := mini(floori(gx), COLS - 2)
	var z := mini(floori(gz), ROWS - 2)
	var dx := gx - x
	var dz := gz - z
	var base := z * COLS + x
	var a := levels[base]
	var b := levels[base + 1]
	var c := levels[base + COLS]
	var d := levels[base + COLS + 1]
	if dx + dz <= 1.0:
		return global_position.y + a + dx * (b - a) + dz * (c - a)
	return global_position.y + d + (1.0 - dz) * (b - d) + (1.0 - dx) * (c - d)

func excavation_radius(using_pickaxe: bool, using_shovel: bool) -> float:
	return shovel_radius if using_shovel else (1.52 if using_pickaxe else 1.35)

func excavation_bite(using_pickaxe: bool, using_shovel: bool) -> float:
	return shovel_bite if using_shovel else (0.46 if using_pickaxe else 0.28)

func _is_border(x: float, z: float) -> bool:
	return x <= MIN_X + 0.4 or x >= -MIN_X - 0.4 or z <= MIN_Z + 0.4 or z >= LIP_Z - 0.4

func _floor_limit(z: float, pickaxe: bool) -> float:
	return maxf(BEDROCK_Y if pickaxe else hard_y, -RETURN_GRADE * (LIP_Z - z))

func dig_block_reason(world_hit: Vector3, using_pickaxe: bool, _using_shovel: bool = false) -> String:
	var p := to_local(world_hit)
	if _is_border(p.x,p.z):
		return "矿坑边缘"
	var height := ground_height(world_hit.x, world_hit.z) - global_position.y
	if absf(p.y-height) > 0.15:
		return "矿面已变化"
	if height <= _floor_limit(p.z,true) + 0.006:
		return "坚硬岩床" if height <= BEDROCK_Y + 0.01 else "矿坑边坡"
	if not using_pickaxe and is_hard(height + global_position.y):
		return "硬岩 · 需要镐子"
	return ""

func dig_at(world_hit: Vector3, using_pickaxe: bool, using_shovel: bool = false) -> bool:
	exposed_gems.clear()
	if not dig_block_reason(world_hit,using_pickaxe,using_shovel).is_empty():
		return false
	var p := to_local(world_hit)
	var radius := excavation_radius(using_pickaxe,using_shovel)
	var bite := excavation_bite(using_pickaxe,using_shovel)
	var before := PackedFloat32Array()
	for site: Vector3 in gem_sites:
		before.append(ground_height(site.x, site.z))
	var changed := false
	for x in range(1, COLS - 1):
		var local_x := MIN_X + x * STEP
		if absf(local_x - p.x) >= radius:
			continue
		for z in range(1, ROWS - 1):
			var local_z := MIN_Z + z * STEP
			var r := Vector2(local_x - p.x, local_z - p.z).length() / radius
			if r >= 1.0:
				continue
			var id := z * COLS + x
			var limit := _floor_limit(local_z,using_pickaxe)
			var next := maxf(levels[id] - bite * (1.0 - smoothstep(0.0, 1.0, r)), limit)
			if next < levels[id] - 0.005:
				levels[id] = next
				changed = true
		# Cut a walkable ramp in this column wherever the extracted soil exposed a steep lip.
		for z in range(1, ROWS - 1):
			var id := z * COLS + x
			levels[id] = minf(levels[id], levels[id - COLS] + STEP * RETURN_GRADE)
	if changed:
		for i in gem_sites.size():
			var site: Vector3 = gem_sites[i]
			if using_pickaxe and before[i] > site.y and ground_height(site.x, site.z) <= site.y:
				exposed_gems.append(site)
		_rebuild()
	return changed

func _rebuild() -> void:
	clear_preview()
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	for z in range(ROWS - 1):
		for x in range(COLS - 1):
			var a := _vertex(x, z)
			var b := _vertex(x + 1, z)
			var c := _vertex(x, z + 1)
			var d := _vertex(x + 1, z + 1)
			_face(surface, a, b, c, x, z)
			_face(surface, b, d, c, x, z)
	var ground_faces := surface.commit().get_faces()
	surface.set_uv(Vector2.ZERO)
	_add_surface_dressing(surface)
	# A thin jade seam follows the actual slope and disappears once its pocket is removed.
	for site: Vector3 in gem_sites:
		var above := ground_height(site.x, site.z) - site.y
		if above <= 0.0 or above > 0.70:
			continue
		var line := PackedVector2Array([Vector2(-0.40,-0.06),Vector2(-0.18,0.06),Vector2(0.06,0.02),Vector2(0.33,0.15)])
		for j in range(line.size()-1):
			var u := Vector2(site.x,site.z) + line[j]
			var v := Vector2(site.x,site.z) + line[j+1]
			var edge := Vector2(0,0.038 if j == 1 else 0.025)
			for uv: Vector2 in [u-edge,v-edge,u+edge,v-edge,v+edge,u+edge]:
				surface.set_normal(Vector3.UP)
				surface.set_color(Color("8ee0ba") if j == 1 else Color("458e79"))
				surface.add_vertex(Vector3(uv.x, ground_height(uv.x, uv.y)+0.022, uv.y))
	var mesh := surface.commit()
	visible_ground.mesh = mesh
	var collider := ConcavePolygonShape3D.new()
	collider.set_faces(ground_faces)
	ground_shape.shape = collider

func _add_surface_dressing(st: SurfaceTool) -> void:
	for i in surface_dressing.size():
		var site := surface_dressing[i]
		var h := ground_height(site.x,site.y)
		if h < -0.22 or _is_border(site.x,site.y):
			continue
		var p := Vector3(site.x,h+0.018,site.y)
		var grassy := absf(site.x)>3.75 or site.y < -6.8
		if grassy and i%3 != 0:
			for j in 3:
				var angle := i * 1.49 + j * 2.01
				var axis := Vector3(cos(angle),0,sin(angle))
				var side := axis.cross(Vector3.UP)*0.023
				var tip := p + axis*(0.06+0.045*j) + Vector3.UP*(0.12+0.035*j)
				st.set_color(Color("66764d") if j==0 else Color("8f9961"))
				st.set_normal(Vector3.UP)
				for vertex: Vector3 in [p-side,p+side,tip]: st.add_vertex(vertex)
		else:
			# Slightly raised, neutral-colored grains are part of the terrain artwork.
			var radius := 0.022 + (i%5)*0.011
			var apex := p + Vector3.UP * radius * 0.50
			var clod_tint := Color("a37554").lerp(Color("6b5a4f"),float(i%4)/3.0)
			for j in 5:
				var angle := i+TAU*j/5.0
				var edge := p + Vector3(cos(angle),0,sin(angle)*0.74)*radius
				var next := p + Vector3(cos(angle+TAU/5.0),0,sin(angle+TAU/5.0)*0.74)*radius
				st.set_normal(Vector3.UP)
				st.set_color(clod_tint.lightened(j*0.035))
				for vertex: Vector3 in [edge,next,apex]: st.add_vertex(vertex)

func _vertex(x: int, z: int) -> Vector3:
	return Vector3(MIN_X + x * STEP, levels[z * COLS + x], MIN_Z + z * STEP)

func _face(s: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, x: int, z: int) -> void:
	var center := (a + b + c) / 3.0
	var variation := sin(float(x * 17 + z * 5) + center.z)
	var depth := -center.y
	var tint := 1.0 - (0.025 + 0.025*variation) * smoothstep(0.24,1.5,depth)
	var normal := (c - a).cross(b - a).normalized()
	for point: Vector3 in [a, b, c]:
		s.set_uv(Vector2(1.0,0.0))
		s.set_color(Color(tint,tint,tint))
		s.set_normal(normal)
		s.add_vertex(point)
