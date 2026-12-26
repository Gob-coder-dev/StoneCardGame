## Régressions tactiles avec de vrais événements routés par le Viewport.
## Exécuter : godot --headless --fixed-fps 60 --path . res://tests/TouchInputChecks.tscn
## Ne nécessite pas GUT et ne modifie pas la sauvegarde du joueur.
extends Node

const TestLog := preload("res://tests/support/TestLog.gd")
const ProfileFixture := preload("res://tests/support/PlayerProfileFixture.gd")
const FakeTransport := preload("res://tests/support/FakeLanTransport.gd")
const SeriesCoordinatorModel := preload("res://scripts/network/LanSeriesCoordinator.gd")
const MatchRulesModel := preload("res://scripts/domain/MatchRules.gd")
const CampaignContentLoaderModel := preload("res://scripts/data/campaign/CampaignContentLoader.gd")
const CampaignGraphModel := preload("res://scripts/domain/campaign/CampaignGraph.gd")
const CampaignProgressModel := preload("res://scripts/domain/campaign/CampaignProgress.gd")
const CampaignStoreModel := preload("res://scripts/data/campaign/CampaignProgressStore.gd")
const CampaignServiceModel := preload("res://scripts/application/campaign/CampaignService.gd")
const Challenges := preload("res://scripts/application/campaign/BossChallenges.gd")
## Secondes de jeu : avec --fixed-fps 60, la limite ne dépend pas de la machine.
const TIME_LIMIT := 120.0

var _checks: int = 0
var _failures: Array[String] = []
var _log: TestLog = TestLog.new()
var _finished := false
var _profile: ProfileFixture

@onready var root: Window = get_tree().root


func _ready() -> void:
	TestLog.current = _log
	OS.add_logger(_log)
	StoryService.auto_start_tutorials = false
	get_tree().create_timer(TIME_LIMIT).timeout.connect(_on_time_limit)
	_run.call_deferred()


func _on_time_limit() -> void:
	if not _finished:
		_failures.append("temps limite de %d s dépassé" % TIME_LIMIT)
		_finish()


func _finish() -> void:
	if _finished:
		return
	_finished = true
	if _profile != null:
		_profile.restore()
	OS.remove_logger(_log)
	TestLog.current = null
	var problems: Array[String] = _log.problems()
	print("TACTILE : %d vérifications, %d échec(s), %d erreur(s) Godot." % [_checks, _failures.size(), problems.size()])
	# printerr : les échecs sont comptés ici, pas comme des erreurs Godot.
	for failure in _failures:
		printerr("ÉCHEC : ", failure)
	for problem in problems:
		printerr("ERREUR GODOT : ", problem)
	Audio.quit_game(0 if _failures.is_empty() and problems.is_empty() else 1)


func _run() -> void:
	# Donne au serveur headless le même indicateur tactile qu'Android.
	Input.emulate_touch_from_mouse = true
	Input.use_accumulated_input = false
	_profile = ProfileFixture.new()
	await _check_rules_scroll()
	await _check_deck_slots()
	await _check_deck_clear()
	await _check_collection()
	await _check_pending_vault_scroll()
	await _check_card_sheet_power_help()
	await _check_evolution_inputs()
	await _check_button_inputs()
	await _check_main_menu()
	await _check_pantheon()
	await _check_laboratory_and_quest_scroll()
	await _check_pvp_lobby()
	await _check_pvp_draft_touch()
	await _check_other_menus()
	await _check_campaign_map()
	await _check_battle_keyboard_and_gamepad()
	await _check_buffered_input()
	await _check_battle_touch()
	await _check_board_hold()
	await _check_battle_power_help()
	await _check_battle_drag()
	await _check_battle_card_inspection()
	_finish()


func _check_rules_scroll() -> void:
	var rules := await _open_scene("res://scenes/menus/HowToPlay.tscn")
	var scroll: ScrollContainer = rules.scroll
	var place: TextureRect = rules.page.get_node("basics_place")
	var compare: TextureRect = rules.page.get_node("basics_compare")
	_check(rules._demos._slots.size() == 3 and not rules.page.has_node("basics_finish"),
		"règles : trois démos dans les bases, sans vidéo de fin de manche")
	_check(rules._demos._players.has(place) and rules._demos._players.has(compare),
		"règles : les deux clips visibles se lancent ensemble")
	var last_rule: Control = rules.page.get_child(-1)
	scroll.scroll_vertical = int(scroll.get_v_scroll_bar().max_value)
	await _settle()
	_check(scroll.get_global_rect().end.y - last_rule.get_global_rect().end.y >= 275.0,
		"règles : la dernière section peut remonter au-dessus du bas de l’écran")
	rules.get_node("Content").offset_bottom = -1020.0
	await _settle()
	var board_demo: TextureRect = rules.page.get_node("basics_board")
	scroll.ensure_control_visible(board_demo)
	await _settle()
	_check(rules._demos._players.has(board_demo) and not rules._demos._players.has(place),
		"règles : le défilement lance le clip entrant et libère le clip hors écran")
	var modes: Button = rules.tabs.get_child(1)
	await _tap(_center(modes))
	_check(modes.button_pressed and not rules.god_tabs.visible, "règles : toucher Modes affiche la bonne page")
	await _swipe(_point(scroll, Vector2(200, 350)), Vector2(0, -240))
	_check(scroll.scroll_vertical > 100, "règles : glisser depuis le texte fait défiler sur un écran court")
	rules.get_node("Content").offset_bottom = -186.0
	var powers: Button = rules.tabs.get_child(2)
	await _tap(_center(powers))
	_check(powers.button_pressed and not modes.button_pressed and rules.god_tabs.visible and scroll.scroll_vertical == 0,
		"règles : changer d’onglet remonte la page")
	var ilyr: Button
	for button in rules.god_tabs.get_children():
		if button.text == MonsterLoader.get_god("ilyr")["name"]:
			ilyr = button
	await _tap(_center(ilyr))
	var badge: Control = rules.page.get_child(1).get_child(0).get_child(0)
	_check(ilyr.button_pressed and badge.kind == "long",
		"règles : le sélecteur tactile affiche uniquement les pouvoirs du dieu choisi")
	var demo: VideoStreamPlayer = rules._demos._players.get(rules.page.get_node("horizon"))
	_check(demo != null and demo.loop and demo.is_playing() and demo.size.y > 0,
		"règles : Horizon lance automatiquement un clip en boucle")
	rules._demos.notification(NOTIFICATION_APPLICATION_PAUSED)
	_check(demo.paused, "règles : l’arrière-plan suspend la lecture")
	rules._demos.notification(NOTIFICATION_APPLICATION_RESUMED)
	_check(not demo.paused, "règles : le retour au premier plan reprend la lecture")
	await _tap(_center(modes))
	_check(not is_instance_valid(demo) and rules._demos._players.is_empty(),
		"règles : quitter Horizon libère le flux vidéo")
	await _tap(_center(powers))
	var clips := {"sylkha": "swarm", "enigma": "theft"}
	for god in clips:
		rules._select_god(god)
		await _settle()
		var player: VideoStreamPlayer = rules._demos._players.get(rules.page.get_node(clips[god]))
		_check(player != null and player.is_playing() and player.loop,
			"règles : la démo de %s se lance sur une page avec un seul pouvoir" % god)
	await _remove(rules)


func _check_pending_vault_scroll() -> void:
	var saved := PlayerData._inventory.pending_card_rewards.duplicate()
	var saved_gods := PlayerData._inventory.unlocked_gods.duplicate()
	for god in ["nerava", "ilyr", "kharun"]:
		PlayerData._inventory.unlocked_gods.erase(god)
		for monster in MonsterLoader.get_lineages_for_god(god):
			PlayerData._inventory.pending_card_rewards[MonsterLoader.monster_lineage(str(monster["id"]))] = true
	var page := await _open_scene("res://scenes/menus/CollectionScreen.tscn")
	var vault: PendingRewardsVault = page.pending_rewards_vault
	vault.open()
	await _settle()
	var scroll: ScrollContainer = vault.get_node("Margin/Panel/Content/Scroll")
	var section: PanelContainer = vault.groups_container.get_child(1)
	var card: Control = section.get_child(0).get_child(1).get_child(0).get_child(0)
	var behind: ScrollContainer = page.get_node("Content/Scroll")
	var behind_before := behind.scroll_vertical
	var family := [""]
	vault.laboratory_requested.disconnect(page._open_laboratory_from_vault)
	vault.laboratory_requested.connect(func(id: String): family[0] = id)
	await _tap(_center(section.get_child(0).get_child(0)))
	_check(family[0] == section.get_meta("god_id") and not family[0].is_empty(),
		"coffre : l'en-tête cible la famille de la récompense")
	await _tap(_center(vault.laboratory_button))
	_check(family[0] == "", "coffre : le bouton général ne force aucune famille")
	_check(scroll.get_v_scroll_bar().max_value > scroll.size.y, "coffre : les récompenses dépassent la fenêtre")
	await _swipe(_center(card), Vector2(0, -240))
	_check(scroll.scroll_vertical > 60 and behind.scroll_vertical == behind_before,
		"coffre : glisser sur une carte fait défiler le coffre sans déplacer la collection")
	await _tap(_center(vault.close_button))
	_check(not vault.visible, "coffre : le bouton Fermer reste accessible après le défilement")
	await _remove(page)
	PlayerData._inventory.pending_card_rewards = saved
	PlayerData._inventory.unlocked_gods = saved_gods


func _check_card_sheet_power_help() -> void:
	var page := await _open_scene("res://scenes/menus/CollectionScreen.tscn")
	page._on_info_requested("devoracle_n1")
	await _settle()
	var info: MonsterInfoSheet = page.info_sheet
	await _tap(_center(info._power_button))
	_check(info._power_help.is_visible_in_tree() and info._power_help._title.text == info._god_label.text
		and info._power_help._rows.get_child_count() == 3,
		"fiche : le bouton sous le nom du dieu ouvre tous ses pouvoirs")
	page._go_back()
	_check(info.visible and not info._power_help.visible, "fiche : le retour ferme d’abord l’aide")
	info.open_for("avortons_des_caves_n1")
	_check(not info._power_button.is_visible_in_tree(), "fiche : une carte neutre masque le bouton d’aide")
	await _remove(page)


