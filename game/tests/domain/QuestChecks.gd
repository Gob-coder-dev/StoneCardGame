## Contrats des quêtes : horloge locale, tirage déterministe, paliers cumulatifs,
## réclamation atomique et format de sauvegarde courant.
extends "res://tests/support/CombatTestSuite.gd"

const Codec := preload("res://scripts/data/PlayerSaveCodec.gd")
const Config := preload("res://scripts/data/quests/QuestConfig.gd")
const Calendar := preload("res://scripts/domain/quests/QuestCalendar.gd")
const StateModel := preload("res://scripts/domain/quests/QuestState.gd")
const Rules := preload("res://scripts/domain/quests/QuestRules.gd")
const DrawModel := preload("res://scripts/domain/quests/QuestDraw.gd")
const Journal := preload("res://scripts/application/quests/QuestJournal.gd")
const Service := preload("res://scripts/application/quests/QuestService.gd")
const Events := preload("res://scripts/domain/quests/QuestEventRules.gd")
const QuestScene := preload("res://scenes/menus/Quests.tscn")
const BottomNavScene := preload("res://scenes/ui/BottomNav.tscn")
const InventoryModel := preload("res://scripts/domain/economy/PlayerInventory.gd")
const Fixture := preload("res://tests/support/PlayerProfileFixture.gd")
const CampaignContent := preload("res://scripts/data/campaign/CampaignContentLoader.gd")
const CampaignGraphModel := preload("res://scripts/domain/campaign/CampaignGraph.gd")
const CampaignProgressModel := preload("res://scripts/domain/campaign/CampaignProgress.gd")
const CampaignServiceModel := preload("res://scripts/application/campaign/CampaignService.gd")
const CampaignStoreModel := preload("res://scripts/data/campaign/CampaignProgressStore.gd")
const CAMPAIGN_PATH := "user://quest_gate_checks.json"


func run() -> void:
	var fixture := Fixture.new(Codec.starter_profile())
	_test_progressive_visibility()
	_test_consecutive_draws()
	_prepare_unlocked_content()
	_test_calendar()
	_test_configuration()
	_test_draw()
	_test_tiers()
	_test_state_round_trip()
	_test_save_format()
	_test_economy_migration()
	await _test_grouped_quests()
	_test_daily()
	_test_recurring_daily_rewards()
	_test_claim()
	_test_rewards()
	await _test_card_reveals()
	_test_sorting()
	_test_card_tiers()
	_test_badge_projection()
	await _test_daily_screen_clock()
	_test_solo_budget()
	CampaignContext.reset_for_tests()
	for suffix in ["", ".tmp", ".unreadable"]:
		if FileAccess.file_exists(CAMPAIGN_PATH + suffix):
			DirAccess.remove_absolute(CAMPAIGN_PATH + suffix)
	fixture.restore()


func _test_progressive_visibility() -> void:
	var graph := CampaignGraphModel.build(CampaignContent.read()["definition"])
	var progress := CampaignProgressModel.new()
	CampaignContext.set_service_for_tests(CampaignServiceModel.new(
		graph, progress, CampaignStoreModel.new(CAMPAIGN_PATH), []))
	var service := Service.new()
	var initial: Array = service.view()["unique"]
	_check(initial.size() == 6, "le journal débute avec six objectifs permanents visibles")
	service.record_event("campaign_result", {"winner": GameState.PLAYER_HUMAN, "boss": true})
	_check(not service.claim("boss_cards")["ok"], "les récompenses épiques attendent le bon laboratoire")
	progress.mark_completed("r04_gate")
	CampaignContext.set_service_for_tests(CampaignServiceModel.new(
		graph, progress, CampaignStoreModel.new(CAMPAIGN_PATH), []))
	var visible := {}
	for item in service.view()["unique"]:
		visible[item["id"]] = item["value"]
	_check(visible.get("boss_cards") == 1 and not visible.has("n4_cards") and not visible.has("series_cards"),
		"le premier palier conserve les victoires précédentes et masque encore la finale et les N4")
	PlayerData._apply_profile(Codec.starter_profile())


