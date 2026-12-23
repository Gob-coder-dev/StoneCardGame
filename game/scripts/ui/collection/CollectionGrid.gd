## Tri, construction et filtrage de la collection, indépendants du contrôleur d'écran.
## Les cartes du deck n'apparaissent pas dans la collection : elles restent
## construites mais masquées, et la grille referme les trous sans recréer de carte.
extends RefCounted
signal card_requested(monster_id: String, wrapper: VBoxContainer, source: int)
## FAMILY : les cartes du dieu, puis les neutres, chaque groupe du moins cher
## au plus cher. Chaque tri départage les
## ex aequo par le nom, pour un ordre toujours identique.
enum SortMode { FAMILY, COST, RARITY, NAME }
const RARITY_ORDER := {"secret": -1, "legendary": 0, "epic": 1, "rare": 2, "uncommon": 3, "common": 4}
const CARDS_PER_ROW := 3
## Espace entre deux cartes, horizontalement et verticalement.
const CARD_SPACING := 18
const Layout := preload("res://scripts/ui/collection/CardGridLayout.gd")
var collection_rows: VBoxContainer
var locked_collection_rows: VBoxContainer
var locked_collection_title: Label
var _owned_grid: GridContainer = null
var _locked_grid: GridContainer = null
var _current_deck: Array = []
var _sort_mode: SortMode = SortMode.FAMILY
var _god_id: String = ""
var _preview_level := 1
var _wrappers: Dictionary = {}


## Expose les cartes visibles comme cibles de surbrillance. Le scénario ne
## manipule jamais la grille : il ne connaît que l'identifiant de la carte.
func register_story_anchors() -> void:
	for raw_lineage in _wrappers.keys():
		var wrapper: VBoxContainer = _wrappers[raw_lineage]
		if not is_instance_valid(wrapper) or wrapper.get_child_count() == 0:
			continue
		if not wrapper.visible:
			continue
		var card := wrapper.get_child(0) as MonsterCard
		if card != null:
			StoryService.register_anchor("collection.card.%s" % card.get_monster_id(), wrapper)

func _init(rows: VBoxContainer, locked_rows: VBoxContainer, locked_title: Label) -> void:
	collection_rows = rows
	locked_collection_rows = locked_rows
	locked_collection_title = locked_title

func rebuild(god_id: String, deck: Array, sorting: int) -> void:
	_god_id = god_id
	_current_deck = deck
	_sort_mode = sorting as SortMode
	_populate_collection()


## Une forme disponible par lignée, choisie par l'éditeur de combat libre.
func rebuild_available(forms: Array, deck: Array, sorting: int) -> void:
	_current_deck = deck
	_sort_mode = sorting as SortMode
	_populate_collection(forms.duplicate(), true)

## Une modification du deck masque ou réaffiche seulement les cartes concernées.
## Les nœuds et la position de défilement sont conservés.
func update_deck(deck: Array) -> void:
	_current_deck = deck
	if not is_instance_valid(_owned_grid):
		return
	for grid in [_owned_grid, _locked_grid]:
		for wrapper in grid.get_children():
			var card: MonsterCard = wrapper.get_child(0) as MonsterCard if wrapper.get_child_count() > 0 else null
			if card != null:
				wrapper.visible = DeckRules.lineage_index(MonsterLoader, deck, MonsterLoader.monster_lineage(card.get_monster_id())) < 0


func set_preview_level(level: int) -> void:
	_preview_level = level
	if not is_instance_valid(_owned_grid):
		return
	_populate_collection()


## L'ancre suit la lignée même si une évolution la déplace entre les deux grilles.
func scroll_anchor(scroll: ScrollContainer, preferred: String) -> Dictionary:
	var best := {}
	var viewport_rect := scroll.get_global_rect()
	for lineage in _wrappers:
		var wrapper: Control = _wrappers[lineage]
		if not wrapper.visible or not viewport_rect.intersects(wrapper.get_global_rect()):
			continue
		var offset := roundi(wrapper.global_position.y - viewport_rect.position.y)
		if lineage == preferred:
			return {"lineage": lineage, "offset": offset}
		if best.is_empty() or absi(offset) < absi(best.offset):
			best = {"lineage": lineage, "offset": offset}
	return best


