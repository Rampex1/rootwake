extends RefCounted
## Island variants. Empty setup always means the original Classic rules.
const RELICS := {
	"Eternal Mist": "Mist also cancels the next turn's intent.",
	"Earth's Wrath": "Each departure hits the oldest town within 3 hexes for 2.",
	"Stormcaller": "Play three elements in a turn to hit all towns for 1, once.",
	"Eclipse": "First power deals double direct damage. Gather grants 1 less.",
	"High Tide": "Flood restores 2 energy if it ruins at least two improvements.",
	"Rainstone": "Restore a scar for +1 energy once per turn.",
	"Endless Current": "First water power each turn costs 1 less.",
	"Fractured Heart": "Tremor hits other towns within 3 hexes for 1.",
	"World Tree": "All powers gain 1 reach.",
	"Sleeping Seed": "Every third Spread leaves growth available.",
	"Fungal Network": "Every third restored hex gains a root.",
	"Living Bark": "Forests next to roots resist clearing.",
	"Long Winter": "Thickets last one extra turn.",
	"Amber": "Start with 2 extra energy.",
	"Wind Seed": "Spread reaches one hex farther.",
	"Lantern": "Awaken grants 1 extra energy.",
	"Sunstone": "Gather grants 1 extra energy.",
	"Echo Shell": "Second cast of each power costs 1 less.",
	"Morning Dew": "Spread grants 1 energy.",
	"Deep Current": "Undertow reduces arrival resolve by 1 more.",
	"Fault Line": "Rockslide deals 1 extra damage.",
	"Sea Glass": "Flood gains 2 reach.",
	"Soft Rain": "Mist grants 1 energy on its first cast each turn.",
	"Wild Honey": "Gain 1 energy when a town leaves.",
	"Night Bloom": "Gain 1 extra income on even turns.",
}
const FACTIONS := {
	"Homesteaders": "Farm twice, then clear forests.",
	"Timber Company": "Clear forests before farming.",
	"Iron Guild": "First hit on each town loses 1 damage.",
	"Mariners": "Two arrivals in the first wave.",
	"Prospectors": "Prefer hills. Hill farms scar a turn sooner.",
	"Crown": "The first town has +2 resolve.",
	"Pilgrims": "Powers targeting towns lose 1 reach.",
}
const WEATHER := {
	"Rain": "Water powers cost 1 less.",
	"Drought": "Farms scar one turn sooner.",
	"Bloom": "Spread reaches one hex farther.",
	"Quake": "Tremor deals 1 extra damage.",
}
const LEVELS := [
	"Standard waves.",
	"Settlers arrive with +1 resolve.",
	"Farms scar one turn sooner.",
	"Extra arrival on turn 6. Gain 1 energy on turns 3, 6 and 9.",
	"Start with 1 less energy.",
	"First hit on each town loses 1 damage.",
	"Each scar can spread to two neighbors.",
	"Towns coordinate to avoid duplicate targets.",
	"Farms shield the first hit each turn after fortification.",
	"Waves arrive on turns 1, 2, 4, 6 and 7.",
	"Final capital gains 2 resolve and heals twice as fast.",
]

# Additional spirits share the existing power art. They are selected in
# Awakening, leaving the Classic roster and its seeded drafts unchanged.
const EXTRA := {
	"ember": {"requires": "cairn", "start": ["tremor", "overgrow"], "trait": "Kindling",
		"text": "Gather burns an adjacent wild forest for 2 extra energy."},
	"gale": {"requires": "tide", "start": ["mist", "undertow"], "trait": "Crosswind",
		"text": "Undertow redirects its landing closer to your roots."},
	"mycelia": {"requires": "moss", "start": ["thicket", "rockslide"], "trait": "Shared soil",
		"text": "Spread beside two roots to gain 2 energy."},
}
# A rank-six heirloom occupies the second relic slot. It discounts the
# first use of the signature power each turn, independent of a draft.
const HEIRLOOMS := {
	"moss": ["Acorn of Spring", "overgrow"],
	"tide": ["Conch of Return", "undertow"],
	"cairn": ["Basalt Bell", "rockslide"],
	"ember": ["Cinder Pearl", "overgrow"],
	"gale": ["Feather of Passage", "undertow"],
	"mycelia": ["Spore Crown", "thicket"],
}
const FOCUS := {"moss":"flood", "tide":"mist", "cairn":"overgrow", "ember":"thicket", "gale":"flood", "mycelia":"undertow"}
const FRAMES := {"Original":1, "Verdant":4, "Moonlit":7, "Ascended":10}
const LORE := {
	"moss":"The first garden began in a footprint. Moss still remembers its shape.",
	"tide":"Before the shores had names, Tide counted each river by its voice.",
	"cairn":"The oldest hill is a promise Cairn made to the sea.",
	"ember":"After the lightning passed, a seed opened in the cooling ash.",
	"gale":"The birds learned the safe way home by following Gale through the fog.",
	"mycelia":"Two trees, a valley apart, dreamed the same dream beneath the soil.",
}

