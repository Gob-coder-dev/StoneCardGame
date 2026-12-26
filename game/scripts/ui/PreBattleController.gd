## PreBattleController.gd
## Écran de transition avant le combat.
## Affiche "Duel contre X" et anime un tirage pile/face qui décide du premier
## joueur. En PVP local, le tirage a déjà été fait par l'hôte : l'écran le
## révèle sans consommer de hasard, pour que les deux appareils annoncent le
## même premier joueur.
extends Control

const SessionLink := preload("res://scripts/network/LanSessionLink.gd")
const CoordinatorModel := preload("res://scripts/network/LanMatchCoordinator.gd")
const ModeIcons := preload("res://scripts/ui/campaign/CampaignModeIcons.gd")
const Routes := preload("res://scripts/ui/GameRoutes.gd")
const GodIdentityModel := preload("res://scripts/data/GodIdentity.gd")

@onready var duel_label: Label = $VBoxCenter/DuelLabel
@onready var npc_label: Label = $VBoxCenter/NPCLabel
@onready var difficulty_label: Label = $VBoxCenter/DifficultyLabel
@onready var mode_badge: HBoxContainer = $VBoxCenter/ModeBadge
@onready var mode_icon: TextureRect = $VBoxCenter/ModeBadge/Icon
@onready var mode_label: Label = $VBoxCenter/ModeBadge/ModeLabel
@onready var player_god_portrait: GodPortrait = $VBoxCenter/GodDuel/PlayerGod/Portrait
@onready var player_god_name: Label = $VBoxCenter/GodDuel/PlayerGod/Name
@onready var player_god_family: Label = $VBoxCenter/GodDuel/PlayerGod/Family
@onready var opponent_god_portrait: GodPortrait = $VBoxCenter/GodDuel/OpponentGod/Portrait
@onready var opponent_god_name: Label = $VBoxCenter/GodDuel/OpponentGod/Name
@onready var opponent_god_family: Label = $VBoxCenter/GodDuel/OpponentGod/Family
@onready var coin: Panel = $VBoxCenter/GodDuel/Coin
@onready var coin_label: Label = $VBoxCenter/GodDuel/Coin/CoinLabel
@onready var coin_flip_label: Label = $VBoxCenter/CoinFlipLabel
@onready var status_label: Label = $VBoxCenter/StatusLabel
@onready var start_button: Button = $VBoxCenter/StartButton
@onready var background: MenuBackground = $Background

const FACE_PLAYER := "TOI"
const FACE_NPC := "LUI"
## Temps laissé au joueur pour lire le résultat du tirage avant que COMMENCER
## ne devienne actif. Le scénario attend cet instant pour guider le bouton.
const RESULT_READ_DELAY := 1.4

var _link: LanSessionLink = null
## En PVP, le plateau ne s'ouvre qu'une fois les deux téléphones d'accord.
var _start_link: LanMatchCoordinator = null
var _remote_ready := false
var _leaving := false
var _start_timeout: Timer = null


func _ready() -> void:
	Audio.set_button_sfx(start_button, AudioCatalog.SFX_BUTTON_2)
	start_button.pressed.connect(_on_start)
	if _is_pvp():
		_setup_pvp()
	else:
		_setup_campaign()

	coin_flip_label.text = ""
	status_label.text = ""
	start_button.disabled = true
	if _is_pvp():
		_open_start_link()
		_start_timeout = Timer.new()
		_start_timeout.name = "StartAgreementTimeout"
		_start_timeout.one_shot = true
		_start_timeout.timeout.connect(_on_start_timeout)
		add_child(_start_timeout)
	## Garder le cadre de la pièce rond, quelle que soit sa taille.
	coin.resized.connect(_style_coin)
	_style_coin.call_deferred()

	StoryService.register_anchor("prebattle.start", start_button)
	StoryService.notify_screen(Routes.PRE_BATTLE)
	if not _is_pvp() and BattleContext.campaign_marathon != null:
		var sequence_id := BattleContext.campaign_marathon.take_intro()
		if sequence_id != "":
			var story := StoryService.play_sequence(sequence_id)
			if story != null:
				await story.finished
				if not is_inside_tree() or _leaving:
					return
	_animate_coin_flip()


func _is_pvp() -> bool:
	return PvpMatchContext.is_active()


