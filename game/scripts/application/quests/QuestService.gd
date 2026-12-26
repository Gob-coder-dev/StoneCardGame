## QuestService.gd
## Orchestration des quêtes : gel du tirage quotidien, comptage des actions déjà
## validées par le jeu et réclamation atomique des récompenses.
##
## Une réclamation écrit l'état de quête, les monnaies et les récompenses de
## contenu dans le même profil : une coupure ne peut ni payer deux fois ni
## marquer une quête sans payer.
## L'identifiant de transaction réutilise le registre idempotent de l'inventaire.
## Le service est consommé par `preload` : aucun nom global n'est nécessaire.
extends RefCounted

const Secrets := preload("res://scripts/domain/quests/PantheonSecrets.gd")
const ConfigModel := preload("res://scripts/data/quests/QuestConfig.gd")
const StateModel := preload("res://scripts/domain/quests/QuestState.gd")
const Rules := preload("res://scripts/domain/quests/QuestRules.gd")
const Calendar := preload("res://scripts/domain/quests/QuestCalendar.gd")
const MetricsModel := preload("res://scripts/application/quests/QuestMetrics.gd")
const InventoryModel := preload("res://scripts/domain/economy/PlayerInventory.gd")
const AccessServiceModel := preload("res://scripts/application/progression/ProgressionAccessService.gd")

const Journal := preload("res://scripts/application/quests/QuestJournal.gd")
const CardGrant := preload("res://scripts/domain/economy/CardRewardGrant.gd")
const TRANSACTION_PREFIX := "quest:"

var _metrics := MetricsModel.new()
var _journal: Journal


func _init(day_override: int = -1) -> void:
	_journal = Journal.new(day_override)


## Projection complète de l'écran des quêtes.
func view(day: int = -1, persist: bool = true) -> Dictionary:
	var access := AccessServiceModel.new().state()
	var state := StateModel.from_dict(PlayerData.quests_dict())
	var rollover_error := _synchronize(state, access, day, persist)
	if rollover_error != OK:
		return {"ok": false, "reason": "Quêtes non enregistrées (%s)."
			% error_string(rollover_error), "daily": [], "unique": [],
			"claimable": 0, "seconds_to_reset": Calendar.seconds_to_reset()}
	var inventory := InventoryModel.from_dict(PlayerData.inventory_dict())
	var daily: Array = []
	for quest_id in state.daily_ids:
		var definition := ConfigModel.definition(quest_id)
		if not definition.is_empty():
			daily.append(_entry(definition, state, true, inventory))
	var unique := Secrets.entries(PlayerData.pantheon_results(), inventory.unlocked_level(MonsterLoader.SECRET_LINEAGE))
	for definition in ConfigModel.uniques():
		if definition is Dictionary and _is_accessible(definition, access):
			var entry := _entry(definition, state, false, inventory)
			if _visible(definition, entry):
				unique.append(entry)
	# Les paliers récoltables passent devant, puis les objectifs en cours ;
	# l'ordre du catalogue départage les égalités de façon stable.
	for index in range(unique.size()):
		unique[index]["sort_order"] = index
	unique.sort_custom(_sort_uniques)
	for entry in unique:
		entry.erase("sort_order")
	var claimable := 0
	for entry in daily + unique:
		claimable += int(entry.get("claimable_tiers", 0))
	return {"ok": true, "reason": "", "daily": daily, "unique": unique,
		"claimable": claimable, "seconds_to_reset": Calendar.seconds_to_reset(),
		"day_index": state.day_index}


func claimable_count() -> int:
	return int(badge().get("claimable", 0))


## La pastille compte les paliers sans construire les cartes, les gains ni le tri.
func badge(day: int = -1) -> Dictionary:
	var access := AccessServiceModel.new().state()
	var state := StateModel.from_dict(PlayerData.quests_dict())
	if _synchronize(state, access, day, true) != OK:
		return {"ok": false, "claimable": 0}
	var count := 0
	for quest_id in state.daily_ids:
		count += _available_tiers(ConfigModel.definition(quest_id), state, true)
	for definition in ConfigModel.uniques():
		if definition is Dictionary and _is_accessible(definition, access):
			count += _available_tiers(definition, state, false)
	var level := int(PlayerData.card_entry(MonsterLoader.SECRET_LINEAGE)["unlocked_level"])
	var secret := Secrets.pending(PlayerData.pantheon_results(), level)
	return {"ok": true, "claimable": count + int(secret > 0), "secret": secret}


