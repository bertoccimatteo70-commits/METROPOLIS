class_name BuildingCatalog
extends RefCounted
## Static building definitions. No scene nodes and no generated meshes live
## here, so placement, saving and rendering all read the same data.
##
## Every type has its own footprint, height, cost, palette and architectural
## style. The geometry generator branches on "style"; the numbers below are
## real dimensions in metres.

enum Category { RESIDENTIAL, COMMERCIAL, INDUSTRIAL, PUBLIC }

const CATEGORY_NAMES := ["RESIDENTIAL", "COMMERCIAL", "INDUSTRIAL", "PUBLIC"]
const CATEGORY_SHORT := ["RES", "COM", "IND", "PUB"]

const DEFINITIONS := [
	{
		"id": "cottage", "name": "Cottage", "category": Category.RESIDENTIAL,
		"width": 8.0, "depth": 7.0, "height": 3.4, "floors": 1, "cost": 3200,
		"style": "cottage", "wall": "e6d3a7", "trim": "8a6748",
		"roof": "b0503a", "glass": "a8ced6",
	},
	{
		"id": "townhouse", "name": "Townhouse", "category": Category.RESIDENTIAL,
		"width": 6.0, "depth": 9.0, "height": 9.8, "floors": 3, "cost": 7600,
		"style": "townhouse", "wall": "a65f48", "trim": "e3d3b8",
		"roof": "5b4a42", "glass": "9fc1cf",
	},
	{
		"id": "apartment", "name": "Apartment Block", "category": Category.RESIDENTIAL,
		"width": 12.0, "depth": 10.0, "height": 15.5, "floors": 5, "cost": 19000,
		"style": "apartment", "wall": "c9c4b6", "trim": "5f6e74",
		"roof": "4b5a60", "glass": "86b4c4",
	},
	{
		"id": "shop", "name": "Corner Shop", "category": Category.COMMERCIAL,
		"width": 9.0, "depth": 8.0, "height": 4.2, "floors": 1, "cost": 6200,
		"style": "shop", "wall": "e6c07a", "trim": "2f4954",
		"roof": "3c5058", "glass": "8fc6d8",
	},
	{
		"id": "office", "name": "Office Tower", "category": Category.COMMERCIAL,
		"width": 11.0, "depth": 11.0, "height": 27.0, "floors": 8, "cost": 34000,
		"style": "office", "wall": "5f7a86", "trim": "b7c7cc",
		"roof": "3f545c", "glass": "7fb6c9",
	},
	{
		"id": "retail", "name": "Retail Hall", "category": Category.COMMERCIAL,
		"width": 14.0, "depth": 10.0, "height": 8.5, "floors": 2, "cost": 14500,
		"style": "retail", "wall": "d8d2c4", "trim": "6b7a80",
		"roof": "556b72", "glass": "8fc3d2",
	},
	{
		"id": "factory", "name": "Factory", "category": Category.INDUSTRIAL,
		"width": 16.0, "depth": 12.0, "height": 7.5, "floors": 1, "cost": 22000,
		"style": "factory", "wall": "9a6b52", "trim": "53443a",
		"roof": "5c665f", "glass": "a9c6c4",
	},
	{
		"id": "warehouse", "name": "Warehouse", "category": Category.INDUSTRIAL,
		"width": 18.0, "depth": 12.0, "height": 8.0, "floors": 1, "cost": 18500,
		"style": "warehouse", "wall": "b3b8b0", "trim": "5e6a68",
		"roof": "788583", "glass": "9fb7bc",
	},
	{
		"id": "workshop", "name": "Workshop", "category": Category.INDUSTRIAL,
		"width": 10.0, "depth": 8.0, "height": 5.5, "floors": 1, "cost": 9500,
		"style": "workshop", "wall": "c2a878", "trim": "5b5f58",
		"roof": "6a726c", "glass": "a4bcc0",
	},
	{
		"id": "school", "name": "School", "category": Category.PUBLIC,
		"width": 20.0, "depth": 12.0, "height": 7.5, "floors": 2, "cost": 26000,
		"style": "school", "wall": "d8b98a", "trim": "7a5d43",
		"roof": "8a4f3e", "glass": "90bdd0",
	},
	{
		"id": "hospital", "name": "Hospital", "category": Category.PUBLIC,
		"width": 14.0, "depth": 14.0, "height": 18.0, "floors": 5, "cost": 38000,
		"style": "hospital", "wall": "e8e6df", "trim": "8b9aa0",
		"roof": "7c8a90", "glass": "9ec8d6",
	},
	{
		"id": "townhall", "name": "Town Hall", "category": Category.PUBLIC,
		"width": 12.0, "depth": 10.0, "height": 10.5, "floors": 3, "cost": 24000,
		"style": "townhall", "wall": "e3d8c0", "trim": "7f6a4f",
		"roof": "5a5f63", "glass": "93b9c6",
	},
]


static func all() -> Array:
	return DEFINITIONS


static func count() -> int:
	return DEFINITIONS.size()


static func get_definition(type_id: String) -> Dictionary:
	for definition in DEFINITIONS:
		if String(definition["id"]) == type_id:
			return definition
	return {}


static func has_type(type_id: String) -> bool:
	return not get_definition(type_id).is_empty()


static func category_name(category: int) -> String:
	return CATEGORY_NAMES[clampi(category, 0, CATEGORY_NAMES.size() - 1)]


static func category_short(category: int) -> String:
	return CATEGORY_SHORT[clampi(category, 0, CATEGORY_SHORT.size() - 1)]


static func for_category(category: int) -> Array:
	var result: Array = []
	for definition in DEFINITIONS:
		if int(definition["category"]) == category:
			result.append(definition)
	return result


static func first_for_category(category: int) -> Dictionary:
	for definition in DEFINITIONS:
		if int(definition["category"]) == category:
			return definition
	return {}


static func type_ids() -> Array:
	var result: Array = []
	for definition in DEFINITIONS:
		result.append(String(definition["id"]))
	return result


static func footprint(definition: Dictionary) -> Vector2:
	if definition.is_empty():
		return Vector2.ZERO
	return Vector2(float(definition["width"]), float(definition["depth"]))


static func wall_color(definition: Dictionary) -> Color:
	return Color(String(definition.get("wall", "cccccc")))


static func trim_color(definition: Dictionary) -> Color:
	return Color(String(definition.get("trim", "666666")))


static func roof_color(definition: Dictionary) -> Color:
	return Color(String(definition.get("roof", "555555")))


static func glass_color(definition: Dictionary) -> Color:
	return Color(String(definition.get("glass", "88aabb")))
