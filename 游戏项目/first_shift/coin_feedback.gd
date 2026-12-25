extends Node
## The transaction owner supplies only successful income. The label never changes the ledger.
const LIFETIME := 0.6
const MERGE_AT := 0.16
const HIGHLIGHT_TIME := 0.27

var popup := Label.new()
var total := 0
var elapsed := 0.0
var _shift: Node
var _wallet: Label
var _base_color: Color
var _merge_pending := false

func setup(shift: Node) -> void:
	_shift = shift
	_wallet = shift.hud.balance
	_base_color = _wallet.get_theme_color("font_color")
	popup.mouse_filter = Control.MOUSE_FILTER_IGNORE
	popup.add_theme_font_override("font", shift.hud.font)
	popup.add_theme_font_size_override("font_size", 23)
	popup.add_theme_color_override("font_color", Color("ffdf84"))
	popup.add_theme_color_override("font_outline_color", Color("362818"))
	popup.add_theme_constant_override("outline_size", 6)
	shift.hud.add_child(popup)
	popup.hide()
	set_process(false)

func record_sale(amount: int) -> void:
	if amount <= 0:
		return
	_merge_pending = total > 0
	popup.text = "金币+%d+%d" % [total, amount] if _merge_pending else "金币+%d" % amount
	total += amount
	elapsed = 0.0
	set_process(true)
	_paint()

func reset() -> void:
	total = 0
	elapsed = 0.0
	_merge_pending = false
	popup.hide()
	popup.text = ""
	if is_instance_valid(_wallet):
		_wallet.scale = Vector2.ONE
		_wallet.add_theme_color_override("font_color", _base_color)
	set_process(false)

func _process(delta: float) -> void:
	elapsed += delta
	if elapsed >= LIFETIME:
		reset()
		return
	if _merge_pending and elapsed >= MERGE_AT:
		_merge_pending = false
		popup.text = "金币+%d" % total
	_paint()

func _paint() -> void:
	var pulse := 1.0 - smoothstep(0.0, HIGHLIGHT_TIME, elapsed)
	_wallet.scale = Vector2.ONE * (1.0 + 0.12 * pulse)
	_wallet.add_theme_color_override("font_color", _base_color.lerp(Color("fffbe0"), pulse))
	popup.reset_size()
	var camera: Camera3D = _shift.camera
	var anchor: Vector3 = _shift.buyer.global_position + Vector3.UP * 0.32
	var size := get_viewport().get_visible_rect().size
	var target := camera.unproject_position(anchor)
	if camera.is_position_behind(anchor) or not target.is_finite() or not Rect2(Vector2.ZERO,size).has_point(target):
		# A player can turn away before a thrown item lands.
		target = Vector2(_wallet.position.x + popup.size.x * 0.5, _wallet.position.y + _wallet.size.y + 65.0)
	var rise := 32.0 * ease(elapsed / LIFETIME, 0.55)
	var pos := target - Vector2(popup.size.x * 0.5, popup.size.y + 6.0 + rise)
	popup.position = pos.clamp(Vector2(10,55), size - popup.size - Vector2(10,95)).round()
	popup.modulate.a = 1.0 - smoothstep(0.30, LIFETIME, elapsed)
	popup.show()
