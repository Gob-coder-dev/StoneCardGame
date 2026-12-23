## BoardView.gd
## Vue du plateau : construit les cases, affiche les monstres, anime les captures.
## Ne contient AUCUNE logique de jeu — on lui donne un GameState, il affiche.
##
## La géométrie est recalculée uniquement lorsque l'espace d'affichage change.
## Les mises à jour de partie ne touchent jamais à la taille du plateau : poser
## une carte ne peut donc plus provoquer de zoom ou de déplacement.
class_name BoardView
extends Control

## Émis quand le joueur touche une case jouable.
signal cell_pressed(row: int, col: int)
signal cell_held(cell: Vector2i, pointer: int, canvas_position: Vector2)
signal card_press_started(card: MonsterCard, pointer: int, canvas_position: Vector2)
signal card_inspected(card: MonsterCard)

const Gesture := preload("res://scripts/ui/input/DragGesture.gd")
const PLACEMENT_HOLD_SECONDS := 0.08
const GAP: float = 16.0
const SwarmLinks := preload("res://scripts/ui/combat/SwarmLinkLayer.gd")
const AnimationController := preload("res://scripts/ui/combat/BoardAnimationController.gd")
const BlockedOverlay := preload("res://scripts/ui/BlockedCellOverlay.gd")
const Symbols := preload("res://scripts/ui/MonsterSymbols.gd")
const NO_CELL := Vector2i(-1, -1)
var animations: Control
var pending_blocks := {}
var _board_size: int = GameState.DEFAULT_BOARD_SIZE

var _slots: Array = []        ## Panel par case (index 1D)
var _cards: Array = []        ## MonsterCard par case (ou null)
var _swarm_link_layer: Control = null
var _built: bool = false
var _input_enabled := true
var _placement := Gesture.new()
var _pressed_cell := NO_CELL
var _pressed_pointer := Gesture.NO_POINTER
var _hold_elapsed := 0.0
## Portée d'une case pour une carte glissée, en écarts entre deux cases.
## Au-delà de la moitié de la diagonale (0,71), tout le plateau est couvert.
const DROP_RADIUS: float = 0.75
var _drop_target := NO_CELL
var _drop_style: StyleBoxFlat = null
var _drop_previous_style: StyleBox = null
var _cell_styles: Dictionary = {}
var _focus_style := UITheme.focus_ring(10)
var _miasma_axis := ""
var _preview_accepts: Callable
var _hover_cell := NO_CELL
var _focus_cell := NO_CELL
## Camp affiché en bleu sur cet appareil. La campagne garde PLAYER_HUMAN ; le
## client PVP reçoit PLAYER_TWO pour retrouver ses propres cases en bleu.
var local_owner: int = GameState.PLAYER_HUMAN


## Configure la géométrie avant build(). Le PVP reste en 4 × 4 ; les rencontres
## de tutoriel peuvent demander un plateau 3 × 3 sans dupliquer la vue.
func configure_board_size(value: int) -> void:
	var next_size := clampi(value, GameState.MIN_BOARD_SIZE, GameState.MAX_BOARD_SIZE)
	if _built and next_size != _board_size:
		push_error("BoardView: la taille doit être configurée avant build().")
		return
	_board_size = next_size


func board_size() -> int:
	return _board_size


static func axis_cell(origin: Vector2i, axis: String, offset: int) -> Vector2i:
	return Vector2i(origin.x, offset) if axis == "row" else Vector2i(offset, origin.y)


func is_built() -> bool:
	return _built and _slots.size() == _board_size * _board_size


func _index(row: int, col: int) -> int:
	return row * _board_size + col


func _in_bounds(row: int, col: int) -> bool:
	return row >= 0 and row < _board_size and col >= 0 and col < _board_size


## Construit les seize cases une seule fois. Leur géométrie peut ensuite être
## recalculée uniquement lors d'un vrai changement de viewport ; un changement
## d'état du match ne redimensionne jamais le plateau.
func build() -> void:
	if _built:
		return
	_built = true

	for child in get_children():
		child.queue_free()
	_slots.clear()
	_cards.clear()

	for row in range(_board_size):
		for col in range(_board_size):
			var slot := _make_slot(row, col)
			add_child(slot)
			_slots.append(slot)
			_cards.append(null)
	_swarm_link_layer = SwarmLinks.new()
	_swarm_link_layer.name = "SwarmLinks"
	_swarm_link_layer.position = Vector2.ZERO
	_swarm_link_layer.size = size
	add_child(_swarm_link_layer)
	animations = AnimationController.new()
	animations.name = "Animations"
	add_child(animations)
	animations.setup(self)
	animations.draw.connect(_draw_miasma_preview)
	update_geometry()


