extends TestCase
## Weapon catalog v2 (CMB-43, docs/weapons.md sections 2, 3.1 and 5): subfolders per family, the new
## fields (roles, tags, band, attributes, ability pool, picks), the role bands as data, the shared
## standard dodge, and the fingerprint rule (only the new predicted fields change it, and only on the
## weapons that set them).


func after_each() -> void:
	CombatCatalog.reload()


func test_data_lives_in_subfolders_and_the_catalog_walks_them() -> void:
	var flat: PackedStringArray = DirAccess.get_files_at("res://data/combat")
	assert_eq(flat, PackedStringArray(["combat_rules.tres"]), "only the rules stay at the top")
	for folder: String in ["sword_shield", "bow", "npc", "shared", "templates", "balance"]:
		assert_true(DirAccess.dir_exists_absolute("res://data/combat/" + folder), "folder %s" % folder)
	var tables: CombatTables = CombatCatalog.tables()
	assert_eq(tables.errors, PackedStringArray(), "the catalog loads without errors")
	for weapon: StringName in [&"sword_shield", &"bow", &"npc_guard", &"npc_captain"]:
		assert_true(CombatCatalog.weapon_id(weapon) > 0, "%s is found by name" % weapon)


func test_every_weapon_shares_the_standard_dodge() -> void:
	var standard: DodgeDefinition = load("res://data/combat/shared/standard_dodge.tres") as DodgeDefinition
	assert_not_null(standard, "standard_dodge.tres exists")
	for path: String in ["sword_shield/sword_shield", "bow/bow", "npc/npc_guard", "npc/npc_captain",
			"npc/npc_guardian", "npc/npc_hollow"]:
		var weapon: WeaponDefinition = load("res://data/combat/%s.tres" % path) as WeaponDefinition
		assert_true(weapon.dodge == standard, "%s uses the standard dodge" % path)


func test_player_weapons_declare_roles_tags_band_and_attributes() -> void:
	var sword: WeaponTicks = CombatCatalog.weapon(CombatCatalog.weapon_id(&"sword_shield"))
	var bow: WeaponTicks = CombatCatalog.weapon(CombatCatalog.weapon_id(&"bow"))
	assert_eq(sword.balance_band, &"shield")
	assert_eq(bow.balance_band, &"ranged")
	assert_eq(sword.primary_attribute, WeaponDefinition.Attribute.STR)
	assert_eq(sword.secondary_attribute, WeaponDefinition.Attribute.DEX)
	assert_eq(bow.primary_attribute, WeaponDefinition.Attribute.DEX)
	assert_eq(bow.secondary_attribute, WeaponDefinition.Attribute.STR)
	var shield_tags: int = WeaponDefinition.Tag.MELEE | WeaponDefinition.Tag.SHIELD \
			| WeaponDefinition.Tag.ONE_HANDED
	assert_eq(sword.tags, shield_tags, "sword and shield: melee, one_handed, shield")
	assert_eq(bow.tags, WeaponDefinition.Tag.RANGED, "bow: ranged")
	assert_true(sword.roles & WeaponDefinition.Role.TANK != 0, "the shield tanks")
	assert_true(bow.roles & WeaponDefinition.Role.RANGED != 0, "the bow is ranged")
	assert_near(sword.block_magic_mitigation, 0.5, 0.0001, "the shield stops half of magic")
	assert_false(sword.uses_mana or bow.uses_mana, "neither uses mana")
	assert_eq(CombatCatalog.ability_pool(CombatCatalog.weapon_id(&"bow")).size(), 0, "no pool yet")


func test_bands_are_data_and_every_weapon_band_exists() -> void:
	var bands: WeaponBalanceBands = CombatCatalog.bands()
	assert_not_null(bands, "weapon_bands.tres loads")
	assert_eq(bands.bands.size(), 8, "the eight bands of weapons.md 3.1")
	var shield: WeaponBand = bands.band(&"shield")
	assert_near(shield.light_dps_min, 145.0, 0.001)
	assert_near(shield.light_dps_max, 160.0, 0.001)
	assert_near(shield.heavy_dps_max, 140.0, 0.001)
	assert_near(bands.band(&"magic").abilities_share_max, 0.6, 0.001)
	assert_null(bands.band(&"nope"), "an unknown band is null")
	assert_near(bands.control_budget_s, 2.5, 0.001)
	assert_near(bands.burst_cap_3s, 500.0, 0.001)
	assert_near(bands.healing_hps_cap, 117.0, 0.001)
	for weapon: WeaponTicks in CombatCatalog.tables().weapons:
		if weapon.balance_band != &"":
			assert_not_null(bands.band(weapon.balance_band), "%s: its band exists" % weapon.name)


