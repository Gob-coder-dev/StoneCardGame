## Format de sauvegarde et évolution des profils, sans lecture/écriture disque.
extends RefCounted
const VERSION := 16
const MigrationV16 := preload("res://scripts/data/economy/EconomyMigrationV16.gd")
const ChallengeProgress := preload("res://scripts/domain/BossChallengeProgress.gd")
const Integer := preload("res://scripts/domain/IntegerValue.gd")
const StatsRules := preload("res://scripts/domain/ProfileStatsRules.gd")
const EconomyConfigModel := preload("res://scripts/data/economy/EconomyConfig.gd")
const InventoryModel := preload("res://scripts/domain/economy/PlayerInventory.gd")
const NEUTRAL_DECK_KEY := "neutral"

static func default_stats() -> Dictionary:
	return StatsRules.defaults()


## Un profil futur est lisible en mode diagnostic, mais ne doit jamais être réécrit.
static func supports(raw: Dictionary) -> bool:
	return Integer.read(raw.get("save_version", 0)) <= VERSION


static func is_complete(raw: Dictionary) -> bool:
	if not supports(raw):
		return true
	if Integer.read(raw.get("save_version", 0)) >= 14:
		var inventory: Variant = raw.get("inventory")
		return raw.get("decks_by_god") is Dictionary and raw.get("selected_deck_by_god") is Dictionary \
			and raw.get("stats") is Dictionary and raw.get("quests") is Dictionary \
			and raw.get("player_god_id") is String and raw.get("player_name") is String \
			and inventory is Dictionary and inventory.get("cards") is Dictionary \
			and inventory.get("unlocked_god_ids") is Array \
			and _valid_balances(raw, inventory)
	return raw.get("player_deck") is Array or raw.get("decks_by_god") is Dictionary


## Un profil antérieur à une extension n'a ni solde ni banque pour celle-ci.
## Les monnaies historiques et celles déjà présentes dans le profil restent obligatoires.
static func _valid_balances(profile: Dictionary, inventory: Dictionary) -> bool:
	var balances: Variant = inventory.get("souls_by_family")
	if not balances is Dictionary or not balances.has(NEUTRAL_DECK_KEY) \
			or not balances.has_all(MigrationV16.FAMILIES):
		return false
	var families := InventoryModel.family_ids()
	for family in balances:
		if not families.has(family) or Integer.read(balances[family], -1, -1) < 0:
			return false
	for family in families:
		if balances.has(family):
			continue
		if profile["decks_by_god"].has(family) or profile["selected_deck_by_god"].has(family) \
				or inventory["unlocked_god_ids"].has(family) or profile["player_god_id"] == family:
			return false
	return true


static func encode(decks: Dictionary, selections: Dictionary, god: String,
		player_name: String, stats: Dictionary, inventory: Dictionary = {},
		quests: Dictionary = {}, legacy_campaign_stats: Dictionary = {},
		pending_campaign_result: Dictionary = {}, pantheon: Dictionary = {}) -> Dictionary:
	var actual_inventory := inventory.duplicate(true) if not inventory.is_empty() \
		else _legacy_inventory().to_dict()
	var result := {"save_version": VERSION, "decks_by_god": decks.duplicate(true),
		"selected_deck_by_god": selections.duplicate(),
		"player_god_id": god, "player_name": player_name, "stats": stats.duplicate(true),
		"inventory": actual_inventory, "quests": quests.duplicate(true),
		"pantheon": pantheon.duplicate(true)}
	if not legacy_campaign_stats.is_empty():
		result["legacy_campaign_stats"] = legacy_campaign_stats.duplicate(true)
	if not pending_campaign_result.is_empty():
		result["pending_campaign_result"] = pending_campaign_result.duplicate(true)
	return result

static func decode(raw: Dictionary) -> Dictionary:
	if raw.is_empty():
		return starter_profile()
	var legacy_deck: Array = raw.get("player_deck", []) if raw.get("player_deck", []) is Array else []
	var god := str(raw.get("player_god_id", ""))
	# Les sauvegardes sans version/dieu utilisent la famille qui conserve le plus de cartes.
	if god != "" and MonsterLoader.get_god(god).is_empty():
		god = best_god_for_deck(legacy_deck)
	if not raw.has("inventory") and god == "":
		god = best_god_for_deck(legacy_deck)
	var player_name := str(raw.get("player_name", "Joueur")).strip_edges()
	if player_name.length() < 2 or player_name.length() > 16:
		player_name = "Joueur"
	var stats := StatsRules.normalize(raw.get("stats", {}))
	# La conversion de campagne se fait dans son propre fichier, avant retrait
	# de ces données. Même un achat précédant l'ouverture de la carte les conserve.
	var legacy: Dictionary = raw.get("legacy_campaign_stats", {}).duplicate(true) \
		if raw.get("legacy_campaign_stats") is Dictionary else {}
	var old_stats: Variant = raw.get("stats", {})
	if old_stats is Dictionary and old_stats.get("per_npc") is Dictionary:
		legacy["per_npc"] = old_stats["per_npc"].duplicate(true)
	# Les anciens totaux proviennent uniquement de la campagne.
	if not old_stats is Dictionary or not old_stats.has("by_scope"):
		var campaign := {}
		for counter in StatsRules.COUNTERS + StatsRules.RECORDS:
			campaign[counter] = stats[counter]
		stats["by_scope"]["campaign"] = campaign
	var decks := _decode_decks(raw, god, legacy_deck)
	var selections := {}
	var saved_selections: Dictionary = raw.get("selected_deck_by_god", {}) if raw.get("selected_deck_by_god") is Dictionary else {}
	for god_id in decks:
		selections[god_id] = _decode_slot(saved_selections.get(god_id, 0))
	var inventory := InventoryModel.from_dict(raw.get("inventory", {})) \
		if raw.has("inventory") else _legacy_inventory()
	if god != "" and not inventory.has_god(god):
		god = ""
	var quests: Dictionary = raw["quests"].duplicate(true) if raw.get("quests") is Dictionary else {}
	if Integer.read(raw.get("save_version")) < 16 and raw.has("inventory"):
		MigrationV16.apply(inventory, quests)
	var pending: Variant = raw.get("pending_campaign_result", {})
	var pantheon := ChallengeProgress.normalize(raw.get("pantheon"), MonsterLoader.get_all_gods())
	return encode(decks, selections, god, player_name, stats, inventory.to_dict(), quests, legacy,
		pending if pending is Dictionary else {}, pantheon)