func update_geometry() -> void:
	if not _built or _slots.size() != _board_size * _board_size:
		return
	var board_side := minf(size.x, size.y) if size.y > 0.0 else size.x
	if board_side <= 0.0:
		return
	var cell_size := (board_side - GAP * float(_board_size - 1)) \
		/ float(_board_size)
	var origin := Vector2((size.x - board_side) * 0.5, (size.y - board_side) * 0.5)
	for row in range(_board_size):
		for col in range(_board_size):
			var index := _index(row, col)
			var slot: Panel = _slots[index]
			slot.position = origin + Vector2(
				col * (cell_size + GAP), row * (cell_size + GAP))
			slot.size = Vector2.ONE * cell_size
			var card: MonsterCard = _cards[index]
			if card != null:
				card.position = Vector2.ZERO
				card.size = slot.size
	if _swarm_link_layer != null:
		_swarm_link_layer.size = size
	animations.queue_redraw()
	queue_redraw()


func _make_slot(row: int, col: int) -> Panel:
	var slot := Panel.new()
	slot.name = "cell_%d_%d" % [row, col]
	slot.accessibility_name = "Case %d, %d" % [row + 1, col + 1]
	slot.add_theme_stylebox_override("panel", _cell_style(GameState.PLAYER_NONE))
	slot.gui_input.connect(_on_slot_input.bind(row, col))
	slot.draw.connect(_draw_slot_focus.bind(slot))
	slot.focus_entered.connect(slot.queue_redraw)
	slot.focus_exited.connect(slot.queue_redraw)
	var cell := Vector2i(row, col)
	slot.mouse_entered.connect(_set_preview_pointer.bind(cell, true))
	slot.mouse_exited.connect(_set_preview_pointer.bind(NO_CELL, true))
	slot.focus_entered.connect(_set_preview_pointer.bind(cell, false))
	slot.focus_exited.connect(_set_preview_pointer.bind(NO_CELL, false))
	return slot


func set_miasma_preview(axis: String, accepts := Callable()) -> void:
	_miasma_axis = axis
	_preview_accepts = accepts
	if animations != null:
		animations.queue_redraw()


func _set_preview_pointer(cell: Vector2i, mouse: bool) -> void:
	if mouse:
		_hover_cell = cell
	else:
		_focus_cell = cell
	if not _miasma_axis.is_empty():
		animations.queue_redraw()


func _draw_miasma_preview() -> void:
	if _miasma_axis.is_empty():
		return
	var origin := _drop_target
	if origin == NO_CELL and _preview_accepts.is_valid():
		origin = _hover_cell if _hover_cell != NO_CELL else _focus_cell
		if origin != NO_CELL and not _preview_accepts.call(origin.x, origin.y):
			return
	if origin == NO_CELL:
		return
	for offset in range(_board_size):
		var cell := axis_cell(origin, _miasma_axis, offset)
		var rect := slot_at(cell.x, cell.y).get_rect().grow(-4.0)
		animations.draw_rect(rect, Color(Symbols.MIASMA, 0.62), false, 2.0, true)


func _draw_slot_focus(slot: Panel) -> void:
	if slot.has_focus():
		slot.draw_style_box(_focus_style, Rect2(Vector2.ZERO, slot.size))


func _ready() -> void:
	set_process(false)
	set_process_input(false)


func _process(delta: float) -> void:
	_hold_elapsed += delta
	if _hold_elapsed >= PLACEMENT_HOLD_SECONDS:
		set_process(false)
		cell_held.emit(_pressed_cell, _pressed_pointer, _placement.position)


## Suivre le pointeur dès l'appui, même lorsqu'il quitte la case de départ.
## Le délai déclenche seulement l'apparition de la carte sous le pointeur.
func _input(event: InputEvent) -> void:
	var result := _placement.update(event)
	if result == Gesture.Result.CANCELED:
		cancel_placement_tap()
	elif result == Gesture.Result.RELEASED:
		var cell := cell_at_pointer(_placement.position)
		cancel_placement_tap()
		if _input_enabled and cell != NO_CELL and card_at(cell.x, cell.y) == null:
			cell_pressed.emit(cell.x, cell.y)


func _on_slot_input(event: InputEvent, row: int, col: int) -> void:
	var slot := slot_at(row, col)
	var card := card_at(row, col)
	if slot.has_focus() and event.is_action_pressed("ui_accept"):
		slot.accept_event()
		if card != null:
			card_inspected.emit(card)
		elif _input_enabled:
			cell_pressed.emit(row, col)
		return
	var pointer := Gesture.pressed_pointer(event)
	if pointer != Gesture.NO_POINTER:
		if _pressed_cell != NO_CELL:
			cancel_placement_tap()
			return
		if card != null:
			card_press_started.emit(card, pointer, slot.get_global_transform_with_canvas() * event.position)
			return
		if _input_enabled:
			_pressed_cell = Vector2i(row, col)
			_pressed_pointer = pointer
			_placement.begin(pointer, slot.get_global_transform_with_canvas() * event.position, true)
			_hold_elapsed = 0.0
			set_process_input(true)
			set_process(true)


