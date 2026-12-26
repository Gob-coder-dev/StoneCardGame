## ResultController.gd
## Écran de résultat après une partie. En campagne, la victoire propose les
## niveaux suivants sous forme de cartes qui déposent le joueur sur la carte
## avec la fiche du niveau ouverte ; une série non terminée propose la manche
## suivante.
extends Control

const Routes := preload("res://scripts/ui/GameRoutes.gd")
const EncounterPresenter := preload("res://scripts/ui/campaign/CampaignEncounterPresenter.gd")
const TouchButtonModel := preload("res://scripts/ui/input/TouchButton.gd")
const SeriesPresenter := preload("res://scripts/ui/result/SeriesResultPresenter.gd")
const Challenges := preload("res://scripts/application/campaign/BossChallenges.gd")
const Medal := preload("res://scripts/ui/pantheon/PantheonMedal.gd")

## Deux cartes par ligne sur le canevas 1080. Si un nom de niveau dépasse cette
## longueur, les noms sont retirés partout plutôt que tronqués inégalement.
const NEXT_LEVEL_CARD_WIDTH := 420.0
const NEXT_LEVEL_CARD_HEIGHT := 128.0
const NEXT_LEVEL_NAME_MAX_CHARS := 24
const NEXT_LEVELS_PER_ROW := 2
## Le bloc forme sa propre carte pour se détacher de la récompense ; les cartes
## de niveau gardent un contour épais pour rester lisibles sur fond sombre.
const NEXT_LEVELS_GOLD := Color(1, 0.82, 0.48)
const NEXT_LEVELS_BG := Color(0.075, 0.062, 0.086, 0.94)
const NEXT_LEVEL_BORDER_WIDTH := 5
## Le ton « danger » du thème est trop sombre pour être lu sur le fond des
## boutons : l'abandon prend un corail franc, réservé à cette action.
const ABANDON_TEXT_COLOR := Color("#ff6f61")
## Pause de lisibilité avant le dialogue de conclusion : le joueur voit
## d'abord le verdict et ses récompenses. Même rythme que les dialogues guidés.
const VICTORY_DIALOGUE_BEAT := 0.65

@onready var result_label: Label = $VBoxCenter/ResultCard/Content/ResultLabel
@onready var score_label: Label = $VBoxCenter/ResultCard/Content/ScoreLabel
@onready var reward_divider: ColorRect = $VBoxCenter/ResultCard/Content/RewardDivider
@onready var rewards: VBoxContainer = $VBoxCenter/ResultCard/Content/Rewards
@onready var lab_reward: Label = $VBoxCenter/ResultCard/Content/Rewards/LabUpgrade
@onready var reward_soul_row: HFlowContainer = $VBoxCenter/ResultCard/Content/Rewards/SoulRow
@onready var reward_cards: HBoxContainer = $VBoxCenter/ResultCard/Content/Rewards/Cards
@onready var background: MenuBackground = $Background
@onready var next_btn: Button = $VBoxCenter/NextButton
@onready var replay_btn: Button = $VBoxCenter/ReplayButton
@onready var level_btn: Button = $VBoxCenter/LevelsButton
@onready var menu_btn: Button = $VBoxCenter/MainMenuButton
@onready var save_status: Label = $VBoxCenter/SaveStatus
@onready var retry_save_btn: Button = $VBoxCenter/RetrySaveButton
@onready var next_levels: PanelContainer = $VBoxCenter/NextLevels
@onready var next_levels_title: Label = $VBoxCenter/NextLevels/Column/Title
@onready var next_levels_rows: VBoxContainer = $VBoxCenter/NextLevels/Column/Rows
## Ces deux composants sont typés dynamiquement : leurs scripts sont chargés
## par la scène, sans dépendre du cache des classes globales du projet.
@onready var series_card = $VBoxCenter/SeriesResultCard
@onready var abandon_btn: Button = $VBoxCenter/AbandonButton
@onready var abandon_popup = $ConfirmPopup

