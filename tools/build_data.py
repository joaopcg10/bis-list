"""Build the addon's Lua data from the raw Wowhead export and the wowsrc loot tables.

Inputs:
  tools/raw/wowhead-bis-raw.json   (browser export, see wowhead_export.js / README)
  tools/raw/loot.json              (tools/fetch_loot.py)
  tools/raw/wowhead-enchants-consumables-raw.json   (enchant and consumable guides, see build_extras.py)
Output:
  BisList/Data/BisLists.lua
"""
import collections
import datetime
import json
import pathlib
import re

from build_extras import load_extras

ROOT = pathlib.Path(__file__).parent
OUT = ROOT.parent / "BisList" / "Data" / "BisLists.lua"

CLASS_TOKEN = {
    "druid": "DRUID", "hunter": "HUNTER", "mage": "MAGE", "paladin": "PALADIN", "priest": "PRIEST",
    "rogue": "ROGUE", "shaman": "SHAMAN", "warlock": "WARLOCK", "warrior": "WARRIOR",
}

# (regex on the slot heading, key, label, how many of this slot can be equipped). First match wins.
SLOT_RULES = [
    (r"head", "HEAD", "Head", 1),
    (r"neck", "NECK", "Neck", 1),
    (r"shoulder", "SHOULDER", "Shoulders", 1),
    (r"back|cloak", "BACK", "Back", 1),
    (r"chest", "CHEST", "Chest", 1),
    (r"wrist|bracer", "WRIST", "Wrist", 1),
    (r"hand armor|gloves|^hands?$", "HANDS", "Hands", 1),
    (r"waist|belt", "WAIST", "Waist", 1),
    (r"leg", "LEGS", "Legs", 1),
    (r"feet|boots", "FEET", "Feet", 1),
    (r"ring", "RING", "Rings", 2),
    (r"trinket", "TRINKET", "Trinkets", 2),
    (r"non-dagger main-hand", "MAINHAND_NONDAGGER", "Main Hand (non-dagger)", 1),
    (r"dagger main-hand", "MAINHAND_DAGGER", "Main Hand (dagger)", 1),
    (r"main-hand", "MAINHAND", "Main Hand", 1),
    (r"two-handed", "TWOHAND", "Two-Hand", 1),
    (r"one-handed", "ONEHAND", "One-Hand", 1),
    (r"shield", "SHIELD", "Shield", 1),
    (r"off-?hand", "OFFHAND", "Off Hand", 1),
    (r"wand", "WAND", "Wand", 1),
    (r"ranged", "RANGED", "Ranged", 1),
    (r"idol|libram|relic|totem", "RELIC", "Relic", 1),
    (r"weapon", "WEAPON", "Weapons", 1),
]

# Wowhead zone ids that are instances (dungeons). Zone name -> canonical instance name.
INSTANCE_ZONES = {
    1583: "Blackrock Spire", 2017: "Stratholme", 2057: "Scholomance", 2557: "Dire Maul",
    1584: "Blackrock Depths", 16554: "Blackmaw Hold", 2100: "Maraudon", 16667: "The Shaper's Terrace",
    1176: "Zul'Farrak", 16620: "Alcaz Prison", 1477: "The Temple of Atal'Hakkar", 721: "Gnomeregan",
    722: "Razorfen Downs", 796: "Scarlet Monastery", 16842: "Krol'dok Stronghold", 16550: "The Drowned City",
}
PVP_ZONES = {2597, 3358, 3277}

# Text aliases for instances, used when a source cell has no zone link.
INSTANCE_ALIASES = [
    (r"\bUBRS\b|upper blackrock spire", "Upper Blackrock Spire"),
    (r"\bLBRS\b|lower blackrock spire", "Lower Blackrock Spire"),
    (r"blackrock spire", "Blackrock Spire"),
    (r"blackrock depths|\bBRD\b", "Blackrock Depths"),
    (r"dire maul north|tribute", "Dire Maul North"),
    (r"dire maul east", "Dire Maul East"),
    (r"dire maul west", "Dire Maul West"),
    (r"dire maul", "Dire Maul"),
    (r"strat(holme)?\s*:?\s*(live|living)|sothos|jarien", "Stratholme Living"),
    (r"strat(holme)?\s*:?\s*(ud|undead)", "Stratholme Undead"),
    (r"stratholme", "Stratholme"),
    (r"scholomance", "Scholomance"),
    (r"blackmaw hold", "Blackmaw Hold"),
    (r"shaper's terrace", "The Shaper's Terrace"),
    (r"alcaz prison", "Alcaz Prison"),
    (r"maraudon", "Maraudon"),
    (r"sunken temple|atal'hakkar", "The Temple of Atal'Hakkar"),
    (r"zul'farrak", "Zul'Farrak"),
    (r"drowned city", "The Drowned City"),
    (r"krol'dok", "Krol'dok Stronghold"),
]

