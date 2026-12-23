## Accueil principal : pseudo, identité du jeu et accès aux deux modes.
extends Control

const Routes := preload("res://scripts/ui/GameRoutes.gd")
const GodIdentityModel := preload("res://scripts/data/GodIdentity.gd")
const FocusScope := preload("res://scripts/ui/input/FocusScope.gd")
const Challenges := preload("res://scripts/application/campaign/BossChallenges.gd")
const Reveal := preload("res://scripts/ui/ExtraContentReveal.gd")

## Destination de chaque mode, après validation du deck.
const MODE_SCENES: Dictionary = {
	"campaign": Routes.CAMPAIGN_MAP,
	"pvp": Routes.PVP_LOBBY,
}
const DECK_WARNING: String = "VEUILLEZ COMPLÉTER VOTRE DECK"

@onready var profile_button: Button = $Content/Header/ProfileButton
@onready var mode_buttons: HBoxContainer = $Content/Hero/Identity/ModeButtons
@onready var campaign_button: Button = $Content/Hero/Identity/ModeButtons/CampaignButton
@onready var pvp_button: Button = $Content/Hero/Identity/ModeButtons/PvpButton
@onready var deck_status: Label = $Content/Hero/Identity/SummarySlot/Summary/DeckStatus
@onready var recovery_notice: Label = $Content/Hero/Identity/RecoveryNotice
@onready var background: MenuBackground = $Background
@onready var portrait_area: Control = $Content/Hero/PortraitArea
@onready var emblem: Control = $Content/Hero/PortraitArea/Emblem
@onready var identity_panel: Control = $Content/Hero/Identity
@onready var summary_slot: Control = $Content/Hero/Identity/SummarySlot
@onready var summary: VBoxContainer = $Content/Hero/Identity/SummarySlot/Summary
@onready var extra_content: Reveal = $Content/Hero/Identity/ExtraContent
@onready var god_portrait: TextureRect = $Content/Hero/PortraitArea/Emblem/GodPortrait
@onready var god_name: Label = $Content/Hero/Identity/SummarySlot/Summary/GodName
@onready var god_title: Label = $Content/Hero/Identity/SummarySlot/Summary/GodTitle
@onready var god_family: Label = $Content/Hero/Identity/SummarySlot/Summary/GodFamily
@onready var deck_warning_overlay: Control = $DeckWarningOverlay
@onready var deck_warning_message: Label = \
	$DeckWarningOverlay/Center/Panel/Content/Message
@onready var complete_deck_button: Button = \
	$DeckWarningOverlay/Center/Panel/Content/Actions/CompleteDeckButton
@onready var close_warning_button: Button = \
	$DeckWarningOverlay/Center/Panel/Content/Actions/CloseButton
@onready var bottom_nav: Control = $BottomNav
@onready var settings_button: Button = $Content/Header/SettingsButton
@onready var settings: SettingsPopover = $Settings

## Navigation injectable : les tests vérifient la destination réelle sans
## changer de scène. Vide en jeu, la scène est alors ouverte normalement.
var scene_changer: Callable = Callable()
var _warning_focus := FocusScope.new()
var _revealing := false


func _ready() -> void:
	profile_button.pressed.connect(_on_profile_pressed)
	campaign_button.pressed.connect(_on_mode_pressed.bind("campaign"))
	pvp_button.pressed.connect(_on_mode_pressed.bind("pvp"))
	extra_content.pantheon_button.pressed.connect(_open_challenges)
	extra_content.free_button.pressed.connect(_open_free_combat)
	summary.minimum_size_changed.connect(_fit_summary)
	complete_deck_button.pressed.connect(_open_collection)
	close_warning_button.pressed.connect(_close_deck_warning)
	portrait_area.resized.connect(_fit_portrait)
	settings.setup(settings_button)
	_fit_portrait.call_deferred()
	_refresh()
	CardArtCache.preload_god_portraits()
	_register_story_anchors()
	_activate_home.call_deferred()


## Les ancres sont des vrais Controls de l'accueil : le spotlight ne dessine
## jamais une copie et le joueur voit exactement la commande qu'il utilisera.
func _register_story_anchors() -> void:
	if get_meta("menu_preview", false):
		return
	StoryService.register_anchor("menu.profile", profile_button)
	StoryService.register_anchor("menu.campaign", campaign_button)
	StoryService.register_anchor("menu.pvp", pvp_button)
	StoryService.register_anchor("menu.deck", deck_status)
	StoryService.register_anchor("menu.bottom_nav", bottom_nav)