## Navigation injectable : les tests vérifient la destination réelle sans
## changer de scène. Vide en jeu, la scène est alors ouverte normalement.
var scene_changer: Callable = Callable()
## Surchargeable par les tests pour ne pas dépendre d'un rythme réel.
var victory_dialogue_beat := VICTORY_DIALOGUE_BEAT

var _campaign := false
var _challenge := false
var _player_name := ""
var _opponent_name := ""
## État public de la série de campagne et sa vue d'affichage. Vides hors FT2/FT3.
var _series: Dictionary = {}
var _series_view: Dictionary = {}


func _ready() -> void:
	next_btn.pressed.connect(_on_next_level)
	replay_btn.pressed.connect(_on_replay)
	level_btn.pressed.connect(_on_level_select)
	menu_btn.pressed.connect(_on_menu)
	retry_save_btn.pressed.connect(_on_retry_save)
	abandon_btn.pressed.connect(_on_abandon)
	abandon_popup.confirmed.connect(_on_abandon_confirmed)
	abandon_btn.add_theme_color_override("font_color", ABANDON_TEXT_COLOR)

	_campaign = BattleContext.has_campaign_node()
	_challenge = BattleContext.challenge_ai != null
	_player_name = PlayerData.player_name
	_opponent_name = UIFormat.campaign_combatant_name(BattleContext.current_opponent())
	_series = BattleContext.campaign_series_state() if _campaign or _challenge else {}
	_series_view = _build_series_view()
	_apply_outcome()
	_apply_campaign_copy()
	next_levels.add_theme_stylebox_override("panel", UITheme.panel_style(
		NEXT_LEVELS_BG, NEXT_LEVELS_GOLD, 2, 22))
	_refresh_actions()
	_refresh_next_levels()
	_refresh_save_status()
	_refresh_reward()
	StoryService.register_anchor("result.home", menu_btn)
	StoryService.register_anchor("result.replay", replay_btn)
	StoryService.notify_screen(Routes.CAMPAIGN_RESULT)
	_play_story_victory()


## Une victoire confirmée peut clore un chapitre du scénario. La séquence est
## lue par-dessus le résultat et ne se rejoue pas : le déclencheur est `once`.
## Elle attend la fin de la pause pour laisser le verdict s'afficher seul.
func _play_story_victory() -> void:
	if not _campaign or not BattleContext.last_result_saved or not BattleContext.campaign_victory_confirmed():
		return
	if BattleContext.campaign_marathon != null:
		StoryService.play_sequence("final_marathon_victory")
		return
	await get_tree().create_timer(victory_dialogue_beat).timeout
	## Le joueur a pu quitter le résultat pendant la pause : le dialogue ne doit
	## alors pas s'ouvrir par-dessus l'écran suivant.
	if not is_inside_tree() or is_queued_for_deletion():
		return
	StoryService.play_level_won(BattleContext.campaign_node_id, "win")


## Une série de campagne FT2/FT3 a sa propre vue ; les autres rencontres gardent
## le résultat classique sans cadre de série.
func _build_series_view() -> Dictionary:
	var marathon := BattleContext.campaign_marathon
	if _campaign and marathon != null:
		var title := _classic_title(marathon.winner if marathon.is_finished() else BattleContext.last_winner)
		if not marathon.is_finished():
			title = "MANCHE %d %s" % [marathon.round_number(),
				"GAGNÉE" if BattleContext.last_winner == GameState.PLAYER_HUMAN else "ÉGALITÉ"]
		return {
			"finished": marathon.is_finished(),
			"title": title,
			"round_score": SeriesPresenter.score_line(BattleContext.last_score_human,
				BattleContext.last_score_ai, true, _player_name, _opponent_name),
			"score": "%d / %d victoires" % [marathon.wins, marathon.round_count()],
			"caption": "Marathon du Pr. Stone",
			"note": "Marathon abandonné" if marathon.abandoned else "",
		}
	if not SeriesPresenter.is_series(_series):
		return {}
	var view := SeriesPresenter.view(_series, {
		"winner": BattleContext.last_winner,
		"score_one": BattleContext.last_score_human,
		"score_two": BattleContext.last_score_ai,
	}, GameState.PLAYER_ONE, _player_name, _opponent_name)
	if _challenge:
		view["caption"] = ""
		if BattleContext.last_result_saved and bool(view.get("local_won", false)):
			var opponent := BattleContext.effective_opponent_god_id()
			var player := BattleContext.effective_player_god_id()
			var winner := str(MonsterLoader.get_god(player).get("name", "Sans dieu"))
			var medals: Array = PlayerData.pantheon_results().get(opponent, [])
			view["caption"] = "%s contre %s" % [winner, _opponent_name]
			view["note"] = "%d/%d médailles" % [medals.size(), DivineCatalog.ids(DivineCatalog.PANTHEON).size()]
	return view


