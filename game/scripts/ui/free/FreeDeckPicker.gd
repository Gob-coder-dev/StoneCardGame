## Toute sélection reste locale jusqu'à la confirmation, y compris le dieu copié.
extends "res://scripts/ui/free/FreeCombatControls.gd"

signal finished

const Match := preload("res://scripts/application/FreeCombat.gd")
const Identity := preload("res://scripts/data/GodIdentity.gd")
const PanelView := preload("res://scripts/ui/collection/DeckPanel.gd")
const Catalogue := preload("res://scripts/ui/collection/CollectionGrid.gd")
const DeckActions := preload("res://scripts/application/CollectionDeckActions.gd")
const Sort := Catalogue.SortMode
const SORTS := [
	{"mode": Sort.COST, "label": "Coût"},
	{"mode": Sort.RARITY, "label": "Rareté"},
	{"mode": Sort.NAME, "label": "Nom"},
]
enum Page { SOURCES, GODS, EDITOR }

var duel: Match
var side: String
var god: String
var source: String
var deck := []
var page := Page.SOURCES
var _pool: Array
var _allowed := {}
var _highest := {}
var _panel: PanelView
var _catalogue: Catalogue
var _deck_actions: DeckActions
var _filter := ""
var _sort_index := 0
var _tools: HBoxContainer
var _confirm: Button
var _count: Label
var _incoming := ""
var _outgoing := ""
var _opened := ""
var _extra_actions: HBoxContainer
var _before_edit := []
var _before_source := ""
var _empty: Label
@onready var sheet: MonsterInfoSheet = preload("res://scenes/ui/MonsterInfoSheet.tscn").instantiate()

func _ready() -> void:
	$Content/Header/Back.pressed.connect(back)
	add_child(sheet)
	_setup_confirmation()
	sheet.use_requested.connect(_equip)
	_extra_actions = row(sheet.use_button.get_parent())
	button(_extra_actions, "REMPLACER", _replace_from_deck)
	button(_extra_actions, "RETIRER", _remove)
	_deck_actions = DeckActions.new(MonsterLoader, _can_use, _write)

func open(match_config: Match, camp: String) -> void:
	duel = match_config
	side = camp
	_pool = duel.monster_pool()
	_set_god(duel.options[side])
	source = duel.options[side + "_source"]
	deck = duel.selected_deck(side)
	_sources()

func _set_god(id: String) -> void:
	god = id
	_allowed.clear()
	_highest.clear()
	for monster in _pool:
		if not MonsterLoader.monster_affinity(monster.id) in ["neutral", god]:
			continue
		_allowed[monster.id] = true
		var lineage := MonsterLoader.monster_lineage(monster.id)
		if not _highest.has(lineage) or MonsterLoader.monster_level(monster.id) > MonsterLoader.monster_level(_highest[lineage]):
			_highest[lineage] = monster.id
	$Background.set_god(Identity.player(god) if god != Match.RANDOM else {})

func _can_use(id: String) -> bool:
	return _allowed.has(id)

func _valid() -> bool:
	return deck.all(_can_use) and DeckRules.is_deck_valid(MonsterLoader, deck, god)

func _sources() -> void:
	page = Page.SOURCES
	_page("TON DECK" if side == "left" else "DECK ADVERSE",
		"Pour les deux camps, choisis parmi tes monstres. Seul un tirage aléatoire peut proposer d’autres formes.")
	if side == "right":
		var caption := "Choisir un dieu" if god == Match.RANDOM else str(Identity.player(god).name)
		button(body, caption + "   ›", _gods, false, 36)
	else:
		label(body, str(Identity.player(god).name).to_upper(), 40, GOLD)
	var tabs := row(body)
	for index in range(DeckRules.DECKS_PER_GOD):
		var tab := button(tabs, "Deck %d" % (index + 1), _tab.bind(index), source == "slot%d" % index, 36)
		tab.disabled = god == Match.RANDOM
	_panel = _make_deck(body)
	_panel.mystery = source == "random"
	_panel.refresh(deck)
	if source == "random":
		label(body, "Les monstres seront tirés au sort au lancement.")
	else:
		var state := "Deck personnalisé" if source == "custom" else "Deck complet"
		if deck.size() < DeckRules.DECK_SIZE:
			state = "Deck incomplet"
		elif not _valid():
			state = "Monstres indisponibles"
		label(body, "%s    %d/8" % [state, deck.size()], 34, GOLD if _valid() else DIM)
	var edit := button(body, "Deck personnalisé    ›", _editor, source == "custom", 35, 108)
	edit.disabled = god == Match.RANDOM
	if god == Match.RANDOM:
		label(body, "Choisis un dieu pour composer son deck.", 29)
	button(body, "Deck aléatoire", _random, source == "random", 35, 108)
	if side == "right":
		button(body, "Copier mon dieu et mon deck", _copy, false, 35, 108)
	_confirm = primary(actions, "CONFIRMER", _commit)
	_confirm.disabled = source != "random" and not _valid()
	if source != "random" and deck.size() == DeckRules.DECK_SIZE and not deck.all(_can_use):
		_error("Vérifie les formes autorisées et le réglage des monstres secrets.")

