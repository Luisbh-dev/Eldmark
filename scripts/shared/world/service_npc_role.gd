class_name ServiceNpcRole
extends RefCounted
## The roles of the service NPCs and the service each one may open (docs/npcs.md section 7.1, MUN-55). A role is a fixed
## property of the NPC's marker in the zone scene: the server refuses to open a service the role does not provide, whatever a
## dialogue file says, so a typo in content cannot turn a mentor into a merchant.
## [br][br]
## The numbers are stable: MUN-50 sends the role as one byte in the NPC SPAWN tail.
## [br][br]
## Shared; data only, no clock, no randomness.

enum Role {
	CIVILIAN = 0,
	QUARTERMASTER = 1,
	PROVISIONS_MERCHANT = 2,
	ARMORER = 3,
	ARTISAN = 4,
	BANKER = 5,
	MASTER_OF_ORDERS = 6,
	MENTOR = 7,
	CARAVAN_MASTER = 8,
	QUEST_GIVER = 9,
	INNKEEPER = 10,
	TOWN_GUARD = 11,
}

const _IDS: Dictionary = {
	Role.CIVILIAN: &"civilian",
	Role.QUARTERMASTER: &"quartermaster",
	Role.PROVISIONS_MERCHANT: &"provisions_merchant",
	Role.ARMORER: &"armorer",
	Role.ARTISAN: &"artisan",
	Role.BANKER: &"banker",
	Role.MASTER_OF_ORDERS: &"master_of_orders",
	Role.MENTOR: &"mentor",
	Role.CARAVAN_MASTER: &"caravan_master",
	Role.QUEST_GIVER: &"quest_giver",
	Role.INNKEEPER: &"innkeeper",
	Role.TOWN_GUARD: &"town_guard",
}

# The services of each role (the [enum DialogueAction.Kind] of the window it opens). Roles that are absent open none: the
# quest giver goes through the quest actions, the mentor and the innkeeper only talk.
const _SERVICES: Dictionary = {
	Role.QUARTERMASTER: [DialogueAction.Kind.OPEN_VENDOR],
	Role.PROVISIONS_MERCHANT: [DialogueAction.Kind.OPEN_VENDOR],
	Role.ARMORER: [DialogueAction.Kind.OPEN_VENDOR, DialogueAction.Kind.OPEN_REPAIR],
	Role.ARTISAN: [DialogueAction.Kind.OPEN_VENDOR],
	Role.BANKER: [DialogueAction.Kind.OPEN_BANK],
	Role.MASTER_OF_ORDERS: [DialogueAction.Kind.OPEN_SPECIALIZATION],
	Role.CARAVAN_MASTER: [DialogueAction.Kind.OPEN_TRAVEL],
}


## The text id of [param role] ("master_of_orders").
static func id_of(role: int) -> StringName:
	return _IDS.get(role, &"civilian")


## The role with text id [param role_id], or -1.
static func from_id(role_id: StringName) -> int:
	for role: int in _IDS:
		if _IDS[role] == role_id:
			return role
	return -1


## Every role, in number order.
static func all() -> Array[int]:
	var roles: Array[int] = []
	for role: int in _IDS:
		roles.append(role)
	roles.sort()
	return roles


## The services (a [enum DialogueAction.Kind] each) the role opens.
static func services_of(role: int) -> Array:
	return _SERVICES.get(role, [])


## true if [param role] may open the service [param kind].
static func allows(role: int, kind: int) -> bool:
	return kind in services_of(role)


## How many NPCs of [param role] each capital must have (one Master of the Orders, one mentor per specialization of the slice).
static func required_in_capital(role: int, mentors: int = 4) -> int:
	match role:
		Role.MASTER_OF_ORDERS:
			return 1
		Role.MENTOR:
			return mentors
	return 0
