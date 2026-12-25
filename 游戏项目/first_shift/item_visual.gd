extends RefCounted
## Reusable, centered low-poly models. The stand's front faces local -Z.

static var _parts: Dictionary = {}
static var _diffuser: CylinderMesh

static func create(kind: StringName) -> Node3D:
	var result := Node3D.new()
	result.name = String(kind)
	# Cache a single shared mesh per type so loose ore does not duplicate geometry.
	if not _parts.has(kind):
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		match kind:
			&"first_bag_slot": _rucksack(st)
			&"sorting_sack": _sorting_sack(st)
			&"inspection_lamp": _inspection_lamp(st)
			&"first_pickaxe": _pickaxe(st)
			&"shovel": _shovel(st)
			&"loose_soil": _soil(st)
			&"hard_ore": _ore(st)
			&"unopened_gemstone": _rough_gem(st)
			_: return result
		var mat := StandardMaterial3D.new()
		mat.vertex_color_use_as_albedo = true
		mat.roughness = 0.88
		st.set_material(mat)
		_parts[kind] = st.commit()
	var visible_part := MeshInstance3D.new()
	visible_part.mesh = _parts[kind]
	result.add_child(visible_part)
	if kind == &"inspection_lamp":
		var diffuser := MeshInstance3D.new()
		if _diffuser == null:
			_diffuser = CylinderMesh.new()
			_diffuser.top_radius = 0.15
			_diffuser.bottom_radius = 0.15
			_diffuser.height = 0.008
			_diffuser.radial_segments = 10
			var glow := StandardMaterial3D.new()
			glow.albedo_color = Color("b0eee9")
			glow.emission_enabled = true
			glow.emission = Color("92dcda")
			glow.emission_energy_multiplier = 0.85
			_diffuser.material = glow
		var aim := Vector3(0.32,-0.72,-0.64).normalized()
		diffuser.quaternion = Quaternion(Vector3.UP,aim)
		diffuser.position = Vector3(0.12,0.38,0.03) + aim * 0.309
		diffuser.mesh = _diffuser
		result.add_child(diffuser)
	return result

# Flat-shaded, convex rings support curved tapered handles, rounded canvas and crystals.
static func _rings(st: SurfaceTool, centers: Array, widths: Array, depths: Array, axis_a: Vector3, axis_b: Vector3, sides: int, base: Color, phase := 0.0) -> void:
	var rings: Array[PackedVector3Array] = []
	for j in centers.size():
		var points := PackedVector3Array()
		for i in sides:
			var a := TAU * i / sides + phase
			points.append(centers[j] + axis_a * (widths[j] * cos(a)) + axis_b * (depths[j] * sin(a)))
		rings.append(points)
	for i in sides:
		var k := (i+1)%sides
		var off := ((i * 7) % 5) * 0.028
		for j in range(1, rings.size()):
			var a := rings[j-1][i]
			var b := rings[j-1][k]
			var c := rings[j][k]
			var d := rings[j][i]
			var outward: Vector3 = (a + b + c + d) / 4 - (centers[j-1] + centers[j])/2
			_face(st,a,b,c,outward,base.darkened(off))
			_face(st,a,c,d,outward,base.darkened(off+0.012))
		_face(st,centers[0],rings[0][i],rings[0][k],centers[0]-centers[1],base.darkened(0.15))
		_face(st,centers[-1],rings[-1][i],rings[-1][k],centers[-1]-centers[-2],base.lightened(0.05))

static func _face(st: SurfaceTool,a:Vector3,b:Vector3,c:Vector3,outward:Vector3,color:Color) -> void:
	var n := (b-a).cross(c-a).normalized()
	if n.is_zero_approx(): return
	if n.dot(outward) < 0:
		n = -n
	else:
		var temp := c
		c = b
		b = temp
	for vertex: Vector3 in [a,b,c]:
		st.set_normal(n)
		st.set_color(color)
		st.add_vertex(vertex)

static func _block(st:SurfaceTool, pos:Vector3, size:Vector3, color:Color) -> void:
	_rings(st,[pos-Vector3.UP*size.y*0.5,pos+Vector3.UP*size.y*0.5],[size.x*0.7071,size.x*0.7071],[size.z*0.7071,size.z*0.7071],Vector3.RIGHT,Vector3.BACK,4,color,PI/4.0)

