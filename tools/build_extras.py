"""Enchant and consumable lists from the Wowhead "Enchants & Consumables" guides.

Input:  tools/raw/wowhead-enchants-consumables-raw.json  (one entry per guide, key "<class>/<spec>/<role>")
        tools/raw/extras/*.json                          (single-guide refreshes, same shape)
        tools/raw/reagents.json                          (enchant materials, tools/fetch_reagents.py)
Used by tools/build_data.py, which writes the result into BisList/Data/BisLists.lua.

The guides do not share one table layout, so the columns are read by their header:
  first column Slot / Type / Category   -> the group (blank cells repeat the group above)
  Enchant(s) / Best / Item / Consumable(s) / Pick -> the recommended picks
  Alternative(s) / Cheaper / Hybrid     -> other options, ranked below the picks
  Requires / Source / Level             -> short "how to get it" text
  anything else (Effect, Notes, ...)    -> the note
"""
import json
import pathlib
import re

ROOT = pathlib.Path(__file__).parent
RAW = ROOT / "raw" / "wowhead-enchants-consumables-raw.json"

GROUP_HEAD = r"slot|type|category"
PRIMARY_HEAD = r'enchants?|best( \(.*\))?|items?|consumables?|pick|"free" consumables'
SECONDARY_HEAD = {"alternative": ("Alternative", 2), "alternatives": ("Alternative", 2),
                  "hybrid": ("Hybrid", 2), "cheaper": ("Cheaper", 3)}
SOURCE_HEAD = r"requires|source|level"
# Links in a notes column that are themselves enchants (and not class spells or zones).
ENCHANT_NAME = r"^enchant |arcanum|armor kit|mantle of the dawn|counterweight|scope|amalgamation|spurs"

# Tables to leave out: unlabelled leveling tabs that sit next to the level 60 table.
SKIP_TABLES = {("druid/balance/dps", 1)}

NOTE_MAX = 220


def tidy(text):
    """Repair text whose line breaks were lost in the export ("DamageNo GCD", "Intellect+5 Spirit")."""
    text = re.sub(r"(?<=[a-z]{3})(?=[A-Z][a-z])", " ", text)
    text = re.sub(r"(?<=[a-z])\+(?=\d)", ", +", text)
    text = re.sub(r"\s+", " ", text).strip(" -�—–")
    return text


def group_label(text):
    # "FoodLimit: 1 total" -> "Food - Limit: 1 total"
    text = re.sub(r"(?<=[a-z])\s*(?=(Limit:|Shared \d|Separate effects))", " - ", text.strip())
    text = re.sub(r"(?<=[a-z]{3})(?=[A-Z][a-z])", " ", text)  # "AdditionalFood"
    return re.sub(r"\s+", " ", text)


def pick_refs(cell):
    """Item and spell links of a cell, without the ones only mentioned in a "(doesn't stack with X)" aside."""
    main = re.sub(r"\(.*?\)", " ", cell["t"])
    refs = [r for r in cell["r"] if r[0] in ("item", "spell")]
    return [r for r in refs if not r[2] or r[2] in main] or refs[:1]


def unique_label(label, table, by_label):
    """Two tables (tabs on Wowhead) can reuse a group name, e.g. "Mana" potions and "Mana" flasks."""
    owner = by_label.get(label)
    if not owner or owner["_table"] is table:
        return label
    words = None
    for row in table["rows"]:
        if group_label(row[0]["t"]) == label or (words is not None and not row[0]["t"].strip()):
            for r in pick_refs(row[1]) if len(row) > 1 else []:
                last = r[2].split()[0] if r[2] else ""
                words = {last} if words is None else words | {last}
        elif words is not None:
            break
    suffix = table["h3"] or (words.pop() if words and len(words) == 1 else "other")
    return f"{label} ({suffix})"


def table_kind(table):
    head = [h.strip().lower() for h in table["head"]]
    if not head or head[0] == "level" or any(re.search(r"\d", h) for h in head):
        return None  # "by level" quick-pick tables
    if not any(r[0] in ("item", "spell") for row in table["rows"] for c in row for r in c["r"]):
        return None
    return "enchants" if head[0] == "slot" else "consumables"


def is_leveling(table):
    return bool(re.search(r"level+ing", table["h2"], re.I))


