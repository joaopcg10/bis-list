-- BiS List: core logic (saved variables, ownership, scoring, prices).
local ADDON, ns = ...

ns.TIER_COLOR = { "ffff8000", "ffa335ee", "ff0070dd", "ff9d9d9d" } -- BiS, Great, Good, Option
ns.KIND_LABEL = {
	drop = "Drop", quest = "Quest", craft = "Crafted", pvp = "PvP", rep = "Reputation",
	vendor = "Vendor", world = "World drop", other = "Other",
}

-- Talent tab order per class, used to guess the spec on first login.
local TAB_ORDER = {
	DRUID = { "balance", "feral-dps", "restoration" },
	HUNTER = { "beast-mastery", "marksmanship", "survival" },
	MAGE = { "arcane", "fire", "frost" },
	PALADIN = { "holy", "protection", "retribution" },
	PRIEST = { "discipline", "holy", "shadow" },
	ROGUE = { "assassination", "combat", "subtlety" },
	SHAMAN = { "elemental", "enhancement", "restoration" },
	WARLOCK = { "affliction", "demonology", "destruction" },
	WARRIOR = { "arms", "fury", "protection" },
}

local DEFAULTS = {
	weights = { 1.0, 0.6, 0.35, 0.15 }, -- per tier: BiS, Great, Good, Option
	situationalFactor = 0.5,           -- situational picks ("BiS against Undead") count for less
	defaultChance = 0.15,              -- used when no drop chance is known
	priceSource = "dbminbuyout",
}

ns.owned = {}    -- itemID -> true (equipped or in bags)
ns.callbacks = {}

local function Print(msg)
	DEFAULT_CHAT_FRAME:AddMessage("|cff33ff99BiS List|r: " .. tostring(msg))
end
ns.Print = Print

-- ---------------------------------------------------------------------------
-- Selection
-- ---------------------------------------------------------------------------
local function GuessSpec(class)
	local order = TAB_ORDER[class]
	local data = ns.CLASSES[class]
	if not data then return nil end
	local best, bestPoints = nil, -1
	if order and type(GetTalentTabInfo) == "function" then
		for tab = 1, 3 do
			local ok, r1, r2, r3, r4, r5 = pcall(GetTalentTabInfo, tab)
			if ok then
				-- Classic returns (name, icon, points); later clients (id, name, desc, icon, points).
				local points = (type(r3) == "number" and r3) or (type(r5) == "number" and r5) or 0
				if points > bestPoints and data.specs[order[tab]] then
					best, bestPoints = order[tab], points
				end
			end
		end
	end
	return best or data.order[1]
end

function ns.GetSelection()
	local db = BisListCharDB
	local class = db.class
	if not class or not ns.CLASSES[class] then
		class = ns.playerClass
		if not ns.CLASSES[class] then
			class = nil
			for token in pairs(ns.CLASSES) do
				if not class or token < class then class = token end
			end
		end
		db.class = class
	end
	local specs = ns.CLASSES[class]
	if not db.spec or not specs.specs[db.spec] then
		db.spec = (class == ns.playerClass and GuessSpec(class)) or specs.order[1]
	end
	return class, db.spec, specs.specs[db.spec]
end

function ns.SetSelection(class, spec)
	BisListCharDB.class = class
	BisListCharDB.spec = spec
	ns.Fire()
end

-- ---------------------------------------------------------------------------
-- Ownership
-- ---------------------------------------------------------------------------
function ns.ScanOwned()
	local owned = {}
	for slot = 1, 19 do
		local ok, id = pcall(GetInventoryItemID, "player", slot)
		if ok and type(id) == "number" then owned[id] = true end
	end
	if C_Container and C_Container.GetContainerNumSlots then
		for bag = 0, 4 do
			local ok, n = pcall(C_Container.GetContainerNumSlots, bag)
			if ok and type(n) == "number" then
				for slot = 1, n do
					local ok2, id = pcall(C_Container.GetContainerItemID, bag, slot)
					if ok2 and type(id) == "number" then owned[id] = true end
				end
			end
		end
	end
	ns.owned = owned
end

-- Does the character have any of the item ids of this option (scanned or marked by hand)?
function ns.HasOption(opt)
	local manual = BisListCharDB.have
	for _, id in ipairs(opt.i) do
		if ns.owned[id] or manual[id] then return true end
	end
	return false
end

function ns.ToggleManual(opt)
	local manual = BisListCharDB.have
	local id = opt.i[1]
	manual[id] = (not manual[id]) or nil
	ns.Fire()