DIRE_MAUL_WINGS = {
    "East": ["Pusillin", "Zevrim Thornhoof", "Hydrospawn", "Lethtendris", "Alzzin the Wildshaper", "Isalien", "Pimgib"],
    "West": ["Tendris Warpwood", "Illyanna Ravenoak", "Magister Kalendris", "Tsu'zee", "Immol'thar",
             "Prince Tortheldrin", "Lord Hel'nurath"],
    "North": ["Guard Mol'dar", "Stomper Kreeg", "Guard Fengus", "Guard Slip'kik", "Captain Kromcrush",
              "Cho'Rush the Observer", "King Gordok", "Knot Thimblejack", "Tribute"],
}

STRATHOLME_WINGS = {
    "Living": ["Skul", "Hearthsinger Forresten", "The Unforgiven", "Timmy the Cruel", "Postmaster Malown",
               "Fras Siabi", "Cannon Master Willey", "Archivist Galford", "Balnazzar", "Grand Crusader Dathrohan",
               "Malor the Zealous", "Crimson Hammersmith", "Crimson Battle Mage", "Ezra Grimm", "Sothos", "Jarien",
               "Sothos and Jarien"],
    "Undead": ["Stonespine", "Magistrate Barthilas", "Nerub'enkan", "Baroness Anastari", "Maleki the Pallid",
               "Ramstein the Gorger", "Baron Rivendare", "Black Guard Swordsmith", "Balzaphon"],
}
# Quests that are finished in one particular wing.
QUEST_WINGS = {"The Active Agent": "Stratholme Undead", "Aurius' Reckoning": "Stratholme Undead"}

# Dungeon quests that Wowhead guides link without naming the dungeon (Classic quests).
DUNGEON_QUESTS = {
    "For The Horde!": "Upper Blackrock Spire",
    "General Drakkisath's Demise": "Upper Blackrock Spire",
    "Warlord's Command": "Lower Blackrock Spire",
    "Maxwell's Mission": "Lower Blackrock Spire",
    "The Princess's Surprise": "Blackrock Depths",
    "The Princess Saved?": "Blackrock Depths",
    "A Taste of Flame": "Blackrock Depths",
    "The Love Potion": "Blackrock Depths",
    "The Active Agent": "Stratholme Undead",
    "Aurius' Reckoning": "Stratholme Undead",
    "Kirtonos the Herald": "Scholomance",
    "The Darkreaver Menace": "Scholomance",
    "Voodoo Feathers": "The Temple of Atal'Hakkar",
    "Da Voodoo": "The Temple of Atal'Hakkar",
    "Trolls of a Feather": "The Temple of Atal'Hakkar",
    "Lethtendris's Web": "Dire Maul East",
    "Unfinished Gordok Business": "Dire Maul North",
    "The Arcanist's Cookbook": "Dire Maul",
    "Harnessing Shadows": "Dire Maul",
    "Necklace Recovery, Take 3": "Uldaman",
}

PROFESSIONS = r"tailoring|blacksmithing|leatherworking|engineering|alchemy|enchanting|enchanters|jewelcrafting|pattern:|plans:|schematic:"

PROFESSION_NAMES = ["Tailoring", "Blacksmithing", "Leatherworking", "Engineering", "Alchemy", "Enchanting", "Jewelcrafting"]
# Alliance/Horde faction pairs appear in either order or under the battleground's name: show one label.
FACTION_GROUPS = [
    (r"stormpike|frostwolf|alterac valley", "Stormpike Guard / Frostwolf Clan (Alterac Valley)"),
    (r"league of arathor|defilers|arathi basin", "League of Arathor / Defilers (Arathi Basin)"),
    (r"silverwing|warsong", "Silverwing Sentinels / Warsong Outriders (Warsong Gulch)"),
    (r"theramore expeditionary|darkspear raiders|darkspear islands",
     "Theramore Expeditionary Force / Darkspear Raiders (Darkspear Islands)"),
]
RECIPE_PREFIX = {"plans:": "Blacksmithing", "schematic:": "Engineering", "formula:": "Enchanting"}
NPC_FACTION = {}  # reputation vendor name -> faction names, learned from cells that link both


