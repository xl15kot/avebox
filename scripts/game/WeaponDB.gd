extends Reference
# Static weapon catalogue. Values mirror the original game's feel: fast and
# readable, with distinct roles per slot.
#
# vm = prefix of the animation set in viewmodel_.glb.

const WEAPONS := [
	{
		"id": "hands", "name": "Руки", "slot": 1, "dmg": 0.0, "rate": 0.30,
		"auto": false, "spread": 0.0, "pellets": 1, "kick": 0.01,
		"no_fire": true,
	},
	{
		"id": "knife", "name": "Нож", "slot": 1, "dmg": 65.0, "rate": 0.45,
		"auto": false, "spread": 0.0, "pellets": 1, "kick": 0.02,
		"melee": true, "range": 2.6, "vm": "KitchenKnife",
	},
	{
		"id": "revolver", "name": "Револьвер", "slot": 2, "dmg": 30.0,
		"rate": 0.50, "auto": false, "spread": 0.0, "pellets": 1,
		"kick": 0.024, "vm": "Revolver", "mag": 6, "reserve": 54,
	},
	{
		"id": "pistol", "name": "Пистолет", "slot": 2, "dmg": 20.0,
		"rate": 0.22, "auto": false, "spread": 0.012, "pellets": 1,
		"kick": 0.014, "vm": "Pistol", "mag": 12, "reserve": 108,
	},
	{
		"id": "shotgun", "name": "Дробовик", "slot": 3, "dmg": 10.0,
		"rate": 1.0, "auto": false, "spread": 0.055, "pellets": 7,
		"kick": 0.03, "vm": "Shotgun", "mag": 6, "reserve": 42,
	},
	{
		"id": "rifle", "name": "Автомат", "slot": 3, "dmg": 8.0,
		"rate": 0.09, "auto": true, "spread": 0.012, "pellets": 1,
		"kick": 0.006, "vm": "AssaultRifle", "mag": 30, "reserve": 210,
	},
	{
		"id": "sniper", "name": "Снайперка", "slot": 3, "dmg": 95.0,
		"rate": 1.30, "auto": false, "spread": 0.0, "pellets": 1,
		"kick": 0.06, "zoom": 0.4, "vm": "AssaultRifle", "mag": 5, "reserve": 25,
	},
	{
		"id": "phone", "name": "Телефон", "slot": 4, "dmg": 0.0,
		"rate": 0.30, "auto": false, "spread": 0.0, "pellets": 1,
		"kick": 0.0, "no_fire": true, "phone": true, "vm": "Phone",
	},
	{
		"id": "beer", "name": "Пиво", "slot": 4, "dmg": 0.0,
		"rate": 0.40, "auto": false, "spread": 0.0, "pellets": 1,
		"kick": 0.0, "no_fire": true, "vm": "Bottle",
	},
	{
		"id": "rpg", "name": "РПГ", "slot": 3, "dmg": 0.0,
		"rate": 1.60, "auto": false, "spread": 0.0, "pellets": 1,
		"kick": 0.10, "vm": "RPG", "projectile": true, "blast": 130.0,
		"blast_radius": 6.5, "mag": 1, "reserve": 6,
	},
	{
		"id": "physgun", "name": "Физган", "slot": 1, "dmg": 0.0,
		"rate": 0.30, "auto": false, "spread": 0.0, "pellets": 1,
		"kick": 0.0, "no_fire": true, "physgun": true, "vm": "PhysGun",
	},
]

# Muzzle flash local offsets (camera space) used for the procedural fallback
# and for the light flash. Imported *_flash nodes are preferred when present.
const FLASH_OFFSETS := {
	"Pistol": Vector3(0.16, -0.12, -0.62),
	"Revolver": Vector3(0.16, -0.12, -0.62),
	"Shotgun": Vector3(0.13, -0.10, -0.72),
	"AssaultRifle": Vector3(0.13, -0.10, -0.72),
	"RPG": Vector3(0.14, -0.10, -0.78),
	"KitchenKnife": Vector3(0.15, -0.15, -0.55),
	"PhysGun": Vector3(0.12, -0.08, -0.55),
	"Phone": Vector3(0.0, 0.0, -0.3),
	"Bottle": Vector3(0.14, -0.15, -0.45),
}


static func count() -> int:
	return WEAPONS.size()


static func at(i: int) -> Dictionary:
	return WEAPONS[int(clamp(i, 0, WEAPONS.size() - 1))]


static func find(id: String) -> int:
	for i in range(WEAPONS.size()):
		if String(WEAPONS[i]["id"]) == id:
			return i
	return -1


static func slot_first(slot: int) -> int:
	for i in range(WEAPONS.size()):
		if int(WEAPONS[i].get("slot", 0)) == slot:
			return i
	return -1


static func slot_next(slot: int, current: int) -> int:
	var candidates: Array = []
	for i in range(WEAPONS.size()):
		if int(WEAPONS[i].get("slot", 0)) == slot:
			candidates.append(i)
	if candidates.empty():
		return -1
	for c in candidates:
		if int(c) > current:
			return int(c)
	return int(candidates[0])


static func display_name(i: int) -> String:
	return String(at(i).get("name", "?"))


static func vm_prefix(i: int) -> String:
	return String(at(i).get("vm", ""))


static func has_mag(i: int) -> bool:
	return at(i).has("mag")
