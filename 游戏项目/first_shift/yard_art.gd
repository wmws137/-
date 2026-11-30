extends Node3D
## Static, deterministic scenery. The gameplay scene owns every usable object and collider.

const EARTH := Color("b18c65")
const WOOD := Color("754b35")
const WOOD_LIGHT := Color("ac7650")
const IRON := Color("3d5052")
const NEEDLES := Color("3b6459")

var _surface := SurfaceTool.new()
var _rng := RandomNumberGenerator.new()
var _wood_materials: Dictionary = {}

func _ready() -> void:
	_rng.seed = 48723
	_add_daylight()
	_surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	_build_ground()
	_build_skyline()
	_build_workings()
	_build_buyer_shelter()
	_build_equipment_stall()
	var terrain := MeshInstance3D.new()
	terrain.name = "FacetedTerrain"
	var painted := StandardMaterial3D.new()
	painted.vertex_color_use_as_albedo = true
	painted.vertex_color_is_srgb = true
	painted.cull_mode = BaseMaterial3D.CULL_DISABLED
	painted.roughness = 1.0
	_surface.set_material(painted)
	terrain.mesh = _surface.commit()
	add_child(terrain)

func _add_daylight() -> void:
	var sky_material := ProceduralSkyMaterial.new()
	sky_material.sky_top_color = Color("78a9bf")
	sky_material.sky_horizon_color = Color("efd5a8")
	sky_material.ground_horizon_color = sky_material.sky_horizon_color
	sky_material.ground_bottom_color = Color("73807a")
	var sky := Sky.new()
	sky.sky_material = sky_material
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("e1e8df")
	env.ambient_light_energy = 0.55
	env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	var atmosphere := WorldEnvironment.new()
	atmosphere.environment = env
	add_child(atmosphere)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-46, -32, 0)
	sun.light_color = Color("ffe8ca")
	sun.light_energy = 0.82
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 44.0
	add_child(sun)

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
		_surface.set_color(color)
		_surface.set_normal(normal)
		_surface.add_vertex(point)

func _build_ground() -> void:
	# The excavation owns the entire central rectangle, including its visible surface.
	var xs := [-50.0, -18.0, -11.0, -5.0, 0.0, 5.0, 11.0, 18.0, 50.0]
	var zs := [-50.0, -18.0, -8.0, -4.0, 1.0, 8.0, 18.0, 50.0]
	for ix in range(xs.size() - 1):
		for iz in range(zs.size() - 1):
			var x: float = xs[ix]
			var z: float = zs[iz]
			if x >= -5 and x < 5 and z >= -8 and z < 1:
				continue
			var a := Vector3(x, 0, z)
			var b := Vector3(xs[ix+1], 0, z)
			var c := Vector3(xs[ix+1], 0, zs[iz+1])
			var d := Vector3(x, 0, zs[iz+1])
			var tint := EARTH.lerp(Color("839572"),clampf((a+c).length()/43.0,0.0,0.85))
			_tri(a,b,c,tint.darkened(_rng.randf()*0.06),Vector3.UP)
			_tri(a,c,d,tint.darkened(_rng.randf()*0.06),Vector3.UP)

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
		var r := _rng.randf_range(14,29)
		_pine(Vector3(r*cos(angle),0,r*sin(angle)),_rng.randf_range(2.1,5.6))
	for i in 18:
		var angle := TAU*i/18.0
		var r := _rng.randf_range(10.5,15.5)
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
		var z := -8.8-_rng.randf_range(0.0,1.2)
		var height := 1.35+0.11*absf(x)+_rng.randf_range(0.1,1.35)
		_boulder(Vector3(x,0,z),Vector3(2.7,height,2.0),Color("877762"))
	for x: float in [-3.55,3.55]:
		_box(Vector3(x,1.45,-8.24),Vector3(0.29,2.9,0.33),WOOD)
		_box(Vector3(x,0.34,-8.24),Vector3(0.32,0.14,0.36),IRON)
		_box(Vector3(x,2.4,-8.24),Vector3(0.29,0.95,0.25),WOOD_LIGHT,Vector3(0,0,-signf(x)*0.62))
	_box(Vector3(0,2.99,-8.24),Vector3(7.62,0.34,0.37),WOOD_LIGHT,Vector3(0,0,-0.012))
	# Small amber work light under the left end of the lintel.
	_box(Vector3(-2.91,2.69,-8.03),Vector3(0.08,0.28,0.08),IRON)
	_box(Vector3(-2.91,2.42,-8.03),Vector3(0.31,0.35,0.27),Color("ffcb66"))
	_box(Vector3(-2.91,2.22,-8.03),Vector3(0.37,0.075,0.32),IRON)
	for i in 9:
		var pos := Vector3(-5.1-i*0.54,0,-4.2+1.1*sin(i*0.72))
		_boulder(pos,Vector3(0.42,0.27,0.31)*_rng.randf_range(0.75,1.4),Color("9c8b70"))