func _test_consecutive_draws() -> void:
	var definition: Dictionary = CampaignContent.read()["definition"]
	var graph := CampaignGraphModel.build(definition)
	var progress := CampaignProgressModel.new()
	for count in [10, 12, 165]:
		for node in definition["nodes"].slice(0, count):
			progress.mark_completed(node["id"])
		CampaignContext.set_service_for_tests(CampaignServiceModel.new(graph, progress))
		var journal := Journal.new()
		var state := StateModel.new()
		var repeated := 0
		var stable := true
		for day in range(20700, 20801):
			var previous := state.daily_ids.duplicate()
			journal.sync(state, day)
			for id in state.daily_ids:
				if previous.has(id):
					repeated += 1
			var saved := state.daily_ids.duplicate()
			state = StateModel.from_dict(state.to_dict())
			journal.sync(state, day)
			stable = stable and state.daily_ids == saved and saved.size() == Config.daily_count()
		_check(stable and repeated == 0,
			"quêtes : 100 changements de jour sans répétition après %d nœuds (%d reprises)" % [count, repeated])
		var fresh := StateModel.new()
		journal.sync(fresh, 20803)
		journal.sync(state, 20803)
		_check(state.daily_ids == fresh.daily_ids, "quêtes : aucune veille inventée après une absence")


func _prepare_unlocked_content() -> void:
	var content := CampaignContent.read()
	var graph: CampaignGraph = CampaignGraphModel.build(content.get("definition", {}))
	var progress := CampaignProgressModel.new()
	progress.mark_completed("r04_gate")
	progress.mark_completed("r07_gate")
	CampaignContext.set_service_for_tests(CampaignServiceModel.new(
		graph, progress, CampaignStoreModel.new(CAMPAIGN_PATH), []))


func _test_calendar() -> void:
	_check(Calendar.day_index(0, 0) == 0 and Calendar.day_index(86399, 0) == 0
		and Calendar.day_index(86400, 0) == 1,
		"quêtes : une journée locale commence à minuit")
	_check(Calendar.day_index(23 * 3600, 60) == 1
		and Calendar.day_index(22 * 3600 + 3599, 60) == 0,
		"quêtes : le biais de l'appareil décale la frontière d'une heure")
	_check(Calendar.seconds_until_next_day(0, 0) == 86400
		and Calendar.seconds_until_next_day(86399, 0) == 1,
		"quêtes : le compte à rebours vise le prochain minuit local")


func _test_configuration() -> void:
	var config := Config.get_config()
	_check(Config.uniques().size() == 22, "quêtes : 22 objectifs permanents hors secrets")
	_check(Config.problems(config).is_empty(),
		"quêtes : le catalogue livré est cohérent (métriques, paliers, récompenses)")
	_check(Config.daily_count() == 3 and Config.dailies().size() >= 8,
		"quêtes : trois quotidiennes sont tirées d'un vivier large")
	_check(str(Config.definition("daily_pvp").get("metric", "")) == "pvp_matches"
		and str(Config.definition("family_owned_nerava").get("id", "")) == "",
		"quêtes : chaque définition reste identifiée par son métrique")


	var broken_card := config.duplicate(true)
	(broken_card["unique"] as Array).append({"id": "broken_card", "title": "X",
		"description": "X", "metric": "captures",
		"tiers": [{"threshold": 1, "cards": [{"lineage_id": "inconnue", "copies": 1}]}]})
	_check(not Config.problems(broken_card).is_empty(),
		"quêtes : une récompense de carte inconnue est refusée")
	var broken_ritual := config.duplicate(true)
	(broken_ritual["unique"] as Array).append({"id": "broken_ritual", "title": "X",
		"description": "X", "metric": "captures",
		"tiers": [{"threshold": 1, "ritual": "inexistant"}]})
	_check(not Config.problems(broken_ritual).is_empty(),
		"quêtes : un Rituel inconnu est refusé")