func _check_deck_slots() -> void:
	var page := await _open_scene("res://scenes/menus/CollectionScreen.tscn")
	var scroll: ScrollContainer = page.get_node("Content/Scroll")
	var slots: HBoxContainer = scroll.get_node(
		"Page/GodDeckPanel/GodDeckContent/GodDeckRow/IdentityDeck/DeckSlots")
	var second: Button = slots.get_child(1)
	await _swipe(_center(second), Vector2(0, -180))
	_check(scroll.scroll_vertical > 60 and PlayerData.get_selected_deck() == 0,
		"decks : glisser depuis un numéro fait défiler sans changer de deck")
	await _reset_scroll(scroll)
	await _tap(_center(second))
	_check(PlayerData.get_selected_deck() == 1 and second.button_pressed
		and page._current_deck.is_empty(), "decks : un toucher sélectionne une seule fois le deuxième emplacement")
	_check(second.get_theme_stylebox("hover") == second.get_theme_stylebox("normal"),
		"decks : actualiser la sélection ne réactive pas le survol pendant un geste tactile")
	await _tap(_center(second))
	_check(second.button_pressed and PlayerData.get_selected_deck() == 1,
		"decks : retoucher le numéro actif conserve sa sélection")
	var empty: Control = page.deck_rows.get_child(0).get_child(0).get_child(0)
	scroll.ensure_control_visible(empty)
	await _settle()
	await _tap(_center(empty))
	_check(absf(scroll.get_node("Page/CollectionTitle").global_position.y - scroll.global_position.y) < 2.0
		and PlayerData.get_active_deck().is_empty(), "decks : le + rejoint la collection sans ajout")
	_check(not page.copy_button.visible, "decks : un deck vide ne peut pas être copié")
	await _reset_scroll(scroll)
	await _tap(_center(slots.get_child(0)))
	scroll.ensure_control_visible(page.copy_button)
	await _settle()
	var revision := PlayerData.profile_revision()
	await _tap(_center(page.copy_button))
	_check(page.copy_button.text == "ANNULER" and page.copy_button.theme_type_variation == &"DangerButton"
		and page.copy_button.get_theme_stylebox("hover") == page.copy_button.get_theme_stylebox("normal")
		and not slots.get_child(0).get_node("CopyTarget").visible and second.get_node("CopyTarget").visible
		and slots.get_child(2).get_node("CopyTarget").visible and page.clear_deck_button.disabled
		and page._copy_pulse != null and not page.menu_swipe_allowed(), "decks : les deux destinations pulsent")
	await _tap(_center(slots.get_child(0)))
	_check(not page.confirm_popup.is_open(), "decks : la source ne peut pas se remplacer elle-même")
	await _tap(_center(second))
	_check(page.confirm_popup.is_open() and page.confirm_popup.yes_btn.text == "VALIDER"
		and page._deck_panel._current_deck.is_empty() and second.button_pressed
		and PlayerData.get_selected_deck() == 0 and PlayerData.profile_revision() == revision,
		"decks : aperçu de la cible vide sans écriture avant accord")
	await _tap(_center(page.confirm_popup.yes_btn))
	_check(PlayerData.get_active_deck() == ProfileFixture.DECK and PlayerData.get_selected_deck() == 1
		and PlayerData.profile_revision() == revision + 1 and page._copy_pulse == null
		and page.copy_button.text == "COPIER LE DECK", "decks : une seule écriture, destination active après copie")
	page._on_primary_requested(ProfileFixture.DECK[0], CardActionDrawer.Source.DECK)
	var partial := PlayerData.get_active_deck()
	await _settle()
	var motion := Accessibility.reduced_motion
	Accessibility.reduced_motion = true
	await _tap(_center(page.copy_button))
	_check(page._copy_pulse == null and slots.get_child(0).get_node("CopyTarget").visible,
		"decks : repère fixe en mouvement réduit pour un deck incomplet")
	Accessibility.reduced_motion = motion
	await _tap(_center(slots.get_child(0)))
	_check(page.confirm_popup.is_open() and page._deck_panel._current_deck == ProfileFixture.DECK
		and partial.size() == 7 and PlayerData.get_active_deck() == partial
		and page.confirm_popup.card.get_global_rect().end.y < page.deck_rows.global_position.y,
		"decks : le deck à remplacer reste visible sous la confirmation")
	page.notification(NOTIFICATION_WM_GO_BACK_REQUEST)
	_check(not page.confirm_popup.is_open() and page._deck_panel._current_deck == partial
		and second.button_pressed and page.copy_button.text == "ANNULER",
		"decks : retour Android restaure la source et permet de choisir une autre cible")
	page.notification(NOTIFICATION_WM_GO_BACK_REQUEST)
	_check(page.copy_button.text == "COPIER LE DECK" and not page.clear_deck_button.disabled
		and PlayerData.get_active_deck() == partial, "decks : second retour quitte la copie")
	await _tap(_center(page.copy_button))
	await _tap(_center(page.copy_button))
	_check(page._copy_source < 0 and not second.get_node("CopyTarget").visible, "decks : annulation au toucher")
	page._select_deck(0)
	await _settle()
	await _tap(_center(page.copy_button))
	await _tap(_center(second))
	_check(page._deck_panel._current_deck == partial, "decks : aperçu du deck incomplet avant remplacement")
	await _tap(_center(page.confirm_popup.yes_btn))
	_check(PlayerData.get_selected_deck() == 1 and PlayerData.get_active_deck() == ProfileFixture.DECK
		and PlayerData.get_deck("veskar", 0) == ProfileFixture.DECK,
		"decks : la copie confirmée conserve l'ordre, les formes et la source")
	page._commit_operation(DeckRules.try_clear(page._current_deck))
	await _settle()
	await _reset_scroll(scroll)
	await _tap(_center(slots.get_child(0)))
	_check(PlayerData.get_active_deck() == ProfileFixture.DECK and not page.status_label.visible,
		"decks : revenir au premier deck restaure ses cartes sans message de sauvegarde")
	await _remove(page)


## Le vidage passe par une vraie confirmation tactile : un appui hors de la
## carte annule, et chaque action reste accessible au clavier.
func _check_deck_clear() -> void:
	var page := await _open_scene("res://scenes/menus/CollectionScreen.tscn")
	var scroll: ScrollContainer = page.get_node("Content/Scroll")
	var button: Button = page.clear_deck_button
	scroll.ensure_control_visible(button)
	await _settle()
	var deck_size: int = ProfileFixture.DECK.size()
	button.grab_focus()
	await _key(KEY_ENTER)
	_check(root.gui_get_focus_owner() == page.confirm_popup.no_btn,
		"confirmation : Entrée ouvre avec le focus sur Annuler")
	await _key(KEY_TAB)
	_check(root.gui_get_focus_owner() == page.confirm_popup.yes_btn,
		"confirmation : Tab atteint la destruction")
	await _key(KEY_TAB)
	_check(root.gui_get_focus_owner() == page.confirm_popup.no_btn,
		"confirmation : Tab ne traverse pas la modale")
	await _key(KEY_TAB, true)
	_check(root.gui_get_focus_owner() == page.confirm_popup.yes_btn,
		"confirmation : Maj+Tab boucle dans le sens inverse")
	await _key(KEY_ESCAPE)
	_check(not page.confirm_popup.is_open() and root.gui_get_focus_owner() == button,
		"confirmation : Échap rend le focus au bouton d’origine")
	await _tap(_center(button))
	_check(page.confirm_popup.is_open() and page.confirm_popup.visible
		and PlayerData.get_active_deck().size() == deck_size,
		"deck : toucher Vider ouvre la confirmation sans rien effacer")
	await _tap(_point(page, Vector2(12, 12)))
	_check(not page.confirm_popup.is_open()
		and PlayerData.get_active_deck().size() == deck_size,
		"deck : toucher hors de la confirmation annule la suppression")
	await _tap(_center(button))
	await _tap(_center(page.confirm_popup.no_btn))
	_check(not page.confirm_popup.is_open()
		and PlayerData.get_active_deck().size() == deck_size,
		"deck : NON conserve le deck affiché")
	await _tap(_center(button))
	await _tap(_center(page.confirm_popup.yes_btn))
	_check(not page.confirm_popup.is_open() and PlayerData.get_active_deck().is_empty()
		and button.disabled and page.deck_count_label.text.begins_with("0/8"),
		"deck : OUI vide le deck affiché et grise le bouton")
	await _tap(_center(button))
	_check(not page.confirm_popup.is_open(),
		"deck : un deck vide ne rouvre pas la confirmation")
	PlayerData.set_player_deck(ProfileFixture.DECK)
	await _remove(page)


func _check_collection() -> void:
	var page := await _open_scene("res://scenes/menus/CollectionScreen.tscn")
	var scroll: ScrollContainer = page.get_node("Content/Scroll")
	var deck_rows: VBoxContainer = scroll.get_node("Page/DeckPanel/DeckContent/DeckRows")
	var first_card: MonsterCard = deck_rows.get_child(0).get_child(0).get_child(0)
	await _swipe(_center(first_card), Vector2(0, -150))
	_check(scroll.scroll_vertical > 50, "deck : glisser depuis une carte fait défiler")
	_check(not is_instance_valid(page._drawer.drawer), "deck : un glissement n'ouvre pas le tiroir")
	await _reset_scroll(scroll)
	await _tap(_center(first_card))
	_check(is_instance_valid(page._drawer.drawer), "deck : un appui ouvre le tiroir")
	await _tap(_center(first_card))
	_check(not is_instance_valid(page._drawer.drawer), "deck : un second appui referme le tiroir une seule fois")
	await _swipe(_center(first_card), Vector2(0, -220))
	_check(scroll._scrolling, "défilement : l'inertie est active après le geste")
	var visible_card := _find_visible_card(scroll, scroll.get_global_rect())
	if visible_card != null:
		var stopped_at := scroll.scroll_vertical
		await _tap(_center(visible_card))
		_check(not is_instance_valid(page._drawer.drawer), "inertie : toucher une carte arrête la liste sans l'ouvrir")
		_check(scroll.scroll_vertical == stopped_at, "inertie : la liste reste arrêtée après le toucher")
	else:
		_check(false, "inertie : une carte est visible pour tester l'arrêt")
	await _reset_scroll(scroll)
	var first_position := _center(first_card)
	_press(first_position)
	_press(first_position, 1)
	_release(first_position, false, 1)
	await _settle()
	_check(not is_instance_valid(page._drawer.drawer), "multitouch : le second doigt ne termine pas l'appui du premier")
	_release(first_position)
	await _settle()
	_check(is_instance_valid(page._drawer.drawer), "multitouch : le premier doigt déclenche une seule action")
	page._drawer.close()
	await _settle()
	await _tap(_center(first_card))
	_check(is_instance_valid(page._drawer.drawer), "deck : rouvrir le tiroir pour tester le fond")
	var deck_title: Label = scroll.get_node("Page/DeckPanel/DeckContent/DeckHeader/DeckTitle")
	await _tap(_center(deck_title))
	_check(not is_instance_valid(page._drawer.drawer), "deck : toucher une zone vide referme le tiroir")

	# Les cartes du deck sont masquées dans la collection : prendre la première affichée.
	var collection_card: MonsterCard = null
	for wrapper in scroll.get_node("Page/CollectionRows").get_child(0).get_children():
		if wrapper.visible:
			collection_card = wrapper.get_child(0)
			break
	scroll.ensure_control_visible(collection_card)
	await _settle()
	var before := scroll.scroll_vertical
	await _swipe(_center(collection_card), Vector2(0, -180))
	_check(scroll.scroll_vertical > before + 60, "collection : glisser sur l'illustration fait défiler")
	_check(not is_instance_valid(page._drawer.drawer), "collection : aucune sélection accidentelle")

	var sort: Button = scroll.get_node("Page/CollectionHeader/SortButton")
	await _reset_scroll(scroll)
	await _swipe(_center(sort), Vector2(0, -180))
	_check(scroll.scroll_vertical > 60, "tri : un glissement démarré sur le bouton fait défiler")
	_check(not page.sort_menu.visible, "tri : glisser n'ouvre pas les options")
	await _reset_scroll(scroll)
	var sort_center := _center(sort)
	_press(sort_center)
	_drag(sort_center + Vector2(70, 0), Vector2(70, 0))
	_drag(sort_center, Vector2(-70, 0))
	_release(sort_center)
	await _settle()
	_check(not page.sort_menu.visible, "tri : revenir au point de départ après un glissement reste annulé")

	var crossing_start := _center(sort) + Vector2(0, 170)
	await _swipe(crossing_start, Vector2(0, -300))
	_check(not page.sort_menu.visible, "tri : traverser le bouton n'active rien")
	_check(sort.get_theme_stylebox("hover") == sort.get_theme_stylebox("normal"), "tri : aucune surbrillance de souris pendant le toucher")
	await _reset_scroll(scroll)
	await _tap(_center(sort))
	_check(page.sort_menu.visible, "tri : un véritable appui ouvre les options")
	var cost_option: Button = scroll.get_node("Page/SortMenu/SortOptions/CostButton")
	scroll.ensure_control_visible(cost_option)
	await _settle()
	await _tap(_center(cost_option))
	_check(page._sort_mode == 1 and not page.sort_menu.visible, "tri : choisir le coût fonctionne au tactile")
	await _reset_scroll(scroll)
	await _tap(_center(sort))
	_check(page.sort_menu.visible, "tri : rouvrir les options pour tester l'extérieur")
	var collection_title: Label = scroll.get_node("Page/CollectionTitle")
	await _tap(_center(collection_title))
	_check(not page.sort_menu.visible, "tri : toucher hors du menu referme les options")
	await _tap(_center(sort))
	_check(page.sort_menu.visible, "tri : rouvrir les options pour tester le retour")
	page._go_back()
	await _settle()
	_check(not page.sort_menu.visible, "tri : le retour ferme les options sans quitter la page")

	await _reset_scroll(scroll)
	first_card = deck_rows.get_child(0).get_child(0).get_child(0)
	_press(_center(first_card))
	_release(_center(first_card), true)
	await _settle()
	_check(not is_instance_valid(page._drawer.drawer), "carte : un toucher annulé par le système n'active rien")
	await _tap(_center(first_card))
	if is_instance_valid(page._drawer.drawer):
		var info_button: Button = page._drawer.drawer.get_node("Actions/InfoButton")
		await _swipe(_center(info_button), Vector2(0, -150))
		_check(not page.info_sheet.visible, "tiroir : glisser sur Infos n'ouvre pas la fiche")
		await _tap(_center(info_button))
		_check(page.info_sheet.visible, "tiroir : toucher Infos ouvre la fiche")
		var modal_scroll := scroll.scroll_vertical
		# Viser la marge réelle du fond, même si la fiche change de hauteur.
		var panel: Control = page.info_sheet.get_node("InfoPanel")
		var backdrop: Control = page.info_sheet.get_node("Backdrop")
		var outside := _point(backdrop, Vector2(panel.position.x * 0.5, panel.position.y + 100))
		await _swipe(outside, Vector2(0, 100))
		_check(scroll.scroll_vertical == modal_scroll, "fenêtre : les gestes ne traversent pas le fond modal")
		await _tap(outside)
		_check(not page.info_sheet.visible, "fenêtre : toucher le fond ferme la fiche")

	var incoming_id := ""
	for monster in MonsterLoader.get_monsters_for_god(PlayerData.player_god_id):
		if not page._current_deck.has(str(monster["id"])):
			incoming_id = str(monster["id"])
			break
	var replacement: ReplacementPanel = page.replacement_panel
	replacement.open_for(page._current_deck, incoming_id)
	await _settle()
	_check(replacement.visible, "remplacement : le panneau s'ouvre")
	var replacement_backdrop: Control = replacement.get_node("Backdrop")
	await _tap(_point(replacement_backdrop, Vector2(10, 10)))
	_check(not replacement.visible, "remplacement : toucher le fond ferme le panneau")
	await _remove(page)


