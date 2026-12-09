# Plan: BiS farming addon for WoW Forever

_Written 2026-12-02, against client build 1.60.1.71139._

## Status (2026-12-02)

- **Done**: Wowhead export for all 28 guides; loot fetch for 27 instances; data build; addon v0.2.0 with BiS, Dungeons and BoE tabs, minimap button, tooltip lines, ownership tracking, TSM prices. Installed into `_forever_\Interface\AddOns\BisList`.
- **Tested**: offline only, against a mocked WoW API (all 28 specs render on all tabs). **Not yet run in the game client.**
- **Added 2026-12-09 (v0.6.0)**: Enchants and Consumables tabs, from each spec's separate Wowhead "Enchants & Consumables" guide (28 guides, `tools/raw/wowhead-enchants-consumables-raw.json`, parsed by `tools/build_extras.py`). The guides use about 25 different table layouts, so columns are read by header name. Tested offline against a mocked WoW API only.
- **Changed from the plan below**:
  - Item name, icon, quality and bind type come from the game client at runtime, so the Wowhead tooltip endpoint is not used.
  - Wowhead's Source column is the main "where to get it" data. wowsrc only supplies drop chances, and only has them for about 5% of BiS drops, so most items show an assumed 15% chance (marked with `~`). Drop chance is display-only and does not affect dungeon priority.
  - wowsrc has no pages for the new Forever dungeons; those are matched from Wowhead's boss and zone links.
  - All data is in one file, `Data/BisLists.lua`; code is `Core.lua`, `UI.lua`, `Tooltip.lua`.

## Goal

An in-game window that shows the best-in-slot (BiS) items still to farm for the current character:

- several ranked options per slot, as on Wowhead
- where each item drops (dungeon and boss, or quest / crafted / vendor)
- a priority list of dungeons to run (more BiS drops, and higher-ranked ones, score higher)
- a section for BoE items with their gold cost, read from TradeSkillMaster (TSM)

## What the research found

- **Client**: the install is `C:\Program Files (x86)\World of Warcraft\_forever_`, build 1.60.1.71139, addon interface `16001`. It uses the modern retail-style API, not the old Classic one. The TOC game type is `forever`.
- **Wowhead BiS guides exist** for every spec at `wowhead.com/forever/guide/classes/<class>/<spec>/bis-gear`. Wowhead refuses scripted requests (HTTP 403), so the guide tables themselves have not been inspected yet.
- **Wowhead's tooltip endpoint does answer scripts**: `https://nether.wowhead.com/forever/tooltip/item/<id>` returns name, quality, icon, slot and bind type as JSON.
- **Drop locations**: `https://wowsrc.com/loot/<dungeon>/` has 28 loot pages with boss, item, slot, bind type and drop chance per item (in `data-tip` JSON attributes). Its robots.txt explicitly allows crawling.
- **TSM prices work**: TSM 4.15.11 is installed with Forever-EU region data and realm auction data. `TSM_API.GetCustomPriceValue("dbminbuyout", "i:<id>")` returns a copper value; `dbmarket` and `dbregionmarketavg` are also available.
- **Similar addons exist**: BiS-Tooltip (MIT, ships Wowhead-derived lists in `Bistooltip_wh_bislists.lua`), ForeverBiS.net and PreBiS Forever. None of the pages read advertise dungeon priority or auction prices, but only BiS-Tooltip's page was read in detail.
- **Already installed locally**: ForeverDungeonJournal has per-boss loot with item IDs in `Data/Dungeons.lua`. Its license is unclear, so it is a cross-check only, not a data source.

One constraint shapes the design: addons cannot reach the internet. All lists must be generated outside the game and shipped as Lua data files.

## Architecture

### 1. Data pipeline (Python, in `tools/`)

| Step | Source | Output |
|---|---|---|
| BiS lists | A small exporter run in your own browser on a Wowhead guide page. It reads the slot tables (item id, rank, label) and saves JSON. | `tools/raw/bis/<class>-<spec>.json` |
| Loot sources | Crawl the wowsrc loot pages. | item → dungeon, boss, drop chance |
| Item metadata | Wowhead tooltip endpoint, to fill gaps (slot, bind type, icon). | item → slot, bind, quality |
| Build | Merge the above. | `Data/BisLists.lua`, `Data/Items.lua`, `Data/Dungeons.lua` |

### 2. Addon (`BisList/`, interface 16001)