func _test_draw() -> void:
	var eligible := func(_quest: Dictionary) -> bool: return true
	var first := DrawModel.draw(Config.dailies(), 42, 3, eligible, [])
	var again := DrawModel.draw(Config.dailies(), 42, 3, eligible, [])
	var tomorrow := DrawModel.draw(Config.dailies(), 43, 3, eligible, [])
	_check(first["ids"] == again["ids"] and first["ids"].size() == 3,
		"quêtes : le tirage est stable pour une même journée")
	_check(first["ids"] != tomorrow["ids"],
		"quêtes : le tirage change d'une journée à l'autre")
	var pvp_only := func(quest: Dictionary) -> bool: return quest["id"] == "daily_pvp"
	var forced := DrawModel.draw(Config.dailies(), 42, 3, pvp_only, [])
	_check(forced["ids"] == ["daily_pvp"] and forced["carrier"] == "daily_pvp",
		"quêtes : une quête inéligible n'est jamais proposée")
	_check((first["ids"] as Array).has(str(first["carrier"])),
		"quêtes : le porteur des bougies appartient au tirage du jour")
	var excluded := DrawModel.draw(Config.dailies(), 43, 3, eligible, first["ids"])
	var overlap := false
	for quest_id in excluded["ids"]:
		overlap = overlap or (first["ids"] as Array).has(quest_id)
	_check(not overlap,
		"quêtes : les quêtes de la veille sont écartées quand le vivier suffit")


func _test_tiers() -> void:
	var definition := {"tiers": [{"threshold": 1, "souls": 60},
		{"threshold": 5, "souls": 150}, {"threshold": 10, "souls_by_family": {"veskar": 2}}]}
	_check(Rules.claimable_count(definition, 0, 0) == 0
		and Rules.claimable_count(definition, 0, 5) == 2
		and Rules.claimable_count(definition, 1, 5) == 1,
		"quêtes : les paliers atteints sont cumulativement réclamables")
	_check(Rules.next_tier(definition, 2) == 2 and Rules.next_tier(definition, 3) == -1,
		"quêtes : une quête terminée ne propose plus de palier")
	_check(int(Rules.reward(definition, 2)["souls"]["veskar"]) == 2,
		"quêtes : la récompense spécifie la famille")


func _test_state_round_trip() -> void:
	var state := StateModel.from_dict({})
	state.reset_daily(12, ["a", "b", "c"], "b")
	state.bump("captures", 3, true)
	state.bump("captures", 7, false)
	state.mark_claimed("a", 1, true)
	var loaded := StateModel.from_dict(state.to_dict())
	_check(loaded.day_index == 12 and loaded.daily_ids == ["a", "b", "c"]
		and loaded.daily_carrier == "b" and loaded.counter("captures", true) == 3
		and loaded.counter("captures", false) == 7
		and loaded.claimed_tier("a", true) == 1,
		"quêtes : l'état sérialisé conserve jour, tirage, compteurs et paliers")


func _test_save_format() -> void:
	var state := StateModel.from_dict({})
	state.reset_daily(12, ["a"], "a")
	var inventory := InventoryModel.new().to_dict()
	var profile := Codec.encode({}, {}, "", "Joueur", Codec.default_stats(),
		inventory, state.to_dict())
	_check(int(Codec.decode(profile).get("quests", {}).get("day_index", -1)) == 12,
		"quêtes : le profil courant conserve l'état des quêtes")
	var legacy := profile.duplicate(true)
	legacy.erase("quests")
	legacy["save_version"] = 9
	_check((Codec.decode(legacy).get("quests", {}) as Dictionary).is_empty(),
		"quêtes : un profil antérieur se charge avec un état vide, sans erreur")


