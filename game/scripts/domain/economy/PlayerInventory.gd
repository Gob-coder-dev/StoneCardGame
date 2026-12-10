## Soldes, sections, cartes et re?us persistants du profil.
class_name PlayerInventory
extends RefCounted

const Integer := preload("res://scripts/domain/IntegerValue.gd")
const Ledger := preload("res://scripts/domain/economy/TransactionLedger.gd")

var souls: Dictionary = {"neutral": 0}
var unlocked_gods: Dictionary = {}
var cards: Dictionary = {}
var pending_card_rewards: Dictionary = {}
var applied_transactions: Dictionary = {}
var transaction_cursors: Dictionary = {}


static func family_ids() -> Array[String]:
	var ids: Array[String] = ["neutral"]
	for god in MonsterLoader.get_all_gods():
		ids.append(str(god["id"]))
	return ids


func same_visible_items(other: PlayerInventory) -> bool:
	return souls == other.souls and unlocked_gods == other.unlocked_gods \
		and cards == other.cards and pending_card_rewards == other.pending_card_rewards


static func from_dict(raw: Variant) -> PlayerInventory:
	var result := PlayerInventory.new()
	var data: Dictionary = raw if raw is Dictionary else {}
	var balances: Variant = data.get("souls_by_family", {})
	for family in family_ids():
		result.souls[family] = Integer.read(balances.get(family)) if balances is Dictionary else 0
	var gods: Variant = data.get("unlocked_god_ids", [])
	if gods is Array:
		for god_id in gods:
			result.unlock_god(str(god_id))
	var owned: Variant = data.get("cards", {})
	if owned is Dictionary:
		for key in owned:
			var lineage := str(key)
			var entry: Variant = owned[key]
			if entry is Dictionary and result.has_section(affinity_of(lineage)):
				result.set_level(lineage, Integer.read(entry.get("unlocked_level")))
	var pending: Variant = data.get("pending_card_rewards", {})
	if pending is Dictionary:
		for key in pending:
			var lineage := str(key)
			var family := affinity_of(lineage)
			if not bool(pending[key]) or family == "":
				continue
			if result.has_section(family):
				result.discover(lineage)
			else:
				result.pending_card_rewards[lineage] = true
	var ledger := Ledger.restore(data.get("applied_transactions"), data.get("transaction_cursors"))
	result.applied_transactions = ledger["keys"]
	result.transaction_cursors = ledger["cursors"]
	return result


func to_dict() -> Dictionary:
	var balances := {}
	for family in family_ids():
		balances[family] = balance(family)
	var god_ids: Array = unlocked_gods.keys()
	god_ids.sort()
	return {"souls_by_family": balances, "unlocked_god_ids": god_ids, "cards": cards.duplicate(true),
		"pending_card_rewards": pending_card_rewards.duplicate(),
		"applied_transactions": applied_transactions.duplicate(true),
		"transaction_cursors": transaction_cursors.duplicate(true)}


func duplicate_inventory() -> PlayerInventory:
	return from_dict(to_dict())


func balance(family: String) -> int:
	return int(souls.get(family, 0))


func credit(gains: Dictionary) -> bool:
	var ids := family_ids()
	for family in gains:
		var amount := Integer.read(gains[family], -1, -1)
		if not ids.has(family) or amount < 0 or amount > 2147483647 - balance(family):
			return false
	for family in gains:
		souls[family] = balance(family) + int(gains[family])
	return true


func has_god(god_id: String) -> bool:
	return unlocked_gods.has(god_id)


func has_section(family: String) -> bool:
	return family == "neutral" or has_god(family)


func unlock_god(god_id: String) -> bool:
	if MonsterLoader.get_god(god_id).is_empty():
		return false
	unlocked_gods[god_id] = true
	return true


func unlocked_level(lineage: String) -> int:
	return int(cards.get(lineage, {}).get("unlocked_level", 0))


func set_level(lineage: String, level: int) -> bool:
	var maximum := MonsterLoader.lineage_max_level(lineage)
	if level <= 0 or level > maximum or not has_section(affinity_of(lineage)):
		return false
	cards[lineage] = {"unlocked_level": maxi(level, unlocked_level(lineage))}
	return true


func discover(lineage: String) -> bool:
	return set_level(lineage, 1)


func owns_monster(monster_id: String) -> bool:
	return MonsterLoader.has_monster(monster_id) \
		and unlocked_level(MonsterLoader.monster_lineage(monster_id)) >= MonsterLoader.monster_level(monster_id)


func pending_lineage_count() -> int:
	return pending_card_rewards.size()


func pending_rewards_by_god() -> Dictionary:
	var result := {}
	for lineage in pending_card_rewards:
		var family := affinity_of(str(lineage))
		if not result.has(family):
			result[family] = []
		result[family].append({"lineage_id": lineage})
	return result


func release_pending_for_god(god_id: String) -> Array:
	var released: Array = []
	for lineage in pending_card_rewards.keys():
		if affinity_of(str(lineage)) == god_id and discover(str(lineage)):
			pending_card_rewards.erase(lineage)
			released.append({"lineage_id": lineage})
	return released


func has_transaction(transaction_id: String) -> bool:
	return transaction_id != "" and Ledger.contains(applied_transactions, transaction_cursors, transaction_id)


func mark_transaction(transaction_id: String) -> void:
	Ledger.mark(applied_transactions, transaction_cursors, transaction_id)


static func affinity_of(lineage: String) -> String:
	var first_form := MonsterLoader.variant_id(lineage, 1)
	return MonsterLoader.monster_affinity(first_form) if first_form != "" else ""
