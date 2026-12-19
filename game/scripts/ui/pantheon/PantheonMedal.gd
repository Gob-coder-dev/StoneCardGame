## Médaillon du Panthéon, commun aux fiches et à l'écran de victoire.
extends AspectRatioContainer

const MedalShader := preload("res://scripts/ui/pantheon/PantheonMedal.gdshader")
var _face: ColorRect


static func of_god(god_name: String) -> String:
	var prefix := "d’" if god_name.left(1).to_lower() in "aàâeéèêëiîïoôuûy" else "de "
	return prefix + god_name


func _init(god: Dictionary, earned: bool) -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	ratio = 1.0 / 1.4
	_face = _layer(earned, god)


func _layer(earned: bool, god: Dictionary = {}) -> ColorRect:
	var paint := ShaderMaterial.new()
	paint.shader = MedalShader
	paint.set_shader_parameter("earned", earned)
	if earned:
		var primary := Color(god["color"])
		paint.set_shader_parameter("accent", primary)
		paint.set_shader_parameter("secondary", MenuBackground.god_secondary_color(god, primary))
	var layer := ColorRect.new()
	layer.material = paint
	layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(layer)
	return layer


func reveal() -> void:
	Audio.play_sfx(AudioCatalog.SFX_MEDAL)
	if Accessibility.reduced_motion:
		return
	pivot_offset = size * 0.5
	scale = Vector2.ONE * 0.7
	modulate.a = 0.0
	var tween := create_tween()
	tween.tween_property(self, "scale", Vector2.ONE, 0.36).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.parallel().tween_property(self, "modulate:a", 1.0, 0.17)
	tween.tween_method(_shine, -0.85, 0.85, 0.52).set_trans(Tween.TRANS_SINE)


## Le logement reste immobile pendant que la pièce descend vers lui.
func insert() -> void:
	if Accessibility.reduced_motion:
		Audio.play_sfx(AudioCatalog.SFX_MEDAL)
		return
	var slot := _layer(false)
	move_child(slot, 0)
	_face.modulate.a = 0.0
	var tween := create_tween()
	tween.tween_interval(0.20)
	tween.tween_method(_lower, 1.0, 0.0, 0.32).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tween.parallel().tween_property(_face, "modulate:a", 1.0, 0.12)
	tween.tween_callback(slot.queue_free)
	tween.tween_callback(Audio.play_sfx.bind(AudioCatalog.SFX_MEDAL))
	tween.tween_method(_shine, -0.85, 0.85, 0.40).set_trans(Tween.TRANS_SINE)


func _lower(height: float) -> void:
	_face.pivot_offset = _face.size * Vector2(0.5, 0.68)
	_face.scale = Vector2.ONE * (1.0 + 0.22 * height)


func _shine(value: float) -> void:
	_face.material.set_shader_parameter("glint", value)