func _synchronize(state: StateModel, access: ContentAccessState, day: int, persist: bool) -> Error:
	_metrics = MetricsModel.new()
	if _journal.sync(state, day, access) and persist:
		return _commit(state)
	return OK


## `kind` identifie l'action déjà acceptée par le jeu. `key` est l'identifiant
## d'idempotence de cette action : une nouvelle tentative ne compte pas deux fois.
func record_event(kind: String, payload: Dictionary, key: String = "") -> Error:
	var state := StateModel.from_dict(PlayerData.quests_dict())
	var next := InventoryModel.from_dict(PlayerData.inventory_dict())
	if not _journal.stage_event(state, next, kind, payload, key):
		return OK
	return PlayerData.commit_economy(next, null, state.to_dict())


## La preuve de la manche couvre à la fois les statistiques et ses compteurs.
func record_pvp_result(result: Dictionary, key: String) -> Error:
	var state := StateModel.from_dict(PlayerData.quests_dict())
	var next := InventoryModel.from_dict(PlayerData.inventory_dict())
	_journal.stage_event(state, next, "pvp_result", result)
	return PlayerData.record_match_with_quests(result, key, next, state.to_dict())


func _claim_secret(quest_id: String, expected_tier: int) -> Dictionary:
	var next := InventoryModel.from_dict(PlayerData.inventory_dict())
	var owned := next.unlocked_level(MonsterLoader.SECRET_LINEAGE)
	var level := Secrets.IDS.find(quest_id) + 1
	if expected_tier > 0 or Secrets.pending(PlayerData.pantheon_results(), owned) != level:
		return _fail("Récompense indisponible.")
	var state := StateModel.from_dict(PlayerData.quests_dict())
	if state.claimed_tier(quest_id, false) > 0 or not next.set_level(MonsterLoader.SECRET_LINEAGE, level):
		return _fail("Récompense déjà récupérée.")
	state.mark_claimed(quest_id, 1, false)
	next.mark_transaction("%s%s:0" % [TRANSACTION_PREFIX, quest_id])
	var error := PlayerData.commit_economy(next, null, state.to_dict())
	if error != OK:
		return _fail("Récompense non enregistrée (%s)." % error_string(error))
	var id := MonsterLoader.variant_id(MonsterLoader.SECRET_LINEAGE, level)
	return {"ok": true, "reason": "", "secret": id, "souls": {},
		"cards": [MonsterLoader.get_monster(id)]}


func claim(quest_id: String, expected_tier: int = -1) -> Dictionary:
	if quest_id in Secrets.IDS:
		return _claim_secret(quest_id, expected_tier)
	var definition := ConfigModel.definition(quest_id)
	if definition.is_empty():
		return _fail("Quête inconnue.")
	var access := AccessServiceModel.new().state()
	if not _is_accessible(definition, access):
		return _fail("Cette quête n'est pas encore accessible.")
	_metrics = MetricsModel.new()
	var state := StateModel.from_dict(PlayerData.quests_dict())
	_journal.sync(state, -1, access)
	var daily := state.daily_ids.has(quest_id)
	if not daily and _in_daily_pool(quest_id):
		return _fail("Cette quête n'est pas active aujourd'hui.")
	if definition["metric"] == "family_sets":
		return _claim_family(definition, state, expected_tier)
	var claimed := state.claimed_tier(quest_id, daily)
	var tier := Rules.next_tier(definition, claimed)
	if tier < 0:
		return _fail("Cette quête est déjà terminée.")
	if expected_tier >= 0 and expected_tier != tier:
		return _fail("Ce palier a déjà changé.")
	if _value(definition, state, daily) < Rules.threshold(definition, tier):
		return _fail("Cette quête n'est pas terminée.")
	var reward := Rules.reward(definition, tier)
	var next := InventoryModel.from_dict(PlayerData.inventory_dict())
	var transaction := "%s%s:%d" % [TRANSACTION_PREFIX, quest_id, tier]
	var already_paid := not daily and next.has_transaction(transaction)
	var granted: Array = []
	if not already_paid:
		if not next.credit(reward["souls"]):
			return _fail("Récompense d’âmes invalide.")
		for raw in reward["cards"]:
			var card := _card_entry(raw, next)
			if card.is_empty() or not access.allows_rarity(str(card["rarity"])) \
					or MonsterLoader.monster_power_tier(card["id"]) > access.lab_tier:
				return _fail("Cette carte demande un meilleur laboratoire.")
			# Après l'attribution, les cartes neuves et les doublons seraient indiscernables.
			card["already_received"] = next.owns_monster(card["id"]) \
				or next.pending_card_rewards.has(card["lineage_id"])
			var applied := CardGrant.apply(next, raw)
			if not bool(applied.get("ok", false)):
				return applied
			granted.append(card)
		if not daily:
			next.mark_transaction(transaction)
	state.mark_claimed(quest_id, tier + 1, daily)
	var error := PlayerData.commit_economy(next, null, state.to_dict())
	if error != OK:
		return _fail("Récompense non enregistrée (%s)." % error_string(error))
	return {"ok": true, "reason": "", "already_paid": already_paid,
		"souls": {} if already_paid else reward["souls"], "cards": granted}


