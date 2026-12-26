## Session d'édition d'un deck. La copie garde un instantané de la révision
## pour refuser une confirmation devenue périmée, quelle que soit la vue.
extends RefCounted

const Actions := preload("res://scripts/application/CollectionDeckActions.gd")
enum CopyResult { SAVED, STALE, FAILED }

var deck: Array = []
var source := -1
var target := -1
var _revision := -1
var _actions := Actions.new(MonsterLoader, PlayerData.owns_monster, PlayerData.set_player_deck)


func refresh() -> void:
	deck = PlayerData.get_active_deck()


func select_god(id: String) -> bool:
	if source >= 0 or not PlayerData.set_player_god(id):
		return false
	refresh()
	return true


func select_slot(slot: int) -> bool:
	if source >= 0 or not PlayerData.set_selected_deck(slot):
		return false
	refresh()
	return true


func set_copy_mode(enabled: bool) -> void:
	source = PlayerData.get_selected_deck() if enabled else -1
	_revision = PlayerData.profile_revision() if enabled else -1
	target = -1


func preview_copy(slot: int) -> Array:
	if source < 0 or slot == source or slot < 0 or slot >= DeckRules.DECKS_PER_GOD:
		target = -1
		return []
	target = slot
	return PlayerData.get_deck(PlayerData.player_god_id, slot)


func confirm_copy() -> CopyResult:
	var result := CopyResult.STALE
	if source >= 0 and target >= 0 and source != target and _revision == PlayerData.profile_revision() \
			and source == PlayerData.get_selected_deck():
		result = CopyResult.SAVED if PlayerData.copy_active_deck_to(target) else CopyResult.FAILED
	set_copy_mode(false)
	refresh()
	return result


func equip(monster_id: String) -> Dictionary:
	return _actions.equip(deck, monster_id, PlayerData.player_god_id)


func replace(old_id: String, new_id: String) -> Dictionary:
	return _actions.replace(deck, old_id, new_id, PlayerData.player_god_id)


func first_replacement(incoming_id: String) -> String:
	for id in deck:
		if replace(str(id), incoming_id)["success"]:
			return str(id)
	return "" if deck.is_empty() else str(deck[0])


func commit(operation: Dictionary) -> bool:
	if not operation.get("success", false) or not _actions.commit(operation["deck"]):
		return false
	deck = operation["deck"].duplicate()
	return true