## Verdict, cadre de série, score de manche et décor suivent le même vainqueur :
## la manche en cours, ou la série entière quand elle est terminée.
func _apply_outcome() -> void:
	var winner := _effective_winner()
	if _series_view.is_empty():
		result_label.text = _classic_title(winner)
		series_card.hide_view()
		score_label.text = SeriesPresenter.score_line(BattleContext.last_score_human,
			BattleContext.last_score_ai, true, _player_name, _opponent_name)
	else:
		result_label.text = str(_series_view["title"])
		series_card.show_view(_series_view)
		score_label.text = str(_series_view["round_score"])
	_apply_background(winner)
	_play_result_sound(winner)


func _effective_winner() -> int:
	if _campaign and BattleContext.campaign_marathon != null \
			and BattleContext.campaign_marathon.is_finished():
		return BattleContext.campaign_marathon.winner
	if not _series_view.is_empty() and bool(_series_view.get("finished", false)):
		return int(_series.get("winner", GameState.PLAYER_NONE))
	return BattleContext.last_winner


static func _classic_title(winner: int) -> String:
	match winner:
		GameState.PLAYER_HUMAN:
			return "VICTOIRE !"
		GameState.PLAYER_AI:
			return "DÉFAITE..."
	return "ÉGALITÉ"


func _apply_background(winner: int) -> void:
	if winner == GameState.PLAYER_HUMAN:
		background.set_result_victory(MonsterLoader.get_god(BattleContext.effective_player_god_id()))
	elif winner == GameState.PLAYER_AI:
		background.set_result_defeat(MonsterLoader.get_god(BattleContext.effective_opponent_god_id()))
	else:
		background.set_result_draw(MonsterLoader.get_god(BattleContext.effective_player_god_id()),
			MonsterLoader.get_god(BattleContext.effective_opponent_god_id()))


## Une manche intermédiaire de série ne doit jamais jouer le verdict final.
func _play_result_sound(winner: int) -> void:
	if (_campaign or _challenge) and BattleContext.campaign_series_pending():
		match winner:
			GameState.PLAYER_HUMAN:
				Audio.play_jingle(AudioCatalog.SFX_ROUND_WON)
			GameState.PLAYER_AI:
				Audio.play_jingle(AudioCatalog.SFX_ROUND_DEFEAT)
			_:
				Audio.play_jingle(AudioCatalog.SFX_DRAW)
		return
	match winner:
		GameState.PLAYER_HUMAN:
			Audio.play_jingle(AudioCatalog.SFX_VICTORY)
		GameState.PLAYER_AI:
			Audio.play_jingle(AudioCatalog.SFX_DEFEAT)
		_:
			Audio.play_jingle(AudioCatalog.SFX_DRAW)