func _test_economy_migration() -> void:
	var raw := Codec.starter_profile()
	raw["save_version"] = 15
	raw["inventory"]["applied_transactions"] = {"campaign:6:init_veskar:first": true,
		"campaign:6:final_01:first": true, "quest:fever_peak:0": true}
	raw["quests"] = {"claimed": {"trophy_wall": 1, "family_nerava": 1, "campaign_nodes": 1},
		"counters": {"mode_wins_mirror": 2}, "daily": {"ids": ["daily_pvp"]}}
	var profile := Codec.decode(raw)
	var inventory := InventoryModel.from_dict(profile["inventory"])
	var state := StateModel.from_dict(profile["quests"])
	_check(inventory.balance("veskar") == 18 + 84 + 100 + 60
		and inventory.balance("nerava") == 84 + 48 + 100 + 60
		and inventory.balance("neutral") == 80, "v16 : seul le supplément des gains prouvés est crédité")
	_check(state.claimed_tier("fever_peak", false) == 2 and state.claimed_tier("trophy_wall", false) == 2
		and state.claimed_tier("family_sets:nerava", false) == 1
		and state.counter("mode_wins_mirror", false) == 2 and state.daily_ids == ["daily_pvp"],
		"v16 : les cartes déplacées et les anciennes familles ne sont pas redistribuées")
	_check(Codec.decode(profile) == profile and raw["quests"]["claimed"]["trophy_wall"] == 1,
		"v16 : rechargement idempotent sans modification de la source")


func _test_grouped_quests() -> void:
	PlayerData._apply_profile(Codec.starter_profile())
	var service := Service.new()
	var state := StateModel.new()
	state.bump("mode_wins_random", 3, false)
	state.bump("mode_wins_draft", 1, false)
	var inventory := InventoryModel.from_dict(PlayerData.inventory_dict())
	for family in ["sylkha", "enigma"]:
		inventory.unlock_god(family)
	for id in MonsterLoader.lineage_ids():
		if InventoryModel.affinity_of(id) in ["sylkha", "enigma"]:
			inventory.discover(id)
	PlayerData.commit_economy(inventory, null, state.to_dict())
	_check(not service.claim("special_modes")["ok"], "les victoires répétées ne remplacent pas le Miroir")
	service.record_event("campaign_result", {"winner": GameState.PLAYER_HUMAN, "mode": "mirror"})
	var view := service.view()
	var families := {}
	var modes := {}
	for item in view["unique"]:
		if item.has("families"):
			families = item
		if item.has("modes"):
			modes = item
	_check(families["claimable_tiers"] == 2 and modes["value"] == 3
		and service.badge()["claimable"] == view["claimable"], "une bannière par groupe, un reçu par famille")
	_check(service.claim("special_modes")["ok"] and not service.claim("special_modes")["ok"],
		"trois modes différents donnent une seule prime")
	var index: int = families["tier_index"]
	_check(service.claim("family_sets", index)["ok"] and not service.claim("family_sets", index)["ok"]
		and service.claim("family_sets")["ok"] and not service.claim("family_sets")["ok"]
		and PlayerData.souls("sylkha") == 160 and PlayerData.souls("enigma") == 160
		and PlayerData.souls("veskar") == 80, "les familles se récoltent hors ordre sans double clic")
	var page := QuestScene.instantiate()
	add_child(page)
	await get_tree().process_frame
	var closed: int = page.unique_list.get_child_count()
	page.unique_list.get_node("ToggleFinished").pressed.emit()
	await get_tree().process_frame
	_check(page.unique_list.get_child_count() == closed + 1 and page.unique_list.size.x <= page.scroll.size.x,
		"le journal replie les quêtes terminées et tient dans la largeur de la page")
	page.queue_free()
	await get_tree().process_frame
	PlayerData._apply_profile(Codec.starter_profile())


func _test_daily() -> void:
	var service := Service.new()
	PlayerData.commit_economy(InventoryModel.from_dict(PlayerData.inventory_dict()),
		null, StateModel.from_dict({}).to_dict())
	var view := service.view()
	var daily: Array = view.get("daily", [])
	var carriers := 0
	for entry in daily:
		if bool(entry.get("carrier", false)):
			carriers += 1
	_check(bool(view.get("ok", false)) and daily.size() == 3 and carriers == 1,
		"quêtes : trois quotidiennes sont tirées et une seule porte les bougies")
	var ids := _daily_ids(view)
	var inventory := InventoryModel.from_dict(PlayerData.inventory_dict())
	inventory.credit({"neutral": 500})
	PlayerData.commit_economy(inventory, null, PlayerData.quests_dict())
	_check(_daily_ids(service.view()) == ids and ids.size() == 3,
		"quêtes : le tirage du jour reste figé même si l'inventaire change")
	var previous := StateModel.from_dict(PlayerData.quests_dict())
	previous.day_index = Calendar.today() - 1
	PlayerData.commit_economy(InventoryModel.from_dict(PlayerData.inventory_dict()),
		null, previous.to_dict())
	var rolled := service.view()
	_check(int(rolled.get("day_index", -1)) == Calendar.today()
		and _daily_ids(rolled).size() == 3,
		"quêtes : un nouveau jour remplace le tirage et remet les compteurs à zéro")