func _build_buyer_shelter() -> void:
	# The ordering desk is viewed from the west. Props remain outside the central delivery square.
	for x: float in [3.68,6.67]:
		for z: float in [-1.63,1.67]:
			_box(Vector3(x,1.38,z),Vector3(0.14,2.76,0.14),WOOD)
	for z: float in [-1.63,1.67]:
		_box(Vector3(5.16,2.66,z),Vector3(3.35,0.16,0.18),WOOD_LIGHT)
	var bands: Array[Color] = [Color("b95833"),Color("e7bb78")]
	for i in 7:
		var z := -1.95+float(i)*0.55
		var z2 := z+0.55
		var fabric := bands[i%2]
		var xs := PackedFloat32Array([3.46,4.96,6.91])
		var ys := PackedFloat32Array([2.82,3.21,2.79])
		for j in 2:
			var a := Vector3(xs[j],ys[j],z)
			var b := Vector3(xs[j+1],ys[j+1],z)
			var c := Vector3(xs[j+1],ys[j+1],z2)
			var d := Vector3(xs[j],ys[j],z2)
			_tri(a,b,c,fabric,Vector3.UP)
			_tri(a,c,d,fabric,Vector3.UP)
		var tip := Vector3(xs[0],ys[0]-0.25,(z+z2)*0.5)
		_tri(Vector3(xs[0],ys[0],z),tip,Vector3(xs[0],ys[0],z2),fabric.darkened(0.07),Vector3.LEFT)
	for i in 2:
		var base := Vector3(6.38,0,1.04-i*0.72)
		_box(base+Vector3.UP*0.3,Vector3(0.6,0.6,0.60),WOOD_LIGHT)
		for y: float in [0.10,0.50]:
			_box(base+Vector3(-0.31,y,0),Vector3(0.045,0.06,0.63),WOOD)

func _build_equipment_stall() -> void:
	var pine := Color("567568")
	var canvas := Color("34766c")
	var trim := Color("d9b875")
	for x:float in [-0.75,3.15]:
		_box(Vector3(x,1.35,5.6),Vector3(0.14,2.7,0.14),WOOD)
		_box(Vector3(x,2.53,4.84),Vector3(0.12,0.13,1.69),WOOD_LIGHT,Vector3(-0.12,0,0))
		_box(Vector3(x,2.1,5.22),Vector3(0.09,0.08,1.03),WOOD,Vector3(0.58,0,0))
	_box(Vector3(1.20,2.66,5.56),Vector3(4.16,0.13,0.16),WOOD_LIGHT)
	for n in 8:
		var x0 := -0.94 + n*0.535
		var x1 := x0+0.538
		var a := Vector3(x0,2.87,5.83)
		var b := Vector3(x1,2.87,5.83)
		var c := Vector3(x1,2.53,3.98)
		var d := Vector3(x0,2.53,3.98)
		var fabric := canvas if n%2==0 else canvas.lightened(0.08)
		_tri(a,b,c,fabric,Vector3.UP)
		_tri(a,c,d,fabric,Vector3.UP)
		var low_left := Vector3(x0+0.04,2.36,3.97)
		var low_right := Vector3(x1-0.04,2.36,3.97)
		_tri(d,c,low_right,fabric.darkened(0.08),Vector3.FORWARD)
		_tri(d,low_right,low_left,fabric.darkened(0.08),Vector3.FORWARD)
		_box(Vector3((x0+x1)/2,2.385,3.965),Vector3(0.41,0.032,0.015),trim)
	for x:float in [0.0,2.4]:
		# Short painted pedestals leave a clear view of each item's silhouette.
		_box(Vector3(x,0.30,4.50),Vector3(1.12,0.60,0.82),pine)
		_box(Vector3(x,0.61,4.50),Vector3(1.24,0.08,0.94),WOOD_LIGHT)
		for offset:float in [-0.45,0.45]:
			_box(Vector3(x+offset,0.29,4.077),Vector3(0.055,0.52,0.033),WOOD)
	# Slatted cart-side rack behind the two display positions.
	for i in 3:
		_box(Vector3(1.20,0.69+0.20*i,5.56),Vector3(3.92,0.11,0.10),WOOD_LIGHT)

func _box(position_in_yard: Vector3, dimensions: Vector3, tint: Color, tilt := Vector3.ZERO) -> void:
	if not _wood_materials.has(tint):
		var material := StandardMaterial3D.new()
		material.albedo_color = tint
		material.roughness = 0.94
		_wood_materials[tint] = material
	var mesh := BoxMesh.new()
	mesh.size = dimensions
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.material_override = _wood_materials[tint]
	instance.position = position_in_yard
	instance.rotation = tilt
	add_child(instance)
