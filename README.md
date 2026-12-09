# BiS List (WoW Forever addon)

Shows the best-in-slot gear still to farm, a dungeon priority list, BoE items with TSM prices, and the
best enchants and consumables for the spec.
Lists come from the Wowhead class guides (`wowhead.com/forever`). See `PLAN.md` for the design.

## Use

- `/bis` opens the window, as does the minimap button (drag it to move; `/bis minimap` hides or shows it).
- `/bis reset` clears the selection and manual marks.
- Pick class and spec at the top. The spec is guessed from talents on first use.
- The window has three tabs: **Gear**, **Consumables** and **Enchants**. Gear has a row of sub-tabs:
- **BiS List**: every slot with Wowhead's ranked options and where each comes from.
- **Dungeons**: dungeons ranked by what you still need. Click a dungeon to expand bosses and items.
- **Quests**: quest rewards you still need that are not dungeon quests, grouped by quest.
- **Reputation**: faction rewards you still need, grouped by faction, with the standing required.
- **Crafted**: crafted items you still need, grouped by profession, with the TSM price for BoE ones.
- **BoE Items**: BoE upgrades you still need, with the TradeSkillMaster price.
- **Consumables** tab: flasks, elixirs, food, potions and so on for the spec. Rows you already carry (bags or
  bank) are green with the count; the others show the TSM price.
- **Enchants** tab: the best enchant for each slot, with the alternatives Wowhead gives, what each does and
  the cost of its materials at TSM prices (hover for the material list; a `+` means some materials have no
  price; item enchants such as armor kits show the item's own price). Right-click an enchant once it is on your gear (the addon cannot read enchants from items).
- Click any group header to fold it; "Collapse all" / "Expand all" does the whole tab. The state is remembered per character.
- Right-click an item to mark it as obtained (for items in the bank). Shift-click links it in chat.

Enchant and consumable ranks follow the guide's columns: `Best` / `Recommended` for the main pick,
`Alternative`, `Hybrid` or `Cheaper` for the other columns, `See note` for enchants a guide only mentions
in its notes, and `Listed` where a guide gives a plain list without a ranking. A few guides (for example
Assassination Rogue) only have leveling tables so far; those are used until a level 60 table exists.

## Layout

```
BisList/            the addon (copy this folder into _forever_\Interface\AddOns)
  Data/BisLists.lua generated, do not edit
tools/
  wowhead_export.js browser console script: exports one guide
  fetch_loot.py     downloads dungeon loot tables (drop chances) from wowsrc.com
  build_data.py     builds BisList/Data/BisLists.lua
  fetch_reagents.py downloads the materials of each enchant from Wowhead's tooltip endpoint
  build_extras.py   reads the Enchants & Consumables guides (used by build_data.py)
  raw/              exported guides and cached loot pages
```

## Refresh the data

1. Open a guide on Wowhead, paste `tools/wowhead_export.js` into the browser console, and move the
   downloaded file into `tools/raw/guides/`. Repeat for each guide that changed.
   For enchants and consumables, do the same on the spec's "Enchants & Consumables" guide and move the
   download into `tools/raw/extras/`.
   If new enchants appeared, run `python tools/fetch_reagents.py` to get their materials.
2. `python tools/fetch_loot.py` (optional; delete `tools/raw/wowsrc/` first to re-download).
3. `python tools/build_data.py`
4. Copy `BisList/` into `C:\Program Files (x86)\World of Warcraft\_forever_\Interface\AddOns\`.

Wowhead rate-limits after roughly 25 guide pages in quick succession; wait a few minutes if pages start failing.
