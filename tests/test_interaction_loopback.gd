extends TestCase
## A real client ([NetClient] in bot mode) interacts with objects over ENet on 127.0.0.1 (MUN-16): INTERACT_REQUEST goes out,
## the server validates, answers with INTERACT_RESULT and tells everybody the new state of a door in an OBJECT_STATE, and a
## request from far away is refused. The rules themselves are in [code]test_interaction.gd[/code].

const SCENE: String = "res://scenes/tests/interaction_test.tscn"
const WAIT_FRAMES: int = 900

var _root: Node
var _server_viewport: SubViewport
var _client_viewport: SubViewport
var _server: ZoneServer
var _client: NetClient
var _port: int = 0
var _results: Array[Array] = []
var _states: Array[Array] = []


func before_each() -> void:
	_root = Node.new()
	_root.name = "InteractionLoopback"
	tree.root.add_child(_root)


func after_each() -> void:
	if is_instance_valid(_client_viewport):
		_client_viewport.free()
	if is_instance_valid(_server_viewport):
		_server_viewport.free()
	_client_viewport = null
	_server_viewport = null
	_server = null
	_client = null
	_results.clear()
	_states.clear()
	if is_instance_valid(_root):
		tree.root.remove_child(_root)
		_root.free()
	_root = null
	await wait_process_frames()


func _wait_until(condition: Callable, max_frames: int = WAIT_FRAMES) -> bool:
	for _i: int in max_frames:
		if condition.call():
			return true
		await tree.physics_frame
	return condition.call()


func _connect() -> bool:
	_port = NetHarness.free_udp_port()
	_server_viewport = NetHarness.make_world_viewport(_root, SCENE)
	var config := ServerConfig.new()
	config.port = _port
	config.zone_id = "test_world"
	config.max_players = 8
	config.no_dummies = true
	_server = NetHarness.start_server(_server_viewport, config)
	await wait_physics_frames(3)
	if not assert_not_null(_server, "the server starts"):
		return false
	_client_viewport = NetHarness.make_world_viewport(_root, SCENE)
	_client = NetHarness.start_bot(_client_viewport, _port, NetProtocol.Realm.VARDHEIM, 7)
	_client.interact_result.connect(func(key: int, code: int, ticks: int) -> void: _results.append([key, code, ticks]))
	_client.interactable_state.connect(func(index: int, state: int) -> void: _states.append([index, state]))
	return await _wait_until(func() -> bool: return _client.get_state() == NetClient.State.IN_WORLD)


func test_a_door_opens_for_everyone_and_a_far_request_is_refused() -> void:
	if not assert_true(await _connect(), "the bot enters the world"):
		return
	var net_id: int = _client.get_net_id()
	var door_key: int = Interactable.key_of(&"test_door")
	# A request from far away: the bot spawns about 12 m from the door.
	assert_true(_client.send_interact(door_key))
	var refused: bool = await _wait_until(func() -> bool: return not _results.is_empty())
	assert_true(refused, "the server answers")
	assert_eq(_results[0][1], InteractionRules.Result.OUT_OF_RANGE, "beyond 3.75 m")
	assert_true(_states.is_empty(), "and nothing changed")
	# Next to the door.
	_results.clear()
	_server.teleport(net_id, Vector3(0.0, 0.0, -1.0))
	await wait_physics_frames(15)
	assert_true(_client.send_interact(door_key))
	var answered: bool = await _wait_until(func() -> bool: return not _results.is_empty())
	assert_true(answered, "the server answers again")
	assert_eq(_results[0][1], InteractionRules.Result.OK, "in reach: it opens")
	var told: bool = await _wait_until(func() -> bool: return not _states.is_empty())
	assert_true(told, "the new state arrives as an OBJECT_STATE")
	assert_eq(_states[0], [1, Interactable.STATE_OPEN])
	var server_door: InteractableNode = NetHarness.get_world(_server_viewport).get_node("Interactables/Door") as InteractableNode
	assert_eq(server_door.get_leaf().collision_layer, 0, "the server's door no longer collides")
	assert_eq(int(_client.get_stats()["malformed_packets"]), 0, "not a single malformed packet")
