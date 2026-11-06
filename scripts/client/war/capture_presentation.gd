class_name CapturePresentation
extends Node
## The capture of a fort as an event you can follow without reading the interface (ART-17, client only). It listens to the
## fortress view ([signal FortressView.state_changed], which fires at the draw tick) and puts together four things:
## [br]- the [GateDamageView]: the gate goes through three damage states, throws splinters and dust at each hit and falls;
## [br]- the [CaptureRing] on the ground at the capture circle: it fills with the capturing realm's color, blinks if contested
## and is hidden outside the VULNERABLE and CAPTURING phases;
## [br]- the [b]banners[/b]: they go down when the capture starts and come back up with the new color (the one
## [FortressView] paints at the change of owner) when it ends, with an ease in and out;
## [br]- the [b]horn[/b] ([method horn_group]): exactly one per client at each change of owner, with no position, through
## the [AudioDirector]. The realm that captures hears its [code]horn_fort_won[/code], the one that loses hears its
## [code]horn_fort_lost[/code] and the rest hear the [code]won[/code] of the realm that captured, to recognize its timbre. On a
## reset to neutral only the previous owner hears its [code]lost[/code].
## [br][br]
## Mounted by [WarHud]. The option [constant DISABLE_ARG] (a user argument) turns the whole thing off, to record "before" captures
## in the quality bench. It does not touch the simulation or the shared scenes.

## User argument that disables the presentation (the quality bench's "before" captures).
const DISABLE_ARG: String = "--no-capture-presentation"
## Seconds the banners take to go down or up, and the fraction of their own height they go down by.
const BANNER_SECONDS: float = 1.1
const BANNER_DROP: float = 0.55
## Priority bonus (m) so that the horn never loses its voice.
const HORN_PRIORITY: float = 1000.0

## The horn of group [param group] was played (one per change of owner).
signal horn_played(group: StringName)

var _view: FortressView = null
var _own_realm: int = NetProtocol.Realm.NONE
var _gate_damage: GateDamageView = null
var _rings: Dictionary[int, CaptureRing] = {}
var _horns: int = 0
# Banners: current lowering (0 up, 1 down) and where it is heading, per fortress.
var _lowering: Dictionary[int, float] = {}
var _lowering_target: Dictionary[int, float] = {}
# Base local position and drop (local vector) of each banner mesh, by instance id.
var _banner_base: Dictionary[int, Vector3] = {}
var _banner_drop: Dictionary[int, Vector3] = {}


func _init() -> void:
	name = "CapturePresentation"


func _process(delta: float) -> void:
	_advance_banners(delta)


func _exit_tree() -> void:
	if is_instance_valid(_view) and _view.state_changed.is_connected(_on_state_changed):
		_view.state_changed.disconnect(_on_state_changed)


## Connects to [param view] and starts presenting. [param own_realm] is the realm code of this client (it decides which horn it
## hears). Returns false (and does nothing) if the presentation is turned off with [constant DISABLE_ARG].
func bind(view: FortressView, own_realm: int) -> bool:
	if OS.get_cmdline_user_args().has(DISABLE_ARG):
		return false
	_view = view
	_own_realm = own_realm
	_gate_damage = GateDamageView.new()
	add_child(_gate_damage)
	_gate_damage.bind(view)
	view.state_changed.connect(_on_state_changed)
	view.fortress_added.connect(_on_fortress_added)
	for net_id: int in view.get_fortress_ids():
		_on_fortress_added(net_id)
	return true


## Name of the horn sound group that a client of realm [param own_realm] hears when a fort goes from owner
## [param previous_owner] to [param new_owner] (realm codes, 0 = neutral), or an empty name if it hears none:
## [br]- the realm that captures (it is the new owner): its [code]horn_fort_won_<realm>[/code];
## [br]- the realm that loses it: its [code]horn_fort_lost_<realm>[/code];
## [br]- everyone else: the [code]horn_fort_won[/code] of the realm that captured;
## [br]- a reset to neutral: only the previous owner, its [code]lost[/code].
static func horn_group(own_realm: int, previous_owner: int, new_owner: int) -> StringName:
	if new_owner == previous_owner:
		return &""
	if new_owner == RealmCatalog.NEUTRAL_CODE:
		if previous_owner != RealmCatalog.NEUTRAL_CODE and own_realm == previous_owner and RealmCatalog.is_realm_code(own_realm):
			return StringName("horn_fort_lost_%s" % RealmCatalog.id_of_code(own_realm))
		return &""
	if not RealmCatalog.is_realm_code(new_owner):
		return &""
	if previous_owner != RealmCatalog.NEUTRAL_CODE and own_realm == previous_owner and own_realm != new_owner \
			and RealmCatalog.is_realm_code(own_realm):
		return StringName("horn_fort_lost_%s" % RealmCatalog.id_of_code(own_realm))
	return StringName("horn_fort_won_%s" % RealmCatalog.id_of_code(new_owner))