end

-- Marks each option of a slot with .have and .need.
-- An option is still needed when fewer than `slot.n` owned options are at least as good (same tier or better).
-- Situational options never satisfy a slot and stay needed until owned.
function ns.EvaluateSlot(slot)
	local ownedByTier = { 0, 0, 0, 0 }
	for _, opt in ipairs(slot.o) do
		opt.have = ns.HasOption(opt)
		if opt.have and not opt.sit then
			ownedByTier[opt.t] = ownedByTier[opt.t] + 1
		end
	end
	for _, opt in ipairs(slot.o) do
		if opt.have then
			opt.need = false
		elseif opt.sit then
			opt.need = true
		else
			local asGood = 0
			for tier = 1, opt.t do asGood = asGood + ownedByTier[tier] end
			opt.need = asGood < slot.n
		end
	end
end

-- ---------------------------------------------------------------------------
-- Item info
-- ---------------------------------------------------------------------------
-- Returns name, link, quality, icon, bindType; values are nil until the client has the item cached.
function ns.ItemInfo(id)
	local name, link, quality, _, _, _, _, _, _, icon, _, _, _, bindType = C_Item.GetItemInfo(id)
	if not name and C_Item.RequestLoadItemDataByID then
		pcall(C_Item.RequestLoadItemDataByID, id)
	end
	return name, link, quality, icon, bindType
end

-- Returns name, icon, link for a spell id (enchants are spells); nil until the client knows the spell.
function ns.SpellInfo(id)
	local name, icon, link
	if C_Spell and C_Spell.GetSpellInfo then
		local ok, info = pcall(C_Spell.GetSpellInfo, id)
		if ok and type(info) == "table" then name, icon = info.name, info.iconID end
	elseif type(GetSpellInfo) == "function" then
		local ok, n, _, i = pcall(GetSpellInfo, id)
		if ok then name, icon = n, i end
	end
	local getLink = (C_Spell and C_Spell.GetSpellLink) or GetSpellLink
	if type(getLink) == "function" then
		local ok, l = pcall(getLink, id)
		if ok and type(l) == "string" then link = l end
	end
	return name, icon, link
end

-- How many of an item the character has, bank included.
function ns.ItemCount(id)
	local count = (C_Item and C_Item.GetItemCount) or GetItemCount
	if type(count) ~= "function" then return 0 end
	local ok, n = pcall(count, id, true)
	return (ok and type(n) == "number") and n or 0
end

-- Enchants cannot be read from gear, so they are ticked off by hand (per character).
function ns.ExtraKey(group, opt)
	return group.l .. "|" .. (opt.sp and ("s" .. opt.sp) or ("i" .. opt.i[1]))
end

function ns.ToggleDone(key)
	local done = BisListCharDB.done
	done[key] = (not done[key]) or nil
	ns.Fire()
end

function ns.IsBoE(opt)
	local _, _, _, _, bindType = ns.ItemInfo(opt.i[1])
	if bindType ~= nil then
		return bindType == 2
	end
	local text = opt.s.x
	return text ~= nil and (text:lower():find("boe", 1, true) ~= nil or text:lower():find("bind on equip", 1, true) ~= nil)
end

-- ---------------------------------------------------------------------------
-- Prices (TradeSkillMaster)
-- ---------------------------------------------------------------------------
local PRICE_FALLBACK = { "dbminbuyout", "dbmarket", "dbregionmarketavg" }

function ns.HasTSM()
	return type(TSM_API) == "table" and type(TSM_API.GetCustomPriceValue) == "function"
end

-- Returns copper value and the TSM source it came from, or nil.
function ns.GetPrice(itemID)
	if not ns.HasTSM() then return nil end
	local itemString = "i:" .. itemID
	local function try(source)
		local ok, value = pcall(TSM_API.GetCustomPriceValue, source, itemString)
		if ok and type(value) == "number" and value > 0 then return value end
	end
	local value = try(BisListDB.priceSource)
	if value then return value, BisListDB.priceSource end
	for _, source in ipairs(PRICE_FALLBACK) do
		value = try(source)
		if value then return value, source end
	end
	return nil
end

-- Price of a crafting material: auction price, or the vendor price for things like dyes and vials.
function ns.GetMatPrice(itemID)
	local price = ns.GetPrice(itemID)
	if price then return price end
	if not ns.HasTSM() then return nil end
	local ok, value = pcall(TSM_API.GetCustomPriceValue, "vendorbuy", "i:" .. itemID)
	if ok and type(value) == "number" and value > 0 then return value end
	return nil
