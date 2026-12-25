extends Node3D
## Rig origin at the feet. The local camera sees only its shadow.
var limbs: Array[Node3D] = []
var stride := 0.0
var actor: CharacterBody3D

func _ready() -> void:
	actor = get_parent().player
	var coat := Color("48706a")
	var leather := Color("6a4635")
	var lamp := Color("ffcc72")
	var pants := Color("344451")
	block(self, Vector3(0,1.00,0),Vector3(0.43,0.61,0.31),coat)
	block(self, Vector3(0,0.83,0),Vector3(0.46,0.1,0.34),leather)
	block(self, Vector3(0,1.48,0),Vector3(0.32,0.36,0.30),Color("c58f65"))
	block(self, Vector3(0,1.64,-0.03),Vector3(0.42,0.065,0.45),lamp)
	block(self, Vector3(0,1.71,0),Vector3(0.34,0.13,0.32),lamp)
	block(self, Vector3(0,1.70,-0.18),Vector3(0.12,0.11,0.08),pants)
	for side in [-1,1]:
		var leg := joint(Vector3(0.125*side,0.76,0))
		block(leg,Vector3(0,-0.31,0),Vector3(0.16,0.63,0.20),pants)
		block(leg,Vector3(0,-0.66,-0.05),Vector3(0.18,0.18,0.30),leather)
		var arm := joint(Vector3(0.29*side,1.24,0))
		block(arm,Vector3(0,-0.22,0),Vector3(0.14,0.50,0.18),coat)
		block(arm,Vector3(0,-0.50,-0.04),Vector3(0.14,0.16,0.18),leather)

func joint(offset: Vector3) -> Node3D:
	var node := Node3D.new()
	node.position = offset
	add_child(node)
	limbs.append(node)
	return node

func block(parent: Node3D, offset: Vector3, size: Vector3, color: Color) -> void:
	var node := MeshInstance3D.new()
	var shape := BoxMesh.new()
	shape.size = size
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	shape.material = mat
	node.mesh = shape
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	parent.add_child(node)
	node.position = offset

func _process(delta: float) -> void:
	global_transform = actor.global_transform
	var speed := Vector2(actor.velocity.x, actor.velocity.z).length()
	stride += speed*delta*2.8
	var swing := sin(stride)*0.46*minf(1.0,speed/3.8) if actor.is_on_floor() else 0.19
	limbs[0].rotation.x = swing
	limbs[2].rotation.x = -swing
	limbs[1].rotation.x = -swing*0.7
	var shift := get_parent()
	limbs[3].rotation.x = 0.85+0.65*sin(shift.swing_phase) if shift.digging else (0.8 if shift.state.hand_id() else swing*0.7)