static func starter_profile() -> Dictionary:
	var config := EconomyConfigModel.get_config()
	var starter: Dictionary = config.get("starter", {})
	var decks := _empty_deck_banks()
	var deck: Array = (starter.get("deck", []) as Array).duplicate()
	decks[NEUTRAL_DECK_KEY][0] = deck
	var selections := _empty_selections(decks)
	var inventory := InventoryModel.new()
	for monster_id in deck:
		inventory.discover(MonsterLoader.monster_lineage(str(monster_id)))
	return encode(decks, selections, "", "Joueur", default_stats(), inventory.to_dict())


## Choisit le dieu qui conserve le plus de cartes d'un ancien deck. Cette règle
## appartient à la migration du profil, pas au catalogue de contenu.
static func best_god_for_deck(monster_ids: Array) -> String:
	var best_id := MonsterLoader.default_god_id()
	var best_count := -1
	for god in MonsterLoader.get_all_gods():
		var god_id := str(god.get("id", ""))
		var available := 0
		for raw_id in monster_ids:
			var monster_id := str(raw_id)
			if MonsterLoader.is_monster_available_to_god(monster_id, god_id):
				available += 1
		if available > best_count:
			best_count = available
			best_id = god_id
	return best_id


## Toujours trois tableaux distincts par dieu. Chaque deck est nettoyé dans
## sa propre famille ; un changement de dieu ne modifie jamais les autres banques.
static func _decode_decks(raw: Dictionary, active_god: String, legacy_deck: Array) -> Dictionary:
	var saved: Dictionary = raw.get("decks_by_god", {}) if raw.get("decks_by_god") is Dictionary else {}
	var decks := _empty_deck_banks()
	for definition in MonsterLoader.get_all_gods():
		var god_id := str(definition["id"])
		var slots: Array = []
		var saved_slots: Array = saved.get(god_id, []) if saved.get(god_id) is Array else []
		for slot in range(DeckRules.DECKS_PER_GOD):
			var cards: Array = saved_slots[slot] if slot < saved_slots.size() and saved_slots[slot] is Array else []
			slots.append(DeckRules.sanitize_deck(MonsterLoader, cards, god_id))
		decks[god_id] = slots
	var neutral_saved: Array = saved.get(NEUTRAL_DECK_KEY, []) \
		if saved.get(NEUTRAL_DECK_KEY) is Array else []
	for slot in range(DeckRules.DECKS_PER_GOD):
		var neutral_cards: Array = neutral_saved[slot] \
			if slot < neutral_saved.size() and neutral_saved[slot] is Array else []
		decks[NEUTRAL_DECK_KEY][slot] = _sanitize_neutral(neutral_cards)
	# Version 1 et profils sans version : conserver le deck dans l'emplacement 1.
	if not raw.has("decks_by_god") and decks.has(active_god):
		decks[active_god][0] = DeckRules.sanitize_deck(MonsterLoader, legacy_deck, active_god)
	return decks


static func _empty_deck_banks() -> Dictionary:
	var decks := {NEUTRAL_DECK_KEY: [[], [], []]}
	for definition in MonsterLoader.get_all_gods():
		decks[str(definition["id"])] = [[], [], []]
	return decks


static func _empty_selections(decks: Dictionary) -> Dictionary:
	var result := {}
	for key in decks:
		result[str(key)] = 0
	return result


static func _sanitize_neutral(cards: Array) -> Array:
	var clean := DeckRules.sanitize_deck(MonsterLoader, cards)
	return clean.filter(func(monster_id):
		return MonsterLoader.monster_affinity(str(monster_id)) == "neutral")


## Les profils antérieurs à l'économie conservent l'accès à leur contenu. Le
## profil de développement réel peut être remis à zéro explicitement sans que
## la migration détruise silencieusement une sauvegarde historique.
static func _legacy_inventory() -> PlayerInventory:
	var inventory := InventoryModel.new()
	for god in MonsterLoader.get_all_gods():
		inventory.unlock_god(str(god.get("id", "")))
	var seen := {}
	for monster in MonsterLoader.get_all_monsters():
		var monster_id := str(monster.get("id", ""))
		var lineage_id := MonsterLoader.monster_lineage(monster_id)
		if seen.has(lineage_id):
			continue
		seen[lineage_id] = true
		inventory.cards[lineage_id] = {
			"unlocked_level": MonsterLoader.lineage_max_level(lineage_id),
		}
	return inventory


static func _decode_slot(value: Variant) -> int:
	if (value is int or value is float) and value >= 0 and value < DeckRules.DECKS_PER_GOD:
		var index := int(value)
		if float(index) == float(value):
			return index
	return 0