def profession_for(kinds, text):
    for _, name in kinds["skill"]:
        if name in PROFESSION_NAMES:
            return name
    low = text.lower()
    for name in PROFESSION_NAMES:
        if name.lower() in low:
            return name
    if "enchanter" in low:
        return "Enchanting"
    for prefix, name in RECIPE_PREFIX.items():
        if prefix in low:
            return name
    return None


def faction_for(kinds, text):
    """Returns (faction label, standing) for a reputation source."""
    names = [n for _, n in kinds["faction"]]
    if not names and kinds["npc"]:
        names = NPC_FACTION.get(norm(kinds["npc"][0][1]), [])
    standing = re.search(r"exalted|revered|honored|friendly", text, re.I)
    if not names:
        rest = re.sub(r"\(.*?\)|exalted|revered|honored|friendly|reputation|requires|vendor|\brep\b|\bwith\b|\bquartermaster\b|[\d:]",
                      " ", text, flags=re.I)
        rest = re.sub(r"[\s\-,/]+", " ", rest).strip()
        names = [rest] if rest else []
    label = " / ".join(dict.fromkeys(names)) or None
    for pattern, group in FACTION_GROUPS:
        if label and re.search(pattern, label, re.I):
            label = group
            break
    return label, standing.group(0).title() if standing else None


TIER_LABEL = {1: "BiS", 2: "Great", 3: "Good", 4: "Option"}


def norm(s):
    return re.sub(r"[^a-z0-9]", "", s.lower())


def slot_for(heading):
    h = re.sub(r"\s+for .*", "", heading, flags=re.I)
    h = re.sub(r"^best (in slot|in)?\s*", "", h, flags=re.I).strip()
    for pattern, key, label, cap in SLOT_RULES:
        if re.search(pattern, h, re.I):
            return key, label, cap
    return norm(h).upper() or "OTHER", h or "Other", 1


def rank_for(label):
    """Returns (tier, situational, tidy label)."""
    tidy = re.sub(r"(?<=[a-z])(?=[A-Z])", " ", label.replace("]", " "))  # "BiSTechnical" -> "BiS Technical"
    tidy = re.sub(r"Bi S", "BiS", tidy)
    tidy = re.sub(r"\s+", " ", tidy).strip()
    low = tidy.lower()
    if re.search(r"\bbis\b", low):
        tier = 1
    elif "great" in low:
        tier = 2
    elif "good" in low:
        tier = 3
    elif re.search(r"option|okay|decent", low):
        tier = 4
    else:
        tier = 1  # niche labels such as "Dinosaur" or "Heavy AoE": best for that niche
    rest = re.sub(r"\b(near|alternative|bis|great|good|optional|option|okay|decent)\b", "", low)
    situational = bool(re.search(r"[a-z]{3,}", rest)) and not re.fullmatch(r"[\s\-]*(set|technical|realistic|and|technical and realistic)[\s\-]*", rest)
    return tier, situational, tidy


def load_loot():
    loot = json.loads((ROOT / "raw" / "loot.json").read_text(encoding="utf8"))
    boss_instance, item_info = {}, {}
    for instance, data in loot.items():
        for boss in data["bosses"]:
            if boss["name"].lower() not in ("trash", "quests", "quest rewards"):
                boss_instance[norm(boss["name"])] = (instance, boss["name"])
            for item in boss["items"]:
                chance = None
                if item.get("chance"):
                    m = re.match(r"([\d.]+)%", item["chance"])
                    chance = float(m.group(1)) / 100 if m else None
                prev = item_info.get(norm(item["name"]))
                if not prev or (chance and not prev["chance"]):
                    item_info[norm(item["name"])] = {"instance": instance, "boss": boss["name"], "chance": chance}
    for wing, bosses in DIRE_MAUL_WINGS.items():
        for b in bosses:
            boss_instance[norm(b)] = (f"Dire Maul {wing}", b)
    for wing, bosses in STRATHOLME_WINGS.items():
        for b in bosses:
            boss_instance[norm(b)] = (f"Stratholme {wing}", b)
    return boss_instance, item_info