static func heirloom_catalog() -> Dictionary:
	var out := {}
	for spirit in HEIRLOOMS:
		var pair: Array = HEIRLOOMS[spirit]
		out[pair[0]] = "%s rank 6 · First %s each turn costs 1 less." % [spirit.capitalize(), pair[1].capitalize()]
	return out

const LOADOUTS := {
	"moss": ["overgrow", "mist"], "tide": ["undertow", "rockslide"],
	"cairn": ["rockslide", "thicket"], "ember": ["flood", "overgrow"],
	"gale": ["undertow", "thicket"], "mycelia": ["mist", "overgrow"],
}
const PASSIVES := {
	"moss": ["Renewal", "First restoration each turn grants 1 energy."],
	"tide": ["Shoreline", "Powers reach coastal hexes up to 4 away."],
	"cairn": ["Ridgeline", "Powers gain 2 reach on hills."],
	"ember": ["Cinders", "Gain 1 energy per scar restored."],
	"gale": ["Tailwind", "Spread reaches one hex farther."],
	"mycelia": ["Colony", "Gain 1 extra income per four roots."],
}

static func passive(s) -> String:
	return PASSIVES[s.spirit][0] if s.setup.get("alternate", false) else s.spirit

static func valid(config: Dictionary, spirit := "") -> bool:
	if config.is_empty():
		return true
	var level: Variant = config.get("level")
	var items: Variant = config.get("relics")
	var extra := 0
	var rewards := 0
	if config.has("voyage"):
		if config.get("balance") != 2 or not config.voyage is Dictionary or not config.voyage.get("route") is Array:
			return false
		extra += 1
		rewards = config.voyage.route.size()
		if not items is Array or items.size() != rewards + 2:
			return false
		for prize in items.slice(2):
			if not RELICS.has(prize) or items.count(prize) != 1:
				return false
	if config.has("frame"):
		if not FRAMES.has(config.frame) or config.get("balance") != 2:
			return false
		extra += 1
	for key in ["loadout", "alternate", "focus"]:
		if config.has(key):
			if config.get("balance") != 2 or not config[key] is bool:
				return false
			extra += 1
	var format_ok: bool = (config.size() == 4 and not config.has("balance")) or (config.size() == 5 + extra and config.get("balance") == 2)
	return format_ok and level is int and level >= 0 and level < LEVELS.size() \
		and FACTIONS.has(config.get("faction")) and config.get("forecast") is bool \
		and items is Array and items.size() == 2 + rewards and items[0] != items[1] \
		and RELICS.has(items[0]) and (RELICS.has(items[1]) or (config.get("balance") == 2 and HEIRLOOMS.has(spirit) and items[1] == HEIRLOOMS[spirit][0]))

# Unmarked configurations belong to the original Awakening saves.
static func revised(s) -> bool:
	return s.setup.get("balance") == 2

const ELEMENTS := {
	"stone": ["tremor", "rockslide", "quake"],
	"water": ["flood", "undertow", "squall", "wellspring"],
	"bloom": ["overgrow", "thicket", "regrow", "windseed"],
	"mist": ["mist", "wisp", "dread"],
}

static func weather(seed_value: int, turn: int) -> String:
	return WEATHER.keys()[posmod(hash([seed_value, "weather", turn]), WEATHER.size())]

static func forecast(seed_value: int) -> String:
	var parts := []
	for turn in [3, 6, 9, 12]:
		parts.append("%d %s" % [turn, weather(seed_value, turn)])
	return "   ·   ".join(parts)

static func active(s, name: String) -> bool:
	return s.setup.get("forecast", false) and s.turn % 3 == 0 and weather(s.seed, s.turn) == name

static func faction(s, name: String) -> bool:
	return not s.setup.is_empty() and s.setup.faction == name

static func level(s) -> int:
	return s.setup.get("level", 0)

