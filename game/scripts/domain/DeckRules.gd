## Règles pures de composition et de modification d'un deck.
## La couche UI utilise les opérations try_* et ne modifie jamais le deck
## persistant directement.
class_name DeckRules
extends RefCounted

const CatalogueModel := preload("res://scripts/data/MonsterLoader.gd")

## Plateau 4×4 : sans case bloquée, chaque joueur pose 8 monstres.
const DECK_SIZE: int = 8
## 10 points en moyenne par monstre.
const DECK_BUDGET: int = 80
## Emplacements indépendants sauvegardés pour chaque dieu.
const DECKS_PER_GOD: int = 3

const REASON_UNKNOWN: String = "unknown_monster"
const REASON_DUPLICATE: String = "duplicate"
const REASON_FULL: String = "full"
const REASON_BUDGET: String = "budget"
const REASON_MISSING: String = "missing"
const REASON_GOD: String = "wrong_god"


static func deck_cost(catalogue: CatalogueModel, monster_ids: Array) -> float:
	var total: float = 0.0
	for monster_id in monster_ids:
		total += catalogue.monster_cost(str(monster_id))
	return total


## Total exact en quarts de point, pour les générateurs et les comparaisons
## d'égalité. Aucun float n'entre dans cette somme.
static func deck_quarters(catalogue: CatalogueModel, monster_ids: Array) -> int:
	var total := 0
	for monster_id in monster_ids:
		total += catalogue.monster_cost_quarters(str(monster_id))
	return total


## Nombre de monstres appartenant réellement au dieu. Les neutres ne comptent
## pas : cette règle sert aux loadouts qui imposent une affinité minimale.
static func affinity_count(catalogue: CatalogueModel, monster_ids: Array, god_id: String) -> int:
	var count := 0
	for monster_id in monster_ids:
		if catalogue.monster_affinity(str(monster_id)) == god_id:
			count += 1
	return count


static func budget_quarters() -> int:
	return DECK_BUDGET * MonsterCostRules.COST_SCALE


## Nettoie un deck chargé depuis une sauvegarde ancienne ou corrompue.
## L'ordre est conservé et le résultat peut rester incomplet.
static func sanitize_deck(catalogue: CatalogueModel, monster_ids: Array, god_id: String = "") -> Array:
	var clean: Array = []
	var total := 0.0
	for raw_id in monster_ids:
		var monster_id := str(raw_id)
		if not catalogue.has_monster(monster_id) or lineage_index(catalogue, clean, catalogue.monster_lineage(monster_id)) >= 0:
			continue
		if god_id != "" and not catalogue.is_monster_available_to_god(monster_id, god_id):
			continue
		if clean.size() >= DECK_SIZE:
			break
		var cost := catalogue.monster_cost(monster_id)
		if total + cost <= DECK_BUDGET:
			clean.append(monster_id)
			total += cost
	return clean


static func validate_deck(catalogue: CatalogueModel, monster_ids: Array, require_full: bool = true, god_id: String = "") -> Dictionary:
	var unique: Array = []
	for raw_id in monster_ids:
		var monster_id := str(raw_id)
		if not catalogue.has_monster(monster_id):
			return {"valid": false, "reason": "Monstre inconnu : %s" % monster_id}
		if lineage_index(catalogue, unique, catalogue.monster_lineage(monster_id)) >= 0:
			return {"valid": false, "reason": "Un monstre ne peut apparaître qu'une fois."}
		if god_id != "" and not catalogue.is_monster_available_to_god(monster_id, god_id):
			return {"valid": false, "reason": "Ce monstre appartient à un autre dieu."}
		unique.append(monster_id)
	if unique.size() > DECK_SIZE or (require_full and unique.size() != DECK_SIZE):
		return {"valid": false, "reason": "Le deck doit contenir %d monstres." % DECK_SIZE}
	if deck_cost(catalogue, unique) > DECK_BUDGET:
		return {"valid": false, "reason": "Le budget de %d points est dépassé." % DECK_BUDGET}
	return {"valid": true, "reason": ""}


static func is_deck_valid(catalogue: CatalogueModel, monster_ids: Array, god_id: String = "") -> bool:
	return bool(validate_deck(catalogue, monster_ids, true, god_id)["valid"])


static func replacement_cost(catalogue: CatalogueModel, monster_ids: Array, old_id: String, new_id: String) -> float:
	return deck_cost(catalogue, monster_ids) - catalogue.monster_cost(old_id) + catalogue.monster_cost(new_id)


