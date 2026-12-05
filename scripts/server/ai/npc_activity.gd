class_name NpcActivity
extends RefCounted
## AI activity LOD of the PvE zones (MUN-51, docs/npcs.md section 8.1): which camps think, which only look around and
## which do not exist for the server until a player comes near.
## [br][br]
## [b]Levels[/b], per NPC:
## [br]· [constant Level.COMBAT]: it is not calm (alert, fighting, returning) or a player is within
## [constant COMBAT_RADIUS]. Its brain thinks every 6 ticks (10 Hz) and the body is simulated every tick.
## [br]· [constant Level.NEAR]: its camp is awake but nobody is close. The brain thinks every 30 ticks (2 Hz) and the
## body is only simulated while it moves or acts ([method PlayerCharacter.is_at_rest] false).
## [br]· [constant Level.ASLEEP]: no player within [constant SLEEP_RADIUS] of the camp's post. Neither the brain nor the
## body runs: it costs a dictionary lookup per tick. It sleeps back at its post.
## [br][br]
## [b]Camps[/b] are the spawner posts ([NpcSpawnerSystem.Slot]). They are evaluated from the post every
## [constant EVALUATION_TICKS] ticks with hysteresis: they fall asleep beyond [constant SLEEP_RADIUS] (140 m) and wake
## inside [constant WAKE_RADIUS] (120 m). A camp with any NPC that is not calm never sleeps. If more than
## [member awake_cap] NPCs are awake, the camps farthest from any player are put to sleep first.
## [br][br]
## Only NPCs of [member NpcDefinition.scales_with_level] take part (the bestiary): the fort garrisons and the guardians
## of Vado Gris always think at full rate. Respawn timers live in the spawner system in absolute ticks and do not depend
## on this.

enum Level { ASLEEP, NEAR, COMBAT }

## Ticks between evaluations of the camps (0.5 s at 60 Hz).
const EVALUATION_TICKS: int = 30
## A camp wakes when a player is closer than this (m, horizontal, from its post).
const WAKE_RADIUS: float = 120.0
## An awake calm camp falls asleep when every player is farther than this (m).
const SLEEP_RADIUS: float = 140.0
## An NPC with a player closer than this (m) thinks at the combat rate.
const COMBAT_RADIUS: float = 50.0
## Default cap on awake NPCs (docs/npcs.md 8.2: PvE 1.5 km zone).
const DEFAULT_AWAKE_CAP: int = 90

## Switch: when false every NPC is awake at the combat rate (the behavior before MUN-51).
var enabled: bool = true
## Most NPCs allowed to be awake at the same time.
var awake_cap: int = DEFAULT_AWAKE_CAP

# net_id -> true for the NPCs asleep.
var _asleep: Dictionary[int, bool] = {}
# net_id -> true for the NPCs that, this tick, neither push an input nor are simulated (they are at rest).
var _resting: Dictionary[int, bool] = {}
# Camp (Slot) -> true while it sleeps.
var _camp_asleep: Dictionary[NpcSpawnerSystem.Slot, bool] = {}
var _stats: Dictionary = {"asleep": 0, "near": 0, "combat": 0, "evaluations": 0, "cap_trimmed": 0,
		"slept_total": 0, "woke_total": 0, "skipped_inputs": 0}
var _teleporter: Callable = Callable()


## [param teleporter] is [code](net_id: int, position: Vector3) -> void[/code]: moves an NPC that goes to sleep away from
## its post back to it.
func _init(teleporter: Callable = Callable()) -> void:
	_teleporter = teleporter


## true if [param net_id] is asleep: the server skips it entirely this tick.
func is_asleep(net_id: int) -> bool:
	return _asleep.has(net_id)


## true if the NPC is not run this tick: asleep, or at rest ([method plan_tick]).
func skips(net_id: int) -> bool:
	return _asleep.has(net_id) or _resting.has(net_id)


## true if the NPC does nothing this tick (at rest, see [method plan_tick]): no input is pushed and it is not simulated.
func is_resting(net_id: int) -> bool:
	return _resting.has(net_id)


## Summary for the server report: how many NPCs are asleep, near and in combat, and the work saved.
func get_stats() -> Dictionary:
	return _stats.duplicate()


## Start of the NPC step of a tick: forgets the NPCs that rested in the previous one.
func begin_tick() -> void:
	_resting.clear()


## Decides whether the managed NPC of [param brain] / [param character] is skipped on tick [param tick] because it is at
## rest: its brain's plan is to stand still and its body would not change. Called after the brain has had its turn
## to think. Returns true if it is resting.
func plan_tick(brain: HfsmBrain, character: PlayerCharacter, tick: int) -> bool:
	if not enabled or brain.definition == null or not brain.definition.scales_with_level:
		return false
	if brain.calm_interval == HfsmBrain.THINK_INTERVAL_TICKS:
		return false
	if not brain.is_calm() or not brain.is_plan_idle(tick) or not character.is_at_rest():
		return false
	_resting[brain.get_net_id()] = true
	_stats["skipped_inputs"] += 1
	return true


