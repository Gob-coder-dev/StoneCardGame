## Choix de divinité par contexte. La collection n'expose que les achats,
## le combat libre propose aussi les adversaires aléatoires.
extends RefCounted

const Identity := preload("res://scripts/data/GodIdentity.gd")
const Match := preload("res://scripts/application/FreeCombat.gd")


static func collection() -> Array:
	return MonsterLoader.get_all_gods().filter(func(god: Dictionary) -> bool:
		return PlayerData.has_unlocked_god(str(god["id"])))


static func free_combat(opponent: bool, draft: bool = false) -> Array:
	var choices := MonsterLoader.get_all_gods()
	if not draft:
		choices.append(Identity.player_godless())
	if opponent:
		choices.append({"id": Match.RANDOM, "name": "Aléatoire", "color": "#c49966"})
	return choices