def refine_instance(instance, boss, text, boss_instance):
    """Narrow 'Blackrock Spire' / 'Dire Maul' down to a wing when the boss or text says which."""
    if instance in ("Blackrock Spire", "Dire Maul", "Stratholme"):
        if boss and norm(boss) in boss_instance:
            cand = boss_instance[norm(boss)][0]
            if cand.endswith(instance) or cand.startswith(instance):
                return cand
        for pattern, name in INSTANCE_ALIASES:
            if re.search(pattern, text, re.I) and (name.endswith(instance) or name.startswith(instance)):
                return name
    return instance


def classify_source(cell, item_names, boss_instance, item_info):
    text = cell["t"].strip()
    refs = cell["r"]
    kinds = collections.defaultdict(list)
    for kind, rid, name in refs:
        kinds[kind].append((rid, name))
    low = text.lower()

    instance = boss = None
    for zid, _ in kinds["zone"]:
        if zid in INSTANCE_ZONES:
            instance = INSTANCE_ZONES[zid]
            break
    if kinds["npc"]:
        boss = kinds["npc"][0][1]
    if not instance:
        for pattern, name in INSTANCE_ALIASES:
            if re.search(pattern, text, re.I):
                instance = name
                break
    if not instance:
        # Plain-text boss name, e.g. "The Beast" or "Thunderhoof".
        cand = boss or re.sub(r"\(.*?\)", "", text).strip()
        if norm(cand) in boss_instance:
            instance, boss = boss_instance[norm(cand)]
    if not instance:
        for _, quest in kinds["quest"]:
            if quest in DUNGEON_QUESTS:
                instance = DUNGEON_QUESTS[quest]
                break
    chance = None
    for name in item_names:
        info = item_info.get(norm(name))
        if info:
            chance = chance or info["chance"]
            if not instance and not kinds["quest"] and not kinds["faction"] and not kinds["skill"]:
                instance, boss = info["instance"], boss or info["boss"]
    if instance:
        instance = refine_instance(instance, boss, text, boss_instance)
        for _, quest in kinds["quest"]:
            if QUEST_WINGS.get(quest, "").startswith(instance):
                instance = QUEST_WINGS[quest]

    is_quest = bool(kinds["quest"]) or bool(re.search(r"quest", low))
    if instance and not is_quest:
        kind = "drop"
    elif is_quest:
        kind = "quest"
    elif kinds["skill"] or kinds["spell"] or re.search(PROFESSIONS, low):
        kind = "craft"
    elif kinds["faction"] or re.search(r"reputation|exalted|revered|honored", low) or (
            kinds["npc"] and norm(kinds["npc"][0][1]) in NPC_FACTION):
        kind = "rep"
    elif any(z in PVP_ZONES for z, _ in kinds["zone"]) or re.search(r"\bpvp\b|\brank \d|warsong|arathi basin|alterac valley", low):
        kind = "pvp"
    elif kinds["currency"] or re.search(r"vendor|sold by|\breals?\b|pix xizzix", low):
        kind = "vendor"
    elif re.search(r"world|boe|bind on equip", low):
        kind = "world"
    elif boss or kinds["zone"] or low == "drop":
        kind = "drop"
    else:
        kind = "other"

    src = {"k": kind, "x": text if text not in ("", "-") else None}
    if instance:
        src["z"] = instance
    elif kinds["zone"]:
        src["a"] = kinds["zone"][0][1]  # open-world area
    if boss and kind in ("drop", "vendor"):
        src["b"] = boss
    if kinds["quest"]:
        src["q"] = kinds["quest"][0][1]
    if kind == "rep":
        src["f"], src["st"] = faction_for(kinds, text)
    if kind == "craft":
        src["p"] = profession_for(kinds, text)
    if chance and kind == "drop":
        src["c"] = round(chance, 3)
    return src


def load_flat(raw):
    """Merge tools/raw/flat/*.txt (one guide per file, '~' separated) into the raw export."""
    def cell(text):
        t, _, refs = text.partition("^")
        out = []
        for ref in filter(None, refs.split(";")):
            kind, rid, name = ref.split(":", 2)
            out.append([kind, int(rid), name])
        return {"t": t, "r": out}

    for path in sorted((ROOT / "raw" / "flat").glob("*.txt")):
        guide = None
        for line in path.read_text(encoding="utf8").splitlines():
            parts = line.split("~")
            if parts[0] == "G":
                guide = {"url": parts[1], "title": parts[2], "at": parts[3], "tables": []}
                raw[parts[1].replace("/forever/guide/classes/", "")] = guide
            elif parts[0] == "T":
                guide["tables"].append({"h2": parts[1], "h3": parts[2], "h4": parts[3], "head": parts[4].split("/"), "rows": []})
            elif parts[0] == "R":
                guide["tables"][-1]["rows"].append([cell(c) for c in parts[1:]])