## ─── Campagne ────────────────────────────────────────────────────────────────

func _setup_campaign() -> void:
	var npc := BattleContext.current_opponent()
	npc_label.text = UIFormat.combatant_name(str(
		npc.get("combatant_name", npc.get("name", "Adversaire"))), 24)
	difficulty_label.visible = true
	difficulty_label.text = _opponent_subtitle(npc)
	if BattleContext.challenge_ai != null:
		var series := BattleContext.campaign_series_state()
		difficulty_label.text = "MANCHE %d" % int(series["round_index"])
	var marathon := BattleContext.campaign_marathon
	if marathon != null:
		difficulty_label.text = "MARATHON • MANCHE %d / %d" % [
			marathon.round_number(), marathon.round_count()]
	var service := BattleContext.campaign_service
	var node := service.node(BattleContext.campaign_node_id) if service != null else null
	var rules: Dictionary = BattleContext.mode_state().get("rules", {})
	var mode := ModeIcons.for_node(node) if node != null else str(rules.get("mode", GameModeRules.MODE_CLASSIC))
	mode_label.text = ModeIcons.label(mode)
	mode_icon.texture = ModeIcons.icon(mode)
	mode_badge.show()
	var human_id := BattleContext.effective_player_god_id()
	var npc_id := BattleContext.effective_opponent_god_id()
	var human_identity := GodIdentityModel.player(human_id)
	var npc_identity := GodIdentityModel.bot(npc_id)
	if BattleContext.free_combat != null:
		npc_identity = GodIdentityModel.player(npc_id)
		npc_label.text = str(npc_identity.name)
	var npc_is_godless := MonsterLoader.get_god(npc_id).is_empty()
	if GameModeRules.generates_loadout(mode) and not npc_is_godless:
		npc_label.text = str(npc_identity.get("name", npc_id))
	background.set_gods(human_identity, npc_identity)
	var separator := "   " if BattleContext.free_combat != null else " • "
	_setup_god_identity(player_god_portrait, player_god_name, player_god_family,
		human_identity, "TOI" + separator + str(human_identity.get("name", "Sans dieu")))
	var npc_god_label := "Sans dieu" if npc_is_godless else str(npc_identity.get("name", "?"))
	_setup_god_identity(opponent_god_portrait, opponent_god_name, opponent_god_family,
		npc_identity, "LUI" + separator + npc_god_label)


## ─── PVP local ───────────────────────────────────────────────────────────────

## Les deux camps viennent du salon : mêmes pseudos et mêmes dieux que sur le
## téléphone d'en face, et surtout le même premier joueur tiré par l'hôte.
func _setup_pvp() -> void:
	duel_label.text = "Duel local contre"
	npc_label.text = PvpMatchContext.remote_name if PvpMatchContext.remote_name != "" \
		else "Adversaire"
	difficulty_label.text = "PVP"
	difficulty_label.visible = true
	var local_identity := GodIdentityModel.player(PvpMatchContext.local_god_id)
	var remote_identity := GodIdentityModel.player(PvpMatchContext.remote_god_id)
	background.set_gods(local_identity, remote_identity)
	_setup_god_identity(player_god_portrait, player_god_name, player_god_family,
		local_identity, "TOI • %s" % str(local_identity.get("name", "Sans dieu")))
	_setup_god_identity(opponent_god_portrait, opponent_god_name, opponent_god_family,
		remote_identity, "LUI • %s" % str(remote_identity.get("name", "Sans dieu")))


func _setup_god_identity(portrait: GodPortrait, name_label: Label, family_label: Label,
		god: Dictionary, display_name: String, family_name_override: String = "") -> void:
	portrait.setup(god)
	name_label.text = display_name
	family_label.text = family_name_override if family_name_override != "" \
		else str(god.get("family_name", ""))
	family_label.add_theme_color_override(
		"font_color", Color(str(god.get("color", UITheme.COL_TEXT.to_html())))
	)


## Résume le palier et la difficulté fournis par la rencontre.
func _opponent_subtitle(npc: Dictionary) -> String:
	var bracket_label := str(npc.get("bracket_label", ""))
	var difficulty_text := str(npc.get("difficulty_label", ""))
	var stars := str(npc.get("difficulty_stars_text", ""))
	if bracket_label == "" and difficulty_text == "":
		return ""
	var level_text := difficulty_text
	if stars != "" and difficulty_text != "":
		level_text = "%s %s" % [stars, difficulty_text]
	if bracket_label == "":
		return level_text
	if level_text == "":
		return bracket_label
	return "%s • %s" % [bracket_label, level_text]


