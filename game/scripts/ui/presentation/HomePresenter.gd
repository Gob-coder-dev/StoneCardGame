## Informations et conditions d'accès partagées par les accueils.
extends RefCounted

const Identity := preload("res://scripts/data/GodIdentity.gd")


static func profile() -> Dictionary:
	var god := Identity.player(PlayerData.player_god_id)
	return {
		"identity": god,
		"profile": "%s\nProfil & statistiques" % PlayerData.player_name,
		"name": str(god.get("name", "Sans dieu")).to_upper(),
		"title": "Deck neutre" if god.get("id", "") == "" else str(god.get("title", "")).capitalize(),
		"family": str(god.get("family_name", "Monstres neutres")),
		"notice": PlayerData.profile_load_notice,
	}


static func deck_status() -> String:
	var deck := PlayerData.get_active_deck()
	return "Deck %d • %d/%d cartes • %s/%d points" % [
		PlayerData.get_selected_deck() + 1, deck.size(), DeckRules.DECK_SIZE,
		UIFormat.cost(DeckRules.deck_cost(MonsterLoader, deck)), DeckRules.DECK_BUDGET
	]


## Condition unique, partagée par les deux modes.
static func deck_is_ready(mode: String = "") -> bool:
	var deck := PlayerData.get_active_deck()
	if DeckRules.is_deck_valid(MonsterLoader, deck, PlayerData.player_god_id):
		return true
	# Exception d'amorçage unique : le tout premier tutoriel est conçu pour les
	# cinq cartes du profil neuf. Le PVP et tous les autres niveaux restent à 8.
	if mode == "campaign" and PlayerData.player_god_id == "" and deck.size() >= 5:
		var service := CampaignContext.get_service()
		return service.is_ready() and not service.is_completed("tuto_01")
	return false
