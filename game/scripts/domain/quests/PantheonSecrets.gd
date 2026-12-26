## Projette les quêtes depuis les victoires persistées. Aucun compteur en double.
extends RefCounted

const Progress := preload("res://scripts/domain/BossChallengeProgress.gd")
const FIRST := "pantheon_conquered"
const SECOND := "pantheon_mastered"
const IDS := [FIRST, SECOND]


static func unlocked(progress: Dictionary, owned: int) -> int:
	var count := DivineCatalog.ids(DivineCatalog.PANTHEON).size()
	if count == 0 or progress.size() < count:
		return 0
	# Même à 36/36, la deuxième quête attend la première récolte.
	if owned >= 1 and Progress.medal_count(progress) == count * count:
		return 2
	return 1


static func pending(progress: Dictionary, owned: int) -> int:
	var level := unlocked(progress, owned)
	return level if level > owned else 0


static func entries(progress: Dictionary, owned: int) -> Array:
	var result := []
	var count := DivineCatalog.ids(DivineCatalog.PANTHEON).size()
	var visible_level := maxi(owned, unlocked(progress, owned))
	for level in range(1, visible_level + 1):
		var first := level == 1
		var goal := count if first else count * count
		var done := level <= owned
		result.append({
			"id": IDS[level - 1], "kind": "secret", "tier_index": 0, "tiers": 1,
			"title": "Tout ça pour ça ?" if first else "Il s’est entraîné.",
			"description": "Vaincre les %d dieux du Panthéon." % goal if first else
				"Obtenir les %d médaillons du Panthéon." % goal,
			"value": goal, "threshold": goal, "finished": done, "claimable": not done,
			"claimable_tiers": 0 if done else 1, "cards": [], "souls": {},
			"carrier": false,
		})
	return result