func _check_evolution_inputs() -> void:
	var page := await _open_scene("res://scenes/menus/CollectionScreen.tscn")
	page._select_deck(1)
	await _settle()
	var scroll: ScrollContainer = page.scroll
	scroll.ensure_control_visible(page.level_button)
	await _settle()
	await _tap(_center(page.level_button))
	_check(page.level_menu.visible, "niveaux : le bouton global ouvre ses quatre choix au toucher")
	var fourth: Button = page.get_node("Content/Scroll/Page/LevelMenu/Levels").get_child(3)
	scroll.ensure_control_visible(fourth)
	await _settle()
	var before := scroll.scroll_vertical
	await _swipe(_center(fourth), Vector2(0, -150))
	_check(page._preview_level == 1 and scroll.scroll_vertical > before + 50,
		"niveaux : glisser depuis un choix fait défiler sans l'activer")
	await _reset_scroll(scroll)
	scroll.ensure_control_visible(fourth)
	await _settle()
	await _tap(_center(fourth))
	_check(page._preview_level == 4 and not page.level_menu.visible and PlayerData.get_active_deck().is_empty(),
		"niveaux : sélectionner quatre modifie uniquement l'aperçu de collection")
	var card: MonsterCard = null
	for wrapper in page.collection_rows.get_child(0).get_children():
		if wrapper.get_child(0).get_monster_id() == "avortons_des_caves_n4":
			card = wrapper.get_child(0)
	if card == null:
		_check(false, "niveaux : la forme quatre est disponible dans la collection")
		await _remove(page)
		return
	scroll.ensure_control_visible(card)
	await _settle()
	await _tap(_center(card))
	# Une carte proche du bas est remontée d'une frame supplémentaire afin que
	# son tiroir superposé reste entièrement visible sous elle.
	await get_tree().process_frame
	var info_button: Button = page._drawer.drawer.info_button
	await _tap(_center(info_button))
	var info: MonsterInfoSheet = page.info_sheet
	_check(info.visible and info._shown_variant == "avortons_des_caves_n4", "niveaux : Infos ouvre au toucher la forme affichée")
	var second: Button = info.get_node("InfoPanel/InfoContent/Levels").get_child(1)
	await _tap(_center(second))
	_check(info._shown_variant == "avortons_des_caves_n2" and PlayerData.get_active_deck().is_empty(),
		"niveaux : toucher deux dans Infos consulte ce niveau sans l'équiper")
	info.description_label.custom_minimum_size.y = 900
	await _settle()
	var info_scroll: ScrollContainer = info.get_node("InfoPanel/InfoContent/Scroll")
	var underlying := scroll.scroll_vertical
	await _swipe(_point(info_scroll, Vector2(100, 300)), Vector2(0, -180))
	_check(info_scroll.scroll_vertical > 60 and scroll.scroll_vertical == underlying,
		"niveaux : une fiche longue défile au doigt sans déplacer la collection derrière")
	await _swipe(_center(info.use_button), Vector2(0, -120))
	_check(info.visible and PlayerData.get_active_deck().is_empty(), "niveaux : glisser sur Utiliser n'équipe pas la carte")
	await _tap(_center(info.use_button))
	_check(not info.visible and PlayerData.get_active_deck() == ["avortons_des_caves_n2"]
		and PlayerData.get_deck("veskar", 0) == ProfileFixture.DECK,
		"niveaux : Utiliser enregistre une seule fois le niveau consulté dans le bon emplacement")
	PlayerData.set_player_deck([])
	page._select_deck(0)
	await _remove(page)


func _check_button_inputs() -> void:
	# Chargé ici : une erreur dans ce script est comptée au lieu de bloquer le lanceur.
	var button: Button = load("res://scripts/ui/input/TouchButton.gd").new()
	button.text = "TEST"
	button.position = Vector2(100, 100)
	button.size = Vector2(300, 100)
	root.add_child(button)
	await _settle()
	var activations := [0]
	button.pressed.connect(func(): activations[0] += 1)
	var position := _center(button)
	_press(position)
	_check(activations[0] == 0, "bouton : aucune action avant le relâchement")
	_release(position)
	_check(activations[0] == 1, "bouton : un toucher déclenche exactement une action")
	_press(position)
	_release(position, true)
	_check(activations[0] == 1, "bouton : un toucher annulé ne déclenche rien")

	button.grab_focus()
	var accept := InputEventKey.new()
	accept.keycode = KEY_ENTER
	accept.pressed = true
	Input.parse_input_event(accept)
	accept = InputEventKey.new()
	accept.keycode = KEY_ENTER
	Input.parse_input_event(accept)
	_check(activations[0] == 2, "bouton : l'activation au clavier/manette reste disponible")
	_mouse_move(position)
	_mouse_button(position, true)
	_mouse_button(position, false)
	_check(activations[0] == 3, "bouton : le clic de souris physique reste disponible")
	_check(button.get_theme_stylebox("hover") != button.get_theme_stylebox("normal"), "bouton : le survol de souris est restauré")
	button.disabled = true
	await _tap(position)
	_check(activations[0] == 3, "bouton : une action désactivée reste inactive au toucher")
	await _remove(button)


func _check_main_menu() -> void:
	var menu := await _open_scene("res://scenes/menus/MainMenu.tscn")
	var god_id: String = PlayerData.player_god_id
	var slot: int = PlayerData.get_selected_deck(god_id)
	var original: Array = PlayerData.get_deck(god_id, slot)
	PlayerData._decks_by_god[god_id][slot] = []
	menu._refresh()
	await _tap(_center(menu.campaign_button))
	_check(menu.deck_warning_overlay.visible,
		"accueil : un deck incomplet ouvre une modale bloquante au toucher")
	await _tap(_center(menu.close_warning_button))
	_check(not menu.deck_warning_overlay.visible,
		"accueil : FERMER referme la modale au toucher")
	await _tap(_center(menu.campaign_button))
	if menu.deck_warning_overlay.visible:
		menu.notification(NOTIFICATION_WM_GO_BACK_REQUEST)
	_check(not menu.deck_warning_overlay.visible and not ProjectSettings.get_setting("application/config/quit_on_go_back"),
		"accueil : retour Android ferme l'avertissement de deck sans quitter")
	PlayerData._decks_by_god[god_id][slot] = original
	menu._refresh()
	var settings: SettingsPopover = menu.settings
	var original_motion := Accessibility.reduced_motion
	await _tap(_center(menu.settings_button))
	_check(settings.is_open(),
		"accueil : le bouton Réglages ouvre la carte au toucher")
	await _tap(_center(settings.reduced_motion))
	_check(Accessibility.reduced_motion != original_motion,
		"réglages : l’option de réduction des animations fonctionne au toucher")
	await _tap(_center(settings.reduced_motion))
	await _tap(_center(settings.close_button))
	_check(not settings.is_open() and root.gui_get_focus_owner() == menu.settings_button,
		"réglages : Fermer rend le focus au bouton Réglages")
	await _key(KEY_ENTER)
	await _key(KEY_TAB, true)
	_check(settings.is_open() and root.gui_get_focus_owner() == settings.close_button,
		"réglages : le parcours clavier reste dans la carte")
	await _key(KEY_ESCAPE)
	_check(not settings.is_open(), "réglages : Échap ferme la carte")
	await _tap(_center(menu.settings_button))
	await _tap(Vector2(menu.size.x - 40.0, menu.size.y * 0.5))
	_check(not settings.is_open(),
		"accueil : toucher hors de la carte referme les réglages sans navigation")
	for path in ["Content/Header/ProfileButton", "Content/Hero/Identity/ModeButtons/CampaignButton",
			"Content/Hero/Identity/ModeButtons/PvpButton"]:
		var button: Button = menu.get_node(path)
		# Les vrais changements de scène fermeraient la suite : on compte seulement.
		for connection in button.pressed.get_connections():
			button.pressed.disconnect(connection["callable"])
		var activations := [0]
		button.pressed.connect(func(): activations[0] += 1)
		await _tap(_center(button))
		_check(activations[0] == 1, "accueil : un toucher sur %s déclenche une seule action" % button.name)
		await _swipe(_center(button), Vector2(0, -150))
		_check(activations[0] == 1, "accueil : glisser depuis %s ne déclenche rien" % button.name)
	await _remove(menu)


func _check_pantheon() -> void:
	var preview := Challenges.preview_enabled()
	var before := PlayerData.get_profile()
	var profile := before.duplicate(true)
	profile["player_god_id"] = "veskar"
	profile["decks_by_god"]["veskar"][0] = ProfileFixture.DECK.duplicate()
	profile["selected_deck_by_god"]["veskar"] = 0
	profile["pantheon"] = {"veskar": ["nerava"], "kharun": []}
	PlayerData._apply_profile(profile)
	ProjectSettings.set_setting(Challenges.PREVIEW_SETTING, true)
	var page := await _open_scene(GameRoutes.BOSS_CHALLENGES)
	var routes := []
	page.scene_changer = func(route: String): routes.append(route)
	var first: Control = page.cards.get_child(0)
	_check(first.mark.visible and not page.cards.get_child(1).mark.visible
		and page.cards.get_child(2).mark.visible and first.launch.text == "VOIR LE DÉFI"
		and not page.has_node("Content/Rules")
		and page.get_node("Content/Summary/Medals").text == "1/36 médailles"
		and page.get_node("Content/Summary/Victories").text == "2/6 dieux vaincus",
		"Panthéon : la coche compte aussi les victoires Sans dieu")
	var last: Button = first.medals.get_child(-1)
	await _tap(_center(last))
	_check(page.hint.visible and page.hint.get_child(0).text.contains("Énigma")
		and page.hint.size.y < 200 and page.hint.get_global_rect().end.x <= page.size.x,
		"Panthéon : aide compacte et lisible pour la dernière médaille manquante")
	await _tap(_center(first.medals.get_child(1)))
	_check(page.hint.visible and page.hint.get_child(0).text.contains("Victoire de Nérava"),
		"Panthéon : la médaille identifie le dieu victorieux")
	await _swipe(_center(first.launch), Vector2(0, -180))
	_check(page.scroll.scroll_vertical > 0 and not page.hint.visible and not page.challenge.visible,
		"Panthéon : défiler depuis Voir le défi ferme l'aide sans ouvrir de fiche")
	await _reset_scroll(page.scroll)
	await _check_pantheon_popup(page, routes)
	await _check_pantheon_reward(page, profile)
	PlayerData._decks_by_god[PlayerData.player_god_id][PlayerData.get_selected_deck()] = []
	await _tap(_center(first.launch))
	_check(page.challenge.visible and page.challenge.problem.visible and routes.is_empty()
		and page.challenge.action.text == "MODIFIER MON DECK" and page.challenge.deck.get_child(0) is MonsterCard,
		"Panthéon : deck incomplet bloqué, inspection toujours accessible")
	await _tap(_center(page.challenge.action))
	_check(routes == [GameRoutes.COLLECTION], "Panthéon : la modale ouvre le bestiaire")
	page.challenge.dismiss()
	page.scroll.scroll_vertical = 410
	await _settle()
	await _tap(_center(page.back))
	await _remove(page)
	var restored := await _open_scene(GameRoutes.BOSS_CHALLENGES)
	_check(restored.scroll.scroll_vertical == 410, "Panthéon : la liste retrouve sa position au retour")
	await _remove(restored)
	await _check_pantheon_insertion()
	PlayerData._apply_profile(before)
	get_tree().remove_meta(&"pantheon_scroll")
	ProjectSettings.set_setting(Challenges.PREVIEW_SETTING, preview)