## ─── Tri de la liste ─────────────────────────────────────────────────────────

static func _sort_uniques(a: Variant, b: Variant) -> bool:
	var left: Dictionary = a
	var right: Dictionary = b
	var left_rank := _unique_rank(left)
	var right_rank := _unique_rank(right)
	if left_rank != right_rank:
		return left_rank < right_rank
	return int(left.get("sort_order", 0)) < int(right.get("sort_order", 0))


static func _unique_rank(entry: Dictionary) -> int:
	if bool(entry.get("claimable", false)):
		return -1 if entry.get("kind") == "secret" else 0
	return 2 if bool(entry.get("finished", false)) else 1


## Projection d'une quête et de son prochain palier pour l'interface.
func _entry(definition: Dictionary, state: StateModel, daily: bool,
		inventory: PlayerInventory) -> Dictionary:
	if definition["metric"] == "family_sets":
		return _family_entry(definition, state)
	var quest_id := str(definition.get("id", ""))
	var claimed := state.claimed_tier(quest_id, daily)
	var tier := Rules.next_tier(definition, claimed)
	var total_tiers := Rules.tiers(definition).size()
	var finished := tier < 0
	var display := claimed if not finished else total_tiers - 1
	var value := _value(definition, state, daily)
	if finished:
		# Une quête déjà payée peut avoir changé de seuil depuis la sauvegarde.
		value = maxi(value, Rules.threshold(definition, display))
	var claimable_tiers := Rules.claimable_count(definition, claimed, value)
	var reward := Rules.reward(definition, display if not finished else -1)
	var cards: Array = []
	for raw_card in reward.get("cards", []):
		var card := _card_entry(raw_card, inventory)
		if not card.is_empty():
			cards.append(card)
	var entry := {
		"id": quest_id,
		"title": str(definition.get("title", "")),
		"description": str(definition.get("description", "")),
		"kind": "daily" if daily else "unique",
		"value": value,
		"threshold": maxi(1, Rules.threshold(definition, display)),
		"tier_index": claimed,
		"tiers": total_tiers,
		"claimable_tiers": claimable_tiers,
		"claimable": claimable_tiers > 0,
		"finished": finished,
		"carrier": daily and quest_id == state.daily_carrier,
		"souls": reward["souls"],
		"cards": cards,
	}
	if definition["metric"] == "special_modes":
		entry["modes"] = MetricsModel.mode_wins(state)
	return entry


## Chaque emblème correspond à un reçu indépendant. Le prochain lot disponible
## dépend du bestiaire du joueur, jamais de l'ordre des familles du catalogue.
func _family_entry(definition: Dictionary, state: StateModel) -> Dictionary:
	var counts := _metrics.family_counts()
	var rewards: Dictionary = Rules.reward(definition, 0)["souls"]
	var progress := {}
	var available := 0
	var completed := 0
	var next := ""
	for family in rewards:
		var key := "%s:%s" % [definition["id"], family]
		var paid := state.claimed_tier(key, false) > 0
		var count := int(counts.get(family, 0))
		var target := Rules.family_target(definition, family)
		progress[family] = {"count": count, "paid": paid, "target": target}
		if paid or count >= target:
			completed += 1
			if not paid:
				available += 1
				if next.is_empty():
					next = family
	var souls := {}
	if not next.is_empty():
		souls[next] = rewards[next]
	return {"id": definition["id"], "kind": "unique", "title": definition["title"],
		"description": definition["description"], "families": progress,
		"value": completed, "threshold": rewards.size(), "tiers": 1,
		"tier_index": rewards.keys().find(next), "claimable_tiers": available,
		"claimable": available > 0, "finished": completed - available == rewards.size(),
		"souls": souls, "cards": [], "carrier": false}