def harvest_npcs(raw, boss_instance):
    """Learn boss -> instance from source cells that link both an NPC and exactly one instance zone."""
    for guide in raw.values():
        for table in guide["tables"]:
            for row in table["rows"]:
                for c in row:
                    zones = {INSTANCE_ZONES[r[1]] for r in c["r"] if r[0] == "zone" and r[1] in INSTANCE_ZONES}
                    npcs = [r[2] for r in c["r"] if r[0] == "npc"]
                    factions = [r[2] for r in c["r"] if r[0] == "faction"]
                    if factions and len(npcs) == 1:
                        NPC_FACTION[norm(npcs[0])] = factions
                    if len(zones) == 1 and len(npcs) == 1:
                        zone = zones.pop()
                        known = boss_instance.get(norm(npcs[0]))
                        # Keep a more specific wing ("Upper Blackrock Spire") over the generic zone.
                        if not known or not (known[0].endswith(zone) or known[0].startswith(zone)):
                            boss_instance[norm(npcs[0])] = (zone, npcs[0])


def lua(value, indent=0):
    pad = "\t" * indent
    if isinstance(value, dict):
        if not value:
            return "{}"
        parts = []
        for k, v in value.items():
            if v is None:
                continue
            key = k if re.fullmatch(r"[A-Za-z_]\w*", str(k)) else f"[{lua(k)}]"
            parts.append(f"{key}={lua(v, indent + 1)}")
        return "{" + ",".join(parts) + "}"
    if isinstance(value, (list, tuple)):
        return "{" + ",".join(lua(v, indent + 1) for v in value) + "}"
    if isinstance(value, bool):
        return "true" if value else "false"
    if isinstance(value, (int, float)):
        return repr(value)
    return '"' + str(value).replace("\\", "\\\\").replace('"', '\\"').replace("\n", " ") + '"'