func _check_pantheon_popup(page: Control, routes: Array) -> void:
	var popup: Control = page.challenge
	var opener: Button = page.cards.get_child(1).launch
	var original := BattleContext.current_opponent()
	await _tap(_center(opener))
	_check(popup.visible and popup.action.text == "AFFRONTER" and routes.is_empty()
		and BattleContext.current_opponent() == original and popup.medal_label.text == "Médaille de Véskar à obtenir",
		"Panthéon : consulter Nérava ne lance rien et indique le médaillon visé")
	_check(popup.deck.get_child_count() == 8 and popup.deck.get_children().all(
		func(child): return not child is MonsterCard and child.accessibility_name.is_empty()),
		"Panthéon : huit dos sans identité avant de vaincre ce dieu")
	await _tap(_center(popup.deck.get_child(0)))
	_check(not popup.inspector.visible and popup.visible, "Panthéon : carte masquée non consultable")
	await _tap(_center(popup.close_button))
	_check(not popup.visible and opener.has_focus(), "Panthéon : retour à la fiche d’origine")
	await _tap(_center(page.cards.get_child(2).launch))
	var card: Control = popup.deck.get_child(0)
	_check(card is MonsterCard and popup.deck.get_child_count() == 8,
		"Panthéon : une victoire Sans dieu révèle le deck de Kharûn")
	if card is MonsterCard:
		await _tap(_center(card))
		_check(popup.inspector.visible and not popup.inspector.use_button.visible
			and popup.inspector._shown_variant == card.get_monster_id(),
			"Panthéon : inspection en lecture seule de la forme jouée")
		page._on_back()
		_check(not popup.inspector.visible and popup.visible, "Panthéon : retour de l'inspection au défi")
	await _tap(_point(page, Vector2(26, 48)))
	_check(not popup.visible and routes.is_empty(), "Panthéon : fermeture hors de la fiche")
	await _tap(_center(page.cards.get_child(0).launch))
	var preview := Challenges.revealed_deck("veskar")
	await _tap(_center(popup.action))
	_check(routes == [GameRoutes.PRE_BATTLE] and BattleContext.challenge_ai != null
		and BattleContext.current_opponent().get("deck") == preview and preview.size() == 8,
		"Panthéon : Affronter prépare le même deck puis ouvre le tirage au sort")
	popup.dismiss()
	BattleContext.select_opponent(original)
	routes.clear()


func _check_pantheon_reward(page: Control, profile: Dictionary) -> void:
	var popup: Control = page.challenge
	var opener: Button = page.cards.get_child(0).launch
	var state := profile.duplicate(true)
	state["player_god_id"] = "ilyr"
	state["pantheon"]["veskar"] = ["ilyr"]
	PlayerData._apply_profile(state)
	await _tap(_center(opener))
	_check(popup.reward.visible and popup.medal_label.text == "Médaille d’Ilyr obtenue",
		"Panthéon : la fiche identifie la médaille déjà obtenue")
	popup.dismiss()
	state["player_god_id"] = ""
	PlayerData._apply_profile(state)
	await _tap(_center(opener))
	_check(not popup.reward.visible and popup.badge.get_child_count() == 0,
		"Panthéon : aucune médaille proposée Sans dieu")
	popup.dismiss()
	state["player_god_id"] = "veskar"
	state["pantheon"]["veskar"] = DivineCatalog.ids(DivineCatalog.PANTHEON)
	PlayerData._apply_profile(state)
	await _tap(_center(opener))
	_check(popup.reward.visible and popup.medal_label.text == "Collection complète"
		and popup.badge.get_child_count() == 0, "Panthéon : couronne pour une collection complète")
	popup.dismiss()
	PlayerData._apply_profile(profile)


func _check_pantheon_insertion() -> void:
	var reduced: bool = Accessibility.reduced_motion
	for immediate in [false, true]:
		Accessibility.reduced_motion = immediate
		get_tree().set_meta(GameRoutes.PANTHEON_INSERTION, {"opponent": "veskar", "player": "nerava"})
		var page := await _open_scene(GameRoutes.BOSS_CHALLENGES)
		var first: Control = page.cards.get_child(0)
		var medal: Control = first.medals.get_node("nerava").get_child(0)
		_check(not get_tree().has_meta(GameRoutes.PANTHEON_INSERTION)
			and page.scroll.scroll_vertical == 0 and medal.get_child_count() == (1 if immediate else 2),
			"Panthéon : retour sur la fiche gagnée, mouvement réduit %s" % immediate)
		_check(first.medals.get_node("veskar").get_child(0).get_child_count() == 1,
			"Panthéon : le logement voisin reste vide")
		await _remove(page)
	Accessibility.reduced_motion = reduced