func _test_claim() -> void:
	PlayerData._apply_profile(Codec.starter_profile())
	var state := StateModel.from_dict({})
	state.day_index = Calendar.today()
	var inventory := InventoryModel.from_dict(PlayerData.inventory_dict())
	for id in inventory.cards.keys():
		inventory.set_level(id, 2)
	PlayerData.commit_economy(inventory, null, state.to_dict())
	var service := Service.new()
	var souls_before := PlayerData.souls()
	var first := service.claim("n2_cards", 0)
	_check(bool(first.get("ok", false)) and PlayerData.souls() == souls_before + 100,
		"quêtes : réclamer un palier verse exactement sa récompense")
	var again := service.claim("n2_cards", 0)
	_check(not bool(again.get("ok", false)) and PlayerData.souls() == souls_before + 100,
		"quêtes : un second clic ne paie jamais deux fois")
	var missing := service.claim("n2_cards")
	_check(not bool(missing.get("ok", false)),
		"quêtes : un palier non atteint ne peut pas être réclamé")
	var entry := {}
	for candidate in service.view().get("unique", []):
		if str(candidate.get("id", "")) == "n2_cards":
			entry = candidate
	_check(int(entry.get("tier_index", -1)) == 1 and not bool(entry.get("claimable", true)),
		"quêtes : le palier réclamé laisse la place au suivant sans double paiement")


## Une clé historique sans date ne doit pas bloquer le même objectif demain.
func _test_recurring_daily_rewards() -> void:
	PlayerData._apply_profile(Codec.starter_profile())
	var before := PlayerData.souls()
	var paid := 0
	for day in [40, 41]:
		var state := StateModel.from_dict({})
		state.reset_daily(day, ["daily_pvp"], "daily_pvp")
		state.bump("pvp_matches", 100, true)
		var inventory := InventoryModel.from_dict(PlayerData.inventory_dict())
		inventory.mark_transaction("quest:daily_pvp:0")
		PlayerData.commit_economy(inventory, null, state.to_dict())
		var service := Service.new(day)
		var first := service.claim("daily_pvp")
		paid += int(first.get("souls", {}).get("neutral", 0))
		_check(bool(first.get("ok", false)) and not bool(first.get("already_paid", true))
			and int(first.get("souls", {}).get("neutral", 0)) > 0,
			"quotidiennes : le jour %d verse sa récompense malgré une ancienne clé" % day)
		PlayerData._apply_profile(Codec.decode(PlayerData.get_profile()))
		_check(not bool(service.claim("daily_pvp").get("ok", false)),
			"quotidiennes : recharger le profil ne permet pas un second paiement")
	_check(PlayerData.souls() == before + paid,
		"quotidiennes : deux journées paient deux récompenses")
	Service.new(40).view()
	_check(int(PlayerData.quests_dict().get("day_index", -1)) == 41,
		"quotidiennes : reculer l'horloge ne rouvre pas une journée réclamée")


func _prepare_card_rewards(already_received := false) -> void:
	PlayerData._apply_profile(Codec.starter_profile())
	var inventory := InventoryModel.from_dict(PlayerData.inventory_dict())
	inventory.unlocked_gods.erase("kharun")
	if already_received:
		inventory.set_level("la_veuve_suspendue", 2)
		inventory.pending_card_rewards["le_reliquaire_ambulant"] = true
	var state := StateModel.new()
	state.day_index = Calendar.today()
	state.bump("pvp_matches", 25, false)
	state.bump("campaign_wins", 40, false)
	state.bump("boss_wins", 15, false)
	state.activate("boss_cards", 0)
	PlayerData.commit_economy(inventory, null, state.to_dict())


