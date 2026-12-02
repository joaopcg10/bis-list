"""Fetch dungeon/raid loot tables from wowsrc.com (robots.txt allows crawling).

Writes tools/raw/loot.json: {instance: {slug, bosses: [{name, items: [{name, bind, slot, ilvl, chance}]}]}}
Pages are cached in tools/raw/wowsrc/ ; delete the cache to refresh.
"""
import html, json, pathlib, re, time, urllib.request

ROOT = pathlib.Path(__file__).parent
CACHE = ROOT / "raw" / "wowsrc"
UA = "bis-list-addon-builder/0.1 (personal use)"


def get(url, cache_name):
    path = CACHE / cache_name
    if path.exists():
        return path.read_text(encoding="utf8")
    req = urllib.request.Request(url, headers={"User-Agent": UA})
    text = urllib.request.urlopen(req, timeout=30).read().decode("utf8")
    path.write_text(text, encoding="utf8")
    time.sleep(1.0)
    return text


def main():
    CACHE.mkdir(parents=True, exist_ok=True)
    sitemap = get("https://wowsrc.com/sitemap-0.xml", "sitemap.xml")
    slugs = sorted(set(re.findall(r"https://wowsrc\.com/loot/([a-z0-9-]+)/", sitemap)))
    out = {}
    for slug in slugs:
        page = get(f"https://wowsrc.com/loot/{slug}/", f"{slug}.html")
        title = re.search(r"<h1[^>]*>(.*?)</h1>", page, re.S)
        name = html.unescape(re.sub(r"<[^>]+>", "", title.group(1))).strip() if title else slug
        bosses = []
        for sec in re.finditer(r'<section class="bc" id="([^"]+)"[^>]*>(.*?)</section>', page, re.S):
            h2 = re.search(r"<h2[^>]*>(.*?)</h2>", sec.group(2), re.S)
            boss = html.unescape(re.sub(r"<[^>]+>", "", h2.group(1))).strip() if h2 else sec.group(1)
            items = []
            for tip in re.findall(r'data-tip="([^"]*)"', sec.group(2)):
                t = json.loads(html.unescape(tip))
                items.append({"name": t["n"], "bind": t.get("b"), "slot": t.get("sl"), "ilvl": t.get("l"), "chance": t.get("d")})
            if items:
                bosses.append({"name": boss, "items": items})
        out[name] = {"slug": slug, "bosses": bosses}
        print(f"{name}: {len(bosses)} sections, {sum(len(b['items']) for b in bosses)} items")
    (ROOT / "raw" / "loot.json").write_text(json.dumps(out, indent=1, ensure_ascii=False), encoding="utf8")


if __name__ == "__main__":
    main()