func _check_laboratory_and_quest_scroll() -> void:
	# La fixture historique possède toutes les formes au maximum. Préparer un
	# inventaire achetable sans modifier les decks utilisés par les autres tests.
	var previous_profile := PlayerData.get_profile()
	var starter := preload("res://scripts/data/PlayerSaveCodec.gd").starter_profile()
	PlayerData._apply_profile(starter)
	var book := await _open_scene(GameRoutes.COLLECTION)
	book._select_deck(1)
	book._select_preview_level(2)
	await _settle()
	var locked_form: Control = book._collection_grid._wrappers["gueule_de_travers"]
	book.scroll.ensure_control_visible(locked_form)
	await _settle()
	await _tap(_center(locked_form.get_child(0)))
	_check(locked_form.get_child(0).silhouette and book.info_sheet.visible and book.info_sheet._card.silhouette
		and book.info_sheet.use_button.text == "VOIR AU LABO" and PlayerData.get_active_deck().is_empty(),
		"bestiaire : le niveau suivant ouvre Infos en silhouette sans l'équiper")
	book.info_sheet._select_level(1)
	_check(not book.info_sheet._card.silhouette, "bestiaire : la forme acquise retrouve son illustration")
	book._select_deck(0)
	await _remove(book)
	var lab := await _open_scene(GameRoutes.LABORATORY)
	var lab_scroll: ScrollContainer = lab.get_node("Content/Scroll")
	var sections: VBoxContainer = lab.page
	var tabs := lab.get_node("Content/Families")
	_check(tabs.get_child_count() == 2 and tabs.get_child(0).get_child_count() == 4
		and tabs.get_child(1).get_children().filter(func(node: Node) -> bool: return node is Button).size() == 3
		and lab._family == "neutral" and sections.has_node("Cards"),
		"labo : les sept familles occupent deux lignes et la première visite ouvre les neutres")
	_check(sections.get_node("Filters").get_child_count() == 3 and not lab._card_buttons.has("mille_gueules"),
		"labo : trois filtres et aucune carte exclusive avant son obtention")
	await _tap(_center(tabs.get_child(0).get_child(1)))
	await _settle()
	var locked_tank: Control = lab._preview.get_node("Tank")
	var purchase_section: Button = lab._preview.get_node("Purchase")
	_check(lab._family == "veskar" and locked_tank.get_child(locked_tank.get_child_count() - 1).text == "Laboratoire indisponible"
		and purchase_section.text == "Acheter" and purchase_section.disabled
		and purchase_section.get_child(0).get_child(0).get_node("Icon").texture == SoulDisplay.icon("veskar"),
		"labo : une famille fermée montre la cuve grisée et le prix")
	var preferences := ConfigFile.new()
	_check(preferences.load("user://laboratory_view.cfg") == OK
		and preferences.get_value("laboratory", "family", "") == "veskar",
		"labo : la dernière famille est mémorisée dans les préférences")
	await _tap(_center(tabs.get_child(0).get_child(0)))
	await _settle()
	var cards: GridContainer = sections.get_node("Cards")
	_check(is_equal_approx(sections.get_parent().size.y - sections.size.y, 140.0),
		"labo : la fin du défilement garde une marge de 140 unités sous le catalogue")
	var selection: String = lab._lineage
	var tile := cards.get_child(0) as Button
	lab_scroll.ensure_control_visible(tile)
	await _settle()
	await _swipe(_center(tile), Vector2(0, -180))
	_check(lab._lineage == selection, "labo : faire défiler une tuile ne change pas la carte dans la cuve")
	var inventory := PlayerInventory.from_dict(PlayerData.inventory_dict())
	_check(inventory.set_level("mille_gueules", MonsterLoader.lineage_max_level("mille_gueules")),
		"labo : préparer une récompense de quête entièrement améliorée")
	inventory.credit({"neutral": 100})
	_check(PlayerData.commit_inventory(inventory) == OK, "labo : préparer un solde d’essai")
	lab.menu_page_activated()
	var maxed: Button = lab._card_buttons.get("mille_gueules")
	var normal: Button = lab._card_buttons.get("gueule_de_travers")
	var level_label: Label = maxed.get_node("Level")
	_check(normal.get_node("Level").text.contains("Évolution") and normal.accessibility_name.contains("Évolution disponible")
		and not maxed.accessibility_name.contains("Évolution") and lab._card_buttons["avortons_des_caves"].get_child(0).silhouette,
		"labo : seules les évolutions achetables sont signalées, les créations sont en silhouette")
	_check(not lab._card_buttons.has("le_roi_des_oubliettes") and maxed.get_index() > normal.get_index()
		and level_label.text == "Max" and level_label.get_theme_color("font_color") == lab._accent_for("neutral"),
		"labo : une carte de quête obtenue s’affiche en bas à son maximum et prend la couleur de sa famille")
	lab._select_filter(2)
	_check(lab._card_buttons.has("mille_gueules") and not lab._card_buttons.has("le_roi_des_oubliettes"),
		"labo : le filtre Possédées inclut les cartes de quête déjà obtenues")
	lab._select_filter(0)
	lab._select_card("gueule_de_travers")
	await _settle()
	var lab_tier: int = lab._access.lab_tier
	lab._access.lab_tier = 0
	lab._draw_preview()
	var blocked: Control = lab._preview.get_node("Tank")
	_check(blocked.get_node("Notice").text.begins_with("Laboratoire pas assez puissant")
		and not blocked._card.visible and lab._preview.get_node("Action").disabled
		and not lab._card_buttons.get("avortons_des_caves").disabled,
		"labo : la puissance bloque uniquement la cuve et laisse les cartes sélectionnables")
	lab._access.lab_tier = lab_tier
	lab._select_card("avortons_des_caves")
	_check(not lab._preview.get_node("Tank").has_node("Notice"),
		"labo : sélectionner une carte accessible rétablit la cuve")
	lab._select_card("gueule_de_travers")
	await _settle()
	var tank: Control = lab._preview.get_node("Tank")
	var comparison: HBoxContainer = lab._preview.get_node("Comparison")
	_check(not tank._card.silhouette and not comparison.get_child(0).get_child(0).get_child(1).silhouette
		and comparison.get_child(1).get_child(0).get_child(1).silhouette,
		"labo : seul l'après est masqué dans la comparaison")
	_check(tank._card.get_monster_id() == "gueule_de_travers_n1" and comparison.get_child_count() == 2,
		"labo : la sélection met la carte dans la cuve et affiche l’avant et l’après")
	var next_scene := [""]
	lab.scene_changer = func(path: String) -> void: next_scene[0] = path
	_check(tank._underwater.get_index() < tank._card.get_index(),
		"labo : les bulles restent derrière la carte")
	_check(tank._power == clampi(lab._access.lab_tier - 1, 1, 3)
		and not tank._fluid_material.get_shader_parameter("cut_glass"),
		"labo : la cuve de départ suit la progression et garde sa vitre droite")
	var catalogue_power: int = tank._power
	var before_purchase := PlayerData.souls()
	var improve: Button = lab._preview.get_node("Action")
	_check(improve.size.x < lab._preview.size.x * 0.60, "labo : le bouton Améliorer reste compact")
	lab_scroll.ensure_control_visible(improve)
	await _settle()
	await _tap(_center(improve))
	_check(next_scene[0] == GameRoutes.LABORATORY_INCUBATION
		and not PlayerData.owns_monster("gueule_de_travers_n2")
		and PlayerData.souls() == before_purchase,
		"labo : ouvrir la cuve ne dépense aucune âme")
	improve.pressed.emit()
	_check(PlayerData.souls() == before_purchase, "labo : un double appui dans le catalogue ne débite rien")
	await _remove(lab)
	var incubation := await _open_scene(GameRoutes.LABORATORY_INCUBATION)
	incubation.scene_changer = func(path: String) -> void: next_scene[0] = path
	_check(incubation.confirm_button.text == "Améliorer" and incubation._tween == null
		and incubation.water.playing and incubation.water.stream.loop
		and AudioCatalog.music_for_scene(GameRoutes.LABORATORY_INCUBATION).is_empty()
		and incubation.tank._card.get_monster_id() == "gueule_de_travers_n1",
		"labo : la cuve présente la carte avant confirmation avec l’eau seule")
	_check(incubation.tank.size.is_equal_approx(incubation.size)
		and incubation.confirm_button.size.x < incubation.size.x * 0.60
		and incubation.return_button.size.x < incubation.size.x * 0.60,
		"labo : la cuve occupe la scène entière et les commandes restent compactes")
	_check(incubation.tank._power == catalogue_power,
		"labo : la scène d’incubation reprend le même modèle de cuve que le catalogue")
	var price_slot := incubation.confirm_button.get_child(0) as Control
	_check(is_equal_approx(_center(price_slot).y, _center(incubation.confirm_button).y),
		"labo : le prix est centré dans le bouton de confirmation")
	var preview_window: Rect2 = incubation.tank._window
	await _tap(_center(incubation.tank))
	_check(incubation._tween == null, "labo : toucher la cuve ne confirme pas l’achat")
	await _tap(_center(incubation.confirm_button))
	_check(incubation.tank._window == preview_window,
		"labo : lancer la métamorphose ne déplace ni ne redimensionne la cuve")
	incubation.confirm_button.pressed.emit()
	_check(PlayerData.owns_monster("gueule_de_travers_n2") and PlayerData.souls() == before_purchase - 24,
		"labo : la confirmation n’enregistre qu’un seul débit")
	await _tap(_center(incubation.tank))
	_check(not incubation.return_button.visible and not incubation.skip_hint.visible,
		"labo : la première révélation ne se passe pas au toucher")
	_check(incubation.tank._evolving and not incubation.tank._contour.is_empty(),
		"labo : la mue suit le contour de la forme précédente")
	incubation._tween.custom_step(5.5)
	_check(not incubation.return_button.visible, "labo : la révélation dure au moins six secondes")
	incubation._tween.custom_step(2.0)
	_check(incubation.return_button.visible and incubation.status.text == "Niveau 2 acquis",
		"labo : la révélation complète montre la forme acquise")
	await _tap(_center(incubation.return_button))
	_check(next_scene[0] == GameRoutes.LABORATORY, "labo : le résultat ramène au laboratoire")
	await _remove(incubation)
	lab = await _open_scene(GameRoutes.LABORATORY)
	_check(lab._family == "neutral" and lab._lineage == "gueule_de_travers",
		"labo : la famille et la carte sont restaurées au retour")
	var reduced := Accessibility.reduced_motion
	Accessibility.reduced_motion = true
	var preview_tank: Control = lab._preview.get_node("Tank")
	var preview_bubble = preview_tank._bubbles.back()
	var idle_start: float = preview_bubble.y
	var flow_start: float = preview_tank._flow_time
	preview_tank._process(0.1)
	var idle_travel: float = (idle_start - preview_bubble.y) / preview_bubble.lift
	_check(preview_tank.is_processing() and idle_travel > 0.0 and preview_tank._flow_time > flow_start,
		"labo : le liquide et les bulles du catalogue bougent en mouvement réduit")
	lab.scene_changer = func(path: String) -> void: next_scene[0] = path
	lab._select_card("avortons_des_caves")
	lab._improve(0)
	await _remove(lab)
	incubation = await _open_scene(GameRoutes.LABORATORY_INCUBATION)
	_check(incubation.confirm_button.text == "Créer" and not PlayerData.owns_monster("avortons_des_caves_n1"),
		"labo : la création attend sa confirmation")
	_check(incubation.tank._card.silhouette, "labo : la cuve garde la silhouette avant création")
	await _tap(_center(incubation.confirm_button))
	_check(not incubation.tank._card.silhouette, "labo : la révélation retrouve l'illustration")
	_check(not incubation.return_button.visible and not incubation.skip_hint.visible
		and incubation.tank._animating, "labo : le mouvement réduit conserve la seconde révélation")
	var original_progress: float = incubation.tank._elapsed
	incubation.tank.advance(0.10)
	_check(is_equal_approx(incubation.tank._latch_amount(), 1.0),
		"labo : les verrous se ferment à la première mise en pression")
	var burst_bubble = incubation.tank._bubbles.back()
	var burst_start: float = burst_bubble.y
	incubation.tank._process(0.1)
	var burst_travel: float = (burst_start - burst_bubble.y) / burst_bubble.lift
	_check(incubation.tank._pressure > 0.9 and burst_travel > idle_travel * 4.0,
		"labo : la mise en pression accélère nettement les bulles")
	incubation.tank.advance(0.67)
	_check(incubation.tank._rupture > 0.9 and incubation.tank._pressure > 0.9,
		"labo : la métamorphose déclenche un deuxième pic")
	incubation.tank.advance(0.81)
	_check(is_equal_approx(incubation.tank._shock, 0.5),
		"labo : une onde accompagne la révélation")
	incubation.tank.advance(0.94)
	_check(incubation.tank._pressure == 0.0, "labo : la pression retombe avant le résultat")
	incubation.tank.advance(original_progress)
	incubation._tween.custom_step(8.0)
	_check(is_zero_approx(incubation.tank._latch_amount()),
		"labo : la cuve se déverrouille à la fin de la création")
	_check(incubation.return_button.visible and incubation.status.text == "Niveau 1 acquis",
		"labo : la seconde révélation se termine normalement")
	await _remove(incubation)
	Accessibility.reduced_motion = reduced
	get_tree().set_meta("laboratory_incubation", {
		"lineage": "avortons_des_caves", "level": 1, "catalogue": {"family": "neutral"}})
	incubation = await _open_scene(GameRoutes.LABORATORY_INCUBATION)
	var pending_request: Dictionary = incubation._request.duplicate(true)
	var cancel_balance := PlayerData.souls()
	incubation.scene_changer = func(path: String) -> void: next_scene[0] = path
	incubation._back()
	_check(next_scene[0] == GameRoutes.LABORATORY and PlayerData.souls() == cancel_balance
		and not PlayerData.owns_monster("avortons_des_caves_n2"),
		"labo : revenir avant confirmation ne modifie pas la carte ni le solde")
	await _remove(incubation)
	get_tree().set_meta("laboratory_incubation", pending_request)
	incubation = await _open_scene(GameRoutes.LABORATORY_INCUBATION)
	await _tap(_center(incubation.confirm_button))
	_check(incubation.skip_hint.visible and not incubation.return_button.visible,
		"labo : après deux révélations complètes, un appui peut passer la scène")
	_check(incubation.bubble.playing and incubation.bubble.get_parent() == incubation,
		"labo : les bulles jouent dans un lecteur qui appartient à la cuve")
	await _tap(_center(incubation.tank))
	_check(incubation.return_button.visible and incubation.status.text == "Niveau 2 acquis",
		"labo : toucher la cuve passe directement au résultat")
	_check(not incubation.bubble.playing and not incubation.flame.playing
		and not incubation.reveal_sound.playing and incubation.water.playing,
		"labo : passer la scène coupe les effets et laisse seulement l’ambiance")
	await _remove(incubation)

	var quests := await _open_scene("res://scenes/menus/Quests.tscn")
	var quest_scroll: ScrollContainer = quests.get_node("Root/Scroll")
	var quest_panel: Control = quests.get_node(
		"Root/Scroll/Content/DailyPanel/DailyContent/DailyList").get_child(0)
	var quest_row: Control = quest_panel.get_child(0)
	var quest_title: Control = quest_row.get_child(0).get_child(0)
	var quest_action: Button = quest_row.get_child(1).get_child(0)
	var quest_souls_before := PlayerData.souls()
	quest_scroll.ensure_control_visible(quest_title)
	await _settle()
	var before := quest_scroll.scroll_vertical
	await _swipe(_center(quest_title), Vector2(0, -240))
	_check(quest_scroll.scroll_vertical > before + 60
		and PlayerData.souls() == quest_souls_before,
		"quêtes : glisser depuis le texte d'une quête fait défiler sans la collecter")
	await _reset_scroll(quest_scroll)
	quest_scroll.ensure_control_visible(quest_action)
	await _settle()
	before = quest_scroll.scroll_vertical
	await _swipe(_center(quest_action), Vector2(0, -240))
	_check(quest_scroll.scroll_vertical > before + 60
		and is_instance_valid(quest_panel)
		and PlayerData.souls() == quest_souls_before,
		"quêtes : glisser depuis l'action active ou désactivée ne déclenche rien")
	await _remove(quests)
	PlayerData._apply_profile(previous_profile)


## Le salon PVP doit rester utilisable au toucher sans ouvrir de socket :
## deck incomplet, bouton PRÊT inactif et message d'attente lisible.
func _check_pvp_lobby() -> void:
	var god_id: String = PlayerData.player_god_id
	var slot: int = PlayerData.get_selected_deck(god_id)
	var original: Array = PlayerData.get_deck(god_id, slot)
	var page := await _open_scene("res://scenes/menus/PvpLobby.tscn")
	var create: Button = page.get_node(
		"Root/Scroll/Content/ModeScreen/CreateCard/CreateBox/CreateButton")
	var ready_button: Button = page.get_node("Root/Scroll/Content/LobbyScreen/ReadyButton")
	var notice: Label = page.get_node("Root/Scroll/Content/NoticeLabel")
	var title: Label = page.get_node("Root/Scroll/Content/ModeScreen/ModeTitle")
	_check(title.text == "JOUER À DEUX" and ready_button.disabled
		and not page.lobby_screen.visible,
		"salon : l'écran initial choisit le mode et PRÊT reste inactif sans adversaire")
	PlayerData._decks_by_god[god_id][slot] = []
	await _tap(_center(create))
	_check(notice.visible and notice.text == "VEUILLEZ COMPLÉTER VOTRE DECK"
		and LanSession.state == LanSession.State.IDLE,
		"salon : un deck incomplet affiche l'avertissement sans ouvrir de socket")
	_check(ready_button.disabled and not page.lobby_screen.visible,
		"salon : un deck incomplet n'ouvre jamais la salle d'attente")
	PlayerData._decks_by_god[god_id][slot] = original
	var join: Button = page.get_node(
		"Root/Scroll/Content/ModeScreen/JoinCard/JoinBox/JoinButton")
	await _tap(_center(join))
	page._flow.attempted_address = "192.0.2.44"
	page._flow.connection_attempt_pending = true
	LanSession.state = LanSession.State.CONNECTING
	page._refresh_status()
	await _tap(_center(page.cancel_connection_button))
	_check(not page.connection_overlay.visible and page.address_input.text == "192.0.2.44"
		and LanSession.state == LanSession.State.DISCOVERING,
		"salon : le bouton tactile annule la connexion et reprend la recherche")
	await _remove(page)


