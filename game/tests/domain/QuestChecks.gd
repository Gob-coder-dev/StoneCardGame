## Contrats des quêtes : horloge locale, tirage déterministe, paliers cumulatifs,
## réclamation atomique et format de sauvegarde courant.
extends "res://tests/support/CombatTestSuite.gd"

const Codec := preload("res://scripts/data/PlayerSaveCodec.gd")
const Config := preload("res://scripts/data/quests/QuestConfig.gd")
const Calendar := preload("res://scripts/domain/quests/QuestCalendar.gd")
const StateModel := preload("res://scripts/domain/quests/QuestState.gd")
const Rules := preload("res://scripts/domain/quests/QuestRules.gd")
const DrawModel := preload("res://scripts/domain/quests/QuestDraw.gd")
const Service := preload("res://scripts/application/quests/QuestService.gd")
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
	_prepare_unlocked_content()
	_test_calendar()
	_test_configuration()
	_test_draw()
	_test_tiers()
	_test_state_round_trip()
	_test_save_format()
	_test_daily()
	_test_recurring_daily_rewards()
	_test_claim()
	_test_rewards()
	await _test_card_reveals()
	_test_sorting()
	_test_card_tiers()
	_test_badge_projection()
	await _test_daily_screen_clock()
	CampaignContext.reset_for_tests()
	for suffix in ["", ".tmp", ".unreadable"]:
		if FileAccess.file_exists(CAMPAIGN_PATH + suffix):
			DirAccess.remove_absolute(CAMPAIGN_PATH + suffix)
	fixture.restore()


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
	state.bump("upgrades", 1, false)
	PlayerData.commit_economy(InventoryModel.from_dict(PlayerData.inventory_dict()),
		null, state.to_dict())
	var service := Service.new()
	var souls_before := PlayerData.souls()
	var first := service.claim("upgrades")
	_check(bool(first.get("ok", false)) and PlayerData.souls() == souls_before + 100,
		"quêtes : réclamer un palier verse exactement sa récompense")
	var again := service.claim("upgrades")
	_check(not bool(again.get("ok", false)) and PlayerData.souls() == souls_before + 100,
		"quêtes : un second clic ne paie jamais deux fois")
	var missing := service.claim("n2_cards")
	_check(not bool(missing.get("ok", false)),
		"quêtes : un palier non atteint ne peut pas être réclamé")
	var entry := {}
	for candidate in service.view().get("unique", []):
		if str(candidate.get("id", "")) == "upgrades":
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
	state.bump("upgrades", 10, false)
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
