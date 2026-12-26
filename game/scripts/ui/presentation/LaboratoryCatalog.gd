## Catalogue du laboratoire. Parcourt les lignées visibles dans l'ordre des
## données sans charger ni copier les illustrations et les définitions de formes.
extends RefCounted

enum Filter { ALL, NEW, OWNED }
const LABELS := ["Toutes", "À créer", "Possédées"]


static func hidden(inventory: PlayerInventory, lineage: String) -> bool:
	return inventory.unlocked_level(lineage) == 0 and QuestConfig.is_exclusive_lineage(lineage)


static func maxed(lineage: String, level: int) -> bool:
	return level > 0 and level >= MonsterLoader.lineage_max_level(lineage)


static func family_lineages(inventory: PlayerInventory, family: String) -> Array[String]:
	var result: Array[String] = []
	for lineage in MonsterLoader.lineage_ids():
		if PlayerInventory.affinity_of(lineage) == family and not hidden(inventory, lineage):
			result.append(lineage)
	return result


static func cards(inventory: PlayerInventory, family: String, filter: int) -> Array[Dictionary]:
	var available: Array[Dictionary] = []
	var completed: Array[Dictionary] = []
	for lineage in family_lineages(inventory, family):
		var level := inventory.unlocked_level(lineage)
		if (filter == Filter.NEW and level > 0) or (filter == Filter.OWNED and level == 0):
			continue
		var finished := maxed(lineage, level)
		var entry := {"lineage": lineage, "level": level, "maxed": finished}
		if finished:
			completed.append(entry)
		else:
			available.append(entry)
	available.append_array(completed)
	return available