## Le premier lancement présente les menus avant toute navigation. Une fois le
## chapitre terminé, l'accueil ne le rejoue plus.
func _start_story_onboarding() -> void:
	if not get_meta("menu_preview", false):
		StoryService.notify_screen(Routes.MAIN_MENU)


func menu_page_activated() -> void:
	_refresh()
	_register_story_anchors()
	_activate_home()


func _activate_home() -> void:
	if get_meta("menu_preview", false) or _revealing:
		return
	if Challenges.available() and get_tree().current_scene == self:
		var service := CampaignContext.get_service()
		var new_unlock := _new_challenge_unlock(service)
		var preview := _challenge_preview_pending()
		if new_unlock or preview:
			var reduced := Accessibility.reduced_motion and not preview
			Challenges.preview_seen = true
			_revealing = true
			var focus := get_viewport().gui_get_focus_owner()
			if focus != null:
				focus.release_focus()
			if not reduced:
				await get_tree().create_timer(Reveal.INTACT_TIME).timeout
				if not is_inside_tree():
					return
			_reserve_extra_space(true)
			if reduced:
				_fit_refuge(1.0)
			else:
				create_tween().tween_method(_fit_refuge, 0.0, 1.0, Reveal.RISE_TIME) \
					.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
			await extra_content.play(summary, Reveal.HEIGHT + 8.0, reduced)
			_revealing = false
			if new_unlock:
				service.mark_story_state(Challenges.REVEAL_STATE)
	_start_story_onboarding()


func menu_swipe_allowed() -> bool:
	return not _revealing and not deck_warning_overlay.visible and not settings.is_open()


func _new_challenge_unlock(service: CampaignService) -> bool:
	return Challenges.unlocked(service) and not service.story_state(Challenges.REVEAL_STATE)


func _challenge_preview_pending() -> bool:
	return Challenges.preview_enabled() and not Challenges.preview_seen


func _reserve_extra_space(show_extra: bool) -> void:
	extra_content.visible = show_extra
	var reserved := UITheme.HOME_IDENTITY_HEIGHT + (Reveal.HEIGHT + 8.0 if show_extra else 0.0)
	identity_panel.offset_top = -reserved - UITheme.HOME_IDENTITY_LIFT
	identity_panel.offset_bottom = -UITheme.HOME_IDENTITY_LIFT


func _fit_refuge(progress: float) -> void:
	background.refuge_progress = progress
	portrait_area.offset_bottom = -UITheme.HOME_IDENTITY_HEIGHT - (Reveal.HEIGHT + 24.0) * progress


func _fit_summary() -> void:
	summary_slot.custom_minimum_size.y = summary.get_combined_minimum_size().y


func _fit_portrait() -> void:
	var portrait_height := clampf(portrait_area.size.y - 80.0,
		UITheme.HOME_PORTRAIT_MIN_HEIGHT, UITheme.HOME_PORTRAIT_MAX_HEIGHT)
	emblem.offset_top = -portrait_height * 0.5
	emblem.offset_bottom = portrait_height * 0.5


func _refresh() -> void:
	profile_button.text = "%s\nProfil & statistiques" % PlayerData.player_name
	var identity := GodIdentityModel.player(PlayerData.player_god_id)
	background.set_god(identity)
	var portrait_path := str(identity.get("asset", ""))
	god_portrait.texture = load(portrait_path) as Texture2D if portrait_path != "" else null
	god_name.text = str(identity.get("name", "Sans dieu")).to_upper()
	var godless := str(identity.get("id", "")) == ""
	god_title.text = "Deck neutre" if godless else str(identity.get("title", "")).capitalize()
	god_family.text = str(identity.get("family_name", "Monstres neutres"))
	god_family.add_theme_color_override("font_color", Color(str(identity.get("color", "#e9e1d1"))))
	god_title.add_theme_color_override("font_color", UITheme.COL_TEXT_DIM)
	_restore_deck_status()
	_fit_summary()
	var show_extra := Challenges.available() and not _challenge_preview_pending() \
		and not _new_challenge_unlock(CampaignContext.get_service())
	_reserve_extra_space(show_extra)
	_fit_refuge(1.0 if show_extra else 0.0)
	recovery_notice.text = PlayerData.profile_load_notice
	recovery_notice.visible = not recovery_notice.text.is_empty()
	recovery_notice.add_theme_color_override("font_color", UITheme.COL_WARNING)
	if not get_meta("menu_preview", false):
		CardArtCache.activate_god(PlayerData.player_god_id, 1, PlayerData.get_active_deck())