## Le draft Sélection doit répondre à un vrai toucher natif, pas seulement à
## l'émission directe du signal de carte par un test.
func _check_pvp_draft_touch() -> void:
	var host_transport := FakeTransport.new()
	host_transport.local_id = 1
	var client_transport := FakeTransport.new()
	client_transport.local_id = 2
	host_transport.remote = client_transport
	client_transport.remote = host_transport
	var host_profile := {"name": "Hote", "god_id": "veskar", "deck": []}
	var client_profile := {"name": "Client", "god_id": "nerava", "deck": []}
	var rules := MatchRulesModel.default_config()
	rules["mode"] = MatchRulesModel.MODE_DRAFT
	rules["series"] = MatchRulesModel.SERIES_FT1
	rules["power_tier"] = 4
	rules["locked"] = true
	var host := SeriesCoordinatorModel.new()
	var client := SeriesCoordinatorModel.new()
	host.attach(host_transport, true, GameState.PLAYER_ONE, 2, host_profile, client_profile,
		rules, 987654)
	client.attach(client_transport, false, GameState.PLAYER_TWO, 0, client_profile,
		host_profile, rules)
	host.host_start_series()
	PvpMatchContext.close_presence()
	PvpMatchContext.clear()
	PvpMatchContext.begin_preparation(host, null, GameState.PLAYER_ONE, 1, 2,
		host_profile, client_profile, rules, host.public_state())
	var page: Control = await _open_scene("res://scenes/menus/PvpPreparation.tscn")
	var view = page.preparation_view
	var cards: Array = view.local_grid._cards
	_check(cards.size() == 2 and view.draft_deck_grid.get_child_count() == 0,
		"draft tactile : deux offres locales et un deck vide sont affichés")
	if cards.size() == 2:
		var point := _center(cards[0] as MonsterCard)
		var remaining := host.remaining_seconds()
		_press(point)
		await get_tree().create_timer(0.52).timeout
		_release(point)
		await _settle()
		_check(view._inspector._sheet.visible and not view._inspector._sheet.use_button.visible
			and view.draft_deck_grid.get_child_count() == 0, "draft : maintenir consulte sans choisir")
		_check(host.remaining_seconds() < remaining and not view._inspector._sheet._card.silhouette,
			"draft : le chrono continue et la carte jouable conserve son illustration")
		if view._inspector._sheet.visible:
			page.notification(NOTIFICATION_WM_GO_BACK_REQUEST)
		_check(not view._inspector._sheet.visible and not page._leaving, "draft : retour ferme la fiche sans quitter la série")
		await _tap(_center(cards[0] as MonsterCard))
	_check(view.draft_deck_grid.get_child_count() == 1
		and view.draft_status.text.contains("Choix enregistré"),
		"draft tactile : un toucher sélectionne une seule offre et actualise le deck")
	if view.draft_deck_grid.get_child_count() == 1:
		var chosen: MonsterCard = view.draft_deck_grid._cards[0]
		page.scroll.ensure_control_visible(chosen)
		await _settle()
		_press(_center(chosen))
		await get_tree().create_timer(0.52).timeout
		_release(_center(chosen))
		_check(view._inspector._sheet.visible and view._inspector._sheet._shown_variant == chosen.get_monster_id(),
			"draft : le deck en construction reste consultable")
		view.show_loadout({"god_id": "veskar", "deck": ProfileFixture.DECK}, 4, "ft1")
		await _settle()
		_check(not view._inspector._sheet.visible, "draft : changement de phase referme la fiche")
		var final_card: MonsterCard = view.deck_grid._cards[0]
		page.scroll.ensure_control_visible(final_card)
		await _settle()
		_press(_center(final_card))
		await get_tree().create_timer(0.52).timeout
		_release(_center(final_card))
		_check(view._inspector._sheet.visible and view._inspector._sheet._shown_variant == final_card.get_monster_id(),
			"préparation : la fiche du deck final est consultable sans validation")
	await _remove(page)
	PvpMatchContext.close_presence()
	PvpMatchContext.clear()
	host.close()
	client.close()
	LanSession.reset()


func _check_other_menus() -> void:
	var stats := await _open_scene("res://scenes/menus/Stats.tscn")
	var scroll: ScrollContainer = stats.get_node("Root/Scroll")
	var edit: Button = scroll.get_node("Content/ProfilePanel/ProfileContent/PseudoRow/EditButton")
	await _tap(_center(edit))
	_check(stats.edit_row.visible, "profil : un seul appui ouvre l'édition du pseudo")
	stats._cancel_edit()
	# Les sections campagne, collection, dieux et records dépassent le viewport.
	await _settle()
	var value_before := scroll.scroll_vertical
	await _swipe(_point(scroll, Vector2(100, 400)), Vector2(0, -200))
	_check(scroll.scroll_vertical > value_before, "profil : défilement tactile des statistiques")
	await _remove(stats)

func _check_buffered_input() -> void:
	# Vérifie aussi le regroupement d'événements utilisé par défaut en jeu.
	Input.use_accumulated_input = true
	var page := await _open_scene("res://scenes/menus/HowToPlay.tscn")
	page.get_node("Content").offset_bottom = -1020.0
	await _tap(_center(page.tabs.get_child(1)))
	var scroll: ScrollContainer = page.scroll
	await _swipe(_point(scroll, Vector2(200, 400)), Vector2(0, -240))
	_check(scroll.scroll_vertical > 100, "entrée regroupée : le défilement fonctionne avec les réglages du jeu")
	await _remove(page)
	Input.use_accumulated_input = false


func _check_battle_touch() -> void:
	var saved_npc: String = BattleContext.selected_npc_id
	var saved_first: int = BattleContext.forced_first_player
	BattleContext.select_opponent(preload("res://tests/support/OpponentFixture.gd").get_npc("disciple_muraille"))
	BattleContext.forced_first_player = GameState.PLAYER_HUMAN
	var board := await _open_scene("res://scenes/game/Board.tscn")
	var hand: HandView = board.get_node("Root/HandView")
	var card: MonsterCard = hand.get_child(0).get_child(0)
	var original_rect := card.get_global_rect()
	await _tap(_center(board.board_view.slot_at(0, 0)))
	_check(board.hud._banner.text == "À toi de jouer", "combat : toucher le plateau sans carte garde l'annonce du tour")
	await _tap(_center(card))
	_check(board._selected_monster_id != "", "combat : sélectionner une carte avec un toucher natif")
	_check(card.hand_lift() > 0 and card.get_global_rect() == original_rect and hand.card_at(1).hand_lift() == 0,
		"combat : seule la carte choisie se soulève, sa cible tactile reste fixe")
	await _tap(_center(card))
	_check(board._selected_monster_id.is_empty() and card.hand_lift() == 0,
		"combat : retoucher la carte active la désélectionne et la rabaisse")
	await _tap(_center(card))
	board.notification(NOTIFICATION_WM_GO_BACK_REQUEST)
	_check(board._selected_monster_id.is_empty(), "combat : retour Android désélectionne sans jouer")
	await _tap(_center(card))
	var slot: Panel = board.get_node("Root/BoardArea/BoardView/cell_1_1")
	var state: GameState = board.turn_manager.get_state()
	# Le plateau peut comporter une case bloquée : choisir une case libre.
	for index in range(state.board.size()):
		if state.board[index]["cell_type"] != GameState.CELL_BLOCKED:
			slot = board.get_node("Root/BoardArea/BoardView").get_node("cell_%d_%d" % [
				index / GameState.BOARD_SIZE, index % GameState.BOARD_SIZE])
			break
	var target := _center(slot)
	_press(target)
	_check(state.human_hand.size() == DeckRules.DECK_SIZE, "combat : aucune pose à l'appui")
	_drag(target + Vector2(70, 0), Vector2(70, 0))
	_release(target, true)
	_check(state.human_hand.size() == DeckRules.DECK_SIZE and board._selected_monster_id == card.get_monster_id(),
		"combat : une annulation système avant le délai ne pose pas la carte")
	await _tap(_center(slot))
	_check(state.human_hand.size() == DeckRules.DECK_SIZE - 1, "combat : une seule carte est posée au toucher")
	await _remove(board)
	BattleContext.selected_npc_id = saved_npc
	BattleContext.forced_first_player = saved_first


func _check_board_hold() -> void:
	var saved_npc := BattleContext.selected_npc_id
	var saved_first := BattleContext.forced_first_player
	BattleContext.select_opponent(preload("res://tests/support/OpponentFixture.gd").get_npc("disciple_muraille"))
	for mouse in [false, true]:
		var board := await _open_battle(GameState.PLAYER_HUMAN)
		var view: BoardView = board.board_view
		var state: GameState = board.turn_manager.get_state()
		var first := _free_cell(state)
		var second := _free_cell(state, func(r: int, c: int) -> bool: return Vector2i(r, c) != first)
		var start := _center(view.slot_at(first.x, first.y))
		var end := _center(view.slot_at(second.x, second.y))
		var card: MonsterCard = board.hand_view.card_at(0)
		var id := card.get_monster_id()
		var device := "à la souris" if mouse else "au doigt"
		if mouse:
			_mouse_move(_center(card))
			_mouse_button(_center(card), true)
			_mouse_button(_center(card), false)
			_mouse_button(_center(card), true)
			_mouse_button(_center(card), false)
			_check(not card.has_focus() and card.hand_lift() == 0 and board._selected_monster_id.is_empty(),
				"souris : la désélection enlève le relief et le cadre de focus")
			_mouse_button(_center(card), true)
			_mouse_button(_center(card), false)
			_mouse_move(start)
			_mouse_button(start, true)
			_mouse_move(end)
		else:
			await _tap(_center(card))
			_press(start)
			_drag(end, end - start)
			var outside := _center(card)
			_drag(outside, outside - end)
			_release(outside)
			await _settle()
			_check(state.human_hand.size() == DeckRules.DECK_SIZE and board._selected_monster_id == id,
				"terrain : sortir du plateau avant le délai conserve la carte")
			_press(start)
			await get_tree().create_timer(BoardView.PLACEMENT_HOLD_SECONDS + 0.05).timeout
			_drag(outside, outside - start)
			_release(outside)
			await _settle()
			_check(view._drop_target == Vector2i(-1, -1) and state.human_hand.size() == DeckRules.DECK_SIZE
				and board._selected_monster_id == id and card.hand_lift() > 0 and is_equal_approx(card.modulate.a, 1.0),
				"terrain : lâcher hors plateau conserve la sélection et retire la copie")
			_press(start)
			await get_tree().create_timer(BoardView.PLACEMENT_HOLD_SECONDS + 0.05).timeout
			_release(start, true)
			await _settle()
			_check(not board._card_drag.is_dragging() and board._selected_monster_id == id
				and view._drop_target == Vector2i(-1, -1) and state.human_hand.size() == DeckRules.DECK_SIZE,
				"terrain : une annulation système après maintien ne pose rien")
			_press(start)
			_drag(end, end - start)
		await get_tree().create_timer(BoardView.PLACEMENT_HOLD_SECONDS * 0.5).timeout
		_check(not board._card_drag.is_dragging() and state.human_hand.size() == DeckRules.DECK_SIZE,
			"terrain : le mouvement initial ne pose rien avant le relâchement " + device)
		await get_tree().create_timer(BoardView.PLACEMENT_HOLD_SECONDS).timeout
		_check(board._card_drag.is_dragging() and view._drop_target == second and card.modulate.a < 1.0
			and state.human_hand.size() == DeckRules.DECK_SIZE,
			"terrain : après le seuil de maintien la visée apparaît sur la case rejointe dès l'appui " + device)
		if mouse:
			_mouse_move(start)
		else:
			_drag(start, start - end)
		await _settle()
		_check(view._drop_target == first, "terrain : le maintien autorise un changement de direction " + device)
		if mouse:
			_mouse_move(end)
		else:
			_drag(end, end - start)
		await _settle()
		_check(view._drop_target == second, "terrain : la surbrillance suit le déplacement " + device)
		if mouse:
			_mouse_button(end, false)
		else:
			_release(end)
		await _settle()
		_check(state.get_cell(first.x, first.y).owner == GameState.PLAYER_NONE
			and state.get_cell(second.x, second.y).owner == GameState.PLAYER_HUMAN
			and state.human_hand.size() == DeckRules.DECK_SIZE - 1 and board._selected_monster_id.is_empty(),
			"terrain : seule la destination finale reçoit la carte " + device)
		await _remove(board)
	var quick := await _open_battle(GameState.PLAYER_HUMAN)
	var quick_state: GameState = quick.turn_manager.get_state()
	var origin := _free_cell(quick_state)
	var destination := _free_cell(quick_state, func(r: int, c: int) -> bool: return Vector2i(r, c) != origin)
	var from := _center(quick.board_view.slot_at(origin.x, origin.y))
	var to := _center(quick.board_view.slot_at(destination.x, destination.y))
	await _tap(_center(quick.hand_view.card_at(0)))
	_press(from)
	_drag(to, to - from)
	_release(to)
	await _settle()
	_check(quick_state.get_cell(origin.x, origin.y).owner == GameState.PLAYER_NONE
		and quick_state.get_cell(destination.x, destination.y).owner == GameState.PLAYER_HUMAN
		and quick_state.human_hand.size() == DeckRules.DECK_SIZE - 1,
		"terrain : un glissement bref pose une seule fois sur la case de relâchement")
	await _remove(quick)
	var still := await _open_battle(GameState.PLAYER_HUMAN)
	var current: GameState = still.turn_manager.get_state()
	var cell := _free_cell(current)
	var slot: Control = still.board_view.slot_at(cell.x, cell.y)
	var point := _center(slot) - Vector2(0, slot.size.y * 0.30)
	await _tap(_center(still.hand_view.card_at(0)))
	_press(point)
	await get_tree().create_timer(BoardView.PLACEMENT_HOLD_SECONDS + 0.05).timeout
	_check(still._card_drag.is_dragging(), "terrain : un maintien immobile affiche la carte après le seuil prévu")
	_release(point)
	await _settle()
	_check(current.get_cell(cell.x, cell.y).owner == GameState.PLAYER_HUMAN
		and current.human_hand.size() == DeckRules.DECK_SIZE - 1,
		"terrain : un maintien immobile pose sur la case pressée malgré le décalage visuel")
	await _remove(still)
	BattleContext.selected_npc_id = saved_npc
	BattleContext.forced_first_player = saved_first


