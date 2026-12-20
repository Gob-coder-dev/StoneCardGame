extends "res://tests/support/CombatTestSuite.gd"

const Fixture := preload("res://tests/support/PlayerProfileFixture.gd")
const Secrets := preload("res://scripts/domain/quests/PantheonSecrets.gd")
const Journal := preload("res://scripts/application/quests/QuestService.gd")
const Grid := preload("res://scripts/ui/collection/CollectionGrid.gd")
const Fingerprint := preload("res://scripts/engine/StateFingerprint.gd")
const N1 := "chamallow_n1"
const N2 := "chamallow_n2"


func run() -> void:
	var fixture := Fixture.new()
	_test_quests()
	_test_placement()
	_test_swarm_neighbors()
	_test_pvp()
	fixture.restore()


func _test_quests() -> void:
	var journal := Journal.new()
	var grid := Grid.new(null, null, null)
	grid.set_preview_level(4)
	var before := journal.view()
	_check(journal.badge()["secret"] == 0 and not journal.claim(Secrets.FIRST)["ok"]
		and not PlayerData.owns_monster(N1) and not str(grid._displayed_monsters()).contains("chamallow"),
		"Secrets : ni quête ni silhouette ni attribution sur ancien profil")
	var ids := []
	for god in MonsterLoader.get_all_gods():
		ids.append(god["id"])
	var raw := PlayerData.get_profile()
	for id in ids:
		raw["pantheon"][id] = []
	PlayerData._apply_profile(raw)
	_check(journal.badge()["secret"] == 1 and journal.view()["unique"].size() == before["unique"].size() + 1
		and not journal.claim(Secrets.SECOND)["ok"], "Secrets : six victoires Sans dieu suffisent pour la première")
	for id in ids:
		raw["pantheon"][id] = ids.duplicate()
	PlayerData._apply_profile(raw)
	_check(journal.badge()["secret"] == 1 and not journal.claim(Secrets.SECOND)["ok"],
		"Secrets : 36 médailles rétroactives respectent l’ordre des révélations")
	var path := PlayerData._save_path
	PlayerData._save_path = path + "/inaccessible.json"
	_expect_log("PlayerData: profil non enregistré")
	var failed := journal.claim(Secrets.FIRST)
	PlayerData._save_path = path
	_check(not failed["ok"] and not PlayerData.owns_monster(N1) and journal.badge()["secret"] == 1,
		"Secrets : une écriture refusée laisse la quête récoltable")
	var first := journal.claim(Secrets.FIRST)
	PlayerData.load_save()
	_check(first.get("secret") == N1 and PlayerData.owns_monster(N1) and not PlayerData.owns_monster(N2)
		and journal.badge()["secret"] == 2 and not journal.claim(Secrets.FIRST)["ok"]
		and not str(grid._displayed_monsters()).contains(N2), "Secrets : N1 seule, même en aperçu maximal")
	_check(not EconomyService.new().improve_card("chamallow", 1)["ok"],
		"Secrets : impossible de fabriquer la deuxième forme")
	var second := journal.claim(Secrets.SECOND)
	PlayerData.load_save()
	_check(second.get("secret") == N2 and PlayerData.owns_monster(N2) and PlayerData.owns_monster(N1)
		and not journal.claim(Secrets.SECOND)["ok"] and journal.badge()["secret"] == 0,
		"Secrets : récupération unique et persistante des deux formes")
	_check(DeckRules.deck_cost(MonsterLoader, [N1]) == 0 and DeckRules.deck_cost(MonsterLoader, [N2]) == 20
		and not DeckRules.validate_deck(MonsterLoader, [N1, N2], false)["valid"]
		and DeckRules.validate_deck(MonsterLoader, [N2], false, "veskar")["valid"],
		"Secrets : coûts, neutralité et unicité de la lignée")


