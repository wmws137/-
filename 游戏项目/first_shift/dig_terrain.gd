extends StaticBody3D
## First-shift open pit. The top mesh and its concave collider share the exact same triangles.

const MIN_X := -5.0
const MIN_Z := -8.0
const STEP := 0.5
const COLS := 21
const ROWS := 19
const HARD_Y := -1.2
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
		var y := minf(ground_height(x,z)-0.30,HARD_Y-0.10)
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
var visible_ground := MeshInstance3D.new()
var ground_shape := CollisionShape3D.new()
var material := StandardMaterial3D.new()

func _ready() -> void:
	add_to_group("dig_terrain")
	collision_layer = 1
	collision_mask = 6
	levels.resize(COLS * ROWS)
	for z in range(1, ROWS - 1):
		for x in range(1, COLS - 1):
			var spot := Vector2(MIN_X + x * STEP, MIN_Z + z * STEP)
			var bowl := clampf(1.0 - spot.distance_to(Vector2(0, -3.8)) / 3.6, 0.0, 1.0)
			levels[z * COLS + x] = -0.19 * bowl + 0.035 * bowl * sin(x * 1.7 + z * 1.3)
	material.vertex_color_use_as_albedo = true
	material.vertex_color_is_srgb = true
	material.roughness = 1.0
	visible_ground.name = "ExcavationSurface"
	visible_ground.material_override = material
	add_child(visible_ground)
	add_child(ground_shape)
	_rebuild()

func is_hard(world_y: float) -> bool:
	return world_y - global_position.y <= HARD_Y + 0.02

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

func dig_at(world_hit: Vector3, using_pickaxe: bool) -> bool:
	exposed_gems.clear()
	var p := to_local(world_hit)
	var lip_z := MIN_Z + (ROWS - 1) * STEP
	if p.x <= MIN_X + 0.4 or p.x >= -MIN_X - 0.4 or p.z <= MIN_Z + 0.4 or p.z >= lip_z - 0.4:
		return false
	var height := ground_height(world_hit.x, world_hit.z)
	if absf(world_hit.y - height) > 0.15 or (not using_pickaxe and is_hard(height)):
		return false
	var radius := 1.52 if using_pickaxe else 1.35
	var bite := 0.46 if using_pickaxe else 0.28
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
			var limit := maxf(BEDROCK_Y if using_pickaxe else HARD_Y, -RETURN_GRADE * (lip_z - local_z))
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

func _vertex(x: int, z: int) -> Vector3:
	return Vector3(MIN_X + x * STEP, levels[z * COLS + x], MIN_Z + z * STEP)

func _face(s: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, x: int, z: int) -> void:
	var center := (a + b + c) / 3.0
	var depth := -center.y
	var tint := Color("b48555").lerp(Color("99623d"), smoothstep(0.02,0.42,depth))
	tint = tint.lerp(Color("744a35"), smoothstep(0.55,1.16,depth))
	tint = tint.lerp(Color("67635b"), smoothstep(1.15,1.42,depth))
	tint = tint.lerp(Color("484d4c"), smoothstep(2.0,3.5,depth))
	var grain := sin(float(x * 17 + z * 5) + center.z) * 0.035
	var seam := sin(depth * 13.0 + center.x * 0.7) * 0.055
	tint = tint.lightened(maxf(0, grain + seam)).darkened(maxf(0, -grain - seam))
	var normal := (c - a).cross(b - a).normalized()
	for point: Vector3 in [a, b, c]:
		s.set_color(tint)
		s.set_normal(normal)
		s.add_vertex(point)
