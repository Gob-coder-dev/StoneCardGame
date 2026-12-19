## La présence de l'adversaire indique sa défaite. Une liste vide signifie
## qu'il a été battu Sans dieu, sans médaille. L'ordre des portraits vient du catalogue.
extends RefCounted


static func normalize(raw: Variant, gods: Array) -> Dictionary:
	var progress := {}
	if not raw is Dictionary:
		return progress
	var ids := gods.map(func(god: Dictionary): return god["id"])
	for id in ids:
		var winners: Variant = raw.get(id)
		if not winners is Array:
			continue
		var medals: Array[String] = []
		for winner in winners:
			if winner is String and ids.has(winner) and not medals.has(winner):
				medals.append(winner)
		if winners.is_empty() or not medals.is_empty():
			progress[id] = medals
	return progress


static func with_victory(progress: Dictionary, opponent_id: String, player_id: String) -> Dictionary:
	var next := progress.duplicate(true)
	var medals: Array = next.get(opponent_id, [])
	if player_id != "" and not medals.has(player_id):
		medals.append(player_id)
	next[opponent_id] = medals
	return next


static func medal_count(progress: Dictionary) -> int:
	var total := 0
	for winners in progress.values():
		total += winners.size()
	return total