func _test_placement() -> void:
	var state := _state_with_hands([N2], ["fx_miasma_column"])
	state.ai_god_id = "nerava"
	_force_instance(state, 1, 0, "fx_wall", 1)
	_force_instance(state, 0, 1, "fx_ranged", 2)
	_force_instance(state, 2, 1, "fx_miasma_row", 2)
	_force_instance(state, 2, 2, "fx_plain", 1)
	_force_instance(state, 0, 0, "fx_miasma_column", 2)
	# Deux monstres déjà capturés : c'est leur camp actuel qui compte.
	state.get_cell(1, 0)["placed_by"] = 2
	state.get_cell(0, 1)["placed_by"] = 1
	var ally: BattleMonster = state.get_cell(1, 0)["monster"]
	var diagonal: BattleMonster = state.get_cell(0, 0)["monster"]
	var distant: BattleMonster = state.get_cell(2, 2)["monster"]
	var caster: BattleMonster = state.get_cell(2, 1)["monster"]
	var ranged: BattleMonster = state.get_cell(0, 1)["monster"]
	ally.random_blades["top"] = 1
	ally.coin_flipped = true
	diagonal.miasma_targets = 1 << state.index_of(1, 0)
	caster.miasma_targets = 1 << state.index_of(2, 2)
	ally.miasma_weakness = 1
	distant.miasma_weakness = 1
	var placed := CombatResolver.place_monster(state, 1, 1, N2, 1)
	_check(placed["success"] and ranged.neutralized and caster.neutralized
		and not diagonal.neutralized and not distant.neutralized and _sum(ranged.long_blades) == 0,
		"Anti-pouvoir : seuls les ennemis adjacents sont neutralisés avant l’attaque")
	_check(not ally.neutralized and _sum(ally.shields) == 4 and _sum(ally.random_blades) == 1
		and ally.coin_flipped and _sum(ally.base_blades) == 4,
		"Anti-pouvoir : un allié capturé conserve ses pouvoirs et ses symboles")
	_check(ally.weakness() == 1 and diagonal.miasma_targets == 1 << state.index_of(1, 0),
		"Anti-pouvoir : le Miasme d’une source en diagonale reste sur l’allié adjacent")
	_check(distant.weakness() == 0 and caster.miasma_targets == 0,
		"Anti-pouvoir : le Miasme de la source neutralisée disparaît même à distance")
	CombatResolver.finish_move(state, 1, 1, 1)
	var copy := state.clone_for_ai()
	_check(copy.get_cell(0, 1)["monster"].neutralized and state.get_cell(0, 1)["owner"] == 1,
		"Anti-pouvoir : reste actif après capture et copie IA")
	var key := Fingerprint.of(state)
	ranged.neutralized = false
	_check(Fingerprint.of(state) != key, "Anti-pouvoir : état inclus dans la synchronisation")
	ranged.neutralized = true
	CombatResolver.place_monster(state, 3, 0, "fx_miasma_column", 2)
	_check(ally.weakness() == 2, "Anti-pouvoir : un nouveau Miasme se cumule avec le précédent")


func _test_swarm_neighbors() -> void:
	var swarm := _state_with_hands([], [N2])
	swarm.human_god_id = "sylkha"
	swarm.ai_god_id = "sylkha"
	for col in 3:
		_force_instance(swarm, 0, col, "fx_swarm_okuni_a", 2)
		_force_instance(swarm, 2, col, "fx_swarm_okuni_b", 1)
	CombatResolver.recalculate_swarm(swarm)
	var ally: BattleMonster = swarm.get_cell(0, 1)["monster"]
	var enemy: BattleMonster = swarm.get_cell(2, 1)["monster"]
	var before := ally.swarm_blades.duplicate()
	_check(CombatResolver.swarm_links(swarm).size() == 4 and _sum(before) > 0,
		"Anti-pouvoir : les deux camps ont chacun deux liaisons avant la pose")
	CombatResolver.place_monster(swarm, 1, 1, N2, 2)
	_check(enemy.neutralized and _sum(enemy.swarm_blades) == 0
		and CombatResolver.swarm_links(swarm).size() == 2,
		"Anti-pouvoir : seul le pont adverse de Sylkha est rompu")
	CombatResolver.finish_move(swarm, 1, 1, 2)
	_check(not ally.neutralized and ally.swarm_blades == before
		and CombatResolver.swarm_links(swarm).size() == 2,
		"Anti-pouvoir : le pont allié et ses feuilles restent intacts après l’attaque")
	_force_instance(swarm, 1, 2, "fx_wall", 1)
	_check(not swarm.get_cell(1, 2)["monster"].neutralized, "Anti-pouvoir : aucune aura après la pose")


