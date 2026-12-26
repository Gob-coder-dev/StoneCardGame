## Duels du Panthéon avec les vraies sessions, un profil isolé et les modèles livrés.
extends "res://tests/support/CombatTestSuite.gd"

const Challenges := preload("res://scripts/application/campaign/BossChallenges.gd")
const Progress := preload("res://scripts/domain/BossChallengeProgress.gd")
const Fixture := preload("res://tests/support/PlayerProfileFixture.gd")
const Codec := preload("res://scripts/data/PlayerSaveCodec.gd")
const Result := preload("res://scenes/menus/Result.tscn")
const NEUTRAL := ["avortons_des_caves_n1", "mordeur_des_combles_n1", "rampant_des_fosses_n1",
	"gueule_de_travers_n1", "ogre_droitier_n1", "le_drape_du_seuil_n1", "mache_mur_n1", "ecorche_angle_n1"]


func run() -> void:
	var fixture := Fixture.new()
	var preview := Challenges.preview_enabled()
	ProjectSettings.set_setting(Challenges.PREVIEW_SETTING, true)
	BattleContext.clear_campaign_node()
	_test_profile()
	_test_decks()
	_test_defeat_and_abandon()
	await _test_medal_retry()
	_test_replay_and_godless()
	_test_secret_discovery()
	BattleContext.clear_campaign_node()
	ProjectSettings.set_setting(Challenges.PREVIEW_SETTING, preview)
	fixture.restore()


func _test_profile() -> void:
	var raw := PlayerData.get_profile()
	raw.erase("pantheon")
	raw["save_version"] = 14
	raw["stats"]["wins"] = 17
	var migrated := Codec.decode(raw)
	_check(Codec.is_complete(raw) and migrated["stats"]["wins"] == 17 and migrated["pantheon"].is_empty(),
		"Panthéon : la version 14 conserve les statistiques sans inventer de médailles")
	var gods := DivineCatalog.gods(DivineCatalog.PANTHEON)
	var progress := Progress.normalize({"ilyr": [], "intrus": [], "sylkha": 9,
		"nerava": ["kharun", null, "kharun", "intrus"]}, gods)
	_check(progress == {"ilyr": [], "nerava": ["kharun"]}, "Panthéon : validation des identifiants")
	for opponent in gods:
		for player in gods:
			progress = Progress.with_victory(progress, opponent["id"], player["id"])
	raw["pantheon"] = progress
	_check(progress.size() == 6 and Progress.medal_count(progress) == 36
		and Codec.decode(raw)["pantheon"] == progress, "Panthéon : 36 couples uniques, dont les six duels contre soi")
	var before := PlayerData.pantheon_results()
	PlayerData.record_match({"winner": 1, "campaign_victory": true, "player_god_id": "veskar",
		"opponent_god_id": "nerava", "series": "ft3"})
	_check(PlayerData.pantheon_results() == before, "Panthéon : une victoire ordinaire ne donne rien")


func _test_decks() -> void:
	_check(PlayerData.set_player_deck(NEUTRAL) and not Challenges.begin("veskar").is_empty()
		and BattleContext.challenge_ai == null, "Panthéon : huit neutres refusés avec un dieu équipé")
	var mixed := NEUTRAL.duplicate()
	mixed[0] = "de_boiteux_n1"
	_check(PlayerData.set_player_deck(mixed) and Challenges.deck_problem().is_empty(),
		"Panthéon : une carte de la famille suffit")


func _begin(id: String) -> bool:
	var problem := Challenges.begin(id)
	_check(problem.is_empty(), "Panthéon : lancement de %s (%s)" % [id, problem])
	return problem.is_empty()


func _play(winner: int) -> Error:
	var mine := 9 if winner == 1 else 7
	var theirs := 9 if winner == 2 else 7
	BattleContext.prepare_result(winner, mine, theirs, 0)
	BattleContext.record_mode_round(winner, mine, theirs)
	var error := BattleContext.persist_result()
	if error == OK and BattleContext.campaign_series_pending():
		BattleContext.prepare_next_mode_round()
	return error


func _test_defeat_and_abandon() -> void:
	if not _begin("nerava"):
		return
	for winner in [1, 0, 1, 2, 2, 2]:
		_play(winner)
	_check(PlayerData.pantheon_results().is_empty() and not BattleContext.campaign_series_pending(),
		"Panthéon : deux manches gagnées et une égalité ne suffisent pas")
	_check(Challenges.revealed_deck("nerava").is_empty(),
		"Panthéon : une série perdue ne révèle aucune carte")
	if not _begin("ilyr"):
		return
	_play(1)
	_check(BattleContext.abandon_campaign_series()["ok"] and PlayerData.pantheon_results().is_empty(),
		"Panthéon : abandon sans victoire")