func _refresh_reward() -> void:
	reward_divider.visible = false
	rewards.visible = false
	lab_reward.hide()
	for child in reward_cards.get_children():
		reward_cards.remove_child(child)
		child.queue_free()
	if _challenge and (BattleContext.earned_pantheon_medal() or BattleContext.completed_secret_quest()):
		_show_medal()
		return
	if not _campaign or BattleContext.last_winner != GameState.PLAYER_HUMAN \
			or BattleContext.last_reward.is_empty():
		return
	var reward := BattleContext.last_reward
	var souls: Dictionary = reward.get("souls", {})
	SoulDisplay.clear(reward_soul_row)
	for family in PlayerInventory.family_ids():
		var amount := int(souls.get(family, 0))
		if amount > 0:
			reward_soul_row.add_child(SoulDisplay.amount(family, amount, 33))
	var has_souls := reward_soul_row.get_child_count() > 0
	reward_soul_row.visible = has_souls
	for card_reward in reward.get("cards", []):
		_add_reward_card(card_reward, bool(card_reward.get("deferred", false)))
	for unlock in reward.get("unlocks", []):
		if unlock is Dictionary:
			_add_unlock_message(unlock)
	if not has_souls and not lab_reward.visible and reward_cards.get_child_count() == 0:
		return
	reward_divider.visible = true
	rewards.visible = true
	reward_cards.visible = reward_cards.get_child_count() > 0
	## Le parcours de Pr. Stone met ces récompenses en surbrillance : le bloc
	## entier devient une ancre réelle dès qu'il est visible.
	StoryService.register_anchor("result.rewards", rewards)


func _show_medal() -> void:
	reward_divider.show()
	rewards.show()
	reward_soul_row.hide()
	reward_cards.show()
	$VBoxCenter/ResultCard/Content/Rewards/Title.text = "NOUVELLE MÉDAILLE"
	if BattleContext.completed_secret_quest():
		var title: Label = $VBoxCenter/ResultCard/Content/Rewards/Title
		title.text = "QUÊTE SECRÈTE ACCOMPLIE"
		title.add_theme_color_override("font_color", Color("#ffd55a"))
		if not Accessibility.reduced_motion:
			var flash := title.create_tween().set_loops(2)
			flash.tween_property(title, "modulate", Color(1.4, 1.3, 1.0), 0.4)
			flash.tween_property(title, "modulate", Color.WHITE, 0.4)
		if not BattleContext.earned_pantheon_medal():
			reward_cards.hide()
			Audio.play_sfx(AudioCatalog.SFX_MEDAL)
			return
	var medal := Medal.new(MonsterLoader.get_god(BattleContext.effective_player_god_id()), true)
	medal.custom_minimum_size = Vector2(130, 182)
	reward_cards.add_child(medal)
	await get_tree().process_frame
	if is_instance_valid(medal) and medal.is_inside_tree():
		medal.reveal()


func _add_reward_card(card_reward: Dictionary, deferred: bool) -> void:
	var monster_id := MonsterLoader.variant_id(str(card_reward.get("lineage_id", "")), 1)
	if monster_id == "":
		return
	var wrapper := VBoxContainer.new()
	wrapper.custom_minimum_size.x = 144
	var card := MonsterCard.new()
	card.custom_minimum_size = Vector2(128, 128)
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.set_show_cost(false)
	card.setup(MonsterLoader.get_monster(monster_id), MonsterCard.OWNER_NONE)
	if deferred:
		card.modulate = Color(0.72, 0.72, 0.78, 1.0)
	wrapper.add_child(card)
	if deferred:
		var god_id := str(card_reward.get("god_id", MonsterLoader.monster_affinity(monster_id)))
		var god_name := str(MonsterLoader.get_god(god_id).get("name", god_id))
		var status := Label.new()
		status.text = "APRÈS %s" % god_name.to_upper()
		status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		status.add_theme_font_size_override("font_size", 16)
		status.add_theme_color_override("font_color", UITheme.COL_WARNING)
		wrapper.add_child(status)
	reward_cards.add_child(wrapper)