## Horns this client has played.
func get_horn_count() -> int:
	return _horns


func get_gate_damage() -> GateDamageView:
	return _gate_damage


## Ring of the fort [param net_id] (null if it has none yet).
func get_ring(net_id: int) -> CaptureRing:
	return _rings.get(net_id)


## Banner lowering of the fort (0 all the way up, 1 all the way down).
func get_lowering(net_id: int) -> float:
	return _lowering.get(net_id, 0.0)


## Where the banners are heading (0 up, 1 down).
func get_lowering_target(net_id: int) -> float:
	return _lowering_target.get(net_id, 0.0)


## Sets the banner lowering by hand, without the tween (tests and the first frame of a capture already under way).
func set_lowering(net_id: int, amount: float) -> void:
	_lowering[net_id] = clampf(amount, 0.0, 1.0)
	_lowering_target[net_id] = _lowering[net_id]
	_apply_lowering(net_id)


func _on_fortress_added(net_id: int) -> void:
	if _rings.has(net_id):
		return
	var ring := CaptureRing.new()
	add_child(ring)
	ring.bind(_view, net_id)
	_rings[net_id] = ring


func _on_state_changed(net_id: int, state: FortressState, previous: FortressState) -> void:
	_on_fortress_added(net_id)
	var ring: CaptureRing = _rings[net_id]
	ring.apply_state(state, _view.get_progress_fraction_now(net_id), previous == null)
	var capturing: bool = state.phase == FortressState.Phase.CAPTURING
	if previous == null:
		# First state seen (the client just arrived): banners go straight to where they belong.
		set_lowering(net_id, 1.0 if capturing else 0.0)
		return
	if capturing:
		_lowering_target[net_id] = 1.0
	else:
		_lowering_target[net_id] = 0.0
	if state.owner != previous.owner:
		_play_horn(horn_group(_own_realm, previous.owner, state.owner))


func _play_horn(group: StringName) -> void:
	if group == &"":
		return
	_horns += 1
	var director: AudioDirector = AudioDirector.get_instance()
	var stream: AudioStream = CombatSoundBank.stream_of(group)
	if director != null and stream != null:
		director.play_ui(stream, CombatSoundBank.volume_db_of(group), 1.0, HORN_PRIORITY)
	horn_played.emit(group)


func _advance_banners(delta: float) -> void:
	for net_id: int in _lowering_target:
		var target: float = _lowering_target[net_id]
		var current: float = _lowering.get(net_id, 0.0)
		if is_equal_approx(current, target):
			continue
		_lowering[net_id] = move_toward(current, target, delta / BANNER_SECONDS)
		_apply_lowering(net_id)


# Puts the banners of a fort at the lowering it has now (eased), remembering where each one hangs when it is up.
func _apply_lowering(net_id: int) -> void:
	if not is_instance_valid(_view):
		return
	var amount: float = smoothstep(0.0, 1.0, _lowering.get(net_id, 0.0))
	for mesh: MeshInstance3D in _view.get_banners(net_id):
		if not is_instance_valid(mesh):
			continue
		var key: int = mesh.get_instance_id()
		if not _banner_base.has(key):
			_banner_base[key] = mesh.position
			_banner_drop[key] = _drop_of(mesh)
		mesh.position = _banner_base[key] + _banner_drop[key] * amount


# Local vector that takes a banner mesh down by a fraction of its own height (straight down in the world).
func _drop_of(mesh: MeshInstance3D) -> Vector3:
	var height: float = (mesh.global_transform * mesh.get_aabb()).size.y if mesh.is_inside_tree() else mesh.get_aabb().size.y
	var world_drop := Vector3(0.0, -height * BANNER_DROP, 0.0)
	var parent: Node3D = mesh.get_parent() as Node3D
	if parent != null and parent.is_inside_tree():
		return parent.global_transform.basis.inverse() * world_drop
	return world_drop