def parse_table(table, kind, groups, by_label):
    head = [h.strip() for h in table["head"]]
    low = [h.lower() for h in head]
    has_group = bool(re.fullmatch(GROUP_HEAD, low[0]))
    level_col = low.index("level") if "level" in low else None
    fallback = table["h3"] or (head[0] if len(head) == 1 else "") or table["h2"]
    label, first_row_of_group = None, True

    for row in table["rows"]:
        if len(row) < len(head):
            continue
        if has_group:
            text = group_label(row[0]["t"])
            if text:
                label, first_row_of_group = unique_label(text, table, by_label), True
            elif label is None:
                continue
        else:
            label = group_label(fallback)
        group = by_label.get(label)
        if not group:
            group = {"l": label, "o": [], "_table": table}
            by_label[label] = group
            groups.append(group)

        notes, source, level = [], None, None
        picks = []  # (rank label, tier, ref)
        for col in range(1 if has_group else 0, len(head)):
            cell, name = row[col], low[col]
            refs = pick_refs(cell)
            if re.fullmatch(PRIMARY_HEAD, name):
                if kind == "consumables":
                    rank = ("Recommended", 1) if has_group else ("Listed", 3)
                else:
                    rank = ("Best", 1) if first_row_of_group else ("Alternative", 2)
                picks += [(rank[0], rank[1], r) for r in refs]
            elif name in SECONDARY_HEAD:
                picks += [(*SECONDARY_HEAD[name], r) for r in refs]
            elif re.fullmatch(SOURCE_HEAD, name):
                skills = [r[2] for r in cell["r"] if r[0] == "skill"]
                text = tidy(cell["t"])
                if name == "level":
                    level = int(text) if text.isdigit() else 60
                    source = f"Level {text}" if text.isdigit() else None
                else:
                    source = skills[0] if skills else text or None
            else:
                text = tidy(cell["t"])
                if text:
                    notes.append(text)
                if kind == "enchants" and name in ("notes", "explanation"):
                    picks += [("See note", 4, r) for r in cell["r"]
                              if r[0] in ("item", "spell") and re.search(ENCHANT_NAME, r[2], re.I)]
        first_row_of_group = False

        note = " - ".join(notes)
        if len(note) > NOTE_MAX:
            note = note[:NOTE_MAX].rsplit(" ", 1)[0] + "..."
        for rank, tier, (ref_kind, rid, name) in picks:
            if any(o.get("i") == [rid] or o.get("sp") == rid for o in group["o"]):
                continue  # already listed for this group, keep the better rank
            opt = {"r": rank, "t": tier}
            if ref_kind == "item":
                opt["i"] = [rid]
            else:
                opt["sp"] = rid
            opt["n"] = name or f"{ref_kind} {rid}"
            opt["x"] = note or None
            opt["q"] = source
            if level_col is not None:
                opt["_level"] = level or 60
            group["o"].append(opt)


def rank_by_level(groups):
    """Tables with a Level column list a whole potion line: the highest level is the one to use."""
    for group in groups:
        opts = group["o"]
        if not opts or any("_level" not in o for o in opts):
            for o in opts:
                o.pop("_level", None)
            continue
        top = max(o["_level"] for o in opts)
        opts.sort(key=lambda o: -o["_level"])  # stable: keeps Wowhead's order inside a level
        for o in opts:
            level = o.pop("_level")
            if level == top:
                o["r"], o["t"] = "Best", 1
            else:
                o["r"], o["t"] = f"Level {level}", 4


def parse_guide(key, guide):
    out = {}
    for kind in ("enchants", "consumables"):
        tables = [t for i, t in enumerate(guide["tables"]) if (key, i) not in SKIP_TABLES and table_kind(t) == kind]
        # Level 60 tables when the guide has them, its leveling tables otherwise.
        main = [t for t in tables if not is_leveling(t)]
        groups, by_label = [], {}
        for table in main or tables:
            parse_table(table, kind, groups, by_label)
        rank_by_level(groups)
        out[kind] = [{"l": g["l"], "o": g["o"]} for g in groups if g["o"]]
    return out


def load_extras():
    """Returns {(class, spec, role): {"url", "exported", "enchants", "consumables"}}."""
    if not RAW.exists():
        return {}
    raw = json.loads(RAW.read_text(encoding="utf8"))
    for path in sorted((ROOT / "raw" / "extras").glob("*.json")):
        raw.update(json.loads(path.read_text(encoding="utf8")))
    reagents_path = ROOT / "raw" / "reagents.json"
    reagents = json.loads(reagents_path.read_text(encoding="utf8")) if reagents_path.exists() else {}
    out = {}
    for key in sorted(raw):
        guide = raw[key]
        data = parse_guide(key, guide)
        for group in data["enchants"]:
            for opt in group["o"]:
                mats = reagents.get(str(opt.get("sp")))
                if mats:
                    opt["m"] = mats  # {item id, count, name}
        data["url"] = "https://www.wowhead.com" + guide["url"]
        data["exported"] = guide["at"][:10]
        out[tuple(key.split("/"))] = data
    return out


if __name__ == "__main__":
    for (cls, spec, role), data in load_extras().items():
        print(f"== {cls}/{spec}/{role}")
        for kind in ("enchants", "consumables"):
            print(f"  {kind}: {len(data[kind])} groups, {sum(len(g['o']) for g in data[kind])} options")
            for g in data[kind]:
                print("     ", g["l"], "::", "; ".join(f"[{o['r']}] {o['n']}" for o in g["o"]))
