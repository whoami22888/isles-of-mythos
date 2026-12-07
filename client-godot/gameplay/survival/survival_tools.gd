extends RefCounted
## Tool tiers for hold-to-harvest (Palmon-style: better tool = fewer hits and
## more yield; some nodes need a minimum tier). Presentation/feel numbers only;
## when a server session is live the server's gather result is authoritative.

const KENNEY := "res://assets/rebuild/kenney_survival/"

## kind: which node families the tool works ("axe" -> trees, "pick" -> rocks).
const TOOLS := {
	"hands": {"label": "Bare hands", "kind": "any", "tier": 0, "power": 1.0, "speed": 0.8, "yield": 1.0, "model": ""},
	"driftwood_hatchet": {"label": "Driftwood Hatchet", "kind": "axe", "tier": 1, "power": 2.0, "speed": 1.0, "yield": 1.0, "model": KENNEY + "tool-axe.glb"},
	"iron_axe": {"label": "Iron Axe", "kind": "axe", "tier": 2, "power": 3.5, "speed": 1.25, "yield": 1.5, "model": KENNEY + "tool-axe-upgraded.glb"},
	"stone_pick": {"label": "Stone Pickaxe", "kind": "pick", "tier": 1, "power": 2.0, "speed": 1.0, "yield": 1.0, "model": KENNEY + "tool-pickaxe.glb"},
	"iron_pick": {"label": "Iron Pickaxe", "kind": "pick", "tier": 2, "power": 3.5, "speed": 1.25, "yield": 1.5, "model": KENNEY + "tool-pickaxe-upgraded.glb"},
}

## Node family -> tool kind that works it.
const FAMILY_TOOL := {"tree": "axe", "palm": "axe", "rock": "pick", "ore": "pick", "bush": "any"}

## Best owned tool for a node family. Hands work only tier-0 nodes.
static func best_tool(owned: Array, family: String) -> String:
	var wanted: String = FAMILY_TOOL.get(family, "any")
	var best := "hands"
	var best_tier := 0
	for id in owned:
		var tool: Dictionary = TOOLS.get(id, {})
		if tool.is_empty():
			continue
		if tool["kind"] != wanted and tool["kind"] != "any":
			continue
		if int(tool["tier"]) > best_tier:
			best = id
			best_tier = int(tool["tier"])
	return best

static func tool(id: String) -> Dictionary:
	return TOOLS.get(id, TOOLS["hands"])

## Seconds per swing for a tool (wind-up + impact + recover).
static func swing_seconds(id: String) -> float:
	return 0.62 / float(tool(id)["speed"])
