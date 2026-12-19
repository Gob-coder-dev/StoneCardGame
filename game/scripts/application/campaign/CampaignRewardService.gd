## Prépare le reçu de victoire et partage le calcul des gains avec la carte.
class_name CampaignRewardService
extends RefCounted

const Economy := preload("res://scripts/application/economy/EconomyService.gd")
const Config := preload("res://scripts/data/economy/EconomyConfig.gd")


static func amounts(node: CampaignNode, first_victory: bool) -> Dictionary:
	var reward := node.reward_definition()
	if first_victory:
		reward = reward.get("first_victory", reward)
	var multiplier := 1.0 if first_victory else float(Config.get_config()["repeat_reward_multiplier"])
	return {"neutral": roundi(float(reward.get("neutral_souls", 0)) * multiplier),
		"divine": roundi(float(reward.get("divine_souls", 0)) * multiplier)}


static func prepare_victory(inventory: Dictionary, neutral_deck: Variant,
		service: CampaignService, node_id: String,
		first_victory: bool, attempt: int, opponent_god: String) -> Dictionary:
	if service == null or not service.has_node(node_id):
		return {"ok": false, "error": ERR_DOES_NOT_EXIST}
	var node := service.node(node_id)
	var reward := node.reward_definition()
	var stream := "campaign:%d:%s" % [service.graph().campaign_version, node_id]
	var attempt_id := "%s:replay:%d" % [stream, attempt]
	var transaction_id := "%s:first" % stream if first_victory else attempt_id
	var values := amounts(node, first_victory)
	var souls := {"neutral": values["neutral"]}
	if int(values["divine"]) > 0:
		if node.is_marathon():
			for god in MonsterLoader.get_all_gods():
				souls[str(god["id"])] = values["divine"]
		elif not MonsterLoader.get_god(opponent_god).is_empty():
			souls[opponent_god] = values["divine"]
	var cards: Array = reward.get("card_rewards", []) if first_victory and node_id == "tuto_01" else []
	var starter_cards: Array = []
	for grant in cards.slice(0, 3):
		starter_cards.append(MonsterLoader.variant_id(str(grant["lineage_id"]), 1))
	var result := Economy.prepare_reward(inventory, neutral_deck,
		transaction_id, souls, cards, starter_cards)
	if result["ok"]:
		# La première victoire occupe aussi son numéro de tentative. Un reçu rejoué
		# après validation du nœud ne peut pas être payé comme une revanche.
		if first_victory:
			result["inventory"].mark_transaction(attempt_id)
		result["receipt"]["first_victory"] = first_victory
		result["receipt"]["transaction_id"] = transaction_id
	return result