func _make_deck(parent: Control) -> PanelView:
	var rows := column(parent)
	var panel := PanelView.new(rows)
	panel.owner = MonsterCard.OWNER_HUMAN if side == "left" else MonsterCard.OWNER_AI
	panel.card_requested.connect(_inspect)
	return panel

func _tab(index: int) -> void:
	source = "slot%d" % index
	deck = PlayerData.get_deck(god, index)
	_sources()

func _random() -> void:
	source = "random"
	deck = []
	_sources()

func _gods() -> void:
	page = Page.GODS
	_page("DIEU ADVERSE")
	var choices := MonsterLoader.get_all_gods()
	choices.append(Identity.player_godless())
	choices.append({"id": Match.RANDOM, "name": "Aléatoire", "color": "#c49966"})
	var list := grid(body, 2)
	for choice in choices:
		god_card(list, choice, 375, _choose_god.bind(choice.id), choice.id == god)

func _choose_god(id: String) -> void:
	if god == id:
		_sources()
		return
	_set_god(id)
	_random()

func _copy() -> void:
	var own := duel.selected_deck("left")
	if not DeckRules.is_deck_valid(MonsterLoader, own, duel.options.left):
		_error("Sélectionne d’abord un deck complet pour ton camp.")
		return
	var previous := god
	_set_god(duel.options.left)
	if not own.all(_can_use):
		_set_god(previous)
		_error("Certaines formes de ton deck sont indisponibles pour l’adversaire.")
		return
	source = "custom"
	deck = own.duplicate()
	_sources()

func _commit() -> void:
	if source != "random" and not _valid():
		return
	if duel.options[side] != god and not duel.options[side + "_custom"].is_empty():
		_ask_confirmation("Changer de dieu effacera le deck personnalisé de ce camp.",
			"CHANGER", _apply_selection)
		return
	_apply_selection()

func _apply_selection() -> void:
	if duel.options[side] != god:
		duel.options[side + "_custom"] = []
	duel.options[side] = god
	duel.options[side + "_source"] = source
	if source == "custom":
		duel.options[side + "_custom"] = deck.duplicate()
	finished.emit()

func _editor() -> void:
	_before_edit = deck.duplicate()
	_before_source = source
	if source == "random" and god == duel.options[side]:
		deck = duel.options[side + "_custom"].duplicate()
	deck = deck.filter(_can_use)
	page = Page.EDITOR
	source = "custom"
	_filter = ""
	_page("DECK TEMPORAIRE" if side == "left" else "DECK TEMPORAIRE IA")
	pinned.show()
	var top := row(pinned)
	_count = label(top, "", 36, GOLD)
	_count.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var erase := button(top, "Vider", _ask_clear, false, 30, 78)
	erase.size_flags_horizontal = Control.SIZE_SHRINK_END
	erase.custom_minimum_size.x = 200
	_panel = _make_deck(pinned)
	_tools = row(pinned, 10)
	var rows := column(body)
	var locked := column(body)
	var locked_title := label(body, "")
	_catalogue = Catalogue.new(rows, locked, locked_title)
	_catalogue.card_requested.connect(_inspect)
	_empty = label(body, "Aucun monstre disponible dans cette famille.", 30)
	_confirm = primary(actions, "CONFIRMER", _commit)
	_refresh_deck()
	_refresh_tools()

func _refresh_tools() -> void:
	clear_box(_tools)
	if god != "":
		var family := str(Identity.player(god).get("family_name", god))
		for pair in [["", "Tous"], ["neutral", "Neutres"], [god, family]]:
			button(_tools, pair[1], _filter_by.bind(pair[0]), _filter == pair[0], 28, 88)
	button(_tools, "Tri   " + SORTS[_sort_index].label, _next_sort, false, 28, 88)

