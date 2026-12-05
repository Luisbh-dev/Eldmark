extends TestCase
## Wolf body with its own skeleton (ART-78): the imported model loads, has the small quadruped skeleton and the
## eight clips, the loops loop, no clip moves the animal across the ground, the recolors change the fur and
## the mesh stays light.

const WOLF_SCENE: String = "res://scenes/creatures/wolf_visual.tscn"
const CLIPS: Array[StringName] = [&"Idle", &"Walk", &"Trot", &"Run", &"Bite", &"Hit", &"Death", &"Howl"]
const REQUIRED_BONES: Array[String] = [
	"root", "hips", "spine", "chest", "neck", "head", "jaw", "tail1", "tail3",
	"upper_f_l", "lower_f_r", "foot_f_l", "upper_b_r", "lower_b_l", "foot_b_r",
]
const MAX_TRIANGLES: int = 3000

var _world: Node3D
var _wolf: CreatureVisual


func before_each() -> void:
	_world = Node3D.new()
	tree.root.add_child(_world)
	_wolf = (load(WOLF_SCENE) as PackedScene).instantiate() as CreatureVisual
	_world.add_child(_wolf)
	await wait_process_frames()


func after_each() -> void:
	if is_instance_valid(_world):
		_world.get_parent().remove_child(_world)
		_world.queue_free()
	await wait_process_frames()


func test_skeleton_and_clips() -> void:
	var skeleton: Skeleton3D = _wolf.skeleton()
	if not assert_not_null(skeleton, "the model has a skeleton"):
		return
	for bone: String in REQUIRED_BONES:
		assert_true(skeleton.find_bone(bone) >= 0, "bone %s" % bone)
	for clip: StringName in CLIPS:
		assert_true(_wolf.has_clip(clip), "clip %s" % clip)
		assert_true(_wolf.clip_length(clip) > 0.3, "clip %s has length" % clip)


func test_loops() -> void:
	var player: AnimationPlayer = _wolf.animation_player()
	for clip: StringName in [&"Idle", &"Walk", &"Trot", &"Run"]:
		assert_eq(player.get_animation(clip).loop_mode, Animation.LOOP_LINEAR, "%s loops" % clip)
	for clip: StringName in [&"Bite", &"Hit", &"Death", &"Howl"]:
		assert_eq(player.get_animation(clip).loop_mode, Animation.LOOP_NONE, "%s plays once" % clip)


func test_loops_close_on_their_first_pose() -> void:
	var player: AnimationPlayer = _wolf.animation_player()
	for clip: StringName in [&"Idle", &"Walk", &"Trot", &"Run"]:
		var anim: Animation = player.get_animation(clip)
		for track: int in anim.get_track_count():
			if anim.track_get_type(track) != Animation.TYPE_ROTATION_3D:
				continue
			var first: Quaternion = anim.rotation_track_interpolate(track, 0.0)
			var last: Quaternion = anim.rotation_track_interpolate(track, anim.length)
			assert_true(first.angle_to(last) < 0.02, "%s track %d closes" % [clip, track])
			break


func test_no_clip_moves_the_animal_across_the_ground() -> void:
	# Only `root` may carry a position track, and only the lunge and the fall use it (a few decimeters).
	var player: AnimationPlayer = _wolf.animation_player()
	for clip: StringName in CLIPS:
		var anim: Animation = player.get_animation(clip)
		for track: int in anim.get_track_count():
			if anim.track_get_type(track) != Animation.TYPE_POSITION_3D:
				continue
			var path: String = str(anim.track_get_path(track))
			var travel: float = 0.0
			var start: Vector3 = anim.position_track_interpolate(track, 0.0)
			for i: int in 20:
				var p: Vector3 = anim.position_track_interpolate(track, anim.length * float(i) / 19.0)
				travel = maxf(travel, p.distance_to(start))
			if clip in [&"Idle", &"Walk", &"Trot", &"Run", &"Hit", &"Howl"]:
				assert_true(travel < 0.15, "%s %s stays in place (%.2f m)" % [clip, path, travel])
			else:
				assert_true(travel < 0.9, "%s %s stays within the clip (%.2f m)" % [clip, path, travel])


func test_variants_recolor_the_fur() -> void:
	var mesh: MeshInstance3D = _first_mesh(_wolf)
	var textures: Array[String] = []
	for variant: StringName in [&"gray", &"frost", &"ash"]:
		_wolf.variant = variant
		var material: StandardMaterial3D = mesh.get_surface_override_material(0) as StandardMaterial3D
		if assert_not_null(material, "variant %s sets a material" % variant):
			textures.append(material.albedo_texture.resource_path)
	assert_eq(textures.size(), 3)
	assert_eq(textures.size(), _unique(textures).size(), "each variant has its own texture")


func test_mesh_is_light() -> void:
	var mesh: MeshInstance3D = _first_mesh(_wolf)
	var arrays: Array = mesh.mesh.surface_get_arrays(0)
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	assert_true(indices.size() / 3 <= MAX_TRIANGLES, "triangles %d" % (indices.size() / 3))
	assert_true(mesh.skin != null or mesh.get_skin() != null or mesh.skeleton != NodePath(), "the mesh is skinned")


func test_play_and_seek() -> void:
	assert_true(_wolf.play_clip(&"Bite"), "plays Bite")
	assert_eq(_wolf.current_clip(), &"Bite")
	assert_false(_wolf.play_clip(&"Fly"), "unknown clip is refused")
	_wolf.seek_clip(&"Run", 0.2)
	assert_eq(_wolf.current_clip(), &"Run")


func _first_mesh(node: Node) -> MeshInstance3D:
	if node is MeshInstance3D:
		return node as MeshInstance3D
	for child: Node in node.get_children():
		var found: MeshInstance3D = _first_mesh(child)
		if found != null:
			return found
	return null


func _unique(items: Array[String]) -> Dictionary:
	var out: Dictionary = {}
	for item: String in items:
		out[item] = true
	return out
