## Réutilise le même signe de monnaie dans le laboratoire et les récompenses.
class_name SoulDisplay
extends RefCounted

const Neutral := preload("res://assets/ui/soul-placeholder.svg")
const Icons := {
	"veskar": preload("res://assets/ui/souls/veskar.svg"),
	"nerava": preload("res://assets/ui/souls/nerava.svg"),
	"kharun": preload("res://assets/ui/souls/kharun.svg"),
	"ilyr": preload("res://assets/ui/souls/ilyr.svg"),
	"sylkha": preload("res://assets/ui/souls/sylkha.svg"),
	"enigma": preload("res://assets/ui/souls/enigma.svg"),
}


static func icon(family: String) -> Texture2D:
	return Icons.get(family, Neutral) as Texture2D


static func caption(family: String) -> String:
	if family == "neutral":
		return "Âmes neutres"
	if family == "":
		return "Âmes du dieu affronté"
	return "Âmes de %s" % str(MonsterLoader.get_god(family).get("name", family))


static func amount(family: String, value: int, font_size: int, display: String = "") -> HBoxContainer:
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_PASS
	row.add_theme_constant_override("separation", 11)
	var number := UIFormat.integer(value)
	row.accessibility_name = "%s · %s" % [caption(family), number]
	row.tooltip_text = row.accessibility_name
	var emblem := TextureRect.new()
	emblem.name = "Icon"
	emblem.mouse_filter = Control.MOUSE_FILTER_IGNORE
	emblem.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	emblem.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	emblem.custom_minimum_size = Vector2.ONE * (font_size + 12)
	emblem.texture = icon(family)
	row.add_child(emblem)
	var label := Label.new()
	label.name = "Amount"
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size", font_size)
	label.text = display if display != "" else number
	row.add_child(label)
	return row


static func configure_price(button: Button, family: String, verb: String, price: int) -> void:
	button.text = verb
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.accessibility_name = "%s · %s %s" % [verb, UIFormat.integer(price), caption(family)]
	var slot := CenterContainer.new()
	slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	button.add_child(slot)
	slot.set_anchors_and_offsets_preset(Control.PRESET_RIGHT_WIDE)
	slot.offset_left = -192
	slot.offset_right = -12
	var cost := amount(family, price, 31)
	cost.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if button.disabled:
		cost.modulate = Color(0.65, 0.65, 0.71)
	slot.add_child(cost)


static func clear(container: Container) -> void:
	for child in container.get_children():
		container.remove_child(child)
		child.queue_free()
