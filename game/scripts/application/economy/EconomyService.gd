## Prépare les récompenses et valide les achats du laboratoire sur le profil courant.
class_name EconomyService
extends RefCounted

const Transaction := preload("res://scripts/application/economy/EconomyTransaction.gd")
const CardGrant := preload("res://scripts/domain/economy/CardRewardGrant.gd")
const Config := preload("res://scripts/data/economy/EconomyConfig.gd")
const Access := preload("res://scripts/application/progression/ProgressionAccessService.gd")


static func prepare_reward(inventory: Dictionary, neutral_deck: Variant, transaction_id: String,
		souls: Dictionary, cards: Array, starter_deck_cards: Array) -> Dictionary:
	var next := PlayerInventory.from_dict(inventory)
	if next.has_transaction(transaction_id):
		return {"ok": true, "inventory": next, "deck_override": null,
			"receipt": {"ok": true, "already_applied": true, "souls": {}, "cards": []}}
	if transaction_id == "" or not next.credit(souls):
		return _fail("Récompense d’âmes invalide.")
	var granted: Array = []
	for raw in cards:
		var applied := CardGrant.apply(next, raw)
		if not bool(applied.get("ok", false)):
			return applied
		granted.append(applied["reward"])
	next.mark_transaction(transaction_id)
	return {"ok": true, "inventory": next,
		"deck_override": _reward_deck(next, neutral_deck, starter_deck_cards),
		"receipt": {"ok": true, "already_applied": false, "souls": souls.duplicate(), "cards": granted}}


static func _reward_deck(inventory: PlayerInventory, neutral_deck: Variant, starter_deck_cards: Array) -> Variant:
	if starter_deck_cards.is_empty() or neutral_deck == null:
		return null
	var current: Array = neutral_deck.duplicate()
	if current.size() >= DeckRules.DECK_SIZE:
		return null
	for raw_monster_id in starter_deck_cards:
		var monster_id := str(raw_monster_id)
		if inventory.owns_monster(monster_id) and current.size() < DeckRules.DECK_SIZE \
				and DeckRules.lineage_index(MonsterLoader, current, MonsterLoader.monster_lineage(monster_id)) < 0:
			current.append(monster_id)
	return current


func card_offer(lineage: String, inventory: PlayerInventory,
		access: ContentAccessState, config: Dictionary) -> Dictionary:
	if lineage == MonsterLoader.SECRET_LINEAGE:
		return _fail("Récompense de quête uniquement.")
	var level := inventory.unlocked_level(lineage)
	var offer := CardProgressionRules.next_form(lineage, level, config)
	if offer.is_empty():
		return _fail("Niveau maximal.")
	var family := str(offer["family"])
	var price := int(offer["price"])
	var reason := ""
	if level == 0 and inventory.pending_card_rewards.has(lineage):
		reason = "Carte réservée. Ouvre la section pour la récupérer."
	elif level == 0 and QuestConfig.is_exclusive_lineage(lineage):
		reason = "À obtenir en quête."
	elif not inventory.has_section(family):
		reason = "Section fermée."
	elif not access.allows_rarity(str(offer["rarity"])) or int(offer["tier"]) > access.lab_tier:
		var required := maxi(int(offer["tier"]),
			3 if offer["rarity"] == "epic" else 4 if offer["rarity"] == "legendary" else 1)
		offer["required_lab_tier"] = required
		reason = "Labo de puissance %d requis." % required
	elif price <= 0:
		reason = "Prix indisponible."
	elif inventory.balance(family) < price:
		reason = missing_souls_message(price - inventory.balance(family))
	offer["ok"] = reason.is_empty()
	offer["reason"] = reason
	return offer


static func missing_souls_message(amount: int) -> String:
	return "Il te manque 1 âme." if amount == 1 else "Il te manque %d âmes." % amount


func improve_card(lineage: String, expected_level: int) -> Dictionary:
	var next := PlayerInventory.from_dict(PlayerData.inventory_dict())
	if next.unlocked_level(lineage) != expected_level:
		return _fail("Cette carte a déjà changé. Vérifie sa forme actuelle.")
	var offer := card_offer(lineage, next, Access.new().state(), Config.get_config())
	if not offer.get("ok", false):
		return offer
	var family := str(offer["family"])
	var price := int(offer["price"])
	if not next.set_level(lineage, expected_level + 1):
		return _fail("Forme indisponible.")
	next.souls[family] = next.balance(family) - price
	var error := Transaction.commit(next, "craft_card" if expected_level == 0 else "upgrade_purchase",
		{"souls": price, "family": family})
	return offer if error == OK else _save_fail(error)


func open_section(family: String) -> Dictionary:
	var next := PlayerInventory.from_dict(PlayerData.inventory_dict())
	if MonsterLoader.get_god(family).is_empty() or next.has_section(family):
		return _fail("Cette section ne peut pas être ouverte.")
	var price := int(Config.get_config().get("section_price", 0))
	if price <= 0 or next.balance(family) < price:
		return _fail("Âmes de cette famille insuffisantes.")
	next.souls[family] = next.balance(family) - price
	next.unlock_god(family)
	var released := next.release_pending_for_god(family)
	var error := Transaction.commit(next, "open_section", {"souls": price, "family": family})
	return {"ok": true, "released_cards": released} if error == OK else _save_fail(error)


## Donne tout le catalogue aux tests qui exercent les règles de deck.
func unlock_all_for_development(_legacy_amount: int = 0) -> Error:
	var next := PlayerInventory.from_dict(PlayerData.inventory_dict())
	for family in PlayerInventory.family_ids():
		if family != "neutral":
			next.unlock_god(family)
	next.pending_card_rewards.clear()
	for monster in MonsterLoader.get_all_monsters():
		var lineage := MonsterLoader.monster_lineage(str(monster["id"]))
		next.set_level(lineage, MonsterLoader.lineage_max_level(lineage))
	return PlayerData.commit_inventory(next)


static func _fail(reason: String) -> Dictionary:
	return {"ok": false, "reason": reason}


static func _save_fail(error: Error) -> Dictionary:
	return {"ok": false, "reason": "Sauvegarde impossible (%s)." % error_string(error), "error": error}