func restore_anchor(scroll: ScrollContainer, state: Dictionary) -> void:
	var wrapper: Control = _wrappers.get(state.get("lineage", ""))
	if wrapper != null and wrapper.visible:
		scroll.scroll_vertical += roundi(wrapper.global_position.y - scroll.global_position.y) - int(state.offset)
	else:
		scroll.scroll_vertical = int(state.scroll)


func _populate_collection(monsters: Array = [], temporary := false) -> void:
	if not temporary:
		monsters = _displayed_monsters()
	monsters.sort_custom(_sorts_before)
	_ensure_grids()
	var desired := {}
	for monster in monsters:
		desired[MonsterLoader.monster_lineage(str(monster["id"]))] = monster
	var reusable := _detach_obsolete_wrappers(desired)
	var owned_ordered: Array[VBoxContainer] = []
	var locked_ordered: Array[VBoxContainer] = []
	for monster in monsters:
		var lineage := MonsterLoader.monster_lineage(str(monster["id"]))
		var wrapper: VBoxContainer = _wrappers.get(lineage)
		if wrapper == null:
			wrapper = reusable.pop_back() if not reusable.is_empty() else _make_wrapper()
			_wrappers[lineage] = wrapper
		var card := wrapper.get_child(0) as MonsterCard
		if card.get_monster_id() != str(monster["id"]):
			card.setup(monster, MonsterCard.OWNER_NONE)
			card.name = "c_" + str(monster["id"])
		if temporary:
			wrapper.show()
			card.set_selected(_current_deck.has(monster.id))
			if not card.has_node("Equipped"):
				var mark := Control.new()
				mark.name = "Equipped"
				mark.mouse_filter = Control.MOUSE_FILTER_IGNORE
				mark.anchor_top = 1.0
				mark.anchor_bottom = 1.0
				mark.offset_left = 29
				mark.offset_top = -29
				mark.draw.connect(_draw_check.bind(mark))
				card.add_child(mark)
			card.get_node("Equipped").visible = _current_deck.has(monster.id)
			owned_ordered.append(wrapper)
			continue
		_update_owned_style(wrapper, lineage, str(monster["id"]))
		wrapper.visible = DeckRules.lineage_index(MonsterLoader, _current_deck, lineage) < 0
		# La section décrit exactement la variante actuellement affichée. Posséder
		# la N1 ne rend donc pas sa N2 possédée tant que cette évolution est verrouillée.
		var unlocked_level := int(PlayerData.card_entry(lineage).get("unlocked_level", 0))
		var displayed_level := MonsterLoader.monster_level(str(monster["id"]))
		if unlocked_level >= displayed_level:
			owned_ordered.append(wrapper)
		else:
			locked_ordered.append(wrapper)
	for wrapper in reusable:
		if wrapper.get_parent() != null:
			wrapper.get_parent().remove_child(wrapper)
		wrapper.queue_free()
	_place_ordered(_owned_grid, owned_ordered)
	_place_ordered(_locked_grid, locked_ordered)
	locked_collection_rows.visible = not locked_ordered.is_empty()
	locked_collection_title.visible = not locked_ordered.is_empty()


static func _draw_check(mark: Control) -> void:
	mark.draw_circle(Vector2.ZERO, 27, Color("#162721"))
	mark.draw_circle(Vector2.ZERO, 25, Color("#70e7ae"), false, 3.0, true)
	mark.draw_polyline(PackedVector2Array([Vector2(-13, 0), Vector2(-4, 10), Vector2(14, -10)]),
		Color("#70e7ae"), 6.0, true)


