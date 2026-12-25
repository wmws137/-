extends Node3D
## Hold each stroke at its first impact. The display can be cancelled without changing inventory or terrain data.
const TimerLogic = preload("res://first_shift/dig_timer.gd")
var chips := CPUParticles3D.new()
var chip_material := StandardMaterial3D.new()
var surface: StaticBody3D
var strike := Vector3.INF
var flake_step := 0
var last_fraction := 0.0
# Existing LAN input asks its local reticle to hide when stunned.
var reticle := Node3D.new()

func _ready() -> void:
	add_child(reticle)
	reticle.visibility_changed.connect(_on_visibility_changed)
	chips.emitting = false
	chips.one_shot = true
	chips.explosiveness = 0.96
	chips.amount = 12
	chips.lifetime = 0.37
	chips.local_coords = false
	chips.direction = Vector3.UP
	chips.spread = 72.0
	chips.gravity = Vector3(0,-9,0)
	chips.initial_velocity_min = 1.4
	chips.initial_velocity_max = 2.8
	chips.angular_velocity_min = -180.0
	chips.angular_velocity_max = 240.0
	chips.scale_amount_min = 0.50
	chips.scale_amount_max = 1.35
	var fragment := PrismMesh.new()
	fragment.size = Vector3(0.105,0.073,0.084)
	fragment.material = chip_material
	chips.mesh = fragment
	chips.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(chips)

func _on_visibility_changed() -> void:
	if not reticle.visible:
		clear_damage()

func clear_damage() -> void:
	if is_instance_valid(surface):
		surface.clear_preview()
	surface = null
	strike = Vector3.INF
	flake_step = 0
	last_fraction = 0.0

func mark(terrain: StaticBody3D, hit: Dictionary, hard: bool, with_pick: bool, progress: float, shovel: bool = false) -> void:
	if hit.get("collider") != terrain or progress <= 0.0:
		clear_damage()
		return
	var point: Vector3 = hit.position
	if progress < last_fraction or strike.distance_to(point) > TimerLogic.AIM_TOLERANCE or terrain != surface:
		clear_damage()
		strike = point
		surface = terrain
		reticle.show()
	last_fraction = progress
	terrain.preview_dig(strike, with_pick, shovel, progress)
	var step := floori(progress * 3.0)
	if step > flake_step:
		flake_step = step
		_emit_fragments(strike,hit.normal,hard,false)

func impact(at: Vector3, normal: Vector3, hard: bool) -> void:
	clear_damage()
	_emit_fragments(at, normal, hard, true)

func _emit_fragments(at: Vector3, normal: Vector3, hard: bool, finished: bool) -> void:
	chip_material.albedo_color = Color("748696") if hard else Color("95502b")
	chips.amount = 12 if finished else 7
	chips.initial_velocity_max = 2.8 if finished else 2.25
	chips.global_position = at + normal * 0.06
	chips.direction = (normal+Vector3.UP*0.5).normalized()
	chips.restart()
	chips.emitting = true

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