end

-- Cost of an enchant or consumable option: its materials (opt.m) or, for an item, the item itself.
-- Returns total copper (nil when nothing has a price) and how many materials have no price.
function ns.OptionCost(opt)
	if not ns.HasTSM() then return nil, 0 end
	if not opt.m then
		if opt.i then return (ns.GetPrice(opt.i[1])), 0 end
		return nil, 0
	end
	local total, missing = 0, 0
	for _, mat in ipairs(opt.m) do
		local price = ns.GetMatPrice(mat[1])
		if price then total = total + price * mat[2] else missing = missing + 1 end
	end
	if missing == #opt.m then return nil, missing end
	return total, missing
end

function ns.FormatMoney(copper)
	if not copper then return "|cff808080no price|r" end
	local gold = math.floor(copper / 10000)
	local silver = math.floor((copper % 10000) / 100)
	if gold > 0 then
		return ("|cffffd100%d|rg |cffc7c7cf%d|rs"):format(gold, silver)
	end
	return ("|cffc7c7cf%d|rs |cffeda55f%d|rc"):format(silver, copper % 100)
end

-- ---------------------------------------------------------------------------
-- Scoring
-- ---------------------------------------------------------------------------
function ns.OptionWeight(opt)
	local w = BisListDB.weights[opt.t] or 0
	if opt.sit then w = w * BisListDB.situationalFactor end
	return w
end