## Evaluates the camps of [param slots] (an [Array] of [NpcSpawnerSystem.Slot]) against the positions of the
## players [param players], on tick [param tick]. Sets each member's level and think interval and puts to sleep or
## wakes camps. Call it every [constant EVALUATION_TICKS] ticks.
func evaluate(tick: int, slots: Array, players: PackedVector3Array) -> void:
	_stats["evaluations"] += 1
	if not enabled:
		_wake_all()
		return
	var awake_camps: Array = []
	var camp_distance: Dictionary = {}
	var awake_npcs: int = 0
	var asleep_count: int = 0
	var near_count: int = 0
	var combat_count: int = 0
	for slot: NpcSpawnerSystem.Slot in slots:
		var members: Array[NpcSpawnerSystem.Member] = _managed(slot)
		if members.is_empty():
			_camp_asleep.erase(slot)
			continue
		var distance: float = _nearest_player(slot.marker.global_position, players)
		var calm: bool = true
		for member: NpcSpawnerSystem.Member in members:
			if member.death_tick < 0 and not member.brain.is_calm():
				calm = false
				break
		var asleep: bool = _camp_asleep.has(slot)
		if asleep and distance < WAKE_RADIUS:
			asleep = false
		elif not asleep and calm and distance > SLEEP_RADIUS:
			asleep = true
		camp_distance[slot] = distance
		if asleep:
			_camp_asleep[slot] = true
		else:
			_camp_asleep.erase(slot)
			awake_camps.append(slot)
			awake_npcs += members.size()
	if awake_npcs > awake_cap:
		awake_npcs = _trim_to_cap(awake_camps, camp_distance, awake_npcs)
	for slot: NpcSpawnerSystem.Slot in slots:
		var members: Array[NpcSpawnerSystem.Member] = _managed(slot)
		if members.is_empty():
			continue
		if _camp_asleep.has(slot):
			for member: NpcSpawnerSystem.Member in members:
				_sleep_member(member, tick)
				asleep_count += 1
		else:
			for member: NpcSpawnerSystem.Member in members:
				if _wake_member(member, players):
					combat_count += 1
				else:
					near_count += 1
	_stats["asleep"] = asleep_count
	_stats["near"] = near_count
	_stats["combat"] = combat_count


## Everything awake at the combat rate (the switch turned off, or the zone shutting down).
func _wake_all() -> void:
	_asleep.clear()
	_resting.clear()
	_camp_asleep.clear()
	_stats["asleep"] = 0


# The camp's living members that take part in the LOD (the bestiary: definitions that scale with level).
func _managed(slot: NpcSpawnerSystem.Slot) -> Array[NpcSpawnerSystem.Member]:
	var found: Array[NpcSpawnerSystem.Member] = []
	for member: NpcSpawnerSystem.Member in slot.members:
		if member.death_tick >= 0 or member.definition == null or not member.definition.scales_with_level:
			continue
		found.append(member)
	return found


# Puts to sleep the calm camps farthest from any player until the awake count is within the cap. Returns the count.
func _trim_to_cap(awake_camps: Array, camp_distance: Dictionary, awake_npcs: int) -> int:
	var order: Array = awake_camps.duplicate()
	order.sort_custom(func(a: NpcSpawnerSystem.Slot, b: NpcSpawnerSystem.Slot) -> bool:
		var da: float = camp_distance[a]
		var db: float = camp_distance[b]
		return da > db if da != db else a.index < b.index)
	for slot: NpcSpawnerSystem.Slot in order:
		if awake_npcs <= awake_cap:
			break
		var members: Array[NpcSpawnerSystem.Member] = _managed(slot)
		var calm: bool = true
		for member: NpcSpawnerSystem.Member in members:
			if not member.brain.is_calm():
				calm = false
				break
		if not calm:
			continue
		_camp_asleep[slot] = true
		awake_npcs -= members.size()
		_stats["cap_trimmed"] += members.size()
	return awake_npcs


func _sleep_member(member: NpcSpawnerSystem.Member, tick: int) -> void:
	if _asleep.has(member.net_id):
		return
	var brain: HfsmBrain = member.brain
	if brain.is_calm():
		brain.sleep(tick)
		if _teleporter.is_valid() and brain.get_position().distance_to(brain.get_home()) > 0.01:
			_teleporter.call(member.net_id, brain.get_home())
	_asleep[member.net_id] = true
	_resting.erase(member.net_id)
	_stats["slept_total"] += 1


# Sets the level of an awake member; returns true if it is COMBAT.
func _wake_member(member: NpcSpawnerSystem.Member, players: PackedVector3Array) -> bool:
	if _asleep.erase(member.net_id):
		_stats["woke_total"] += 1
	var brain: HfsmBrain = member.brain
	var combat: bool = not brain.is_calm() or _nearest_player(brain.get_position(), players) <= COMBAT_RADIUS
	brain.calm_interval = HfsmBrain.THINK_INTERVAL_TICKS if combat else HfsmBrain.NEAR_THINK_INTERVAL_TICKS
	return combat


## Forgets [param net_id] (the NPC was removed).
func forget(net_id: int) -> void:
	_asleep.erase(net_id)
	_resting.erase(net_id)


static func _nearest_player(center: Vector3, players: PackedVector3Array) -> float:
	var best: float = INF
	for position: Vector3 in players:
		var dx: float = position.x - center.x
		var dz: float = position.z - center.z
		best = minf(best, dx * dx + dz * dz)
	return sqrt(best) if best != INF else INF