static func can_replace(catalogue: CatalogueModel, monster_ids: Array, old_id: String, new_id: String, god_id: String = "") -> bool:
	return bool(try_replace(catalogue, monster_ids, old_id, new_id, god_id)["success"])


## Les opérations suivantes renvoient toujours une copie du deck. En cas
## d'échec, cette copie est inchangée et reason explique la cause à l'UI.
static func try_add(catalogue: CatalogueModel, monster_ids: Array, monster_id: String, god_id: String = "") -> Dictionary:
	var deck := monster_ids.duplicate()
	if not catalogue.has_monster(monster_id):
		return _operation_result(false, deck, REASON_UNKNOWN, deck_cost(catalogue, deck))
	if lineage_index(catalogue, deck, catalogue.monster_lineage(monster_id)) >= 0:
		return _operation_result(false, deck, REASON_DUPLICATE, deck_cost(catalogue, deck))
	if god_id != "" and not catalogue.is_monster_available_to_god(monster_id, god_id):
		return _operation_result(false, deck, REASON_GOD, deck_cost(catalogue, deck))
	if deck.size() >= DECK_SIZE:
		return _operation_result(false, deck, REASON_FULL, deck_cost(catalogue, deck))
	deck.append(monster_id)
	var cost := deck_cost(catalogue, deck)
	if cost > DECK_BUDGET:
		return _operation_result(false, monster_ids.duplicate(), REASON_BUDGET, cost)
	return _operation_result(true, deck, "", cost)


static func try_remove(catalogue: CatalogueModel, monster_ids: Array, monster_id: String) -> Dictionary:
	var deck := monster_ids.duplicate()
	var index := deck.find(monster_id)
	if index < 0:
		return _operation_result(false, deck, REASON_MISSING, deck_cost(catalogue, deck))
	deck.remove_at(index)
	return _operation_result(true, deck, "", deck_cost(catalogue, deck))


## Vider un deck ne supprime pas son emplacement : seule sa composition est
## effacée, et le joueur peut le reconstruire immédiatement.
static func try_clear(_monster_ids: Array) -> Dictionary:
	return _operation_result(true, [], "", 0.0)


static func try_replace(catalogue: CatalogueModel, monster_ids: Array, old_id: String, new_id: String, god_id: String = "") -> Dictionary:
	var deck := monster_ids.duplicate()
	var index := deck.find(old_id)
	if index < 0:
		return _operation_result(false, deck, REASON_MISSING, deck_cost(catalogue, deck))
	if not catalogue.has_monster(new_id):
		return _operation_result(false, deck, REASON_UNKNOWN, deck_cost(catalogue, deck))
	if god_id != "" and not catalogue.is_monster_available_to_god(new_id, god_id):
		return _operation_result(false, deck, REASON_GOD, deck_cost(catalogue, deck))
	var duplicate_index := lineage_index(catalogue, deck, catalogue.monster_lineage(new_id))
	if duplicate_index >= 0 and duplicate_index != index:
		return _operation_result(false, deck, REASON_DUPLICATE, deck_cost(catalogue, deck))
	deck[index] = new_id
	var cost := deck_cost(catalogue, deck)
	if cost > DECK_BUDGET:
		return _operation_result(false, monster_ids.duplicate(), REASON_BUDGET, cost)
	return _operation_result(true, deck, "", cost)


static func lineage_index(catalogue: CatalogueModel, monster_ids: Array, lineage_id: String) -> int:
	for index in range(monster_ids.size()):
		if catalogue.monster_lineage(str(monster_ids[index])) == lineage_id:
			return index
	return -1


static func try_set_level(catalogue: CatalogueModel, monster_ids: Array, lineage_id: String, level: int, god_id: String = "") -> Dictionary:
	var index := lineage_index(catalogue, monster_ids, lineage_id)
	if index < 0:
		return _operation_result(false, monster_ids.duplicate(), REASON_MISSING, deck_cost(catalogue, monster_ids))
	var variant := catalogue.variant_id(lineage_id, level)
	return try_replace(catalogue, monster_ids, str(monster_ids[index]), variant, god_id)


static func _operation_result(success: bool, deck: Array, reason: String, cost: float) -> Dictionary:
	return {
		"success": success,
		"deck": deck,
		"reason": reason,
		"cost": cost
	}