func _displayed_monsters() -> Array:
	var monsters: Array = []
	var lineages := MonsterLoader.get_neutral_lineages() if _god_id == "" \
		else MonsterLoader.get_lineages_for_god(_god_id)
	var secret := MonsterLoader.SECRET_LINEAGE
	var level := int(PlayerData.card_entry(secret).get("unlocked_level", 0))
	if level > 0:
		monsters.append(MonsterLoader.get_monster(MonsterLoader.variant_id(secret, mini(_preview_level, level))))
	for base in lineages:
		var monster_id := MonsterLoader.preview_variant(str(base["id"]), _preview_level)
		monsters.append(MonsterLoader.get_monster(monster_id))
	return monsters


func _ensure_grids() -> void:
	if is_instance_valid(_owned_grid):
		return
	_owned_grid = _make_grid("OwnedGrid")
	_locked_grid = _make_grid("LockedGrid")
	collection_rows.add_child(_owned_grid)
	locked_collection_rows.add_child(_locked_grid)


func _make_grid(grid_name: String) -> GridContainer:
	var grid := GridContainer.new()
	grid.name = grid_name
	grid.columns = CARDS_PER_ROW
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", CARD_SPACING)
	grid.add_theme_constant_override("v_separation", CARD_SPACING)
	return grid


func _place_ordered(grid: GridContainer, ordered: Array[VBoxContainer]) -> void:
	for index in range(ordered.size()):
		var wrapper := ordered[index]
		if wrapper.get_parent() != grid:
			if wrapper.get_parent() != null:
				wrapper.get_parent().remove_child(wrapper)
			grid.add_child(wrapper)
		grid.move_child(wrapper, index)


func _detach_obsolete_wrappers(desired: Dictionary) -> Array[VBoxContainer]:
	var reusable: Array[VBoxContainer] = []
	for raw_lineage in _wrappers.keys():
		var lineage := str(raw_lineage)
		if desired.has(lineage):
			continue
		reusable.append(_wrappers[lineage])
		_wrappers.erase(lineage)
	return reusable


func _make_wrapper() -> VBoxContainer:
	var wrapper := Layout.make_card_wrapper(true, UITheme.CARD_COLLECTION)
	var card := Layout.make_monster_card({}, MonsterCard.OWNER_NONE, UITheme.CARD_COLLECTION)
	card.focus_mode = Control.FOCUS_ALL
	card.card_pressed.connect(card_requested.emit.bind(wrapper, CardActionDrawer.Source.COLLECTION))
	wrapper.add_child(card)
	return wrapper


func _update_owned_style(wrapper: VBoxContainer, lineage_id: String, shown_monster_id: String) -> void:
	var card := wrapper.get_child(0) as MonsterCard
	var entry := PlayerData.card_entry(lineage_id)
	var unlocked := int(entry.get("unlocked_level", 0))
	var shown_owned := unlocked >= MonsterLoader.monster_level(shown_monster_id)
	card.silhouette = not shown_owned


## Comparaison du tri choisi ; le nom départage les égalités.
func _sorts_before(a: Dictionary, b: Dictionary) -> bool:
	var key_a := 0.0
	var key_b := 0.0
	match _sort_mode:
		SortMode.FAMILY:
			# Les cartes du dieu avant les neutres, puis par coût dans chaque groupe.
			var neutral_a := str(a.get("god_id", "neutral")) == "neutral"
			var neutral_b := str(b.get("god_id", "neutral")) == "neutral"
			if neutral_a != neutral_b:
				return neutral_b
			key_a = MonsterLoader.monster_cost(a["id"])
			key_b = MonsterLoader.monster_cost(b["id"])
		SortMode.COST:
			key_a = MonsterLoader.monster_cost(a["id"])
			key_b = MonsterLoader.monster_cost(b["id"])
		SortMode.RARITY:
			key_a = RARITY_ORDER.get(a.get("rarity", ""), 9)
			key_b = RARITY_ORDER.get(b.get("rarity", ""), 9)
	if key_a != key_b:
		return key_a < key_b
	return str(a["name"]).naturalnocasecmp_to(str(b["name"])) < 0