func _add_unlock_message(unlock: Dictionary) -> void:
	var tier := int(unlock.get("lab_tier", 0))
	if tier > 0:
		lab_reward.text = "Laboratoire amélioré puissance %d" % clampi(tier - 1, 1, 3)
		lab_reward.show()
		return
	var message := Label.new()
	message.custom_minimum_size = Vector2(280, 96)
	message.text = str(unlock.get("message", unlock.get("label", "Contenu débloqué")))
	message.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	message.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	message.add_theme_font_size_override("font_size", 18)
	message.add_theme_color_override("font_color", UITheme.COL_GOLD)
	reward_cards.add_child(message)


## Les résultats de campagne donnent accès à la carte et à une nouvelle tentative.
func _apply_campaign_copy() -> void:
	if _challenge:
		level_btn.text = "Retour au Panthéon"
		return
	if not _campaign:
		return
	replay_btn.text = "Rejouer"
	if BattleContext.campaign_marathon != null:
		replay_btn.text = "Recommencer le marathon"
	level_btn.text = "Carte de campagne"
	menu_btn.text = "Accueil"


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		_on_back_requested()
		get_viewport().set_input_as_handled()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		_on_back_requested()


## Pendant une série, quitter n'est pas une sortie gratuite : c'est un abandon.
func _on_back_requested() -> void:
	if _campaign and BattleContext.campaign_marathon != null and StoryService.is_playing():
		return
	if abandon_popup.is_open():
		abandon_popup.dismiss()
	elif _series_active():
		_on_abandon()
	else:
		_on_menu()


## Une série en cours propose la manche suivante et l'abandon.
func _refresh_actions() -> void:
	var mid_series := _series_active()
	var first_final_victory := _campaign and BattleContext.campaign_marathon != null \
		and BattleContext.last_result_saved and BattleContext.campaign_victory_confirmed() \
		and bool(BattleContext.last_reward.get("first_victory", false))
	next_btn.text = "Manche suivante"
	if mid_series and BattleContext.campaign_marathon != null \
			and BattleContext.last_winner == GameState.PLAYER_NONE:
		next_btn.text = "Rejouer la manche"
	next_btn.visible = mid_series and BattleContext.last_result_saved
	replay_btn.visible = not mid_series and not first_final_victory
	replay_btn.disabled = not BattleContext.last_result_saved
	abandon_btn.visible = mid_series
	level_btn.visible = not mid_series and not first_final_victory
	menu_btn.visible = not mid_series
	if first_final_victory:
		menu_btn.text = "Retour au menu"


## Une série est active tant qu'elle n'est pas terminée : c'est la seule
## situation où abandonner a un sens.
func _series_active() -> bool:
	return not _series_view.is_empty() and not bool(_series_view.get("finished", false))


func _on_abandon() -> void:
	if not _series_active() or abandon_popup.is_open():
		return
	abandon_popup.open("Voulez-vous vraiment abandonner et perdre la partie ?",
		"ABANDONNER", null, "ANNULER", abandon_btn)


## L'abandon concède la série et l'écran bascule
## sur le résultat de fin, avec les sorties habituelles.
func _on_abandon_confirmed() -> void:
	var result := BattleContext.abandon_campaign_series()
	if not bool(result.get("ok", false)):
		_show_action_error(str(result.get("reason", "Abandon impossible.")))
		return
	_series = BattleContext.campaign_series_state()
	_series_view = _build_series_view()
	_apply_outcome()
	_refresh_actions()
	_refresh_next_levels()


func _refresh_save_status() -> void:
	var failed := not BattleContext.last_result_saved
	save_status.visible = failed
	retry_save_btn.visible = failed
	if failed:
		save_status.text = "La progression n'a pas pu être enregistrée (%s)." \
			% error_string(BattleContext.last_save_error)