func _test_rewards() -> void:
	_prepare_card_rewards()
	var service := Service.new()
	var card_claim := service.claim("pvp_cards")
	_check(bool(card_claim.get("ok", false)), "une carte exclusive s’obtient en solo")
	var deferred := service.claim("boss_cards")
	_check(bool(deferred.get("ok", false)) and bool(PlayerData.inventory_dict()
		.get("pending_card_rewards", {}).get("le_reliquaire_ambulant", false)),
		"une carte divine attend l’ouverture de sa section")
	_check(not service.claim("boss_cards", 0).get("ok", false),
		"le même palier exclusif ne paie qu’une fois")


func _test_card_reveals() -> void:
	_prepare_card_rewards()
	var reduced := Accessibility.reduced_motion
	Accessibility.reduced_motion = true
	var page := QuestScene.instantiate()
	add_child(page)
	await get_tree().process_frame
	page._claim("pvp_cards", 0)
	_check(not page.menu_swipe_allowed() and PlayerData.owns_monster("la_veuve_suspendue_n1")
		and _has_text(page._reveal, "NOUVELLE CARTE") and _has_text(page._reveal, "RARE   •   N1")
		and not _has_text(page._reveal, "Placé dans le coffre"),
		"Quêtes : révélation après attribution, sans mention du coffre pour une carte reçue")
	page._claim("boss_cards", 0)
	_check(PlayerData.pending_card_reward_count() == 0, "Quêtes : pas de deuxième récolte sous la révélation")
	page._close()
	await get_tree().process_frame
	page._claim("boss_cards", 0)
	_check(not page.menu_swipe_allowed() and _has_text(page._reveal, "Placé dans le coffre")
		and _has_text(page._reveal, "Le Reliquaire ambulant") and PlayerData.pending_card_reward_count() == 1
		and not PlayerData.owns_monster("le_reliquaire_ambulant_n1"),
		"Quêtes : une carte réservée est révélée dès sa récolte, même en mouvement réduit")
	page._close()
	await get_tree().process_frame
	_prepare_card_rewards(true)
	page._build()
	await get_tree().process_frame
	var saved_cards: Dictionary = PlayerData.inventory_dict()["cards"]
	var title := str(Config.definition("pvp_cards")["title"])
	for row in page.unique_list.get_children():
		if _has_text(row, title):
			var button := row.find_children("*", "Button", true, false)[0] as Button
			if not button.disabled:
				button.pressed.emit()
			break
	_check(not page.menu_swipe_allowed() and _has_text(page._reveal, "CARTE DE QUÊTE")
		and _has_text(page._reveal, "La Veuve suspendue")
		and PlayerData.inventory_dict()["cards"] == saved_cards,
		"Quêtes : Récolter révèle aussi une carte déjà évoluée et préserve son niveau")
	if not page.menu_swipe_allowed():
		page._close()
	await get_tree().process_frame
	page._claim("pvp_cards", 0)
	_check(page.menu_swipe_allowed(), "Quêtes : aucun rejeu pour un palier déjà récolté")
	page._claim("boss_cards", 0)
	_check(not page.menu_swipe_allowed() and _has_text(page._reveal, "Placé dans le coffre")
		and PlayerData.pending_card_reward_count() == 1,
		"Quêtes : une carte déjà réservée se révèle sans doublon dans le coffre")
	if not page.menu_swipe_allowed():
		page._close()
	await get_tree().process_frame
	page._reveal_cards([{"id": "le_roi_des_oubliettes_n1"}, {"id": "chamallow_n2"}])
	_check(_has_text(page._reveal, "LÉGENDAIRE   •   N1"), "Quêtes : première carte de la série")
	page._close()
	_check(_has_text(page._reveal, "QUÊTE SECRÈTE") and _has_text(page._reveal, "Chamallow costaud"),
		"Quêtes : la carte suivante conserve sa présentation secrète")
	page._close()
	_check(page.menu_swipe_allowed(), "Quêtes : retour au journal après la dernière carte")
	page.queue_free()
	Accessibility.reduced_motion = reduced
	await get_tree().process_frame