func _check_battle_keyboard_and_gamepad() -> void:
	var saved_npc: String = BattleContext.selected_npc_id
	var saved_first: int = BattleContext.forced_first_player
	BattleContext.select_opponent(preload("res://tests/support/OpponentFixture.gd").get_npc("disciple_muraille"))
	var board := await _open_battle(GameState.PLAYER_HUMAN)
	var view: BoardView = board.board_view
	var state: GameState = board.turn_manager.get_state()
	view.slot_at(0, 0).grab_focus()
	await _key(KEY_SPACE)
	_check(board.hud._banner.text == "À toi de jouer" and state.human_hand.size() == DeckRules.DECK_SIZE,
		"combat : une case sans sélection conserve le message du tour")
	view.slot_at(0, 0).release_focus()
	await _key(KEY_TAB)
	var card: MonsterCard = board.hand_view.card_at(0)
	_check(root.gui_get_focus_owner() == card, "combat : Tab ouvre la navigation sur la main")
	await _key(KEY_SPACE)
	var focused := root.gui_get_focus_owner()
	_check(board._selected_monster_id == card.get_monster_id()
		and focused != null and view.is_ancestor_of(focused),
		"combat : Espace sélectionne la carte et conduit à une case jouable")
	await _joy(JOY_BUTTON_A)
	_check(state.human_hand.size() == DeckRules.DECK_SIZE - 1,
		"combat : la validation à la manette pose exactement une carte")
	await _remove(board)
	BattleContext.selected_npc_id = saved_npc
	BattleContext.forced_first_player = saved_first


func _check_battle_power_help() -> void:
	var saved_npc: String = BattleContext.selected_npc_id
	var saved_first: int = BattleContext.forced_first_player
	BattleContext.select_opponent(preload("res://tests/support/OpponentFixture.gd").get_npc("disciple_muraille"))
	var board := await _open_battle(GameState.PLAYER_HUMAN)
	var view: BoardView = board.board_view
	var state: GameState = board.turn_manager.get_state()
	var card: MonsterCard = board.hand_view.card_for_monster("devoracle_n2")
	var hud: BattleHUD = board.hud
	var button: Button = hud._human_help
	_check(not card.has_node("PowerHelpButton")
		and button.get_global_rect().position.y >= hud._human_portrait.get_global_rect().end.y
		and hud._ai_help.get_global_rect().position.y >= hud._ai_portrait.get_global_rect().end.y,
		"combat : l’aide est sous les deux portraits et libère les cartes")
	await _swipe(_center(button), Vector2(0, -160))
	_check(not board._power_help.visible and board._selected_monster_id == ""
		and not board._card_drag.is_dragging(), "combat : glisser sur le ? ne déclenche aucune action")
	await _tap(_center(button))
	_check(board._power_help.visible and board._selected_monster_id == ""
		and state.human_hand.size() == DeckRules.DECK_SIZE
		and board._power_help._title.text == hud._human_god.text
		and board._power_help._rows.get_child_count() == 3,
		"combat : toucher le ? ouvre tous les pouvoirs du dieu local")
	var panel: PanelContainer = board._power_help._panel
	_check(Rect2(Vector2.ZERO, board.size).encloses(panel.get_rect())
		and is_equal_approx(panel.size.y, panel.get_combined_minimum_size().y),
		"combat : la bulle tient à l’écran et prend la hauteur de son contenu")
	await _tap(_center(board._power_help._close_button))
	await _tap(_center(hud._ai_help))
	_check(board._power_help.visible and board._power_help._title.text == hud._ai_god.text
		and board._power_help._rows.get_child_count() == 1,
		"combat : l’autre bouton affiche les pouvoirs du dieu adverse")
	await _tap(_center(board._power_help._close_button))
	await _tap(_center(card))
	await _tap(_center(button))
	# Prend une case libre en dehors de la bulle.
	var cell := _free_cell(state, func(row: int, col: int) -> bool:
		return not panel.get_global_rect().has_point(_center(view.slot_at(row, col))))
	if cell.x < 0:
		_check(false, "combat : une case libre reste visible à côté de l’aide")
		await _remove(board)
		BattleContext.selected_npc_id = saved_npc
		BattleContext.forced_first_player = saved_first
		return
	var destination := _center(view.slot_at(cell.x, cell.y))
	await _tap(destination)
	_check(not board._power_help.visible and board._selected_monster_id == card.get_monster_id()
		and state.human_hand.size() == DeckRules.DECK_SIZE,
		"combat : fermer l’aide en touchant une case libre ne pose pas la carte sélectionnée")
	await _tap(destination)
	_check(state.human_hand.size() == DeckRules.DECK_SIZE - 1
		and not view.card_at(cell.x, cell.y).has_node("PowerHelpButton"),
		"combat : la carte peut être jouée et sa case ne porte pas de bouton d’aide")
	await _remove(board)
	BattleContext.selected_npc_id = saved_npc
	BattleContext.forced_first_player = saved_first


## Glisser une carte de la main jusqu'au plateau, au doigt puis à la souris.
func _check_battle_drag() -> void:
	var saved_npc: String = BattleContext.selected_npc_id
	var saved_first: int = BattleContext.forced_first_player
	BattleContext.select_opponent(preload("res://tests/support/OpponentFixture.gd").get_npc("disciple_muraille"))

	var board := await _open_battle(GameState.PLAYER_HUMAN)
	var hand: HandView = board.get_node("Root/HandView")
	var view: BoardView = board.get_node("Root/BoardArea/BoardView")
	var state: GameState = board.turn_manager.get_state()
	var cell := _free_cell(state)
	var card: MonsterCard = hand.get_child(0).get_child(0)
	var start := _center(card)
	var lift: float = board._card_drag.TOUCH_LIFT * view.slot_at(0, 0).size.y
	var release := _center(view.slot_at(cell.x, cell.y)) + Vector2(0, lift)
	_press(start)
	for step in range(1, 9):
		var point := start.lerp(release, float(step) / 8.0)
		_drag(point, (release - start) / 8.0)
		await get_tree().process_frame
	await _settle()
	_check(board._card_drag.is_dragging() and view._drop_target == cell and card.modulate.a < 1.0,
		"glisser : la copie suit le doigt et la case visée s'éclaire")
	_release(release)
	await _settle()
	_check(state.human_hand.size() == DeckRules.DECK_SIZE - 1 and state.get_cell(cell.x, cell.y)["owner"] == GameState.PLAYER_HUMAN
		and view._drop_target == Vector2i(-1, -1) and board._card_drag.get_child_count() == 0,
		"glisser : relâcher sur une case y pose la carte une seule fois")
	await _remove(board)

	board = await _open_battle(GameState.PLAYER_HUMAN)
	hand = board.get_node("Root/HandView")
	view = board.get_node("Root/BoardArea/BoardView")
	state = board.turn_manager.get_state()
	cell = _free_cell(state)
	card = hand.get_child(0).get_child(0)
	# Lâchée un peu à côté du centre, la carte va quand même sur la case la plus proche.
	var near := _center(view.slot_at(cell.x, cell.y)) + Vector2(view.slot_at(0, 0).size.x * 0.3, lift)
	await _drag_touch(_center(card), near)
	_check(state.human_hand.size() == DeckRules.DECK_SIZE - 1 and state.get_cell(cell.x, cell.y)["owner"] == GameState.PLAYER_HUMAN,
		"glisser : une carte lâchée près d'une case est posée sur cette case")
	await _remove(board)

	board = await _open_battle(GameState.PLAYER_HUMAN)
	hand = board.get_node("Root/HandView")
	state = board.turn_manager.get_state()
	card = hand.get_child(0).get_child(0)
	await _drag_touch(_center(card), _center(card) + Vector2(0, 260))
	_check(state.human_hand.size() == DeckRules.DECK_SIZE and board._selected_monster_id == ""
		and is_equal_approx(card.modulate.a, 1.0) and board._card_drag.get_child_count() == 0,
		"glisser : relâcher hors du plateau ne joue rien et la carte revient sans sélection")
	_press(_center(card))
	_drag(_center(card) + Vector2(8, 0), Vector2(8, 0))
	_release(_center(card) + Vector2(8, 0))
	await _settle()
	_check(board._selected_monster_id == card.get_monster_id() and state.human_hand.size() == DeckRules.DECK_SIZE,
		"glisser : un petit mouvement reste un appui qui sélectionne la carte")
	await _remove(board)

	board = await _open_battle(GameState.PLAYER_HUMAN)
	hand = board.get_node("Root/HandView")
	view = board.get_node("Root/BoardArea/BoardView")
	state = board.turn_manager.get_state()
	cell = _free_cell(state)
	card = hand.get_child(0).get_child(0)
	var mouse_start := _center(card)
	var mouse_end := _center(view.slot_at(cell.x, cell.y))
	_mouse_move(mouse_start)
	_mouse_button(mouse_start, true)
	for step in range(1, 9):
		_mouse_move(mouse_start.lerp(mouse_end, float(step) / 8.0))
		await get_tree().process_frame
	_mouse_button(mouse_end, false)
	await _settle()
	_check(state.human_hand.size() == DeckRules.DECK_SIZE - 1 and state.get_cell(cell.x, cell.y)["owner"] == GameState.PLAYER_HUMAN,
		"glisser : la souris pose aussi la carte sur la case visée")
	await _remove(board)

	board = await _open_battle(GameState.PLAYER_AI)
	hand = board.get_node("Root/HandView")
	view = board.get_node("Root/BoardArea/BoardView")
	state = board.turn_manager.get_state()
	cell = _free_cell(state)
	card = hand.get_child(0).get_child(0)
	await _drag_touch(_center(card), _center(view.slot_at(cell.x, cell.y)) + Vector2(0, lift))
	_check(state.human_hand.size() == DeckRules.DECK_SIZE and state.get_cell(cell.x, cell.y)["owner"] != GameState.PLAYER_HUMAN,
		"glisser : aucune carte ne peut être posée pendant le tour adverse")
	await _remove(board)

	BattleContext.selected_npc_id = saved_npc
	BattleContext.forced_first_player = saved_first


