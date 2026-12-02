# BiS List (WoW Forever addon)

Shows the best-in-slot gear still to farm, a dungeon priority list, and BoE items with TSM prices.
Lists come from the Wowhead class guides (`wowhead.com/forever`). See `PLAN.md` for the design.

## Use

- `/bis` opens the window, as does the minimap button (drag it to move; `/bis minimap` hides or shows it).
- `/bis reset` clears the selection and manual marks.
- Pick class and spec at the top. The spec is guessed from talents on first use.
- **BiS List**: every slot with Wowhead's ranked options and where each comes from.
- **Dungeons**: dungeons ranked by what you still need. Click a dungeon to expand bosses and items.
- **Quests**: quest rewards you still need that are not dungeon quests, grouped by quest.
- **Reputation**: faction rewards you still need, grouped by faction, with the standing required.
- **Crafted**: crafted items you still need, grouped by profession, with the TSM price for BoE ones.
- **BoE Items**: BoE upgrades you still need, with the TradeSkillMaster price.
- Click any group header to fold it; "Collapse all" / "Expand all" does the whole tab. The state is remembered per character.
- Right-click an item to mark it as obtained (for items in the bank). Shift-click links it in chat.

## Layout

```
BisList/            the addon (copy this folder into _forever_\Interface\AddOns)
  Data/BisLists.lua generated, do not edit
tools/
  wowhead_export.js browser console script: exports one guide
  fetch_loot.py     downloads dungeon loot tables (drop chances) from wowsrc.com
  build_data.py     builds BisList/Data/BisLists.lua
  raw/              exported guides and cached loot pages
```

## Refresh the data

1. Open a guide on Wowhead, paste `tools/wowhead_export.js` into the browser console, and move the
   downloaded file into `tools/raw/guides/`. Repeat for each guide that changed.
2. `python tools/fetch_loot.py` (optional; delete `tools/raw/wowsrc/` first to re-download).
3. `python tools/build_data.py`
4. Copy `BisList/` into `C:\Program Files (x86)\World of Warcraft\_forever_\Interface\AddOns\`.

Wowhead rate-limits after roughly 25 guide pages in quick succession; wait a few minutes if pages start failing.