func cancel_placement_tap() -> void:
	set_process(false)
	set_process_input(false)
	_placement.cancel()
	_pressed_cell = NO_CELL
	_pressed_pointer = Gesture.NO_POINTER


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		cancel_placement_tap()


## Synchronise l'affichage avec l'état logique.
func refresh(state: GameState, defer_weakness := false) -> void:
	pending_blocks.clear()
	if not _built:
		return
	if state.board_size != _board_size:
		push_error("BoardView: état %d × %d reçu par une vue %d × %d." % [state.board_size, state.board_size, _board_size, _board_size])
		return
	for row in range(_board_size):
		for col in range(_board_size):
			var idx := _index(row, col)
			var cell: Dictionary = state.board[idx]
			var slot: Panel = _slots[idx]
			_update_slot_pointer(slot, cell["owner"] != GameState.PLAYER_NONE)

			if cell["cell_type"] == GameState.CELL_BLOCKED:
				slot.accessibility_description = "Bloquée"
				_apply_cell_style(idx, GameState.PLAYER_NONE, true)
				_mark_blocked(slot)
				continue
			_apply_cell_style(idx, int(cell["owner"]))

			if cell["owner"] == GameState.PLAYER_NONE:
				slot.accessibility_description = "Libre"
				if _cards[idx] != null:
					_cards[idx].queue_free()
					_cards[idx] = null
				continue

			if _cards[idx] == null:
				_cards[idx] = _spawn_card(slot, cell["monster_id"], cell["owner"], cell.get("monster"))
			else:
				var monster = cell.get("monster")
				if defer_weakness:
					_cards[idx].hold_previous_weakness(monster)
					var before = _cards[idx].power_before_block(monster)
					if before != null:
						pending_blocks[_cards[idx]] = before
				_cards[idx].set_combat_owner(cell["owner"])
				_cards[idx].set_battle_monster(monster)
			slot.accessibility_description = "Occupée par %s" % _cards[idx].accessibility_name


func _spawn_card(slot: Panel, monster_id: String, owner_val: int, battle_monster = null) -> MonsterCard:
	var card := MonsterCard.new()
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE  ## le clic va à la case
	card.position = Vector2.ZERO
	card.size = slot.size
	slot.add_child(card)
	card.setup(MonsterLoader.get_monster(monster_id), owner_val, battle_monster)
	return card


## Une case reste bloquée pendant tout le match : elle n'est habillée qu'une fois.
func _mark_blocked(slot: Panel) -> void:
	if slot.get_node_or_null("BlockedMark") != null:
		return
	var overlay := BlockedOverlay.new()
	overlay.name = "BlockedMark"
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	slot.add_child(overlay)


## La capture est montrée à l'impact, avant que le moteur ne publie son état
## final. Cette méthode ne change que l'habillage de la case concernée.
func reveal_cell_owner(row: int, col: int, monster_owner: int) -> void:
	if not _in_bounds(row, col):
		return
	_apply_cell_style(_index(row, col), monster_owner)


func _apply_cell_style(index: int, monster_owner: int, blocked: bool = false) -> void:
	var slot: Panel = _slots[index]
	var style := _cell_style(monster_owner, blocked)
	if _drop_target != Vector2i(-1, -1) and index == _index(_drop_target.x, _drop_target.y):
		_drop_previous_style = style
		return
	slot.add_theme_stylebox_override("panel", style)


func _cell_style(monster_owner: int, blocked: bool = false) -> StyleBoxFlat:
	var shown := monster_owner if blocked else _display_owner(monster_owner)
	var key := "blocked" if blocked else str(shown)
	if _cell_styles.has(key):
		return _cell_styles[key]
	var style := StyleBoxFlat.new()
	if blocked:
		style.bg_color = UITheme.COL_BOARD_BLOCKED_BG
		style.border_color = UITheme.COL_BOARD_BLOCKED_EDGE
		style.set_border_width_all(6)
		style.set_corner_radius_all(4)
	elif shown == GameState.PLAYER_HUMAN:
		style.bg_color = UITheme.COL_BOARD_HUMAN_BG
		style.border_color = UITheme.COL_BOARD_HUMAN_EDGE
		style.set_border_width_all(7)
		style.set_corner_radius_all(12)
	elif shown == GameState.PLAYER_AI:
		style.bg_color = UITheme.COL_BOARD_AI_BG
		style.border_color = UITheme.COL_BOARD_AI_EDGE
		# Bord plus anguleux et horizontalement renforcé : le camp reste
		# reconnaissable autrement que par sa seule teinte.
		style.border_width_left = 5
		style.border_width_right = 5
		style.border_width_top = 8
		style.border_width_bottom = 8
		style.set_corner_radius_all(2)
	else:
		style.bg_color = UITheme.COL_BOARD_EMPTY_BG
		style.border_color = UITheme.COL_BOARD_EMPTY_EDGE
		style.set_border_width_all(2)
		style.set_corner_radius_all(7)
	_cell_styles[key] = style
	return style