## Donne à la pièce une forme de cercle parfait : le rayon de coin = la moitié
## du plus petit côté. Ainsi la pièce reste ronde quelle que soit sa taille.
func _style_coin() -> void:
	var radius: int = int(min(coin.size.x, coin.size.y) * 0.5)
	if radius <= 0:
		radius = 120  ## valeur de repli si la taille n'est pas encore connue
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color("#35282b")
	sb.border_color = Color("#b77451")
	sb.set_border_width_all(4)
	sb.set_corner_radius_all(radius)
	coin.add_theme_stylebox_override("panel", sb)
	coin_label.add_theme_color_override("font_color", Color("#f1d8c4"))


## Le premier joueur ne change qu'ici : la campagne tire au sort, le PVP lit le
## tirage déjà transmis par l'hôte et le mémorise pour le moteur.
func _starting_player() -> int:
	if _is_pvp():
		return PvpMatchContext.starting_player
	# Un niveau scénarisé peut imposer le premier joueur dans son setup de
	# match. Le tirage ne doit pas écraser cette décision.
	if BattleContext.forced_first_player == GameState.PLAYER_HUMAN \
			or BattleContext.forced_first_player == GameState.PLAYER_AI:
		return BattleContext.forced_first_player
	var drawn := BoardSetupGenerator.draw_first_player()
	BattleContext.forced_first_player = drawn
	return drawn


## Le camp de cet appareil : l'hôte ou le client en PVP, l'humain en campagne.
## La pièce parle toujours au joueur local, jamais au camp de l'hôte : sinon
## les deux téléphones annoncent la même face et personne ne sait qui commence.
func _local_side() -> int:
	if _is_pvp():
		return PvpMatchContext.local_side
	return GameState.PLAYER_HUMAN


## Animation : la pièce "tourne" (écrase/étire horizontalement) plusieurs fois,
## alterne les faces, puis s'arrête sur le résultat tiré par le moteur.
func _animate_coin_flip() -> void:
	var player_starts := _starting_player() == _local_side()
	Audio.play_sfx(AudioCatalog.SFX_COIN_FLIP_START_BATTLE)

	coin.pivot_offset = coin.size * 0.5

	var tween := create_tween()
	var flips := 8
	for i in range(flips):
		## Alterner l'affichage de face à chaque demi-tour
		var show_player := (i % 2 == 0)
		tween.tween_callback(_show_coin_face.bind(show_player))
		## Écraser puis réétirer pour simuler la rotation
		tween.tween_property(coin, "scale:x", 0.1, 0.09)
		tween.tween_property(coin, "scale:x", 1.0, 0.09)

	## Résultat final
	tween.tween_callback(func(): _finish_flip(player_starts))


func _finish_flip(player_starts: bool) -> void:
	_show_coin_face(player_starts)
	coin_flip_label.text = "Tu commences !" if player_starts \
		else "%s commence !" % _opponent_name()
	## Seul le tout premier duel guidé laisse la pièce et son verdict seuls
	## quelques instants ; partout ailleurs, COMMENCER s'active aussitôt.
	if StoryService.needs_prebattle_reading_time():
		await get_tree().create_timer(RESULT_READ_DELAY).timeout
		if not is_inside_tree() or _leaving:
			return
	start_button.disabled = false
	if get_viewport().gui_get_focus_owner() == null and not StoryService.is_playing():
		start_button.grab_focus()
	if _remote_ready:
		status_label.text = "L'adversaire est prêt. Touchez COMMENCER."
	StoryService.notify_event("prebattle_ready", {"player_starts": player_starts})


func _opponent_name() -> String:
	if _is_pvp():
		return PvpMatchContext.remote_name if PvpMatchContext.remote_name != "" \
			else "L'adversaire"
	return UIFormat.combatant_name(npc_label.text, 18)


func _show_coin_face(show_player: bool) -> void:
	coin_label.text = FACE_PLAYER if show_player else FACE_NPC
	player_god_portrait.set_emphasized(show_player)
	opponent_god_portrait.set_emphasized(not show_player)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		_go_back()
		get_viewport().set_input_as_handled()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		_go_back()


