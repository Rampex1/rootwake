extends RefCounted
## Set-based discoveries and records make repeated finishes idempotent.
const Expedition = preload("res://scripts/expedition.gd")
const State = preload("res://scripts/game_state.gd")
const A = preload("res://scripts/awakening.gd")
const VERSION := 2
const BADGES := {
	"Across the Sea": "Complete an expedition of any length.",
	"Long Voyage": "Finish a Grand expedition.",
	"Unbroken": "At mastery 9 or above, win without evolving a power in Awakening.",
	"First Light": "Win your first island.",
	"Minimalist": "Win without awakening another power.",
	"Domino Effect": "Drive away three towns in a single action.",
	"Strong Roots": "Win with eight or more roots.",
	"Restorer": "Restore five hexes in one game.",
	"Clear Skies": "Win an Awakening game with weather disabled.",
	"High Ground": "Win at Awakening 5 or higher.",
	"Capital Fall": "Defeat the capital at Awakening 10.",
	"Three Voices": "Win with Moss, Tide and Cairn.",
	"Field Naturalist": "Discover all 25 standard relics.",
}
const CATEGORIES := ["Spirits", "Powers", "Evolutions", "Relics", "Factions", "Achievements"]
var journal := {}

func _init() -> void:
	_reset_journal()

func _reset_journal() -> void:
	journal.clear()
	for category in CATEGORIES:
		journal[category] = []

var records := {}
var writable := true

func load_file(path: String) -> void:
	records.clear()
	_reset_journal()
	writable = true
	if not FileAccess.file_exists(path):
		return
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	writable = false
	if not data is Dictionary or (data.get("version") != 1 and data.get("version") != VERSION) or not data.get("records") is Dictionary:
		return
	for row in data.records.values():
		if not row is Dictionary:
			return
		for key in ["turn", "scars", "seed"]:
			if not (row.get(key) is float or row.get(key) is int):
				return
			row[key] = int(row[key])
	if data.version == VERSION:
		if not data.get("journal") is Dictionary:
			return
		if not data.journal.has("Evolutions"):
			data.journal["Evolutions"] = []
		for category in CATEGORIES:
			var entries: Variant = data.journal.get(category)
			if not entries is Array or not entries.all(func(item): return item is String):
				return
		journal = data.journal
	records = data.records
	for key in records:
		_discover(journal, "Spirits", key.get_slice("/", 0))
	_record_badges(journal, records)
	writable = true

func unlocked(spirit: String) -> int:
	var n := 0
	while n < A.LEVELS.size() - 1 and records.has(spirit + "/" + str(n)):
		n += 1
	return n

## Each first win in Classic or a distinct Awakening level counts once.
## Derive mastery from records so existing wins count without a migration.
func mastery(spirit: String) -> int:
	var rank := 1 + int(records.has(spirit + "/classic"))
	for level in A.LEVELS.size():
		rank += int(records.has(spirit + "/" + str(level)))
	return mini(rank, 10)

func available(spirit: String) -> bool:
	return not A.EXTRA.has(spirit) or mastery(A.EXTRA[spirit].requires) >= 2

func key_for(s) -> String:
	if Expedition.active(s):
		return "%s/voyage/%s/%d" % [s.spirit, s.setup.voyage.length, s.setup.level]
	return s.spirit + "/" + ("classic" if s.setup.is_empty() else str(A.level(s)))

static func _discover(book: Dictionary, category: String, item: String) -> void:
	if not book[category].has(item):
		book[category].append(item)

static func _record_badges(book: Dictionary, bests: Dictionary) -> void:
	if not bests.is_empty():
		_discover(book, "Achievements", "First Light")
	var winners := {}
	for key in bests:
		winners[key.get_slice("/", 0)] = true
		var tier: String = key.get_slice("/", 1)
		if tier.to_int() >= 5:
			_discover(book, "Achievements", "High Ground")
		if tier == "10":
			_discover(book, "Achievements", "Capital Fall")
	if winners.has_all(["moss", "tide", "cairn"]):
		_discover(book, "Achievements", "Three Voices")