static func _shovel(st: SurfaceTool) -> void:
	var steel := Color("71868c")
	var wood := Color("c88d51")
	var brass := Color("ecad50")
	# Rounded spade blade with a raised spine, silver cutting lip and socket.
	_rings(st,[Vector3(0,0.08,0),Vector3(0,0.13,0),Vector3(0,0.36,0),Vector3(0,0.44,-0.02),Vector3(0,0.49,-0.04)],
		[0.14,0.21,0.20,0.13,0.035],[0.035,0.055,0.048,0.028,0.012],Vector3.RIGHT,Vector3.BACK,8,steel)
	_rings(st,[Vector3(0,0.43,-0.018),Vector3(0,0.48,-0.035),Vector3(0,0.505,-0.04)],
		[0.15,0.095,0.03],[0.034,0.025,0.009],Vector3.RIGHT,Vector3.BACK,8,Color("bccbcc"))
	_rings(st,[Vector3(0,-0.33,0),Vector3(0,0.09,0)],[0.034,0.04],[0.034,0.04],Vector3.RIGHT,Vector3.BACK,8,wood)
	_rings(st,[Vector3(0,0.015,0),Vector3(0,0.11,0),Vector3(0,0.33,0)],
		[0.055,0.064,0.011],[0.06,0.079,0.056],Vector3.RIGHT,Vector3.BACK,6,steel.darkened(0.20))
	_block(st,Vector3(0,0.01,0),Vector3(0.095,0.032,0.095),brass)
	for side:float in [-1,1]:
		_rings(st,[Vector3(0,-0.30,0),Vector3(0.105*side,-0.41,0),Vector3(0.105*side,-0.48,0)],
			[0.032,0.023,0.024],[0.03,0.023,0.023],Vector3.RIGHT,Vector3.BACK,6,steel)
	_block(st,Vector3(0,-0.48,0),Vector3(0.26,0.055,0.055),wood)

static func _rucksack(st: SurfaceTool) -> void:
	var canvas := Color("71865e")
	var leather := Color("733d25")
	_rings(st,[Vector3(0,-0.34,0),Vector3(0,-0.23,0),Vector3(0,0.22,0),Vector3(0,0.31,0)],[0.26,0.37,0.35,0.26],[0.16,0.25,0.23,0.15],Vector3.RIGHT,Vector3.BACK,8,canvas,PI/8.0)
	_block(st,Vector3(0,0.15,-0.19),Vector3(0.56,0.20,0.12),Color("b3a57a"))
	_block(st,Vector3(0,-0.13,-0.22),Vector3(0.37,0.22,0.13),Color("89906a"))
	for x:float in [-0.19,0.19]:
		_block(st,Vector3(x,0.07,-0.253),Vector3(0.055,0.25,0.035),leather)
		_block(st,Vector3(x,0.025,-0.275),Vector3(0.085,0.046,0.022),Color("edb454"))
		_block(st,Vector3(x,0.0,0.216),Vector3(0.072,0.42,0.064),leather)
	for x:float in [-0.083,0.083]:
		_block(st,Vector3(x,0.34,0),Vector3(0.038,0.12,0.055),leather)
	_block(st,Vector3(0,0.40,0),Vector3(0.203,0.036,0.055),leather)

static func _pickaxe(st: SurfaceTool) -> void:
	_rings(st,[Vector3(-0.12,-0.50,0),Vector3(-0.10,-0.27,0),Vector3(0.03,0.23,0),Vector3(0.04,0.36,0)],[0.045,0.045,0.053,0.045],[0.036,0.036,0.045,0.038],Vector3.RIGHT,Vector3.BACK,7,Color("9e6338"))
	_rings(st,[Vector3(-0.12,-0.47,0),Vector3(-0.09,-0.31,0)],[0.054,0.049],[0.046,0.042],Vector3.RIGHT,Vector3.BACK,7,Color("554037"))
	var points := [Vector3(-0.45,0.01,0),Vector3(-0.29,0.20,0),Vector3(-0.12,0.29,0),Vector3(0.045,0.31,0),Vector3(0.23,0.27,0),Vector3(0.47,0.14,0)]
	_rings(st,points,[0.009,0.038,0.056,0.08,0.058,0.018],[0.011,0.044,0.058,0.078,0.059,0.105],Vector3.UP,Vector3.BACK,6,Color("a7bdc1"))
	_block(st,Vector3(0.04,0.30,0),Vector3(0.12,0.15,0.16),Color("566569"))