func _on_retry_save() -> void:
	retry_save_btn.disabled = true
	var error := BattleContext.persist_result()
	retry_save_btn.disabled = false
	_refresh_reward()
	if error == OK:
		if _challenge:
			_series_view = _build_series_view()
			series_card.show_view(_series_view)
		save_status.text = "Progression enregistrée."
		save_status.add_theme_color_override("font_color", UITheme.COL_SUCCESS)
		retry_save_btn.visible = false
		_refresh_actions()
		_refresh_next_levels()
		_play_story_victory()
		return
	save_status.text = "Échec de l'enregistrement (%s). Réessayez ou vérifiez l'espace disponible." \
		% error_string(error)
	save_status.add_theme_color_override("font_color", UITheme.COL_ERROR)


func _on_next_level() -> void:
	if _campaign or _challenge:
		if not BattleContext.campaign_series_pending():
			return
		var prepared := BattleContext.prepare_next_mode_round()
		if not bool(prepared.get("ok", false)):
			_show_action_error(str(prepared.get("reason", "Manche suivante impossible.")))
			return
		Routes.go(get_tree(), ScreenId.CAMPAIGN_PREPARATION
			if bool(prepared.get("requires_draft", false)) else ScreenId.PRE_BATTLE)
		return

func _next_level_entries() -> Array:
	var result: Array = []
	var service := CampaignContext.get_service()
	if service == null or not service.is_ready():
		return result
	var node_id := BattleContext.campaign_node_id
	if node_id == "" or not service.has_node(node_id):
		return result
	for successor_id in service.graph().successors(node_id):
		var id := str(successor_id)
		if not service.is_available(id):
			continue
		var node := service.node(id)
		if node == null:
			continue
		var summary := EncounterPresenter.summary(node, PlayerData.player_god_id)
		if not summary.is_empty():
			result.append(summary)
	return result


## Bloc des niveaux suivants : victoire confirmée, résultat réellement écrit et
## aucune manche de série en attente. Le parcours guidé le masque, puisque son
## spotlight impose son propre chemin.
func _refresh_next_levels() -> void:
	_clear_next_levels()
	next_levels.visible = false
	if not _campaign or not BattleContext.last_result_saved:
		return
	if StoryService.is_tutorial_running():
		return
	if not BattleContext.campaign_victory_confirmed() \
			or BattleContext.campaign_series_pending():
		return
	var entries := _next_level_entries()
	if entries.is_empty():
		return
	next_levels_title.text = "NIVEAU SUIVANT" if entries.size() == 1 else "NIVEAUX SUIVANTS"
	_build_next_level_cards(entries)
	next_levels.visible = true


func _clear_next_levels() -> void:
	for child in next_levels_rows.get_children():
		next_levels_rows.remove_child(child)
		child.queue_free()


## Deux cartes par ligne, la dernière centrée : chaque rangée est une HBox
## alignée au centre, jamais une grille qui collerait la carte seule à gauche.
func _build_next_level_cards(entries: Array) -> void:
	var show_name := true
	for summary in entries:
		if str(summary.get("name", "")).length() > NEXT_LEVEL_NAME_MAX_CHARS:
			show_name = false
			break
	var row: HBoxContainer = null
	for index in range(entries.size()):
		if index % NEXT_LEVELS_PER_ROW == 0:
			row = HBoxContainer.new()
			row.alignment = BoxContainer.ALIGNMENT_CENTER
			row.add_theme_constant_override("separation", UITheme.GAP_SMALL)
			next_levels_rows.add_child(row)
		row.add_child(_make_next_level_card(entries[index], show_name))