## État normal du deck : texte recalculé depuis le profil, jamais depuis une
## chaîne mémorisée. Un ancien minuteur ne peut donc pas restaurer un texte
## obsolète après plusieurs clics rapides.
func _restore_deck_status() -> void:
	var deck := PlayerData.get_active_deck()
	deck_status.text = "Deck %d • %d/%d cartes • %s/%d points" % [
		PlayerData.get_selected_deck() + 1, deck.size(), DeckRules.DECK_SIZE,
		UIFormat.cost(DeckRules.deck_cost(MonsterLoader, deck)), DeckRules.DECK_BUDGET
	]
	deck_status.add_theme_color_override("font_color", UITheme.COL_TEXT)


## Condition unique, partagée par les deux modes.
func _deck_is_ready(mode: String = "") -> bool:
	var deck := PlayerData.get_active_deck()
	if DeckRules.is_deck_valid(MonsterLoader, deck, PlayerData.player_god_id):
		return true
	# Exception d'amorçage unique : le tout premier tutoriel est conçu pour les
	# cinq cartes du profil neuf. Le PVP et tous les autres niveaux restent à 8.
	if mode == "campaign" and PlayerData.player_god_id == "" and deck.size() >= 5:
		var service := CampaignContext.get_service()
		return service.is_ready() and not service.is_completed("tuto_01")
	return false


func _open_free_combat() -> void:
	if not _revealing and Challenges.available():
		Routes.go_with_override(get_tree(), scene_changer, Routes.FREE_COMBAT)


func _on_mode_pressed(mode: String) -> void:
	if mode == "campaign" and CampaignContext.get_service().load_error() != OK:
		Routes.go_with_override(get_tree(), scene_changer, Routes.CAMPAIGN_MAP)
		return
	if not _deck_is_ready(mode):
		_show_deck_warning(campaign_button if mode == "campaign" else pvp_button)
		return
	Routes.go_with_override(get_tree(), scene_changer, str(MODE_SCENES[mode]))


func _show_deck_warning(opener: Button) -> void:
	settings.close()
	_warning_focus.capture(deck_warning_overlay, opener)
	var deck := PlayerData.get_active_deck()
	deck_warning_message.text = "%s\n\nVotre deck contient %d carte%s sur %d. Complétez-le avant de lancer une campagne ou une partie PVP." % [
		DECK_WARNING, deck.size(), "s" if deck.size() > 1 else "", DeckRules.DECK_SIZE
	]
	deck_warning_overlay.visible = true
	complete_deck_button.grab_focus()


func _close_deck_warning() -> void:
	deck_warning_overlay.visible = false
	_warning_focus.restore()


func _open_collection() -> void:
	_close_deck_warning()
	Routes.go_with_override(get_tree(), scene_changer, Routes.COLLECTION)


func _input(event: InputEvent) -> void:
	if _revealing:
		get_viewport().set_input_as_handled()
	elif deck_warning_overlay != null and deck_warning_overlay.is_visible_in_tree():
		_warning_focus.handle(event, [complete_deck_button, close_warning_button], get_viewport())
	elif is_visible_in_tree() and not get_meta("menu_preview", false) \
			and get_viewport().gui_get_focus_owner() == null and FocusScope.navigation_step(event) != 0:
		campaign_button.grab_focus()
		get_viewport().set_input_as_handled()


func _unhandled_input(event: InputEvent) -> void:
	if settings.is_open() and event.is_action_pressed("ui_cancel"):
		settings.close()
		get_viewport().set_input_as_handled()
		return
	if deck_warning_overlay.visible and event.is_action_pressed("ui_cancel"):
		_close_deck_warning()
		get_viewport().set_input_as_handled()


func _notification(what: int) -> void:
	# Le retour Android quitte l'application depuis l'accueil ; les autres
	# écrans l'interceptent avant d'arriver ici.
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		if get_meta("menu_preview", false) or _revealing:
			return
		if MenuNavigation.cancel_for_back():
			return
		if is_instance_valid(settings) and settings.is_open():
			settings.close()
			return
		if is_instance_valid(deck_warning_overlay) and deck_warning_overlay.visible:
			_close_deck_warning()
			return
		if StoryService.is_playing() or StoryService.is_tutorial_running():
			return
		Audio.quit_game()


func _on_profile_pressed() -> void:
	Routes.go(get_tree(), Routes.STATS)


func _open_challenges() -> void:
	if not _revealing and Challenges.available():
		Routes.go_with_override(get_tree(), scene_changer, Routes.BOSS_CHALLENGES)