func _has_text(panel: Control, text: String) -> bool:
	if not is_instance_valid(panel):
		return false
	for label in panel.find_children("*", "Label", true, false):
		if label.is_visible_in_tree() and label.text == text:
			return true
	return false


func _test_sorting() -> void:
	PlayerData._apply_profile(Codec.starter_profile())
	var state := StateModel.from_dict({})
	state.day_index = Calendar.today()
	state.bump("perfect_rounds", 1, false)
	PlayerData.commit_economy(InventoryModel.from_dict(PlayerData.inventory_dict()),
		null, state.to_dict())
	var unique: Array = Service.new().view().get("unique", [])
	var ordered := not unique.is_empty() \
		and bool((unique[0] as Dictionary).get("claimable", false))
	var seen_unclaimable := false
	for raw_entry in unique:
		var entry: Dictionary = raw_entry
		if bool(entry.get("claimable", false)):
			if seen_unclaimable:
				ordered = false
		else:
			seen_unclaimable = true
	_check(ordered,
		"quêtes : les objectifs récoltables remontent en tête de liste")


func _test_card_tiers() -> void:
	var definition := Config.definition("feast_of_souls")
	var count := 0
	for tier in Rules.tiers(definition):
		count += (tier.get("cards", []) as Array).size()
	_check(count == 1, "une lignée exclusive n’est offerte qu’une fois")


func _test_badge_projection() -> void:
	var service := Service.new()
	var displayed := service.view()
	var revision := PlayerData.profile_revision()
	var badge := service.badge()
	_check(bool(badge["ok"]) and int(badge["claimable"]) == int(displayed["claimable"])
		and PlayerData.profile_revision() == revision,
		"quêtes : la pastille compte les mêmes paliers et relire le jour courant n’écrit rien")
	var definition := Config.definition("daily_pvp")
	definition["metric"] = "modified"
	_check(Config.definition("daily_pvp")["metric"] == "pvp_matches",
		"quêtes : le catalogue indexé conserve des copies indépendantes")


func _daily_ids(view: Dictionary) -> Array:
	var ids: Array = []
	for entry in view.get("daily", []):
		ids.append(str(entry.get("id", "")))
	return ids


func _test_daily_screen_clock() -> void:
	PlayerData._apply_profile(Codec.starter_profile())
	var today := Calendar.today()
	var state := StateModel.new()
	state.reset_daily(today, ["daily_pvp"], "daily_pvp")
	state.bump("pvp_matches", 1, true)
	PlayerData.commit_economy(InventoryModel.from_dict(PlayerData.inventory_dict()), null, state.to_dict())
	var date := {"day_index": today, "seconds_to_reset": 1}
	var page := QuestScene.instantiate()
	page._read_calendar = func(): return date
	var nav := page.get_node("BottomNav") as BottomNav
	nav._read_day = func(): return int(date["day_index"])
	add_child(page)
	await get_tree().process_frame
	var badge := nav.get_node("Tabs/QuestsButton/Badge/Count") as Label
	var initial_count := int(badge.text)
	_check(page.daily_list.get_child_count() == 1 and initial_count > 0,
		"quêtes : la page ouverte affiche le tirage et la pastille de la veille")
	date["day_index"] = today + 1
	date["seconds_to_reset"] = Calendar.SECONDS_PER_DAY
	page.get_node("DayCheck").timeout.emit()
	_check(int(PlayerData.quests_dict()["day_index"]) == today + 1
		and page.daily_list.get_child_count() == Config.daily_count()
		and int(badge.text) == initial_count - 1
		and page._daily_subtitle.text.ends_with("24 h 00"),
		"quêtes : à minuit le timer rafraîchit ensemble liste, pastille et compte à rebours")
	date["day_index"] = today + 3
	page.notification(NOTIFICATION_APPLICATION_RESUMED)
	_check(int(PlayerData.quests_dict()["day_index"]) == today + 3
		and page._displayed_day == today + 3 and nav._badge_day == today + 3,
		"quêtes : le retour au premier plan rattrape plusieurs jours de veille")
	date["day_index"] = today + 2
	page.get_node("DayCheck").timeout.emit()
	_check(page._displayed_day == today + 3 and page._daily_subtitle.text.ends_with("48 h 00"),
		"quêtes : le compte à rebours respecte le dernier jour si l’horloge recule")
	page.queue_free()
	await get_tree().process_frame
	_test_badge_outside_quests(today + 4)