func _test_pvp() -> void:
	var rules := PvpLobbyRules.normalized({"mode": "draft", "ready_one": true, "ready_two": true})
	var changed := PvpLobbyRules.apply_change(rules, "secret_level", 2, true)
	var shared: Dictionary = changed["config"]
	_check(changed["ok"] and not shared["ready_one"] and not shared["ready_two"]
		and not PvpLobbyRules.apply_change(rules, "secret_level", 1, false)["ok"]
		and PvpLobbyRules.apply_change(shared, "mode", "classic", true)["config"]["secret_level"] == 0,
		"PvP : partage réservé à l’hôte, confirmations effacées et retour au classique")
	var payload := {"mode": "draft", "power_tier": 4, "rules_revision": 1, "series": "ft1", "secret_level": 2}
	var valid := LanProtocol.validate(LanProtocol.KIND_RULES_UPDATE, payload)
	payload["secret_level"] = 3
	_check(valid["ok"] and not LanProtocol.validate(LanProtocol.KIND_RULES_UPDATE, payload)["ok"],
		"PvP : contrôle de la règle transmise")
	var base := LoadoutGenerator.new()
	var limited := LoadoutGenerator.new(MonsterLoader.get_all_monsters(1))
	_check(base.card(N1).is_empty() and not limited.card(N1).is_empty() and limited.card(N2).is_empty()
		and not PvpLoadoutFactory.permits_cards([N1], rules) and PvpLoadoutFactory.permits_cards([N2], shared),
		"Secrets : les tirages de campagne et les invitations respectent le niveau autorisé")
	var factory := PvpLoadoutFactory.new(2)
	var seen := {}
	for generation in range(1, 50):
		var result := factory.draft(generation, 4, {"god_id":"veskar"}, {"god_id":"nerava"}, 30)
		if not result["ok"]:
			break
		var draft: DraftEngine = result["draft"]
		var first := draft.offers_for(1)
		if not (first[1] in [N1, N2]):
			continue
		draft.choose(1, first[1])
		draft.choose(2, first[0])
		_check(draft.public_state(1)["offers_two"].is_empty() and draft.public_state(2)["offers_one"].is_empty(),
			"Secrets : la deuxième paire ne révèle pas le choix adverse")
		draft.auto_complete()
		_check(draft.result()["ok"] and draft.generator.deck_cost_sum(draft.deck(1)) == draft.total_quarters(),
			"Secrets : budgets égaux même pour deux choix différents")
		if seen.is_empty():
			_test_network_draft(generation, shared, first[1])
		seen[first[1]] = true
		if seen.size() == 2:
			break
	_check(seen.size() == 2, "Secrets : chaque forme peut être proposée en Sélection")


func _test_network_draft(generation: int, rules: Dictionary, id: String) -> void:
	var fake := preload("res://tests/support/FakeLanTransport.gd")
	var server := fake.new()
	var guest := fake.new()
	server.local_id = 1
	guest.local_id = 2
	server.remote = guest
	guest.remote = server
	var host := LanSeriesCoordinator.new()
	var client := LanSeriesCoordinator.new()
	var a := {"name": "Hote", "god_id": "veskar", "deck": []}
	var b := {"name": "Invite", "god_id": "nerava", "deck": []}
	host.attach(server, true, 1, 2, a, b, rules, generation - 104729)
	client.attach(guest, false, 2, 0, b, a, rules)
	var started := host.host_start_series()
	_check(started and client.choose_local(id) and client.public_state()["draft"]["offers_one"].is_empty(),
		"PvP : l’invité peut choisir Chamallow et reçoit sa deuxième paire en privé")
	for flow in [client, host]:
		for i in DeckRules.DECK_SIZE:
			var offers: Array = flow.public_state()["draft"].get("own_offers", [])
			if offers.is_empty() or not flow.choose_local(offers[0]):
				break
	_check(client.public_state()["own_loadout"].get("deck", []).has(id)
		and host.confirm_local() and client.confirm_local()
		and client.public_state()["phase"] == MatchRules.PHASE_IN_MATCH,
		"PvP : deux choix différents débouchent sur la même manche")
	host.close()
	client.close()
