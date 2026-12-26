## Modèle de la collection et de l'éditeur libre, sans nœud ni dimensions.
## Les vues gardent leurs propres cartes et peuvent demander le même ordre.
extends RefCounted

## FAMILY : les cartes du dieu, puis les neutres, chaque groupe du moins cher
## au plus cher. Chaque tri départage les
## ex aequo par le nom, pour un ordre toujours identique.
enum SortMode { FAMILY, COST, RARITY, NAME }
const RARITY_ORDER := {"secret": -1, "legendary": 0, "epic": 1, "rare": 2, "uncommon": 3, "common": 4}
const SORT_LABELS: Array[String] = ["FAMILLE", "COÛT", "RARETÉ", "NOM"]


static func ordered(god_id: String, preview_level: int, sorting: int) -> Array:
	return ordered_forms(_displayed_monsters(god_id, preview_level), sorting)


static func ordered_forms(forms: Array, sorting: int) -> Array:
	var result := forms.duplicate()
	result.sort_custom(_sorts_before.bind(sorting))
	return result


static func is_equipped(deck: Array, lineage: String) -> bool:
	return DeckRules.lineage_index(MonsterLoader, deck, lineage) >= 0


static func _displayed_monsters(god_id: String, preview_level: int) -> Array:
	var monsters: Array = []
	var lineages := MonsterLoader.get_neutral_lineages() if god_id == "" \
		else MonsterLoader.get_lineages_for_god(god_id)
	var secret := MonsterLoader.SECRET_LINEAGE
	var level := int(PlayerData.card_entry(secret).get("unlocked_level", 0))
	if level > 0:
		monsters.append(MonsterLoader.get_monster(MonsterLoader.variant_id(secret, mini(preview_level, level))))
	for base in lineages:
		var monster_id := MonsterLoader.preview_variant(str(base["id"]), preview_level)
		monsters.append(MonsterLoader.get_monster(monster_id))
	return monsters


## Comparaison du tri choisi ; le nom départage les égalités.
static func _sorts_before(a: Dictionary, b: Dictionary, sorting: int) -> bool:
	var key_a := 0.0
	var key_b := 0.0
	match sorting:
		SortMode.FAMILY:
			# Les cartes du dieu avant les neutres, puis par coût dans chaque groupe.
			var neutral_a := str(a.get("god_id", "neutral")) == "neutral"
			var neutral_b := str(b.get("god_id", "neutral")) == "neutral"
			if neutral_a != neutral_b:
				return neutral_b
			key_a = MonsterLoader.monster_cost(a["id"])
			key_b = MonsterLoader.monster_cost(b["id"])
		SortMode.COST:
			key_a = MonsterLoader.monster_cost(a["id"])
			key_b = MonsterLoader.monster_cost(b["id"])
		SortMode.RARITY:
			key_a = RARITY_ORDER.get(a.get("rarity", ""), 9)
			key_b = RARITY_ORDER.get(b.get("rarity", ""), 9)
	if key_a != key_b:
		return key_a < key_b
	return str(a["name"]).naturalnocasecmp_to(str(b["name"])) < 0