func _claim_family(definition: Dictionary, state: StateModel, expected: int) -> Dictionary:
	var rewards: Dictionary = Rules.reward(definition, 0)["souls"]
	# Une autre récolte peut avoir complété une famille entre l'affichage et le clic.
	var index: int = expected if expected >= 0 else _family_entry(definition, state)["tier_index"]
	if index < 0 or index >= rewards.size():
		return _fail("Cette famille n’est pas disponible.")
	var family: String = rewards.keys()[index]
	var key := "%s:%s" % [definition["id"], family]
	var target := Rules.family_target(definition, family)
	if state.claimed_tier(key, false) > 0 \
			or int(_metrics.family_counts().get(family, 0)) < target:
		return _fail("Cette famille n’est pas disponible.")
	var souls := {family: rewards[family]}
	var inventory := InventoryModel.from_dict(PlayerData.inventory_dict())
	var transaction := TRANSACTION_PREFIX + key + ":0"
	var paid := inventory.has_transaction(transaction)
	if not paid and not inventory.credit(souls):
		return _fail("Récompense d’âmes invalide.")
	inventory.mark_transaction(transaction)
	state.mark_claimed(key, 1, false)
	var error := _commit(state, inventory)
	if error != OK:
		return _fail("Récompense non enregistrée (%s)." % error_string(error))
	return {"ok": true, "already_paid": paid, "souls": {} if paid else souls, "cards": []}


func _value(definition: Dictionary, state: StateModel, daily: bool) -> int:
	var metric := str(definition.get("metric", ""))
	var raw := 0
	if metric == "special_modes":
		return MetricsModel.mode_wins(state).values().count(true)
	if daily:
		raw = state.counter(metric, true)
	elif MetricsModel.is_derived(metric):
		raw = _metrics.value(metric, definition)
	else:
		raw = state.counter(metric, false)
	if not daily and str(definition.get("progress_policy", "lifetime")) == "since_gate":
		var baseline := state.activation_baseline(str(definition.get("id", "")))
		# Une ancienne sauvegarde peut déjà posséder tout sauf la carte offerte.
		if metric == "lineages_owned":
			baseline = mini(baseline, MonsterLoader.lineage_ids().size() - 1 - Rules.threshold(definition, 0))
		raw = maxi(0, raw - baseline)
	return raw


func _available_tiers(definition: Dictionary, state: StateModel, daily: bool) -> int:
	if definition.get("metric") == "family_sets":
		return _family_entry(definition, state)["claimable_tiers"]
	var claimed := state.claimed_tier(str(definition.get("id", "")), daily)
	return Rules.claimable_count(definition, claimed, _value(definition, state, daily))


func _is_accessible(definition: Dictionary, access: ContentAccessState) -> bool:
	return access.has_gate(str(definition.get("required_gate", "")))


## Une quête masquée continue à progresser. Toute récolte annoncée par la
## pastille doit pouvoir être trouvée, même sur une ancienne sauvegarde.
func _visible(definition: Dictionary, entry: Dictionary) -> bool:
	if entry["finished"] or entry["claimable"]:
		return true
	if definition.get("show_at_final", false):
		var campaign := CampaignContext.get_service()
		return campaign.is_ready() and campaign.is_available(campaign.graph().final_node_id)
	var required := int(definition.get("show_after_nodes", 0))
	return required == 0 or required <= _metrics.value("campaign_nodes")


func _in_daily_pool(quest_id: String) -> bool:
	for quest in ConfigModel.dailies():
		if quest is Dictionary and str(quest.get("id", "")) == quest_id:
			return true
	return false


func _commit(state: StateModel, inventory: Variant = null) -> Error:
	if inventory is PlayerInventory:
		return PlayerData.commit_economy(inventory, null, state.to_dict())
	return PlayerData.commit_economy(
		InventoryModel.from_dict(PlayerData.inventory_dict()), null, state.to_dict())


## ─── Récompenses de contenu ──────────────────────────────────────────────────

func _card_entry(raw: Variant, inventory: PlayerInventory) -> Dictionary:
	if not raw is Dictionary:
		return {}
	var lineage := str(raw.get("lineage_id", ""))
	var id := MonsterLoader.variant_id(lineage, 1)
	if id == "":
		return {}
	var monster := MonsterLoader.get_monster(id)
	var family := MonsterLoader.monster_affinity(id)
	return {"id": id, "lineage_id": lineage, "name": str(monster.get("name", lineage)),
		"asset": str(monster.get("asset", "")), "rarity": MonsterLoader.monster_rarity(id),
		"god_id": family, "deferred": not inventory.has_section(family)}


static func _fail(reason: String) -> Dictionary:
	return {"ok": false, "reason": reason, "souls": {}, "cards": []}