static func has(s, name: String) -> bool:
	return not s.setup.is_empty() and name in s.setup.relics

static func waves(s, base: Array) -> Array:
	if level(s) < 3 and not faction(s, "Mariners"):
		return base
	var schedule := base.duplicate(true)
	if level(s) >= 3:
		schedule.insert(3, [6, 1])
	if level(s) >= 9:
		schedule = [[1,1], [2,1], [4,1], [6,1], [7,1]]
	if faction(s, "Mariners"):
		schedule[0][1] += 1
	return schedule

static func bonus(s, key: String, amount := 1) -> void:
	s.stats[key] = s.stats.get(key, 0) + amount

static func energy(s, amount: int) -> void:
	s.energy += amount
	bonus(s, "energy", amount)

static func discount(s, id: String) -> int:
	if s.setup.is_empty():
		return 0
	var water: Array = ELEMENTS.water if revised(s) else ["flood", "undertow"]
	var heirloom: Array = HEIRLOOMS[s.spirit]
	var n := int(has(s, heirloom[0]) and id == heirloom[1] and not id in s.used)
	n += int(has(s, "Echo Shell") and s.used.count(id) == 1)
	if id in water:
		n += int(active(s, "Rain"))
		n += int(has(s, "Endless Current") and not s.used.any(func(power): return power in water))
	return n

static func reach(s, id: String, base: int) -> int:
	return base + int(has(s, "World Tree")) + 2 * int(id == "flood" and has(s, "Sea Glass"))

static func armor(s, town: Dictionary, farmed: bool) -> int:
	if (level(s) >= 5 or faction(s, "Iron Guild")) and not town.get("struck", false):
		return 1
	return int(level(s) >= 8 and farmed and (not revised(s) or town.get("last_hit") != s.turn))

static func summary(s) -> String:
	if s.setup.is_empty():
		return "Classic"
	var parts := ["Awakening %d · %s" % [level(s), s.setup.faction], " + ".join(s.setup.relics)]
	if s.setup.get("focus", false):
		parts.append("First draft · " + FOCUS[s.spirit].capitalize())
	if s.setup.get("loadout", false):
		parts.append("Starting pair · " + " + ".join(LOADOUTS[s.spirit]).capitalize())
	if s.setup.get("alternate", false):
		parts.append(passive(s))
	return "\n".join(parts)

static func storm(s) -> bool:
	if not has(s, "Stormcaller") or s.stats.get("storm_turn") == s.turn:
		return false
	var elements := {}
	for element in ELEMENTS:
		for id in ELEMENTS[element]:
			if id in s.used:
				elements[element] = true
				break
	if elements.size() < 3:
		return false
	s.stats.storm_turn = s.turn
	return true

# Two permanent choices for this island. Unspent selections carry forward.
const PATHS := {
	"tremor": {"Seismic Wave": "Hit other towns within 3 hexes for 1.", "Deep Fracture": "Deal 1 more direct damage."},
	"overgrow": {"Wild Bloom": "Restore all neighboring scars.", "Rebirth": "Grow a root on the restored hex."},
	"flood": {"Tsunami": "Destroy improvements up to 2 hexes away.", "Deluge": "Repeat casts cost 2 less."},
	"mist": {"Moonveil": "Suppress the next two turns of intent too.", "Rolling Fog": "Also cancel other towns’ plans within 3 hexes."},
	"thicket": {"Ironwood": "Protect the target for two more turns.", "Creeping Vines": "Also protect adjacent wild soil."},
	"undertow": {"Riptide": "Reduce arrival resolve by 1 more.", "Backwash": "Gain 2 energy after weakening a landing."},
	"rockslide": {"Avalanche": "Ruin improvements up to 2 hexes away.", "Landslide": "Block work on nearby wild soil for two turns."},
}

static func evolution(s, id: String) -> String:
	return s.stats.get("evolved", {}).get(id, "")

static func remaining(s) -> int:
	if not revised(s):
		return 0
	var inherited: int = s.setup.voyage.paths.size() if s.setup.has("voyage") else 0
	var shrine := int(s.setup.has("voyage") and s.setup.voyage.get("blessing") == "listen")
	return inherited + shrine + int(s.turn >= 4) + int(s.turn >= 8) - s.stats.get("evolved", {}).size()

static func eligible(s) -> Array:
	if remaining(s) <= 0:
		return []
	return s.powers.filter(func(id): return PATHS.has(id) and evolution(s, id).is_empty())
