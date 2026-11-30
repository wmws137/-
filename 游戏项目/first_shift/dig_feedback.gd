extends Node3D
## Local visual feedback for a successful cut. Only the gameplay controller changes material or inventory.
var reticle := MeshInstance3D.new()
var strokes := ImmediateMesh.new()
var line_material := StandardMaterial3D.new()
var chips := CPUParticles3D.new()
var chip_material := StandardMaterial3D.new()
var last_position := Vector3.INF
var last_normal := Vector3.UP
var active_radius := -1.0
var active_color := Color.WHITE

func _ready() -> void:
	reticle.mesh = strokes
	reticle.material_override = line_material
	line_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	line_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	reticle.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(reticle)
	reticle.hide()
	chips.emitting = false
	chips.one_shot = true
	chips.explosiveness = 0.96
	chips.amount = 12
	chips.lifetime = 0.32
	chips.local_coords = false
	chips.direction = Vector3.UP
	chips.spread = 72.0
	chips.gravity = Vector3(0,-9,0)
	chips.initial_velocity_min = 1.4
	chips.initial_velocity_max = 2.8
	chips.angular_velocity_min = -180.0
	chips.angular_velocity_max = 240.0
	chips.scale_amount_min = 0.45
	chips.scale_amount_max = 1.25
	var fragment := PrismMesh.new()
	fragment.size = Vector3(0.065,0.043,0.046)
	fragment.material = chip_material
	chips.mesh = fragment
	chips.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(chips)

func mark(terrain: StaticBody3D, hit: Dictionary, hard: bool, with_pick: bool, progress: float) -> void:
	if hit.get("collider") != terrain:
		reticle.hide()
		return
	var at: Vector3 = hit.position
	var surface_normal: Vector3 = hit.normal
	var radius := snappedf(0.22 - progress * 0.07,0.01)
	var color := Color("e9b59b") if hard and not with_pick else Color("ffe3a5")
	reticle.show()
	if at.distance_squared_to(last_position)<0.000025 and surface_normal.dot(last_normal)>0.999 and radius==active_radius and color==active_color:
		return
	last_position = at
	last_normal = surface_normal
	active_radius = radius
	active_color = color
	line_material.albedo_color = color
	strokes.clear_surfaces()
	strokes.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	# Four short arcs leave the actual crack and the center crosshair unobstructed.
	for section in 4:
		for seg in 3:
			var a := TAU*(section/4.0+seg/60.0)
			var b := a+TAU/60.0
			var p := Vector2(cos(a),sin(a))
			var q := Vector2(cos(b),sin(b))
			for offset: Vector2 in [p*radius,q*radius,p*(radius+0.018),q*radius,q*(radius+0.018),p*(radius+0.018)]:
				var x := at.x + offset.x
				var z := at.z + offset.y
				var y: float = terrain.ground_height(x,z)
				strokes.surface_add_vertex(Vector3(x,y+0.013,z))
	strokes.surface_end()

func impact(at: Vector3, normal: Vector3, hard: bool) -> void:
	chip_material.albedo_color = Color("afb6af") if hard else Color("c58e64")
	chips.global_position = at + normal * 0.06
	chips.direction = (normal+Vector3.UP*0.5).normalized()
	chips.restart()
	chips.emitting = true
	last_position = Vector3.INF

func make_glove() -> Node3D:
	var glove := Node3D.new()
	var leather := StandardMaterial3D.new()
	leather.albedo_color = Color("b88a5b")
	var cuff := StandardMaterial3D.new()
	cuff.albedo_color = Color("54736d")
	for piece in 3:
		var part := MeshInstance3D.new()
		var mesh := BoxMesh.new()
		mesh.size = [Vector3(0.082,0.07,0.13),Vector3(0.064,0.062,0.07),Vector3(0.025,0.038,0.075)][piece]
		mesh.material = cuff if piece==0 else leather
		part.mesh=mesh
		part.position = [Vector3(0,-0.013,0.082),Vector3(0,0,-0.013),Vector3(-0.04,-0.01,-0.012)][piece]
		part.rotation.x = -0.3
		part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		glove.add_child(part)
	return glove