func _test_medal_retry() -> void:
	if not _begin("veskar"):
		return
	_play(1)
	_play(1)
	var before := PlayerData.get_profile()
	var path: String = PlayerData._save_path
	PlayerData._save_path = path + "/inaccessible.json"
	_expect_log("PlayerData: profil non enregistré")
	var error := _play(1)
	PlayerData._save_path = path
	var page := Result.instantiate()
	add_child(page)
	_check(error != OK and PlayerData.get_profile() == before and not page.rewards.visible
		and page.retry_save_btn.visible, "Panthéon : aucune médaille publiée si l'écriture échoue")
	_check(Challenges.revealed_deck("veskar").is_empty(),
		"Panthéon : attendre la sauvegarde de la victoire pour révéler le deck")
	page.retry_save_btn.pressed.emit()
	await get_tree().process_frame
	_check(page.rewards.visible and page.reward_cards.get_child_count() == 1
		and not str(page._series_view["caption"]).contains("FT3") and BattleContext.earned_pantheon_medal(),
		"Panthéon : la médaille apparaît après le réessai sur la même page")
	_check(BattleContext.persist_result() == OK and PlayerData.stats["wins"] == before["stats"]["wins"] + 1
		and PlayerData.quests_dict() == before["quests"] and PlayerData.inventory_dict() == before["inventory"],
		"Panthéon : un seul enregistrement sans prime de campagne")
	page.queue_free()
	await get_tree().process_frame
	PlayerData.load_save()
	_check(PlayerData.pantheon_results() == {"veskar": ["veskar"]},
		"Panthéon : victoire contre soi conservée au rechargement")
	_check(Challenges.revealed_deck("veskar") == BattleContext.current_opponent()["deck"]
		and Challenges.revealed_deck("nerava").is_empty(),
		"Panthéon : seul le deck réellement vaincu est révélé après rechargement")


func _test_replay_and_godless() -> void:
	if not _begin("veskar"):
		return
	for i in 3:
		_play(1)
	_check(not BattleContext.earned_pantheon_medal() and Progress.medal_count(PlayerData.pantheon_results()) == 1,
		"Panthéon : aucune nouvelle médaille pour une revanche identique")
	_check(PlayerData.set_player_god("") and PlayerData.set_player_deck(NEUTRAL),
		"Panthéon : deck Sans dieu complet")
	if not _begin("kharun"):
		return
	for i in 3:
		_play(1)
	PlayerData.load_save()
	_check(not BattleContext.earned_pantheon_medal()
		and PlayerData.pantheon_results() == {"veskar": ["veskar"], "kharun": []},
		"Panthéon : Sans dieu marque la victoire sans médaille et conserve les acquis")
	_check(Challenges.revealed_deck("kharun") == BattleContext.current_opponent()["deck"],
		"Panthéon : la victoire Sans dieu révèle les huit cartes jouées")
	PlayerData.set_player_god("veskar")
	if not _begin("kharun"):
		return
	# Le dieu réellement joué reste celui de la session, y compris si le profil change.
	PlayerData.set_player_god("")
	for i in 3:
		_play(1)
	_check(BattleContext.earned_pantheon_medal() and PlayerData.pantheon_results()["kharun"] == ["veskar"],
		"Panthéon : la victoire Sans dieu peut ensuite être complétée avec le dieu de la session")


func _test_secret_discovery() -> void:
	var profile := PlayerData.get_profile()
	for god in DivineCatalog.gods(DivineCatalog.PANTHEON):
		if god["id"] != "ilyr":
			profile["pantheon"][god["id"]] = []
	PlayerData._apply_profile(profile)
	PlayerData.set_player_god("")
	PlayerData.set_player_deck(NEUTRAL)
	if not _begin("ilyr"):
		return
	for i in 3:
		_play(1)
	_check(BattleContext.completed_secret_quest() and not BattleContext.earned_pantheon_medal()
		and not PlayerData.owns_monster("chamallow_n1"),
		"Panthéon : la sixième victoire Sans dieu annonce la quête et attend la récolte")
	if not _begin("ilyr"):
		return
	for i in 3:
		_play(1)
	_check(not BattleContext.completed_secret_quest(), "Panthéon : une revanche ne répète pas la découverte")