static func _stone(st:SurfaceTool,pos:Vector3,size:Vector3,color:Color,phase:float) -> void:
	_rings(st,[pos+Vector3(0.06,-0.45,0)*size,pos+Vector3(-0.08,-0.11,0)*size,pos+Vector3(0.04,0.26,0.02)*size,pos+Vector3(-0.02,0.47,-0.034)*size],[size.x*0.32,size.x*0.54,size.x*0.45,size.x*0.15],[size.z*0.32,size.z*0.54,size.z*0.43,size.z*0.14],Vector3.RIGHT,Vector3.BACK,7,color,phase)

static func _soil(st:SurfaceTool) -> void:
	_stone(st,Vector3(-0.04,-0.035,0),Vector3(0.90,0.57,0.71),Color("986244"),0.25)
	_stone(st,Vector3(0.23,0.055,-0.15),Vector3(0.38,0.36,0.31),Color("ca8a53"),0.55)
	_stone(st,Vector3(-0.16,0.17,-0.05),Vector3(0.31,0.24,0.39),Color("986f4f"),0.8)
	# Broken ochre clay face and a fibrous root distinguish a loose clod from hard ore.
	var tip := Vector3(0.05,0.12,-0.31)
	_face(st,tip+Vector3(-0.24,-0.10,0.01),tip+Vector3(0.18,-0.14,-0.01),tip+Vector3(0.04,0.06,0),Vector3.FORWARD,Color("c49162"))
	_rings(st,[Vector3(-0.18,0.18,-0.06),Vector3(-0.24,0.24,-0.10),Vector3(-0.31,0.26,-0.07)],[0.024,0.016,0.003],[0.019,0.013,0.003],Vector3.UP,Vector3.BACK,5,Color("69503c"))

static func _ore(st:SurfaceTool) -> void:
	_stone(st,Vector3(0,-0.08,0),Vector3(0.91,0.61,0.76),Color("51606c"),0.5)
	for p:Vector3 in [Vector3(-0.22,0.09,-0.1),Vector3(-0.02,0.14,-0.15),Vector3(0.16,0.1,-0.14)]:
		var tall := 0.24 if p.x < 0.1 else 0.16
		_rings(st,[p,p+Vector3(0.02,tall,-0.06),p+Vector3(0.055,tall+0.075,-0.08)],[0.105,0.10,0.007],[0.095,0.084,0.004],Vector3.RIGHT,Vector3.BACK,5,Color("bad5d1"),0.3)

static func _rough_gem(st: SurfaceTool) -> void:
	_stone(st, Vector3.ZERO, Vector3(0.9,0.8,0.74), Color("645949"),0.37)
	var centers := [Vector3(-0.08,0.12,-0.25),Vector3(-0.06,0.18,-0.22),Vector3(0.02,0.24,-0.16)]
	_rings(st,centers,[0.27,0.25,0.18],[0.08,0.08,0.06],Vector3.RIGHT,Vector3.BACK,7,Color("6db699"),0.5)