## Le retour retrouve la carte de campagne. En PVP, il rend la main au salon en fermant la
## session réseau, sinon deux téléphones resteraient attachés à un match mort.
func _go_back() -> void:
	if BattleContext.free_combat != null:
		_leaving = true
		BattleContext.clear_campaign_node()
		Routes.go(get_tree(), ScreenId.FREE_COMBAT)
		return
	if _is_pvp():
		_leaving = true
		_close_start_link()
		PvpMatchContext.clear()
		LanSession.leave_with_notice("Partie annulée avant le premier coup.")
		Routes.go(get_tree(), ScreenId.PVP_LOBBY)
		return
	if BattleContext.campaign_marathon != null and StoryService.is_playing():
		return
	if BattleContext.challenge_ai != null:
		_leaving = true
		BattleContext.clear_campaign_node()
		Routes.go(get_tree(), ScreenId.BOSS_CHALLENGES)
		return
	if BattleContext.has_campaign_node():
		BattleContext.clear_campaign_node()
		Routes.go(get_tree(), ScreenId.CAMPAIGN_MAP)
		return
	Routes.go(get_tree(), ScreenId.CAMPAIGN_MAP)


func _on_start() -> void:
	if _leaving:
		return
	if _is_pvp() and _start_link != null:
		_request_start()
		return
	_open_board()


## ─── Lancement négocié en PVP ────────────────────────────────────────────────

## Le coordinateur ne sert qu'à la poignée de main : après le feu vert de
## l'hôte, le plateau créera le sien, comme pour la revanche.
func _open_start_link() -> void:
	if not LanSession.is_online():
		set_status("Session locale : le plateau s'ouvre directement.")
		return
	var is_host := PvpMatchContext.local_side == GameState.PLAYER_ONE
	var client_peer := PvpMatchContext.peer_of_side(GameState.PLAYER_TWO) if is_host else 0
	_link = SessionLink.new()
	_link.attach(LanSession)
	_start_link = CoordinatorModel.new()
	_start_link.attach(_link, PvpMatchContext.match_id, is_host,
		PvpMatchContext.local_side, client_peer)
	_start_link.enable_start(PvpMatchContext.config())
	_start_link.start_pending.connect(_on_start_pending)
	_start_link.match_ready.connect(_on_match_ready)
	_start_link.aborted.connect(_on_start_aborted)


## Chacun doit toucher COMMENCER : le premier qui appuie attend l'autre, et
## c'est l'hôte qui donne le départ aux deux appareils en même temps.
func _request_start() -> void:
	if not _start_link.request_start():
		_open_board()
		return
	start_button.disabled = true
	status_label.text = "En attente de l'adversaire…"
	if _start_timeout != null:
		_start_timeout.start(LanProtocol.START_AGREEMENT_TIMEOUT_SECONDS)


func _on_start_pending() -> void:
	if start_button.disabled:
		## La pièce tourne encore : le message s'affichera à son atterrissage.
		_remote_ready = true
		return
	status_label.text = "L'adversaire est prêt. Touchez COMMENCER."


func _on_match_ready(_config: Dictionary) -> void:
	if _start_timeout != null:
		_start_timeout.stop()
	_open_board()


func _on_start_aborted(message: String) -> void:
	if _start_timeout != null:
		_start_timeout.stop()
	status_label.text = message
	start_button.disabled = true


func _on_start_timeout() -> void:
	if _leaving or _start_link == null:
		return
	status_label.text = "L'adversaire n'a pas confirmé le lancement. Revenez au salon."
	start_button.disabled = true
	_start_link.abort(status_label.text)


func set_status(message: String) -> void:
	status_label.text = message


func _open_board() -> void:
	if _leaving:
		return
	_leaving = true
	_close_start_link()
	if _is_pvp():
		PvpMatchContext.set_presence(LanPvpPresence.IN_MATCH)
	Routes.go(get_tree(), ScreenId.BOARD)


func _close_start_link() -> void:
	if _start_timeout != null:
		_start_timeout.stop()
	if _start_link != null:
		_start_link.close()
		_start_link = null
	if _link != null:
		_link.detach()
		_link = null


func _exit_tree() -> void:
	_close_start_link()
