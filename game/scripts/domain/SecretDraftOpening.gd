## Réserve deux choix de coût total identique pour les deux camps. Les cartes
## neutres sont communes. La deuxième paire dépend uniquement du premier choix.
extends RefCounted

const CHANCE_DENOMINATOR := 3
const Shuffle := preload("res://scripts/domain/SeededShuffle.gd")


static func build(cards: Array, rng: RandomNumberGenerator) -> Dictionary:
	var secrets := []
	var by_cost := {}
	for card in cards:
		if card["god_id"] != "neutral":
			continue
		if card["rarity"] == "secret":
			secrets.append(card)
			continue
		var cost := int(card["cost_q"])
		if not by_cost.has(cost):
			by_cost[cost] = {}
		by_cost[cost][card["lineage"]] = card["id"]
	if secrets.is_empty() or rng.randi_range(1, CHANCE_DENOMINATOR) != 1:
		return {}
	var secret: Dictionary = secrets[rng.randi_range(0, secrets.size() - 1)]
	var costs := by_cost.keys()
	Shuffle.apply(costs, rng)
	for second in costs:
		var total := int(secret["cost_q"]) + int(second)
		var after_secret := _pair(by_cost[second], rng)
		if after_secret.is_empty():
			continue
		for first in costs:
			var remainder := total - int(first)
			if not by_cost.has(remainder):
				continue
			var normal := _pair(by_cost[remainder], rng)
			if normal.is_empty():
				continue
			var alternatives: Array = by_cost[first].keys()
			Shuffle.apply(alternatives, rng)
			for lineage in alternatives:
				if not normal.has(lineage):
					return {"first": [by_cost[first][lineage], secret["id"]],
						"normal": normal.values(), "secret": after_secret.values(),
						"reserved": normal.keys() + after_secret.keys() + [lineage, secret["lineage"]],
						"costs": [first, remainder], "total": total}
	return {}


static func _pair(group: Dictionary, rng: RandomNumberGenerator) -> Dictionary:
	var keys := group.keys()
	if keys.size() < 2:
		return {}
	Shuffle.apply(keys, rng)
	var result := {}
	for key in keys.slice(0, 2):
		result[key] = group[key]
	return result
