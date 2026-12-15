extends RefCounted
## A route choice selects both the next island and its reward. There is no
## partly claimed reward state. A win waiting for a route is itself savable.
const A = preload("res://scripts/awakening.gd")
const State = preload("res://scripts/game_state.gd")
const LENGTHS := {"Short":3, "Standard":5, "Grand":8}
const NAMES := ["Whispering Coast", "Glasswater", "The Red Cliffs", "Willow Reach", "The Broken Coast", "Singing Marsh", "Cloud Basin"]

const BIOMES := {
	"Temperate Forest": "Standard island rules.",
	"Volcanic Island": "Every fourth turn, eruptions cost each town 1 resolve.",
	"Frozen Archipelago": "Towns cannot recover on even turns.",
	"Tropical Jungle": "A scar heals at the start of each new turn.",
	"Desert": "Scars can spread to three neighbors.",
	"Mangrove Coast": "Powers gain 1 reach at the coast.",
	"Ancient Highlands": "Stone powers gain 1 reach.",
	"Corrupted Island": "Begin with three scars.",
	"Sacred Island": "Gain 1 energy when a town leaves.",
}
const EVENTS := {
	"The Dying Grove": {"preserve":"Start with an extra root.", "consume":"Start with 4 extra energy and 2 scars."},
	"The Lost Spring": {"shelter":"Start with 2 extra energy.", "channel":"Gain 1 energy on turns 3, 6 and 9."},
	"Stone Circle": {"listen":"Start with an evolution choice.", "scatter":"The first arriving town loses 2 resolve."},
}

static func biome_for(seed_value: int) -> String:
	return BIOMES.keys()[posmod(hash([seed_value, "biome"]), BIOMES.size())]

static func biome(s) -> String:
	return biome_for(s.seed) if active(s) and stage(s) > 1 else "Temperate Forest"

static func event_for(seed_value: int) -> String:
	return EVENTS.keys()[posmod(hash([seed_value, "encounter"]), EVENTS.size())]

static func blessing(s) -> String:
	return s.setup.voyage.get("blessing", "") if active(s) else ""

static func first(length: String, seed_value: int, faction: String) -> Dictionary:
	return {"length":length, "origin":str(seed_value), "first_side":faction, "route":[], "powers":[], "paths":{}, "turns":[]}

static func active(s) -> bool:
	return s.setup.has("voyage")

static func stage(s) -> int:
	return s.setup.voyage.route.size() + 1

static func final_island(s) -> bool:
	return active(s) and stage(s) == LENGTHS[s.setup.voyage.length]

static func pending(s) -> bool:
	return active(s) and s.result == State.Result.WIN and not final_island(s)

static func shielded(s, town: Dictionary, wave_count: int) -> bool:
	return town.get("citadel", false) and (s.next_wave < wave_count or s.towns.any(func(t): return t.alive and t.id != town.id))

static func title(s) -> String:
	var v: Dictionary = s.setup.voyage
	var name: String = "The Iron Capital" if final_island(s) else NAMES[stage(s) - 1]
	return "%s   ·   %d / %d" % [name, stage(s), LENGTHS[v.length]]

static func total_turns(s) -> int:
	var count: int = s.turn
	for t in s.setup.voyage.turns:
		count += int(t)
	return count

static func valid(v: Variant, pool: Dictionary) -> bool:
	if not v is Dictionary or v.size() != (8 if v.has("blessing") else 7) or not LENGTHS.has(v.get("length")):
		return false
	if not v.get("origin") is String or not v.origin.is_valid_int() or not A.FACTIONS.has(v.get("first_side")):
		return false
	if not v.get("route") is Array or not v.get("turns") is Array or v.turns.size() != v.route.size() or v.route.size() >= LENGTHS[v.length]:
		return false
	for route in v.route:
		if route not in ["grove","ridge"]:
			return false
	for turn in v.turns:
		if not turn is String or not turn.is_valid_int() or int(turn) < 1 or int(turn) > 12:
			return false
	if not v.get("powers") is Array or not v.get("paths") is Dictionary:
		return false
	if v.route.is_empty():
		return not v.has("blessing") and v.powers.is_empty() and v.paths.is_empty()
	if not v.get("blessing") is String or not EVENTS.values().any(func(event): return event.has(v.blessing)):
		return false
	# Stage 1 grants up to 2 evolutions; each later stage adds up to 2 plus 1 from Stone Circle ("listen").
	if v.powers.size() < 2 or v.powers.size() > pool.size() or v.paths.size() > 3 * v.route.size() - 1:
		return false
	for power in v.powers:
		if not pool.has(power) or v.powers.count(power) != 1:
			return false
	for power in v.paths:
		if power not in v.powers or not A.PATHS.get(power, {}).has(v.paths[power]):
			return false
	return true

static func choices(s) -> Array:
	if not pending(s):
		return []
	var options := []
	var boss: bool = stage(s) + 1 == LENGTHS[s.setup.voyage.length]
	var available := A.RELICS.keys().filter(func(item): return item not in s.setup.relics)
	for branch in ["grove", "ridge"]:
		var next_seed := posmod(hash([s.seed, stage(s), branch, "route"]), 99999) + 1
		var prize: String = available.pop_at(posmod(hash([next_seed, "reward"]), available.size()))
		var sides := ["Timber Company", "Iron Guild", "Prospectors", "Pilgrims", "Homesteaders", "Mariners"]
		var side: String = sides[posmod((stage(s) - 1) * 2 + options.size(), sides.size())]
		if boss:
			side = "Crown" if branch == "grove" else "Mariners"
		var label := "Sacred grove" if branch == "grove" else "High ridge"
		options.append({"branch":branch, "seed":next_seed, "prize":prize, "side":side, "label":label, "biome":biome_for(next_seed), "event":event_for(next_seed)})
	return options

static func advance(s, branch: String, decision := "") -> Dictionary:
	for option in choices(s):
		if option.branch != branch:
			continue
		var event: Dictionary = EVENTS[option.event]
		if decision.is_empty():
			decision = event.keys()[0]
		if not event.has(decision):
			return {}
		var config: Dictionary = s.setup.duplicate(true)
		var v: Dictionary = config.voyage
		v["blessing"] = decision
		v.route.append(branch)
		v.turns.append(str(s.turn))
		v.powers = Array(s.powers)
		v.paths = s.stats.get("evolved", {}).duplicate(true)
		config.relics.append(option.prize)
		config.faction = option.side
		return {"seed":option.seed, "setup":config}
	return {}

static func restart(s) -> Dictionary:
	var config: Dictionary = s.setup.duplicate(true)
	var v: Dictionary = config.voyage
	config.relics = config.relics.slice(0, 2)
	config.faction = v.first_side
	config.voyage = first(v.length, v.origin.to_int(), v.first_side)
	return {"seed":v.origin.to_int(), "setup":config}