func _test_badge_outside_quests(day: int) -> void:
	var clock := {"today": day - 1}
	var menu := Control.new()
	var nav := BottomNavScene.instantiate() as BottomNav
	nav._read_day = func(): return clock["today"]
	menu.add_child(nav)
	add_child(menu)
	clock["today"] = day
	nav.notification(NOTIFICATION_APPLICATION_FOCUS_IN)
	_check(nav._badge_day == day and int(PlayerData.quests_dict()["day_index"]) == day,
		"quêtes : la pastille se met à jour au retour sur un autre menu")
	menu.queue_free()


## Une première victoire par niveau, sans créditer les tirages divins variables.
## Le joueur atteint les objectifs de combat solo mais ne récolte ni PvP ni quotidienne.
func _test_solo_budget() -> void:
	var graph := CampaignContext.get_service().graph()
	var progress := CampaignProgressModel.new()
	var state := StateModel.new()
	var starter := Codec.starter_profile()
	var inventory := InventoryModel.from_dict(starter["inventory"])
	var campaign := CampaignContext.get_service()
	for node in graph.nodes():
		progress.mark_completed(node.id)
		var god: String = node.fixed_god_id()
		if god.is_empty():
			god = node.generator_god_id()
		var grant := CampaignRewardService.prepare_victory(inventory.to_dict(), null,
			campaign, node.id, true, 1, god)
		inventory = grant["inventory"]
		var increments := Events.increments("campaign_result", {
			"winner": GameState.PLAYER_HUMAN, "mode": node.game_mode(),
			"boss": node.is_boss() or node.is_mini_boss(), "series_complete": true,
			"series": CampaignNode.FORMAT_MARATHON if node.is_marathon() else node.series_format(),
			"score_local": 16, "score_opponent": 0})
		for metric in increments:
			state.bump(metric, increments[metric], false)
	CampaignContext.set_service_for_tests(CampaignServiceModel.new(
		graph, progress, CampaignStoreModel.new(CAMPAIGN_PATH), []))
	starter["stats"]["best_streak"] = 8
	starter["stats"]["total_captures"] = 1200
	starter["inventory"] = inventory.to_dict()
	starter["quests"] = state.to_dict()
	PlayerData._apply_profile(starter)
	var lab := EconomyService.new()
	var journal := Service.new()
	for god in MonsterLoader.get_all_gods():
		_check(lab.open_section(god["id"])["ok"], "budget : ouverture de " + str(god["id"]))
	# Alterner achats et récoltes pour détecter les cycles de déblocage.
	var cards := 0
	for step in 16:
		var changed := false
		for entry in journal.view()["unique"]:
			if not entry["claimable"]:
				continue
			var result := journal.claim(entry["id"], entry["tier_index"])
			if not result["ok"]:
				_check(false, "récolte impossible : " + str(entry["id"]))
				return
			cards += result["cards"].size()
			changed = true
		for id in MonsterLoader.lineage_ids():
			var level := int(PlayerData.card_entry(id)["unlocked_level"])
			if level < MonsterLoader.lineage_max_level(id) and lab.improve_card(id, level)["ok"]:
				changed = true
		if not changed:
			break
	var missing := []
	for id in MonsterLoader.lineage_ids():
		if int(PlayerData.card_entry(id)["unlocked_level"]) != MonsterLoader.lineage_max_level(id):
			missing.append(id)
	_check(cards == 10 and missing.is_empty(), "budget solo : 10 exclusives et collection maximale, manquent %s" % [missing])
	var balances: Dictionary = PlayerData.inventory_dict()["souls_by_family"]
	_check(balances == {"neutral": 414, "veskar": 204, "nerava": 215, "kharun": 207,
		"ilyr": 189, "sylkha": 187, "enigma": 211}, "soldes après tous les achats solo : %s" % [balances])