func test_server_only_v2_fields_do_not_change_the_fingerprint() -> void:
	var base_hash: int = _hash_with(func(_w: WeaponDefinition) -> void: pass)
	var changers: Array[Callable] = [
		func(w: WeaponDefinition) -> void: w.roles = 0,
		func(w: WeaponDefinition) -> void: w.tags = 0,
		func(w: WeaponDefinition) -> void: w.balance_band = &"magic",
		func(w: WeaponDefinition) -> void: w.primary_attribute = WeaponDefinition.Attribute.INT,
		func(w: WeaponDefinition) -> void: w.secondary_weight = 0.4,
		func(w: WeaponDefinition) -> void: w.block_magic_mitigation = 0.1,
		func(w: WeaponDefinition) -> void: w.backstab_multiplier = 1.8,
	]
	for changer: Callable in changers:
		assert_eq(_hash_with(changer), base_hash, "a server-only field leaves the fingerprint alone")


func test_predicted_v2_fields_change_the_fingerprint() -> void:
	var base_hash: int = _hash_with(func(_w: WeaponDefinition) -> void: pass)
	assert_true(_hash_with(func(w: WeaponDefinition) -> void: w.uses_mana = true) != base_hash,
			"uses_mana is predicted")
	var with_pool: int = _hash_with(func(w: WeaponDefinition) -> void:
		w.ability_pool = w.abilities.duplicate())
	assert_true(with_pool != base_hash, "the ability pool is predicted")
	var with_picks: int = _hash_with(func(w: WeaponDefinition) -> void:
		w.ability_pool = w.abilities.duplicate()
		w.default_picks = PackedInt32Array([2, 1, 0]))
	assert_true(with_picks != with_pool, "the default picks are predicted")


func test_v2_validation_errors() -> void:
	var errors: PackedStringArray = _errors_with(func(w: WeaponDefinition) -> void:
		w.primary_attribute = WeaponDefinition.Attribute.CON)
	assert_true(_has(errors, "atributo"), "CON is never a weapon attribute")
	errors = _errors_with(func(w: WeaponDefinition) -> void: w.secondary_weight = 1.5)
	assert_true(_has(errors, "secondary_weight"))
	errors = _errors_with(func(w: WeaponDefinition) -> void: w.backstab_multiplier = 0.5)
	assert_true(_has(errors, "backstab_multiplier"))
	errors = _errors_with(func(w: WeaponDefinition) -> void: w.default_picks = PackedInt32Array([0, 1, 2]))
	assert_true(_has(errors, "fuera de la reserva"), "picks must point inside the pool")
	errors = _errors_with(func(w: WeaponDefinition) -> void: w.default_picks = PackedInt32Array([0]))
	assert_true(_has(errors, "default_picks debe tener"), "three picks or none")
	errors = _errors_with(func(w: WeaponDefinition) -> void:
		var pool: Array[AbilityDefinition] = []
		for i: int in 16:
			pool.append(w.abilities[0])
		w.ability_pool = pool)
	assert_true(_has(errors, "reserva de habilidades"), "at most 15 in the pool")
	errors = _errors_with(func(w: WeaponDefinition) -> void: w.balance_band = &"nope", true)
	assert_true(_has(errors, "banda"), "a band missing from the table is an error")


func test_the_weapon_sheet_lists_the_shipped_weapons() -> void:
	var sheet: String = WeaponSheet.build()
	assert_true(sheet.contains("sword_shield"), "sword and shield is in the sheet")
	assert_true(sheet.contains("| bow "), "the bow is in the sheet")
	assert_true(sheet.contains("shield"), "its band")
	assert_true(sheet.contains("Light combo"), "the DPS table")
	assert_eq(sheet, WeaponSheet.build(), "the sheet is deterministic")


# --- Helpers --------------------------------------------------------------------------------

# Builds a catalog around a copy of the sword weapon after [param mutate] touches it.
func _tables_with(mutate: Callable, with_bands: bool = false) -> CombatTables:
	var weapon: WeaponDefinition = (load("res://data/combat/sword_shield/sword_shield.tres") \
			as WeaponDefinition).duplicate() as WeaponDefinition
	mutate.call(weapon)
	var resources: Array[Resource] = [load("res://data/combat/combat_rules.tres"), weapon]
	if with_bands:
		resources.append(load("res://data/combat/balance/weapon_bands.tres"))
	return CombatCatalog.build_from_resources(resources)


func _hash_with(mutate: Callable) -> int:
	return _tables_with(mutate).prediction_hash


func _errors_with(mutate: Callable, with_bands: bool = false) -> PackedStringArray:
	return _tables_with(mutate, with_bands).errors


func _has(errors: PackedStringArray, fragment: String) -> bool:
	for message: String in errors:
		if message.contains(fragment):
			return true
	return false