def build():
    raw = json.loads((ROOT / "raw" / "wowhead-bis-raw.json").read_text(encoding="utf8"))
    for path in sorted((ROOT / "raw" / "guides").glob("*.json")):  # single-guide refreshes
        raw.update(json.loads(path.read_text(encoding="utf8")))
    load_flat(raw)
    boss_instance, item_info = load_loot()
    harvest_npcs(raw, boss_instance)
    classes = collections.OrderedDict()
    stats = collections.Counter()

    for key in sorted(raw):
        guide = raw[key]
        cls, spec, page = key.split("/")
        spec_key = spec + ("-" + page.replace("bis-gear-", "") if page != "bis-gear" else "")
        label = re.sub(r"\s+(Best in Slot|BiS).*", "", guide["title"], flags=re.I).strip()
        label = re.sub(r"\s+(DPS|Healer|Healing)$", "", label)
        slots, by_key = [], {}

        for table in guide["tables"]:
            head = table["head"]
            if head in (["Rank", "Item", "Source"], ["Niche", "Item", "Source"]):
                item_col, default_rank = 1, None
            elif head == ["Item", "Source"]:
                item_col, default_rank = 0, "Option"  # warlock "Other options" tables
            else:
                continue
            heading = table["h3"] or table["h4"] or table["h2"]
            if default_rank and not re.search(r"best in", heading, re.I):
                slot = slots[-1] if slots else None  # belongs to the slot table just above it
            else:
                skey, slabel, cap = slot_for(heading)
                slot = by_key.get(skey)
                if not slot:
                    slot = {"k": skey, "l": slabel, "n": cap, "o": []}
                    by_key[skey] = slot
                    slots.append(slot)
            if slot is None:
                continue

            for row in table["rows"]:
                if len(row) <= item_col + 1:
                    continue
                items = [(r[1], r[2]) for r in row[item_col]["r"] if r[0] == "item"]
                # The first link in an item cell can repeat as icon + text; keep unique ids in order.
                seen, uniq = set(), []
                for iid, name in items:
                    if iid not in seen:
                        seen.add(iid)
                        uniq.append((iid, name))
                if not uniq:
                    continue
                tier, situational, tidy = rank_for(default_rank or row[0]["t"])
                names = [n for _, n in uniq if n]
                opt = {
                    "r": tidy, "t": tier,
                    "i": [iid for iid, _ in uniq],
                    "n": names[0] if names else row[item_col]["t"][:60],
                    "s": classify_source(row[item_col + 1], names, boss_instance, item_info),
                }
                if situational:
                    opt["sit"] = True
                if any(o["i"] == opt["i"] for o in slot["o"]):
                    continue
                slot["o"].append(opt)
                stats[opt["s"]["k"]] += 1
                stats["options"] += 1
                if opt["s"].get("c"):
                    stats["with_chance"] += 1

        cdata = classes.setdefault(CLASS_TOKEN[cls], {"order": [], "specs": {}})
        cdata["order"].append(spec_key)
        cdata["specs"][spec_key] = {"label": label, "url": "https://www.wowhead.com" + guide["url"],
                                    "exported": guide["at"][:10], "slots": slots}
        stats["specs"] += 1
        print(f"{key:34} {label:28} slots={len(slots):2} options={sum(len(s['o']) for s in slots)}")

    # Crafted items whose source only links the recipe: take the profession from another guide's entry.
    item_profession = {}
    all_opts = [o for c in classes.values() for sp in c["specs"].values() for sl in sp["slots"] for o in sl["o"]]
    for o in all_opts:
        if o["s"].get("p"):
            item_profession[o["i"][0]] = o["s"]["p"]
    for o in all_opts:
        if o["s"]["k"] == "craft" and not o["s"].get("p"):
            o["s"]["p"] = item_profession.get(o["i"][0])

    # Enchant and consumable lists, from the separate "Enchants & Consumables" guide of each spec.
    for (cls, spec, role), extra in load_extras().items():
        specs = classes.get(CLASS_TOKEN.get(cls), {"specs": {}})["specs"]
        target = specs.get(f"{spec}-{role}") or specs.get(spec)
        if not target:
            print(f"no BiS list for {cls}/{spec}/{role}: enchants and consumables skipped")
            continue
        target["extra"] = extra
        stats["enchants"] += sum(len(g["o"]) for g in extra["enchants"])
        stats["consumables"] += sum(len(g["o"]) for g in extra["consumables"])

    OUT.parent.mkdir(parents=True, exist_ok=True)
    lines = [
        "-- Generated by tools/build_data.py. Do not edit by hand.",
        "-- BiS rankings, sources, enchants and consumables: Wowhead class guides (wowhead.com/forever).",
        "-- Drop chances: wowsrc.com.",
        "local _, ns = ...",
        f'ns.DATA_BUILT = "{datetime.date.today().isoformat()}"',
        "ns.CLASSES = {",
    ]
    for token, cdata in classes.items():
        lines.append(f"\t{token} = {{")
        lines.append(f"\t\torder = {lua(cdata['order'])},")
        lines.append("\t\tspecs = {")
        for spec_key, spec in cdata["specs"].items():
            lines.append(f"\t\t\t[{lua(spec_key)}] = {{label={lua(spec['label'])},url={lua(spec['url'])},exported={lua(spec['exported'])},slots={{")
            for slot in spec["slots"]:
                lines.append(f"\t\t\t\t{{k={lua(slot['k'])},l={lua(slot['l'])},n={slot['n']},o={{")
                for opt in slot["o"]:
                    lines.append("\t\t\t\t\t" + lua(opt) + ",")
                lines.append("\t\t\t\t}},")
            lines.append("\t\t\t},")
            extra = spec.get("extra")
            if extra:
                lines.append(f"\t\t\textraUrl={lua(extra['url'])},extraExported={lua(extra['exported'])},")
                for kind in ("enchants", "consumables"):
                    lines.append(f"\t\t\t{kind}={{")
                    for group in extra[kind]:
                        lines.append(f"\t\t\t\t{{l={lua(group['l'])},o={{")
                        for opt in group["o"]:
                            lines.append("\t\t\t\t\t" + lua(opt) + ",")
                        lines.append("\t\t\t\t}},")
                    lines.append("\t\t\t},")
            lines.append("\t\t\t},")
        lines.append("\t\t},")
        lines.append("\t},")
    lines.append("}")
    OUT.write_text("\n".join(lines) + "\n", encoding="utf8")
    print(dict(stats))
    print(f"wrote {OUT} ({OUT.stat().st_size // 1024} KB)")


if __name__ == "__main__":
    build()
