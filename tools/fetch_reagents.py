"""Download the materials of every enchant spell used in the enchant lists.

Reads the spell ids from tools/raw/wowhead-enchants-consumables-raw.json (via build_extras.py) and asks
Wowhead's tooltip endpoint for each one. The "Reagents:" line of the tooltip lists item ids and counts.

Output: tools/raw/reagents.json   {"<spell id>": [[item id, count, name], ...]}  ([] = no materials)
Spells already in the file are skipped; delete the file to re-download everything.
"""
import html
import json
import pathlib
import re
import time
import urllib.request

from build_extras import load_extras

ROOT = pathlib.Path(__file__).parent
OUT = ROOT / "raw" / "reagents.json"
URL = "https://nether.wowhead.com/forever/tooltip/spell/{}"


def parse_reagents(tooltip):
    m = re.search(r"Reagents:<br />\s*<div[^>]*>(.*?)</div>", tooltip, re.S)
    if not m:
        return []
    out = []
    for item_id, name, count in re.findall(r'item=(\d+)[^"]*">(.*?)</a>(?:&nbsp;\((\d+)\))?', m.group(1)):
        out.append([int(item_id), int(count or 1), html.unescape(name)])
    return out


def main():
    known = json.loads(OUT.read_text(encoding="utf8")) if OUT.exists() else {}
    spells = sorted({o["sp"] for data in load_extras().values() for g in data["enchants"] for o in g["o"] if "sp" in o})
    todo = [s for s in spells if str(s) not in known]
    print(f"{len(spells)} enchant spells, {len(todo)} to download")
    for spell in todo:
        req = urllib.request.Request(URL.format(spell), headers={"User-Agent": "Mozilla/5.0 (addon data build)"})
        try:
            with urllib.request.urlopen(req, timeout=20) as res:
                data = json.loads(res.read().decode("utf8"))
        except Exception as err:  # keep going; the spell is retried on the next run
            print(f"  {spell}: failed ({err})")
            continue
        known[str(spell)] = parse_reagents(data.get("tooltip", ""))
        print(f"  {spell} {data.get('name')}: {len(known[str(spell)])} materials")
        time.sleep(0.3)
    OUT.write_text(json.dumps(known, indent=1, sort_keys=True), encoding="utf8")
    print(f"wrote {OUT}")


if __name__ == "__main__":
    main()