# A flared canvas pannier with a sloping sieve mouth. The open side faces the HUD camera (-Z).
static func _sorting_sack(st: SurfaceTool) -> void:
	var cloth := Color("a8683b")
	var hem := Color("d6aa72")
	var iron := Color("849897")
	var lip := PackedVector3Array()
	var inner := PackedVector3Array()
	var foot := PackedVector3Array()
	for i in 8:
		var angle := TAU * i / 8.0 + PI / 8.0
		var x := cos(angle)
		var z := sin(angle)
		lip.append(Vector3(x * 0.50, 0.15 + z * 0.13, z * 0.37))
		inner.append(Vector3(x * 0.45, 0.13 + z * 0.13, z * 0.32))
		foot.append(Vector3(x * 0.30, -0.34, z * 0.21))
	for i in 8:
		var j := (i + 1) % 8
		var outward := Vector3(lip[i].x + lip[j].x, 0, lip[i].z + lip[j].z)
		_face(st,foot[i],foot[j],lip[j],outward,cloth.darkened(0.04 * (i % 3)))
		_face(st,foot[i],lip[j],lip[i],outward,cloth.darkened(0.08 * (j % 3)))
		_face(st,lip[i],lip[j],inner[j],Vector3.UP,hem)
		_face(st,lip[i],inner[j],inner[i],Vector3.UP,hem)
		_face(st,Vector3(0,-0.20,0),inner[j],inner[i],Vector3.UP,Color("514036"))
		_face(st,Vector3(0,-0.34,0),foot[i],foot[j],Vector3.DOWN,cloth.darkened(0.22))
	for x: float in [-0.24,-0.12,0.0,0.12,0.24]:
		# Narrower outer rails follow the octagonal rim.
		var span := 0.50 if absf(x) < 0.20 else 0.43
		_rings(st,[Vector3(x,0.034,-span * 0.5),Vector3(x,0.19,span * 0.5)],[0.012,0.012],[0.018,0.018],Vector3.RIGHT,Vector3.UP,4,iron,PI/4.0)
	for z: float in [-0.13,0.0,0.13]:
		_block(st,Vector3(0,0.116+0.30*z,z),Vector3(0.70,0.02,0.021),iron)
	# Lift handle sits behind the sieve and leaves the front teeth visible in silhouette.
	for x: float in [-0.31,0.31]:
		_rings(st,[Vector3(x,0.17,0.17),Vector3(x,0.45,0.15)],[0.027,0.024],[0.024,0.022],Vector3.RIGHT,Vector3.BACK,5,iron)
	_rings(st,[Vector3(-0.32,0.45,0.15),Vector3(0.32,0.45,0.15)],[0.035,0.035],[0.032,0.032],Vector3.UP,Vector3.BACK,6,Color("754a2c"))

static func _inspection_lamp(st: SurfaceTool) -> void:
	var frame := Color("3c5960")
	var collars := Color("bd9864")
	var arm := Color("69858a")
	_rings(st,[Vector3(-0.10,-0.43,0),Vector3(-0.10,-0.36,0),Vector3(-0.10,-0.31,0)],[0.33,0.32,0.22],[0.26,0.26,0.18],Vector3.RIGHT,Vector3.BACK,8,frame)
	var elbow := Vector3(-0.27,0.13,0.03)
	var hinge := Vector3(0.12,0.38,0.03)
	for depth: float in [-0.038,0.038]:
		var offset := Vector3.BACK * depth
		_rings(st,[Vector3(-0.10,-0.31,0)+offset,elbow+offset],[0.033,0.033],[0.018,0.018],Vector3.RIGHT,Vector3.BACK,5,arm)
		_rings(st,[elbow+offset,hinge+offset],[0.028,0.028],[0.018,0.018],Vector3.UP,Vector3.BACK,5,arm)
	for joint: Vector3 in [elbow,hinge]:
		_rings(st,[joint-Vector3.BACK*0.075,joint+Vector3.BACK*0.075],[0.055,0.055],[0.055,0.055],Vector3.RIGHT,Vector3.UP,8,collars)
	var aim := Vector3(0.32,-0.72,-0.64).normalized()
	var side := aim.cross(Vector3.UP).normalized()
	var radial := aim.cross(side).normalized()
	_rings(st,[hinge,hinge+aim*0.12,hinge+aim*0.27],[0.066,0.13,0.19],[0.066,0.13,0.19],side,radial,10,frame)
	_rings(st,[hinge+aim*0.268,hinge+aim*0.29],[0.19,0.19],[0.19,0.19],side,radial,10,collars)
	_rings(st,[hinge+aim*0.29,hinge+aim*0.305],[0.166,0.154],[0.166,0.154],side,radial,10,Color("a3f7f2"))