```
BisList/
  BisList.toc
  Core.lua            -- namespace, saved variables, events, /bis command
  Data/
    BisLists.lua      -- class → spec → phase → slot → ranked item ids
    Items.lua         -- item id → slot, bind type, source(s)
    Dungeons.lua      -- dungeon → bosses → item ids with drop chance
  Modules/
    Ownership.lua     -- scans equipped gear and bags
    Scoring.lua       -- dungeon priority
    Prices.lua        -- TSM wrapper, degrades cleanly if TSM is absent
    Tooltip.lua       -- "BiS #2 Head – Frost" line on item tooltips
  UI/
    MainFrame.lua     -- window, tabs, spec/phase selector
    BisTab.lua
    DungeonTab.lua
    BoeTab.lua
```

- **BiS tab**: one row per slot with all ranked options. Shows the source and marks items already equipped or in bags.
- **Dungeons tab**: a ranked list of dungeons, expandable to bosses and the items still needed from each.
- **BoE tab**: BoE items from the list with the TSM price, sortable, with a total cost. Shows "no price data" if TSM is missing.
- **Extras**: class/spec/phase selector, `/bis` command, minimap button, tooltip line.

BoE detection uses the bind type from the pipeline, confirmed at runtime with `C_Item.GetItemInfo` (bind type 2 = BoE).

### 3. Dungeon priority score

For each slot, only items ranked better than what the character currently owns count. Each counts as:

```
item score    = rank weight (drop chance is shown in the UI but does not affect priority)
rank weight   = 1.0 (rank 1), 0.6 (rank 2), 0.35 (rank 3), lower beyond
dungeon score = sum of item scores over all its bosses
```

The score recalculates when gear changes. The weights are a starting point and should be exposed as a setting.

## Build phases

1. Pipeline for one spec, validated end to end.
2. Addon skeleton, data loading and BiS tab.
3. Ownership tracking and dungeon priority tab.
4. BoE tab with TSM.
5. All specs, tooltips, settings and polish.

## Risks

- **Wowhead access**: the exporter depends on the guide page layout, which has not been seen yet. Writing it needs the Claude Chrome extension connected, or a guide page saved from the browser.
- **Wowhead terms**: bulk reuse of guide content may be against their terms. Fine for personal use; check before publishing the addon.
- **Random-suffix BoEs** ("of the Eagle") need suffix-specific TSM item strings, so their prices may be approximate.
- **Non-dungeon sources** (quests, crafting, reputation, world drops) are not on the loot pages and need a second source or manual tagging.
- **Guide updates**: lists go stale when Wowhead authors revise them or a new phase launches; the pipeline has to be re-run.

## Decided: BiS lists come from Wowhead

The lists are exported from Wowhead guide pages in the browser with `tools/wowhead_export.js`, and re-exported when guides change.

Guide page layout, confirmed on the Frost Mage guide (2026-12-02):

- `#guide-body` holds 19 item tables.
- Two are summaries: "Slot | Name | Source" (the single best set) and "Slot | Enchant | Source".
- The other 17 are per-slot tables under an `<h3>` "Best in Slot <Slot> ... for <Spec> in WoW: Forever", with columns **Rank | Item | Source** and 3 to 11 options each.
- Rank is a label, not a number: `BiS`, `Great`, `Good`, and situational ones such as `BiS against Undead`. Row order gives the priority.
- Trinkets have two tables (general and situational); rings and trinkets fill two equip slots each.
- Source cells carry text plus links to NPC, zone and quest pages, for example "Cannon Master Willey - Stratholme", "Tailoring", "BOE World Drop", "Alterac Valley Exalted", "75 Tarnished Undermine Real".

Consequences for the design:

- Wowhead's Source column covers quests, crafting, reputation, vendors and world drops, so it is the primary source of "where to get it". The wowsrc loot pages only add drop chances for dungeon bosses.
- The dungeon is matched from the zone link in the Source cell, not from free text.
- Rank weights map from labels (BiS 1.0, Great 0.6, Good 0.35), with row order as tie-breaker.

The exporter is written but has not yet been run end to end; the page-reading logic was tested against the live page, the file download was not.

## Sources

- [Wowhead Forever BiS guide (Frost Mage)](https://www.wowhead.com/forever/guide/classes/mage/frost/bis-gear)
- [Patch 1.60.1 API changes – Warcraft Wiki](https://warcraft.wiki.gg/wiki/Patch_1.60.1/API_changes)
- [wowsrc loot tables](https://wowsrc.com/loot/the-deadmines/)
- [BiS-Tooltip](https://www.curseforge.com/wow/addons/bis-tooltip) ([repo](https://github.com/Hellixoid/BistooltipAddon))
- [ForeverBiS.net addon](https://www.curseforge.com/wow/addons/foreverbis-net)
- [PreBiS Forever](https://www.curseforge.com/wow/addons/prebis-forever)
- [WoW Forever overview – Wowhead](https://www.wowhead.com/forever/guide/overview-features-zones-raids)