func _refresh_deck() -> void:
	_panel.mystery = false
	_panel.refresh(deck)
	_count.text = "%s     %d/8" % [Identity.player(god).name, deck.size()]
	_confirm.disabled = not _valid()
	_refresh_grid()

func _refresh_grid() -> void:
	var shown := []
	for lineage in _highest:
		var i := DeckRules.lineage_index(MonsterLoader, deck, lineage)
		var id: String = deck[i] if i >= 0 else _highest[lineage]
		if _filter == "" or MonsterLoader.monster_affinity(id) == _filter:
			shown.append(MonsterLoader.get_monster(id))
	_catalogue.rebuild_available(shown, deck, SORTS[_sort_index].mode)
	_empty.visible = shown.is_empty()

func _filter_by(id: String) -> void:
	_filter = id
	scroll.scroll_vertical = 0
	_refresh_tools()
	_refresh_grid()

func _next_sort() -> void:
	_sort_index = (_sort_index + 1) % SORTS.size()
	_filter_by(_filter)

func _inspect(id: String, wrapper: VBoxContainer, origin: int) -> void:
	if _incoming != "":
		if origin == CardActionDrawer.Source.DECK:
			_apply(_deck_actions.replace(deck, id, _incoming, god))
		return
	if _outgoing != "" and deck.has(id):
		_error("Choisis un autre monstre dans le catalogue.")
		return
	_opened = id
	_extra_actions.visible = page == Page.EDITOR and deck.has(id)
	sheet.open_temporary(id, deck, wrapper.get_child(0), _allowed, page == Page.SOURCES,
		_extra_actions.get_children())

func _equip(id: String) -> void:
	if page != Page.EDITOR or not _can_use(id):
		return
	if _outgoing != "":
		_apply(_deck_actions.replace(deck, _outgoing, id, god))
		return
	var operation := _deck_actions.equip(deck, id, god)
	if operation.reason == DeckRules.REASON_FULL:
		sheet.close_sheet()
		_incoming = id
		_prompt("Choisis le monstre à remplacer en haut.")
		return
	_apply(operation)

func _apply(operation: Dictionary) -> void:
	if not operation.success:
		var reason := "Essaie une forme moins puissante ou change de monstre."
		if sheet.visible:
			sheet.show_error(reason)
		else:
			_error(reason)
		return
	_deck_actions.commit(operation.deck)

func _write(cards: Array) -> bool:
	if not cards.all(_can_use) or not DeckRules.validate_deck(MonsterLoader, cards, false, god).valid:
		return false
	if sheet.visible:
		sheet.close_sheet()
	deck = cards.duplicate()
	_cancel_replace()
	return true

func _replace_from_deck() -> void:
	sheet.close_sheet()
	_outgoing = _opened
	_prompt("Choisis son remplaçant dans le catalogue.")

func _prompt(text: String) -> void:
	message.visible = true
	message.text = text
	message.add_theme_color_override("font_color", GOLD)
	clear_box(actions)
	button(actions, "ANNULER LE REMPLACEMENT", _cancel_replace)
	for slots in _panel.deck_rows.get_children():
		for wrapper in slots.get_children():
			var card := wrapper.get_child(0) as MonsterCard
			if card != null:
				card.set_selected(_incoming != "" or card.get_monster_id() == _outgoing)

func _cancel_replace() -> void:
	_incoming = ""
	_outgoing = ""
	message.hide()
	clear_box(actions)
	_confirm = primary(actions, "CONFIRMER", _commit)
	_refresh_deck()

func _remove() -> void:
	_apply(DeckRules.try_remove(MonsterLoader, deck, _opened))

func _ask_clear() -> void:
	if not deck.is_empty():
		_ask_confirmation("Vider ce deck temporaire ?", "VIDER", _write.bind([]))

func back() -> void:
	if clear_dialog.is_open():
		clear_dialog.dismiss()
	elif sheet.visible:
		if not sheet.close_power_help():
			sheet.close_sheet()
	elif _incoming != "" or _outgoing != "":
		_cancel_replace()
	elif page == Page.EDITOR:
		deck = _before_edit
		source = _before_source
		_sources()
	elif page == Page.GODS:
		_sources()
	else:
		finished.emit()