func _check_battle_card_inspection() -> void:
	var saved_npc := BattleContext.selected_npc_id
	var saved_first := BattleContext.forced_first_player
	BattleContext.select_opponent(preload("res://tests/support/OpponentFixture.gd").get_npc("disciple_muraille"))
	var board := await _open_battle(GameState.PLAYER_HUMAN)
	var state: GameState = board.turn_manager.get_state()
	var card: MonsterCard = board.hand_view.card_for_monster("devoracle_n2")
	var sheet: MonsterInfoSheet = board._card_inspector._sheet
	var origin := _center(card)
	_press(origin)
	await get_tree().create_timer(0.52).timeout
	_check(sheet.visible and sheet._shown_variant == card.get_monster_id()
		and sheet.description_label.text == MonsterLoader.get_monster(card.get_monster_id())["power_text"]
		and not sheet.use_button.visible and board._selected_monster_id == "",
		"inspection : un appui long affiche le pouvoir de la forme en main sans la sélectionner")
	_release(origin)
	await _settle()
	_check(sheet.visible and not board._card_drag.is_dragging() and board._selected_monster_id == "",
		"inspection : le relâchement laisse la fiche ouverte sans déclencher le glissement")
	_check(sheet._panel.get_rect().get_center().is_equal_approx(board.size * 0.5)
		and Rect2(Vector2.ZERO, board.size).encloses(sheet._panel.get_rect()),
		"inspection : la fiche est centrée et tient dans le plateau")
	await _tap(_center(sheet.close_button))
	_check(not sheet.visible, "inspection : la croix ferme la fiche")

	_press(origin)
	_drag(origin + Vector2(0, -90), Vector2(0, -90))
	await get_tree().create_timer(0.52).timeout
	_check(not sheet.visible and board._card_drag.is_dragging(),
		"inspection : un déplacement annule l'appui long et amorce le glissement")
	_release(origin, true)
	await _settle()

	var cell := _free_cell(state)
	var variant := MonsterLoader.get_monster("devoracle_n2")
	var placed := BattleMonster.new()
	placed.configure("devoracle_n2", variant)
	placed.temporary_weakness = 1
	_check(state.place_initial_monster(cell.x, cell.y, placed, GameState.PLAYER_AI),
		"inspection : un monstre adverse peut servir de cible de consultation")
	board.board_view.refresh(state)
	await _settle()
	await _tap(_center(card))
	var occupied := _center(board.board_view.slot_at(cell.x, cell.y))
	_press(occupied)
	await get_tree().create_timer(0.52).timeout
	_release(occupied)
	await _settle()
	_check(sheet.visible and not board._card_drag.is_dragging() and board._selected_monster_id == card.get_monster_id()
		and state.human_hand.size() == DeckRules.DECK_SIZE, "terrain : une case occupée garde l'inspection avec une sélection")
	await _tap(_center(sheet.close_button))
	await _tap(_center(card))
	state.current_player = GameState.PLAYER_AI
	board.board_view.refresh(state)
	board._update_interaction()
	await _settle()
	var target := _center(board.board_view.slot_at(cell.x, cell.y))
	_mouse_button(target, true)
	await get_tree().create_timer(0.52).timeout
	_mouse_button(target, false)
	await _settle()
	_check(sheet.visible and sheet._shown_variant == "devoracle_n2"
		and not sheet.stats_label.visible and sheet._card.displayed_weakness() == 1
		and sheet._card.get_battle_monster() == placed,
		"inspection : un clic maintenu montre le monstre adverse et son état en combat")
	placed.temporary_weakness = 2
	await _settle()
	_check(sheet._card.displayed_weakness() == 2,
		"inspection : les valeurs se mettent à jour pendant que la fiche reste ouverte")
	await _tap(Vector2(15.0, 15.0))
	_check(not sheet.visible and state.human_hand.size() == DeckRules.DECK_SIZE,
		"inspection : toucher à côté ferme la fiche sans poser de carte")

	var ally_cell := _free_cell(state)
	var ally := BattleMonster.new()
	ally.configure("mache_mur_n1", MonsterLoader.get_monster("mache_mur_n1"))
	state.place_initial_monster(ally_cell.x, ally_cell.y, ally, GameState.PLAYER_HUMAN)
	board.board_view.refresh(state)
	target = _center(board.board_view.slot_at(ally_cell.x, ally_cell.y))
	_press(target)
	await get_tree().create_timer(0.52).timeout
	_release(target)
	await _settle()
	_check(sheet.visible and sheet._shown_variant == "mache_mur_n1"
		and not sheet.description_label.visible and not sheet.power_row.visible,
		"inspection : une carte alliée sans pouvoir ne réserve pas d'espace pour un pouvoir")
	await _tap(_center(sheet.close_button))
	for monster_id: String in ["nud_vivant_n1", "nud_vivant_n3"]:
		var swarm_cell := _free_cell(state)
		var swarm := BattleMonster.new()
		swarm.configure(monster_id, MonsterLoader.get_monster(monster_id))
		state.place_initial_monster(swarm_cell.x, swarm_cell.y, swarm, GameState.PLAYER_HUMAN)
		board.board_view.refresh(state)
		target = _center(board.board_view.slot_at(swarm_cell.x, swarm_cell.y))
		_press(target)
		await get_tree().create_timer(0.52).timeout
		_release(target)
		await _settle()
		var placement := "au hasard" if monster_id.ends_with("n1") else "en priorité vers les ennemis"
		_check(sheet.visible and sheet.description_label.text.contains("1 lame d’attaque par carte reliée")
			and sheet.description_label.text.contains(placement)
			and not sheet.stats_label.visible,
			"inspection : un texte Essaim court correspondant au pouvoir de la forme")
		await _tap(_center(sheet.close_button))
	await _remove(board)
	BattleContext.selected_npc_id = saved_npc
	BattleContext.forced_first_player = saved_first


func _open_battle(first_player: int) -> Control:
	BattleContext.forced_first_player = first_player
	return await _open_scene("res://scenes/game/Board.tscn")


## Première case jouable : le plateau peut comporter une case bloquée.
func _free_cell(state: GameState, accepts: Callable = Callable()) -> Vector2i:
	for row in range(state.board_size):
		for col in range(state.board_size):
			var cell := state.get_cell(row, col)
			if cell["cell_type"] != GameState.CELL_BLOCKED and cell["owner"] == GameState.PLAYER_NONE \
					and (not accepts.is_valid() or accepts.call(row, col)):
				return Vector2i(row, col)
	return Vector2i(-1, -1)


func _drag_touch(start: Vector2, finish: Vector2) -> void:
	_press(start)
	for step in range(1, 9):
		_drag(start.lerp(finish, float(step) / 8.0), (finish - start) / 8.0)
		await get_tree().process_frame
	_release(finish)
	await _settle()


func _open_scene(path: String) -> Control:
	var scene: PackedScene = load(path)
	var page := scene.instantiate() as Control
	root.add_child(page)
	await _settle()
	return page


func _remove(node: Node) -> void:
	root.remove_child(node)
	node.queue_free()
	await _settle()


func _reset_scroll(scroll: ScrollContainer) -> void:
	var point := _point(scroll, Vector2(3, 50))
	_press(point)
	_release(point, true)
	scroll.scroll_vertical = 0
	await _settle()


func _tap(position: Vector2) -> void:
	_press(position)
	_release(position)
	await _settle()


func _swipe(start: Vector2, movement: Vector2) -> void:
	_press(start)
	for step in range(1, 9):
		_drag(start + movement * (float(step) / 8.0), movement / 8.0)
		await get_tree().process_frame
	_release(start + movement)
	await _settle()


func _press(position: Vector2, index: int = 0) -> void:
	var event := InputEventScreenTouch.new()
	event.index = index
	event.position = position
	event.pressed = true
	_inject(event)


func _release(position: Vector2, canceled: bool = false, index: int = 0) -> void:
	var event := InputEventScreenTouch.new()
	event.index = index
	event.position = position
	event.canceled = canceled
	_inject(event)


func _drag(position: Vector2, relative: Vector2) -> void:
	var event := InputEventScreenDrag.new()
	event.position = position
	event.relative = relative
	_inject(event)


func _mouse_move(position: Vector2) -> void:
	var event := InputEventMouseMotion.new()
	event.position = position
	_inject(event)


func _mouse_button(position: Vector2, pressed: bool) -> void:
	var event := InputEventMouseButton.new()
	event.position = position
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = pressed
	_inject(event)


func _key(code: Key, shift: bool = false) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.shift_pressed = shift
	event.pressed = true
	root.push_input(event)
	event.pressed = false
	root.push_input(event)
	await _settle()


func _joy(code: JoyButton) -> void:
	var event := InputEventJoypadButton.new()
	event.button_index = code
	event.pressed = true
	root.push_input(event)
	event.pressed = false
	root.push_input(event)
	await _settle()


func _inject(event: InputEvent) -> void:
	# L'entrée passe par Input, y compris l'émulation native et le routage GUI.
	# Les contrôles vivent dans le canevas 1080p ; l'OS reçoit des pixels écran.
	Input.parse_input_event(event.xformed_by(root.get_final_transform()))


func _point(control: Control, local_point: Vector2) -> Vector2:
	return control.get_global_transform_with_canvas() * local_point


func _center(control: Control) -> Vector2:
	return _point(control, control.size * 0.5)


func _find_visible_card(node: Node, rect: Rect2) -> MonsterCard:
	if node is CanvasItem and not node.is_visible_in_tree():
		return null
	if node is MonsterCard and rect.has_point(_center(node)):
		return node
	for child in node.get_children():
		var found := _find_visible_card(child, rect)
		if found != null:
			return found
	return null


func _settle() -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().process_frame


func _check_campaign_map() -> void:
	var path := "user://campaign_touch_checks.json"
	for suffix in ["", ".tmp", ".unreadable"]:
		if FileAccess.file_exists(path + suffix):
			DirAccess.remove_absolute(path + suffix)
	var content := CampaignContentLoaderModel.read()
	if not bool(content.get("ok", false)):
		_check(false, "campagne tactile : le contenu est valide")
		return
	var graph: CampaignGraph = CampaignGraphModel.build(content["definition"])
	var progress := CampaignProgressModel.new()
	progress.mark_completed("tuto_01")
	var service := CampaignServiceModel.new(graph, progress, CampaignStoreModel.new(path), [])
	CampaignContext.set_service_for_tests(service)
	CampaignContext.focus_node_id = "tuto_02"
	var page: Control = await _open_scene("res://scenes/campaign/CampaignMap.tscn")
	await _settle()
	var map: CampaignMapView = page.get_node("Root/Scroll/MapView")
	var scroll: ScrollContainer = page.get_node("Root/Scroll")
	var dialog: CampaignLevelDialog = page.get_node("LevelDialog")
	scroll.scroll_vertical = 0
	await _settle()
	var locked: Control = map.node_control("tuto_03")
	await _tap(_center(locked))
	_check(dialog.visible and dialog.launch_button.disabled,
		"campagne tactile : un nœud verrouillé ouvre sa fiche en consultation")
	var active_node := BattleContext.campaign_node_id
	var attempts := service.progress().attempts_for("tuto_03")
	await _tap(_center(dialog.launch_button))
	_check(dialog.visible and BattleContext.campaign_node_id == active_node
		and service.progress().attempts_for("tuto_03") == attempts,
		"campagne tactile : la fiche d’un verrou ne peut pas lancer le combat")
	await _tap(_center(dialog.close_button))
	var available: Control = map.node_control("tuto_02")
	await _tap(_center(available))
	_check(dialog.visible and not dialog.launch_button.disabled,
		"campagne tactile : toucher un nœud accessible ouvre sa fiche")
	await _tap(_center(dialog.close_button))
	_check(not dialog.visible, "campagne tactile : la croix referme la fiche")
	var completed: Control = map.node_control("tuto_01")
	await _tap(_center(completed))
	_check(dialog.visible and dialog.launch_button.text == "REJOUER",
		"campagne tactile : un niveau terminé reste rejouable")
	await _tap(_center(dialog.close_button))
	await _joy(JOY_BUTTON_DPAD_DOWN)
	_check(root.gui_get_focus_owner() == available,
		"campagne : la manette atteint le niveau accessible")
	await _key(KEY_ENTER)
	_check(dialog.visible and root.gui_get_focus_owner() == dialog.launch_button,
		"campagne : Entrée ouvre la fiche avec le focus sur Affronter")
	await _key(KEY_ESCAPE)
	_check(not dialog.visible and root.gui_get_focus_owner() == available,
		"campagne : la fermeture rend le focus au niveau ouvert")
	await _joy(JOY_BUTTON_DPAD_DOWN)
	_check(root.gui_get_focus_owner() == locked,
		"campagne : la manette atteint aussi le niveau verrouillé")
	await _key(KEY_ENTER)
	_check(dialog.visible and dialog.launch_button.disabled and root.gui_get_focus_owner() == dialog.close_button,
		"campagne : Entrée consulte un niveau verrouillé et place le focus sur Fermer")
	await _key(KEY_ESCAPE)
	scroll.scroll_vertical = 0
	await _settle()
	var before := scroll.scroll_vertical
	await _swipe(_center(available), Vector2(0, -260))
	_check(scroll.scroll_vertical > before + 30 and not dialog.visible,
		"campagne tactile : glisser depuis un nœud fait défiler sans l'activer")
	scroll.scroll_vertical = roundi(scroll.get_v_scroll_bar().max_value)
	await _settle()
	_check(map.node_control("tuto_02") == null, "campagne : le défilement éloigné décharge les niveaux")
	page.get_node("Root/Header/BackButton").grab_focus()
	await _joy(JOY_BUTTON_DPAD_DOWN)
	var focused := root.gui_get_focus_owner()
	_check(focused is CampaignNodeView and focused.node_id in ["tuto_01", "tuto_02"],
		"campagne : la manette recharge et rend visible un niveau accessible hors écran")
	await _remove(page)
	CampaignContext.reset_for_tests()
	for suffix in ["", ".tmp", ".unreadable"]:
		if FileAccess.file_exists(path + suffix):
			DirAccess.remove_absolute(path + suffix)


func _check(condition: bool, label: String) -> void:
	_checks += 1
	print("%s %s" % ["OK" if condition else "ÉCHEC", label])
	if not condition:
		_failures.append(label)