## Le camp local reste bleu sur son propre téléphone ; l'adversaire reste rouge.
func _display_owner(monster_owner: int) -> int:
	if local_owner == GameState.PLAYER_ONE:
		return monster_owner
	if monster_owner == GameState.PLAYER_ONE:
		return GameState.PLAYER_AI
	if monster_owner == GameState.PLAYER_AI:
		return GameState.PLAYER_HUMAN
	return monster_owner



## ─── Glisser une carte vers le plateau ──────────────────────────────────────

## Lors d'un maintien sur le terrain, la case sous le doigt reste la référence
## même si l'illustration est légèrement relevée pour rester lisible.
func cell_at_pointer(canvas_point: Vector2) -> Vector2i:
	var local := get_global_transform_with_canvas().affine_inverse() * canvas_point
	for row in range(_board_size):
		for col in range(_board_size):
			if slot_at(row, col).get_rect().has_point(local):
				return Vector2i(row, col)
	return NO_CELL


## Case acceptée la plus proche d'un point du canevas, ou (-1, -1). Une case est
## retenue jusqu'à DROP_RADIUS fois l'écart entre deux cases de son centre :
## le plateau entier est couvert et la carte peut être lâchée entre deux cases.
## accepts(row, col) -> bool décide des cases possibles ; la vue ne connaît aucune règle.
func nearest_cell(canvas_point: Vector2, accepts: Callable) -> Vector2i:
	var best := Vector2i(-1, -1)
	if not _built:
		return best
	var best_distance := INF
	for row in range(_board_size):
		for col in range(_board_size):
			var slot: Panel = _slots[_index(row, col)]
			var to_canvas := slot.get_global_transform_with_canvas()
			var reach := DROP_RADIUS * (slot.size.x + GAP) * to_canvas.get_scale().x
			var distance := canvas_point.distance_to(to_canvas * (slot.size * 0.5))
			if distance < reach and distance < best_distance and accepts.call(row, col):
				best = Vector2i(row, col)
				best_distance = distance
	return best


## Éclaire la case où la carte serait posée ; (-1, -1) retire l'éclairage.
func set_drop_target(cell: Vector2i) -> void:
	if _drop_target != NO_CELL:
		var previous: Panel = _slots[_index(_drop_target.x, _drop_target.y)]
		previous.add_theme_stylebox_override("panel", _drop_previous_style)
	_drop_target = cell
	if not _miasma_axis.is_empty():
		animations.queue_redraw()
	if cell == NO_CELL:
		return
	var slot: Panel = _slots[_index(cell.x, cell.y)]
	_drop_previous_style = slot.get_theme_stylebox("panel")
	if _drop_style == null:
		_drop_style = StyleBoxFlat.new()
		_drop_style.bg_color = Color("#3c2a16")
		_drop_style.border_color = UITheme.COL_GOLD
		_drop_style.set_border_width_all(5)
		_drop_style.set_corner_radius_all(6)
	slot.add_theme_stylebox_override("panel", _drop_style)


## Accès géométrique pour le coordinateur d'animations.
func card_at(row: int, col: int) -> MonsterCard:
	return _cards[_index(row, col)]

func slot_at(row: int, col: int) -> Panel:
	return _slots[_index(row, col)]

func replace_swarm_links(links: Array) -> void:
	_swarm_link_layer.replace_links(links)

func remove_swarm_links(links: Array) -> void:
	_swarm_link_layer.remove_links(links)

func add_swarm_links(links: Array) -> void:
	_swarm_link_layer.add_links(links)

func swarm_link_count() -> int:
	return _swarm_link_layer.link_count() if is_instance_valid(_swarm_link_layer) else 0

func set_input_enabled(enabled: bool) -> void:
	if not enabled:
		cancel_placement_tap()
	_input_enabled = enabled
	for index in range(_slots.size()):
		var slot: Panel = _slots[index]
		_update_slot_pointer(slot, _cards[index] != null)
		slot.focus_mode = Control.FOCUS_ALL if enabled else Control.FOCUS_NONE


func _update_slot_pointer(slot: Panel, occupied: bool) -> void:
	slot.mouse_filter = Control.MOUSE_FILTER_STOP if _input_enabled or occupied else Control.MOUSE_FILTER_IGNORE
