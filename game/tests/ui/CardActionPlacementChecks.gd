## Régressions de géométrie des tiroirs : collection, deck et carte sans jauge.
extends "res://tests/support/CombatTestSuite.gd"

const Placement := preload("res://scripts/ui/collection/CardActionPlacement.gd")


func run() -> void:
	var layer := Control.new()
	layer.position = Vector2(17.0, 23.0)
	add_child(layer)
	var wrapper := Control.new()
	wrapper.position = Vector2(120.0, 210.0)
	wrapper.size = Vector2(280.0, 360.0)
	add_child(wrapper)
	var card := MonsterCard.new()
	card.position = Vector2(30.0, 10.0)
	card.size = Vector2(200.0, 200.0)
	card.setup(MonsterLoader.get_monster("la_gueule_sous_le_lit_n1"))
	wrapper.add_child(card)
	await get_tree().process_frame
	var wrapper_rect := Placement.control_rect_in(layer, wrapper)
	var card_rect := Placement.control_rect_in(layer, card)
	var deck_legendary := Placement.resolve(layer, wrapper, card, false)
	var collection_legendary := Placement.resolve(layer, wrapper, card, true)
	_check(is_equal_approx(float(deck_legendary["x"]), card_rect.position.x)
		and is_equal_approx(float(deck_legendary["width"]), card_rect.size.x),
		"tiroir : sans jauge, le deck reprend la largeur de la carte")
	_check(float(deck_legendary["bottom"]) < card_rect.end.y
		and is_equal_approx(float(deck_legendary["bottom"]),
			float(collection_legendary["bottom"]))
		and is_equal_approx(float(collection_legendary["x"]), wrapper_rect.position.x)
		and is_equal_approx(float(collection_legendary["width"]), wrapper_rect.size.x),
		"tiroir : une carte sans lame basse ne conserve aucune marge verticale vide")

	var drawer_scene := load("res://scenes/ui/CardActionDrawer.tscn") as PackedScene
	var deck_drawer := drawer_scene.instantiate() as CardActionDrawer
	var collection_drawer := drawer_scene.instantiate() as CardActionDrawer
	layer.add_child(deck_drawer)
	layer.add_child(collection_drawer)
	deck_drawer.setup("la_gueule_sous_le_lit_n1", CardActionDrawer.Source.DECK)
	collection_drawer.setup("la_gueule_sous_le_lit_n1",
		CardActionDrawer.Source.COLLECTION)
	await get_tree().process_frame
	_check(deck_drawer.info_button.custom_minimum_size.y
		< collection_drawer.info_button.custom_minimum_size.y
		and deck_drawer.primary_button.custom_minimum_size.y
		< collection_drawer.primary_button.custom_minimum_size.y,
		"tiroir : seule la variante du deck utilise des actions compactes")

	# Le texte natif du bouton Améliorer ne doit jamais élargir le tiroir du
	# deck au-delà de la carte, même avec une action longue.
	deck_drawer.upgrade_button.visible = true
	deck_drawer.upgrade_button.set_content(
		"LABORATOIRE", false, 0, UITheme.COL_WARNING)
	var deck_drawer_height := deck_drawer.get_combined_minimum_size().y
	deck_drawer.custom_minimum_size = Vector2(card_rect.size.x,
		deck_drawer_height)
	deck_drawer.size = deck_drawer.custom_minimum_size
	await get_tree().process_frame
	_check(is_equal_approx(deck_drawer.size.x, card_rect.size.x)
		and deck_drawer.upgrade_button.clip_text
		and not collection_drawer.upgrade_button.clip_text,
		"tiroir : Laboratoire respecte la largeur de la carte uniquement dans le deck")

	wrapper.queue_free()
	layer.queue_free()
	await get_tree().process_frame