func _discoveries(s, bests: Dictionary) -> Dictionary:
	var book := journal.duplicate(true)
	_discover(book, "Spirits", s.spirit)
	for power in s.powers:
		_discover(book, "Powers", power)
	for path in s.stats.get("evolved", {}).values():
		_discover(book, "Evolutions", path)
	for title in s.setup.get("relics", []):
		_discover(book, "Relics", title)
	_discover(book, "Factions", s.setup.get("faction", "Homesteaders"))
	_record_badges(book, bests)
	var won: bool = s.result == State.Result.WIN
	var cleared := won and Expedition.final_island(s)
	var conditions := {
		"Across the Sea": cleared,
		"Long Voyage": cleared and s.setup.voyage.length == "Grand",
		"Unbroken": won and mastery(s.spirit) >= 9 and not s.setup.is_empty() and not s.stats.has("evolved"),
		"Minimalist": won and s.powers.size() == 2,
		"Domino Effect": s.stats.get("chain", 0) >= 3,
		"Strong Roots": won and s.roots.size() >= 8,
		"Restorer": s.stats.get("restored", 0) >= 5,
		"Clear Skies": won and not s.setup.is_empty() and not s.setup.forecast,
		"Field Naturalist": A.RELICS.keys().all(func(title): return title in book.Relics),
	}
	for title in conditions:
		if conditions[title]:
			_discover(book, "Achievements", title)
	return book

func finish(s, scars: int, path: String) -> String:
	if s.result == State.Result.NONE:
		return ""
	var previous_rank := mastery(s.spirit)
	var key := key_for(s)
	var old: Dictionary = records.get(key, {})
	var note := ""
	if not writable:
		return "Profile unreadable. Original file preserved."
	var next := records.duplicate(true)
	var turns: int = Expedition.total_turns(s) if Expedition.active(s) else s.turn
	var origin: int = s.setup.voyage.origin.to_int() if Expedition.active(s) else s.seed
	if s.result == State.Result.WIN and not Expedition.pending(s) and (old.is_empty() or turns < old.turn or (turns == old.turn and scars < old.scars)):
		next[key] = {"turn": turns, "scars": scars, "seed": origin}
	var book := _discoveries(s, next)
	var awards: Array = book.Achievements.filter(func(title): return title not in journal.Achievements)
	if next != records or book != journal:
		var file := FileAccess.open(path + ".tmp", FileAccess.WRITE)
		if file == null or not file.store_string(JSON.stringify({"version": VERSION, "records": next, "journal": book})):
			return "Could not write profile."
		file.close()
		if DirAccess.rename_absolute(ProjectSettings.globalize_path(path + ".tmp"), ProjectSettings.globalize_path(path)) != OK:
			return "Could not replace profile."
		journal = book
	if records != next:
		records = next
		note = "Personal best   ·   "
		if old.is_empty() and not Expedition.active(s) and not s.setup.is_empty() and A.level(s) < unlocked(s.spirit):
			note += "Awakening %d unlocked   ·   " % unlocked(s.spirit)
	if records.has(key) and not Expedition.pending(s):
		var best: Dictionary = records[key]
		note += "Best finish   ·   Turn %d   /   %d scars   /   Seed %d" % [best.turn, best.scars, best.seed]
	if not awards.is_empty():
		note += "\nUnlocked   ·   " + "   /   ".join(awards)
	var rank := mastery(s.spirit)
	if previous_rank == 1 and rank > 1:
		for id in A.EXTRA:
			if A.EXTRA[id].requires == s.spirit:
				note += "\nNew spirit in Awakening   ·   " + id.capitalize()
	if previous_rank < 5 and rank >= 5:
		note += "\nNew starting powers   ·   " + " + ".join(A.LOADOUTS[s.spirit]).capitalize()
	if previous_rank < 8 and rank >= 8:
		note += "\nNew passive   ·   " + A.PASSIVES[s.spirit][0]
	var progress := "Mastery advanced to %d / 10" if rank > previous_rank else "Mastery %d / 10"
	return (progress % rank) + ("\n" + note if not note.is_empty() else "")