## La carte n'affiche que le dieu et le mode, de quoi choisir sans rouvrir la
## carte. Un appui dépose la demande de fiche, jamais un lancement.
func _make_next_level_card(summary: Dictionary, show_name: bool) -> Button:
	var card: Button = TouchButtonModel.new()
	card.custom_minimum_size = Vector2(NEXT_LEVEL_CARD_WIDTH, NEXT_LEVEL_CARD_HEIGHT)
	card.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	card.text = ""
	card.clip_contents = true
	var accent := Color(str(summary.get("accent", UITheme.COL_NEON_PINK.to_html())))
	var normal := UITheme.panel_style(
		UITheme.COL_SURFACE, accent, NEXT_LEVEL_BORDER_WIDTH, 18)
	var hover := normal.duplicate() as StyleBoxFlat
	hover.bg_color = UITheme.COL_SURFACE.lightened(0.08)
	var pressed := normal.duplicate() as StyleBoxFlat
	pressed.bg_color = UITheme.COL_SURFACE.darkened(0.12)
	card.add_theme_stylebox_override("normal", normal)
	card.add_theme_stylebox_override("hover", hover)
	card.add_theme_stylebox_override("pressed", pressed)
	card.add_theme_stylebox_override("hover_pressed", pressed)
	var content := VBoxContainer.new()
	content.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	content.offset_left = 14.0
	content.offset_right = -14.0
	content.offset_top = 10.0
	content.offset_bottom = -10.0
	content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	content.alignment = BoxContainer.ALIGNMENT_CENTER
	content.add_theme_constant_override("separation", 2)
	card.add_child(content)
	content.add_child(_next_level_label(
		str(summary.get("opponent_god_label", "")), 30, accent))
	content.add_child(_next_level_label(
		str(summary.get("mode_label", "")), 24, UITheme.COL_TEXT_DIM))
	if show_name:
		content.add_child(_next_level_label(
			str(summary.get("name", "")), 20, UITheme.COL_TEXT_DIM))
	card.pressed.connect(_on_next_level_pressed.bind(str(summary.get("id", ""))))
	return card


func _next_level_label(text: String, font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.text = text
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.clip_text = true
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	return label


## Même une carte ne lance rien : elle demande la fiche du niveau sur la carte,
## où « AFFRONTER » reste le seul déclencheur.
func _on_next_level_pressed(node_id: String) -> void:
	if node_id == "":
		return
	CampaignContext.request_node(node_id)
	Routes.go_with_override(get_tree(), scene_changer, ScreenId.CAMPAIGN_MAP)


func _on_replay() -> void:
	## Une revanche commence par un nouveau tirage au sort.
	BattleContext.forced_first_player = 0
	if _challenge:
		var problem := Challenges.begin(BattleContext.effective_opponent_god_id())
		if problem != "":
			_show_action_error(problem)
			return
		Routes.go(get_tree(), ScreenId.PRE_BATTLE)
		return
	if _campaign:
		var replay := CampaignContext.replay_current()
		if not bool(replay.get("ok", false)):
			_show_action_error(str(replay.get("reason", "Revanche impossible.")))
			return
		Routes.go(get_tree(), ScreenId.CAMPAIGN_PREPARATION
			if bool(replay.get("needs_preparation", false)) else ScreenId.PRE_BATTLE)
		return
	Routes.go(get_tree(), ScreenId.PRE_BATTLE)


## Le choix d'un autre niveau passe par la carte de campagne.
func _on_level_select() -> void:
	if _challenge:
		if BattleContext.earned_pantheon_medal():
			get_tree().set_meta(Routes.PANTHEON_INSERTION, {
				"opponent": BattleContext.effective_opponent_god_id(),
				"player": BattleContext.effective_player_god_id(),
			})
		BattleContext.clear_campaign_node()
		Routes.go(get_tree(), ScreenId.BOSS_CHALLENGES)
		return
	if _campaign:
		CampaignContext.focus_node_id = BattleContext.campaign_node_id
		Routes.go(get_tree(), ScreenId.CAMPAIGN_MAP)
		return
	Routes.go(get_tree(), ScreenId.CAMPAIGN_MAP)


func _on_menu() -> void:
	if _challenge:
		BattleContext.clear_campaign_node()
	Routes.go(get_tree(), ScreenId.MAIN_MENU)


func _show_action_error(message: String) -> void:
	save_status.visible = true
	retry_save_btn.visible = false
	save_status.text = message
	save_status.add_theme_color_override("font_color", UITheme.COL_ERROR)