-- Builds the dungeon priority list for a spec:
-- { { name, score, count, bosses = { { name, score, items = { {opt, slot, score, chance, known} } } } } }, best first.
function ns.BuildDungeons(spec)
	local byName, list = {}, {}
	for _, slot in ipairs(spec.slots) do
		ns.EvaluateSlot(slot)
		for _, opt in ipairs(slot.o) do
			local src = opt.s
			if opt.need and src.z then
				local chance, known = src.c, src.c ~= nil
				if src.k == "quest" then
					chance, known = 1, true
				elseif not chance then
					chance = BisListDB.defaultChance
				end
				-- Priority depends only on the item's rank in the BiS list; the drop chance is display-only.
				local score = ns.OptionWeight(opt)
				local dungeon = byName[src.z]
				if not dungeon then
					dungeon = { name = src.z, score = 0, count = 0, bosses = {}, bossByName = {} }
					byName[src.z] = dungeon
					list[#list + 1] = dungeon
				end
				local bossName = (src.k == "quest" and "Quest rewards") or src.b or "Various / trash"
				local boss = dungeon.bossByName[bossName]
				if not boss then
					boss = { name = bossName, score = 0, items = {} }
					dungeon.bossByName[bossName] = boss
					dungeon.bosses[#dungeon.bosses + 1] = boss
				end
				boss.items[#boss.items + 1] = { opt = opt, slot = slot, score = score, chance = chance, known = known }
				boss.score = boss.score + score
				dungeon.score = dungeon.score + score
				dungeon.count = dungeon.count + 1
			end
		end
	end
	table.sort(list, function(a, b)
		if a.score ~= b.score then return a.score > b.score end
		return a.name < b.name
	end)
	for _, dungeon in ipairs(list) do
		table.sort(dungeon.bosses, function(a, b)
			if a.score ~= b.score then return a.score > b.score end
			return a.name < b.name
		end)
		for _, boss in ipairs(dungeon.bosses) do
			table.sort(boss.items, function(a, b) return a.score > b.score end)
		end
	end
	return list
end

-- Needed quest rewards that are not tied to a dungeon, grouped by quest:
-- { { name, area, score, items = { {opt, slot} } } }, most valuable quest first.
function ns.BuildQuests(spec)
	local byName, list = {}, {}
	for _, slot in ipairs(spec.slots) do
		ns.EvaluateSlot(slot)
		for _, opt in ipairs(slot.o) do
			local src = opt.s
			if opt.need and src.k == "quest" and not src.z then
				local name = src.q or src.x or "Unknown quest"
				local quest = byName[name]
				if not quest then
					quest = { name = name, area = src.a, score = 0, items = {} }
					byName[name] = quest
					list[#list + 1] = quest
				end
				quest.items[#quest.items + 1] = { opt = opt, slot = slot }
				quest.score = quest.score + ns.OptionWeight(opt)
			end
		end
	end
	table.sort(list, function(a, b)
		if a.score ~= b.score then return a.score > b.score end
		return a.name < b.name
	end)
	return list
end

-- Needed options of one source kind, grouped by keyFunc(source):
-- { { name, score, items = { {opt, slot} } } }, most valuable group first.
function ns.BuildGroups(spec, kind, keyFunc, fallback)
	local byName, list = {}, {}
	for _, slot in ipairs(spec.slots) do
		ns.EvaluateSlot(slot)
		for _, opt in ipairs(slot.o) do
			if opt.need and opt.s.k == kind then
				local name = keyFunc(opt.s) or fallback
				local group = byName[name]
				if not group then
					group = { name = name, score = 0, items = {} }
					byName[name] = group
					list[#list + 1] = group
				end
				group.items[#group.items + 1] = { opt = opt, slot = slot }
				group.score = group.score + ns.OptionWeight(opt)
			end
		end
	end
	table.sort(list, function(a, b)
		if a.score ~= b.score then return a.score > b.score end
		return a.name < b.name
	end)
	return list
end

-- Needed BoE options for a spec: { {opt, slot, price, source} }, best tier first, then cheapest.
function ns.BuildBoE(spec)
	local list = {}
	for _, slot in ipairs(spec.slots) do
		ns.EvaluateSlot(slot)
		for _, opt in ipairs(slot.o) do
			if opt.need and ns.IsBoE(opt) then
				local price, source
				for _, id in ipairs(opt.i) do
					local p, s = ns.GetPrice(id)
					if p and (not price or p < price) then price, source = p, s end
				end
				list[#list + 1] = { opt = opt, slot = slot, price = price, source = source }
			end
		end
	end
	table.sort(list, function(a, b)
		if a.opt.t ~= b.opt.t then return a.opt.t < b.opt.t end
		if (a.price ~= nil) ~= (b.price ~= nil) then return a.price ~= nil end
		if a.price and b.price and a.price ~= b.price then return a.price < b.price end
		return a.opt.n < b.opt.n
	end)
	return list
end

-- ---------------------------------------------------------------------------
-- Events
-- ---------------------------------------------------------------------------
function ns.OnChange(func)
	ns.callbacks[#ns.callbacks + 1] = func
end

function ns.Fire()
	for _, func in ipairs(ns.callbacks) do func() end
end

local pending = false
local function QueueRefresh(rescan)
	if rescan then ns.needScan = true end
	if pending then return end
	pending = true
	C_Timer.After(0.3, function()
		pending = false
		if ns.needScan then
			ns.needScan = false
			ns.ScanOwned()
		end
		ns.Fire()
	end)
end
ns.QueueRefresh = QueueRefresh

local frame = CreateFrame("Frame")
frame:RegisterEvent("ADDON_LOADED")
frame:RegisterEvent("PLAYER_LOGIN")
frame:RegisterEvent("BAG_UPDATE_DELAYED")
frame:RegisterEvent("PLAYER_EQUIPMENT_CHANGED")
frame:RegisterEvent("GET_ITEM_INFO_RECEIVED")
frame:SetScript("OnEvent", function(_, event, arg1)
	if event == "ADDON_LOADED" then
		if arg1 ~= ADDON then return end
		BisListDB = BisListDB or {}
		for key, value in pairs(DEFAULTS) do
			if BisListDB[key] == nil then
				BisListDB[key] = type(value) == "table" and { unpack(value) } or value
			end
		end
		BisListCharDB = BisListCharDB or {}
		BisListCharDB.have = BisListCharDB.have or {}
		BisListCharDB.collapsed = BisListCharDB.collapsed or {}
		BisListCharDB.done = BisListCharDB.done or {}
	elseif event == "PLAYER_LOGIN" then
		local _, class = UnitClass("player")
		ns.playerClass = class
		ns.ScanOwned()
		Print("loaded. Type |cffffff00/bis|r to open.")
	elseif event == "GET_ITEM_INFO_RECEIVED" then
		if ns.IsShown and ns.IsShown() then QueueRefresh(false) end
	else
		QueueRefresh(true)
	end
end)

SLASH_BISLIST1 = "/bis"
SLASH_BISLIST2 = "/bislist"
SlashCmdList["BISLIST"] = function(msg)
	msg = (msg or ""):lower():match("^%s*(.-)%s*$")
	if msg == "reset" then
		BisListCharDB.have = {}
		BisListCharDB.done = {}
		BisListCharDB.class, BisListCharDB.spec = nil, nil
		ns.Fire()
		Print("selection and manual marks reset.")
	elseif msg == "minimap" then
		ns.ToggleMinimapButton()
	else
		ns.Toggle()
	end
end

function BisList_OnAddonCompartmentClick()
	ns.Toggle()
end
