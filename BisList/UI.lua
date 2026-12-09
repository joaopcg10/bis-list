-- BiS List: main window. Three tabs: Gear (with sub-tabs BiS list, Dungeons, Quests, Reputation, Crafted, BoE),
-- Consumables and Enchants.
local ADDON, ns = ...

local WIDTH, HEIGHT, ROW_HEIGHT = 840, 600, 24
local WHITE = "Interface\\Buttons\\WHITE8x8"
local CHECK = "|TInterface\\RaidFrame\\ReadyCheck-Ready:14:14|t"
local ADDON_ICON = "Interface\\Icons\\INV_Misc_Note_01"
local CLASS_NAMES = {
	DRUID = "Druid", HUNTER = "Hunter", MAGE = "Mage", PALADIN = "Paladin", PRIEST = "Priest",
	ROGUE = "Rogue", SHAMAN = "Shaman", WARLOCK = "Warlock", WARRIOR = "Warrior",
}
-- Top-level tabs. "gear" shows the GEAR_TABS row underneath; the other two are a list of their own.
local TABS = {
	{ key = "gear", label = "Gear" },
	{ key = "consumables", label = "Consumables", columns = { "RANK", "ITEM", "EFFECT", "HAVE / PRICE" } },
	{ key = "enchants", label = "Enchants", columns = { "RANK", "ENCHANT", "EFFECT", "MATERIALS" } },
}
local GEAR_TABS = {
	{ key = "bis", label = "BiS List", columns = { "RANK", "ITEM", "SOURCE", "STATUS" } },
	{ key = "dungeons", label = "Dungeons", columns = { "RANK", "ITEM", "SLOT", "DROP CHANCE" } },
	{ key = "quests", label = "Quests", columns = { "RANK", "ITEM", "SLOT", "" } },
	{ key = "rep", label = "Reputation", columns = { "RANK", "ITEM", "SLOT", "STANDING" } },
	{ key = "craft", label = "Crafted", columns = { "RANK", "ITEM", "SLOT", "PRICE" } },
	{ key = "boe", label = "BoE Items", columns = { "RANK", "ITEM", "SLOT", "PRICE" } },
}
local SUBTAB_ROW = 26 -- height of the Gear sub-tab row; the list starts this much lower while it shows
local QUESTION_ICON = "Interface\\Icons\\INV_Misc_QuestionMark"
-- Column x offsets and widths for item rows.
local COL = { rankX = 34, rankW = 132, nameX = 170, nameW = 240, srcX = 416, srcW = 280, rightW = 110 }
local KIND_COLOR = {
	drop = "ffe6806b", quest = "ffffd100", craft = "ff7fd4ff", pvp = "ffd76bff", rep = "ff6be69a",
	vendor = "ffc8b27a", world = "ff8fb5ff", other = "ffaaaaaa",
}
local TIER_RGB = { { 1, 0.5, 0 }, { 0.64, 0.21, 0.93 }, { 0, 0.44, 0.87 }, { 0.5, 0.5, 0.5 } }

local main, content, rows, menu, footer
local activeTop, activeGear = "gear", "bis"
local activeTab = "bis" -- the list being shown: a GEAR_TABS key, "consumables" or "enchants"
local accent = { 1, 0.82, 0 }

-- ---------------------------------------------------------------------------
-- Drawing helpers
-- ---------------------------------------------------------------------------
local function Fill(parent, layer, r, g, b, a)
	local t = parent:CreateTexture(nil, layer or "BACKGROUND")
	t:SetColorTexture(r, g, b, a or 1)
	return t
end

-- 1px outline around a frame.
local function Outline(frame, r, g, b, a)
	local edges = {}
	for i = 1, 4 do edges[i] = Fill(frame, "BORDER", r, g, b, a) end
	edges[1]:SetPoint("TOPLEFT"); edges[1]:SetPoint("TOPRIGHT"); edges[1]:SetHeight(1)
	edges[2]:SetPoint("BOTTOMLEFT"); edges[2]:SetPoint("BOTTOMRIGHT"); edges[2]:SetHeight(1)
	edges[3]:SetPoint("TOPLEFT"); edges[3]:SetPoint("BOTTOMLEFT"); edges[3]:SetWidth(1)
	edges[4]:SetPoint("TOPRIGHT"); edges[4]:SetPoint("BOTTOMRIGHT"); edges[4]:SetWidth(1)
	frame.edges = edges
	return edges
end

local function SetOutlineColor(frame, r, g, b, a)
	for _, edge in ipairs(frame.edges) do edge:SetColorTexture(r, g, b, a or 1) end
end

-- Flat button with a hover state.
local function FlatButton(parent, width, height, text)
	local b = CreateFrame("Button", nil, parent)
	b:SetSize(width, height)
	b.bg = Fill(b, "BACKGROUND", 0.13, 0.13, 0.17, 1)
	b.bg:SetAllPoints()
	Outline(b, 0.25, 0.25, 0.3, 1)
	b.label = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	b.label:SetPoint("LEFT", 8, 0)
	b.label:SetPoint("RIGHT", -8, 0)
	b.label:SetJustifyH("CENTER")
	b.label:SetWordWrap(false)
	b.label:SetText(text or "")
	b:SetScript("OnEnter", function(self) self.bg:SetColorTexture(0.2, 0.2, 0.26, 1) end)
	b:SetScript("OnLeave", function(self) self.bg:SetColorTexture(0.13, 0.13, 0.17, 1) end)
	return b
end

local function ClassColor(class)
	local c = RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
	if c then return c.r, c.g, c.b end
	return 1, 0.82, 0
end

local function Hex(r, g, b)
	return ("ff%02x%02x%02x"):format(math.floor(r * 255 + 0.5), math.floor(g * 255 + 0.5), math.floor(b * 255 + 0.5))
end

-- ---------------------------------------------------------------------------
-- Popup menu (class / spec pickers)
-- ---------------------------------------------------------------------------
local function ShowMenu(anchor, entries)
	if not menu then
		menu = CreateFrame("Frame", nil, main)
		menu:SetFrameStrata("DIALOG")
		menu:EnableMouse(true)
		local bg = Fill(menu, "BACKGROUND", 0.08, 0.08, 0.1, 0.98)
		bg:SetAllPoints()
		Outline(menu, 0.3, 0.3, 0.36, 1)
		menu.buttons = {}
	end
	if menu:IsShown() and menu.anchor == anchor then
		menu:Hide()
		return
	end
	menu.anchor = anchor
	for _, b in ipairs(menu.buttons) do b:Hide() end
	local width = anchor:GetWidth() or 120
	if type(width) ~= "number" then width = 120 end
	for i, entry in ipairs(entries) do
		local b = menu.buttons[i]
		if not b then
			b = CreateFrame("Button", nil, menu)
			b:SetHeight(22)
			b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
			b.text:SetPoint("LEFT", 10, 0)
			b.mark = Fill(b, "ARTWORK", 1, 1, 1, 1)
			b.mark:SetSize(3, 14)
			b.mark:SetPoint("LEFT", 2, 0)
			local hl = b:CreateTexture(nil, "HIGHLIGHT")
			hl:SetAllPoints()
			hl:SetColorTexture(1, 1, 1, 0.12)
			menu.buttons[i] = b
		end
		b.text:SetText(entry.text)
		if entry.selected then
			b.mark:SetColorTexture(accent[1], accent[2], accent[3], 1)
			b.mark:Show()
		else
			b.mark:Hide()
		end
		b:SetScript("OnClick", function()
			menu:Hide()
			entry.func()
		end)
		b:ClearAllPoints()
		b:SetPoint("TOPLEFT", 1, -1 - (i - 1) * 22)
		b:SetPoint("RIGHT", -1, 0)
		b:Show()
		local w = b.text:GetStringWidth()
		if type(w) == "number" then width = math.max(width, w + 28) end
	end
	menu:SetSize(width, #entries * 22 + 2)
	menu:ClearAllPoints()
	menu:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -2)
	menu:Show()
end

-- ---------------------------------------------------------------------------
-- Row text
-- ---------------------------------------------------------------------------
local function ItemNameText(opt)
	local name, _, quality = ns.ItemInfo(opt.i[1])
	name = name or opt.n
	local color = "ffffffff"
	if quality and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality] then
		local c = ITEM_QUALITY_COLORS[quality]
		color = Hex(c.r, c.g, c.b)
	end
	local text = "|c" .. color .. name .. "|r"
	if #opt.i > 1 then text = text .. " |cff808080(+" .. (#opt.i - 1) .. ")|r" end
	return text, quality
end

local function SourceText(src)
	local label = ns.KIND_LABEL[src.k] or src.k
	local where
	local place = src.z or src.a
	if src.q then
		where = src.q .. (place and (" (" .. place .. ")") or "")
	elseif src.z then
		where = src.b and (src.b .. " - " .. src.z) or src.z
	else
		where = src.x
	end
	local tag = "|c" .. (KIND_COLOR[src.k] or "ffaaaaaa") .. label .. "|r"
	if where and where ~= "" and where:lower() ~= label:lower() then
		return tag .. "  |cffd0d0d0" .. where .. "|r"
	end
	return tag
end

local function RankText(opt)
	return "|c" .. (ns.TIER_COLOR[opt.t] or "ffffffff") .. opt.r .. "|r"
end

-- ---------------------------------------------------------------------------
-- Rows
-- ---------------------------------------------------------------------------
local function Row_OnEnter(self)
	local d = self.data
	if not d then return end
	self.hover:Show()
	local opt = d.opt
	if not opt then return end
	GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
	local ok
	if opt.sp then
		ok = pcall(GameTooltip.SetHyperlink, GameTooltip, "spell:" .. opt.sp)
	else
		local _, link = ns.ItemInfo(opt.i[1])
		ok = pcall(GameTooltip.SetHyperlink, GameTooltip, link or ("item:" .. opt.i[1]))
	end
	if not ok then GameTooltip:SetText(opt.n) end
	-- Gear options keep Wowhead's note on the source; enchants and consumables on the option itself.
	local note = (opt.s and opt.s.x) or opt.x
	if note or opt.q then GameTooltip:AddLine(" ") end
	if note then GameTooltip:AddLine("Wowhead: " .. note, 0.7, 0.7, 0.7, true) end
	if opt.q then GameTooltip:AddLine("Requires: " .. opt.q, 0.7, 0.7, 0.7, true) end
	if opt.m then
		GameTooltip:AddLine(" ")
		GameTooltip:AddLine("Materials:", 1, 0.82, 0)
		for _, mat in ipairs(opt.m) do
			local matName = ns.ItemInfo(mat[1]) or mat[3]
			local price = ns.GetMatPrice(mat[1])
			GameTooltip:AddDoubleLine(mat[2] .. "x " .. matName, price and ns.FormatMoney(price * mat[2]) or "|cff808080no price|r", 0.9, 0.9, 0.9)
		end
		local total, missing = ns.OptionCost(opt)
		if total then
			GameTooltip:AddDoubleLine("Total" .. (missing > 0 and (" (" .. missing .. " without a price)") or ""), ns.FormatMoney(total), 1, 0.82, 0)
		end
	end
	for i = 2, opt.i and #opt.i or 0 do
		local altName = ns.ItemInfo(opt.i[i])
		GameTooltip:AddLine("Variant: " .. (altName or ("item " .. opt.i[i])), 0.7, 0.7, 0.7)
	end
	GameTooltip:AddLine(d.hint or "Shift-click to link. Right-click to mark as obtained.", 0.4, 0.8, 0.4, true)
	GameTooltip:Show()
end

local function Row_OnLeave(self)
	self.hover:Hide()
	GameTooltip:Hide()
end

local function Row_OnClick(self, button)
	local d = self.data
	if not d then return end
	if d.toggle then
		d.toggle()
		return
	end
	if not d.opt then return end
	if button == "RightButton" then
		if d.mark then
			d.mark()
		elseif d.opt.s then -- gear option
			ns.ToggleManual(d.opt)
		end
	elseif IsShiftKeyDown() then
		local link, _
		if d.opt.sp then
			_, _, link = ns.SpellInfo(d.opt.sp)
		else
			_, link = ns.ItemInfo(d.opt.i[1])
		end
		if link and ChatEdit_InsertLink then ChatEdit_InsertLink(link) end
	end
end

local function GetRow(index)
	local row = rows[index]
	if row then return row end
	row = CreateFrame("Button", nil, content)
	row:SetHeight(ROW_HEIGHT)
	row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	row.bg = Fill(row, "BACKGROUND", 0, 0, 0, 0)
	row.bg:SetAllPoints()
	row.bar = Fill(row, "BORDER", 1, 1, 1, 0.2) -- score bar on dungeon headers
	row.bar:SetPoint("TOPLEFT")
	row.bar:SetPoint("BOTTOMLEFT")
	row.stripe = Fill(row, "ARTWORK", 1, 1, 1, 1) -- tier / accent stripe on the left edge
	row.stripe:SetPoint("TOPLEFT", 0, -1)
	row.stripe:SetPoint("BOTTOMLEFT", 0, 1)
	row.stripe:SetWidth(3)
	row.hover = Fill(row, "ARTWORK", 1, 1, 1, 0.07)
	row.hover:SetAllPoints()
	row.hover:Hide()
	row.iconBorder = Fill(row, "ARTWORK", 0, 0, 0, 1)
	row.iconBorder:SetSize(20, 20)
	row.icon = row:CreateTexture(nil, "OVERLAY")
	row.icon:SetSize(18, 18)
	row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	row.cols = {}
	for i = 1, 4 do
		local fs = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		fs:SetJustifyH(i == 4 and "RIGHT" or "LEFT")
		fs:SetWordWrap(false)
		row.cols[i] = fs
	end
	row:SetScript("OnEnter", Row_OnEnter)
	row:SetScript("OnLeave", Row_OnLeave)
	row:SetScript("OnClick", Row_OnClick)
	rows[index] = row
	return row
end

-- d: { header, sub, indent, icon, quality, c1..c4, opt, toggle, dim, have, bar (0..1) }
local function LayoutRow(index, d)
	local row = GetRow(index)
	row.data = d
	row:ClearAllPoints()
	row:SetPoint("TOPLEFT", 0, -(index - 1) * ROW_HEIGHT)
	row:SetPoint("RIGHT", content, "RIGHT", 0, 0)
	local c = row.cols
	for i = 1, 4 do c[i]:ClearAllPoints() end
	row.icon:Hide()
	row.iconBorder:Hide()
	row.bar:Hide()

	if d.header then
		row.bg:SetColorTexture(0.14, 0.14, 0.19, 1)
		row.stripe:SetColorTexture(accent[1], accent[2], accent[3], 1)
		row.stripe:Show()
		if d.bar then
			row.bar:SetColorTexture(accent[1], accent[2], accent[3], 0.22)
			row.bar:SetWidth(math.max(1, (WIDTH - 46) * d.bar))
			row.bar:Show()
		end
		c[1]:SetFontObject("GameFontNormal")
		c[1]:SetPoint("LEFT", 12, 0)
		c[1]:SetWidth(WIDTH - 320)
		c[4]:SetWidth(250)
	elseif d.sub then
		row.bg:SetColorTexture(0.1, 0.1, 0.13, 1)
		row.stripe:Hide()
		c[1]:SetFontObject("GameFontHighlightSmall")
		c[1]:SetPoint("LEFT", 12 + (d.indent or 0) * 14, 0)
		c[1]:SetWidth(WIDTH - 320)
		c[4]:SetWidth(250)
	else
		if d.have then
			row.bg:SetColorTexture(0.1, 0.32, 0.12, 0.28)
		else
			row.bg:SetColorTexture(1, 1, 1, index % 2 == 0 and 0.025 or 0)
		end
		local tier = d.opt and TIER_RGB[d.opt.t]
		if tier then
			row.stripe:SetColorTexture(tier[1], tier[2], tier[3], 1)
			row.stripe:Show()
		else
			row.stripe:Hide()
		end
		if d.icon then
			local q = d.quality and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[d.quality]
			if q then row.iconBorder:SetColorTexture(q.r, q.g, q.b, 1) else row.iconBorder:SetColorTexture(0.3, 0.3, 0.3, 1) end
			row.iconBorder:ClearAllPoints()
			row.iconBorder:SetPoint("LEFT", 9, 0)
			row.iconBorder:Show()
			row.icon:SetTexture(d.icon)
			row.icon:ClearAllPoints()
			row.icon:SetPoint("CENTER", row.iconBorder, "CENTER", 0, 0)
			row.icon:Show()
		end
		c[1]:SetFontObject("GameFontHighlightSmall")
		c[1]:SetPoint("LEFT", COL.rankX, 0)
		c[1]:SetWidth(COL.rankW)
		c[2]:SetPoint("LEFT", COL.nameX, 0)
		c[2]:SetWidth(COL.nameW)
		c[3]:SetPoint("LEFT", COL.srcX, 0)
		c[3]:SetWidth(COL.srcW)
		c[4]:SetWidth(COL.rightW)
	end
	c[4]:SetPoint("RIGHT", -10, 0)
	local plain = not (d.header or d.sub)
	c[1]:SetText(d.c1 or "")
	c[2]:SetText(plain and d.c2 or "")
	c[3]:SetText(plain and d.c3 or "")
	c[4]:SetText(d.c4 or "")
	row:SetAlpha(d.dim and 0.4 or 1)
	row.hover:Hide()
	row:Show()
end

-- ---------------------------------------------------------------------------
-- Tab contents
-- ---------------------------------------------------------------------------
local function ItemRow(opt, extra)
	local _, _, _, icon = ns.ItemInfo(opt.i[1])
	local nameText, quality = ItemNameText(opt)
	local d = {
		icon = icon or QUESTION_ICON,
		quality = quality,
		c1 = RankText(opt),
		c2 = nameText,
		c3 = SourceText(opt.s),
		opt = opt,
	}
	if extra then for k, v in pairs(extra) do d[k] = v end end
	return d
end

-- Row for an enchant or consumable option: an item (opt.i) or a spell (opt.sp), with Wowhead's note.
local function ExtraRow(opt, extra)
	local icon, nameText, quality
	if opt.i then
		local _, _, _, itemIcon = ns.ItemInfo(opt.i[1])
		icon = itemIcon
		nameText, quality = ItemNameText(opt)
	else
		local name, spellIcon = ns.SpellInfo(opt.sp)
		icon = spellIcon
		nameText = "|cff71d5ff" .. (name or opt.n) .. "|r"
	end
	local d = {
		icon = icon or QUESTION_ICON,
		quality = quality,
		c1 = RankText(opt),
		c2 = nameText,
		c3 = opt.x and ("|cffd0d0d0" .. opt.x .. "|r") or "",
		opt = opt,
	}
	for k, v in pairs(extra) do d[k] = v end
	return d
end

-- Folding: every group header can be collapsed. State is kept per character and per tab.
local function IsOpen(name, default)
	local db = BisListCharDB
	db.collapseAll = db.collapseAll or {}
	local state = db.collapsed[activeTab .. ":" .. name]
	if state ~= nil then return not state end
	local all = db.collapseAll[activeTab]
	if all ~= nil then return not all end
	return default
end

-- Returns the +/- prefix for a header and the function that flips it.
local function Fold(name, open)
	return "|cffffffff" .. (open and "-" or "+") .. "|r  ", function()
		BisListCharDB.collapsed[activeTab .. ":" .. name] = open
		ns.Fire()
	end
end

local function SetAllCollapsed(collapse)
	local db = BisListCharDB
	db.collapseAll = db.collapseAll or {}
	db.collapseAll[activeTab] = collapse
	local prefix = activeTab .. ":"
	for key in pairs(db.collapsed) do
		if key:sub(1, #prefix) == prefix then db.collapsed[key] = nil end
	end
	ns.Fire()
end

local function BuildBisRows(spec, out)
	local hideOwned = BisListCharDB.hideDone
	for _, slot in ipairs(spec.slots) do
		ns.EvaluateSlot(slot)
		local needed = 0
		for _, opt in ipairs(slot.o) do
			if opt.need then needed = needed + 1 end
		end
		local done = needed == 0
		if not (hideOwned and done) then
			local open = IsOpen(slot.k, true)
			local prefix, toggle = Fold(slot.k, open)
			out[#out + 1] = {
				header = true,
				c1 = prefix .. slot.l,
				c4 = done and (CHECK .. " |cff40ff40done|r") or ("|cffd0d0d0" .. needed .. " upgrade" .. (needed == 1 and "" or "s") .. " left|r"),
				toggle = toggle,
			}
			for _, opt in ipairs(slot.o) do
				if open and not (hideOwned and not opt.need and not opt.have) then
					local status = ""
					if opt.have then
						status = CHECK .. " |cff40ff40have|r"
					elseif not opt.need then
						status = "|cff808080not needed|r"
					elseif ns.IsBoE(opt) then
						local price = ns.GetPrice(opt.i[1])
						status = price and ns.FormatMoney(price) or "|cff66ccffBoE|r"
					end
					out[#out + 1] = ItemRow(opt, { c4 = status, have = opt.have, dim = not opt.need and not opt.have })
				end
			end
		end
	end
	return "Options are in Wowhead's order. Greyed-out rows are no better than what you already have."
end

local function BuildDungeonRows(spec, out)
	local dungeons = ns.BuildDungeons(spec)
	if #dungeons == 0 then
		out[#out + 1] = { sub = true, c1 = "Nothing left to farm in dungeons for this list." }
	end
	local top = dungeons[1] and dungeons[1].score or 1
	if top <= 0 then top = 1 end
	for rank, dungeon in ipairs(dungeons) do
		local open = IsOpen(dungeon.name, rank == 1)
		local prefix, toggle = Fold(dungeon.name, open)
		out[#out + 1] = {
			header = true,
			bar = dungeon.score / top,
			c1 = ("%s%d. %s"):format(prefix, rank, dungeon.name),
			c4 = ("|cffd0d0d0%d item%s|r   |cffffd100%.2f|r"):format(dungeon.count, dungeon.count == 1 and "" or "s", dungeon.score),
			toggle = toggle,
		}
		if open then
			for _, boss in ipairs(dungeon.bosses) do
				out[#out + 1] = { sub = true, indent = 1, c1 = "|cffe0e0e0" .. boss.name .. "|r", c4 = ("|cff909090%.2f|r"):format(boss.score) }
				for _, entry in ipairs(boss.items) do
					local chance
					if entry.opt.s.k == "quest" then
						chance = "|cffffd100quest|r"
					else
						chance = ("%s%d%%"):format(entry.known and "" or "|cff909090~|r", math.floor(entry.chance * 100 + 0.5))
					end
					out[#out + 1] = ItemRow(entry.opt, { c3 = "|cffd0d0d0" .. entry.slot.l .. "|r", c4 = chance })
				end
			end
		end
	end
	return "Score = sum of rank weights for items you still need. Drop chance is shown for information; ~ marks an assumed one."
end

local function BuildQuestRows(spec, out)
	local quests = ns.BuildQuests(spec)
	if #quests == 0 then
		out[#out + 1] = { sub = true, c1 = "No quest rewards left to get outside dungeons for this list." }
	end
	local top = quests[1] and quests[1].score or 1
	if top <= 0 then top = 1 end
	for _, quest in ipairs(quests) do
		local open = IsOpen(quest.name, true)
		local prefix, toggle = Fold(quest.name, open)
		out[#out + 1] = {
			header = true,
			bar = quest.score / top,
			c1 = prefix .. quest.name .. (quest.area and ("  |cffb0b0b0" .. quest.area .. "|r") or ""),
			c4 = ("|cffd0d0d0%d item%s|r"):format(#quest.items, #quest.items == 1 and "" or "s"),
			toggle = toggle,
		}
		for _, entry in ipairs(open and quest.items or {}) do
			local detail = entry.opt.s.x
			out[#out + 1] = ItemRow(entry.opt, {
				c3 = "|cffd0d0d0" .. entry.slot.l .. "|r" .. ((detail and detail ~= quest.name) and ("  |cff909090" .. detail .. "|r") or ""),
				c4 = "",
			})
		end
	end
	return "Quest rewards you still need that are not dungeon quests. Dungeon quests are on the Dungeons tab."
end

local STANDING_COLOR = { Exalted = "ff00ffcc", Revered = "ff00ff88", Honored = "ff00ff00", Friendly = "ff80ff00" }

-- Shared layout for the Reputation and Crafted tabs: a header per group, item rows below.
local function BuildGroupRows(out, groups, emptyText, rightText)
	if #groups == 0 then
		out[#out + 1] = { sub = true, c1 = emptyText }
	end
	local top = groups[1] and groups[1].score or 1
	if top <= 0 then top = 1 end
	for _, group in ipairs(groups) do
		local open = IsOpen(group.name, true)
		local prefix, toggle = Fold(group.name, open)
		out[#out + 1] = {
			header = true,
			bar = group.score / top,
			c1 = prefix .. group.name,
			c4 = ("|cffd0d0d0%d item%s|r"):format(#group.items, #group.items == 1 and "" or "s"),
			toggle = toggle,
		}
		for _, entry in ipairs(open and group.items or {}) do
			out[#out + 1] = ItemRow(entry.opt, {
				c3 = "|cffd0d0d0" .. entry.slot.l .. "|r",
				c4 = rightText(entry.opt),
			})
		end
	end
end

local function BuildRepRows(spec, out)
	local groups = ns.BuildGroups(spec, "rep", function(src) return src.f end, "Other reputation")
	BuildGroupRows(out, groups, "No reputation rewards left to get for this list.", function(opt)
		local standing = opt.s.st
		if not standing then return "" end
		return "|c" .. (STANDING_COLOR[standing] or "ffffffff") .. standing .. "|r"
	end)
	return "Items sold by a faction once you reach the listed standing. Hover an item for Wowhead's full note."
end

local function BuildCraftRows(spec, out)
	local groups = ns.BuildGroups(spec, "craft", function(src) return src.p end, "Other professions")
	BuildGroupRows(out, groups, "No crafted items left to get for this list.", function(opt)
		if not ns.IsBoE(opt) then return "|cff808080bind on pickup|r" end
		if not ns.HasTSM() then return "|cff66ccffBoE|r" end
		return ns.FormatMoney((ns.GetPrice(opt.i[1])))
	end)
	return "Crafted items, by profession. Bind-on-pickup ones need the profession yourself; BoE ones show the TSM price."
end

local function BuildBoeRows(spec, out)
	local list = ns.BuildBoE(spec)
	if #list == 0 then
		out[#out + 1] = { sub = true, c1 = "No BoE upgrades left in this list (or item data is still loading)." }
	end
	local bestPerSlot, total, missing = {}, 0, 0
	-- Group by slot (list order is best tier first, then cheapest, and is kept inside each group).
	local bySlot, slotOrder = {}, {}
	for _, entry in ipairs(list) do
		if not bySlot[entry.slot] then
			bySlot[entry.slot] = {}
			slotOrder[#slotOrder + 1] = entry.slot
		end
		table.insert(bySlot[entry.slot], entry)
	end
	local open = true
	local ordered = {}
	for _, slot in ipairs(spec.slots) do
		for _, entry in ipairs(bySlot[slot] or {}) do ordered[#ordered + 1] = entry end
	end
	local lastSlot
	for _, entry in ipairs(ordered) do
		if entry.slot ~= lastSlot then
			lastSlot = entry.slot
			open = IsOpen(entry.slot.k, true)
			local prefix, toggle = Fold(entry.slot.k, open)
			local count = #bySlot[entry.slot]
			out[#out + 1] = {
				header = true,
				c1 = prefix .. entry.slot.l,
				c4 = ("|cffd0d0d0%d item%s|r"):format(count, count == 1 and "" or "s"),
				toggle = toggle,
			}
		end
		if open then out[#out + 1] = ItemRow(entry.opt, {
			c3 = "|cffd0d0d0" .. entry.slot.l .. "|r  |c" .. (KIND_COLOR[entry.opt.s.k] or "ffaaaaaa") .. (ns.KIND_LABEL[entry.opt.s.k] or "") .. "|r",
			c4 = ns.HasTSM() and ns.FormatMoney(entry.price) or "|cff808080TSM missing|r",
		}) end
		-- Cheapest top-tier BoE per slot, for the footer total.
		local best = bestPerSlot[entry.slot]
		if not best or entry.opt.t < best.opt.t or (entry.opt.t == best.opt.t and entry.price and (not best.price or entry.price < best.price)) then
			bestPerSlot[entry.slot] = entry
		end
	end
	for _, entry in pairs(bestPerSlot) do
		if entry.price then total = total + entry.price else missing = missing + 1 end
	end
	if not ns.HasTSM() then
		return "TradeSkillMaster is not loaded, so no prices are available."
	end
	local text = "Best BoE for each slot: " .. ns.FormatMoney(total)
	if missing > 0 then text = text .. ("  (%d without a price)"):format(missing) end
	return text .. "    |cff808080TSM " .. BisListDB.priceSource .. "|r"
end

local function BuildEnchantRows(spec, out)
	local groups = spec.enchants or {}
	if #groups == 0 then
		out[#out + 1] = { sub = true, c1 = "Wowhead's guide has no enchant table for this spec." }
	end
	local done, hideDone = BisListCharDB.done, BisListCharDB.hideDone
	for _, group in ipairs(groups) do
		local applied = false
		for _, opt in ipairs(group.o) do
			if done[ns.ExtraKey(group, opt)] then applied = true break end
		end
		if not (hideDone and applied) then
			local open = IsOpen(group.l, true)
			local prefix, toggle = Fold(group.l, open)
			out[#out + 1] = {
				header = true,
				c1 = prefix .. group.l,
				c4 = applied and (CHECK .. " |cff40ff40done|r") or ("|cffd0d0d0" .. #group.o .. " option" .. (#group.o == 1 and "" or "s") .. "|r"),
				toggle = toggle,
			}
			for _, opt in ipairs(open and group.o or {}) do
				local key = ns.ExtraKey(group, opt)
				local have = done[key] and true or false
				-- Materials cost (or the item's own price); "+" when some materials have no price.
				local right
				local cost, missing = ns.OptionCost(opt)
				if have then
					right = CHECK .. " |cff40ff40applied|r"
				elseif cost then
					right = ns.FormatMoney(cost) .. (missing > 0 and " |cff909090+|r" or "")
				elseif opt.m and not ns.HasTSM() then
					right = "|cff808080TSM missing|r"
				else
					right = opt.q and ("|cff909090" .. opt.q .. "|r") or ""
				end
				out[#out + 1] = ExtraRow(opt, {
					c4 = right,
					have = have,
					dim = applied and not have,
					mark = function() ns.ToggleDone(key) end,
					hint = "Shift-click to link. Right-click to mark as applied.",
				})
			end
		end
	end
	return "Price = materials at TSM prices (+ = some have no price; hover for the list). Right-click an enchant when it is on your gear."
end

local function BuildConsumableRows(spec, out)
	local groups = spec.consumables or {}
	if #groups == 0 then
		out[#out + 1] = { sub = true, c1 = "Wowhead's guide has no consumable table for this spec." }
	end
	local hasTSM = ns.HasTSM()
	for _, group in ipairs(groups) do
		local open = IsOpen(group.l, true)
		local prefix, toggle = Fold(group.l, open)
		out[#out + 1] = {
			header = true,
			c1 = prefix .. group.l,
			c4 = "|cffd0d0d0" .. #group.o .. " option" .. (#group.o == 1 and "" or "s") .. "|r",
			toggle = toggle,
		}
		for _, opt in ipairs(open and group.o or {}) do
			local count = opt.i and ns.ItemCount(opt.i[1]) or 0
			local right = ""
			if count > 0 then
				right = "|cff40ff40x" .. count .. "|r"
			elseif opt.i and hasTSM then
				local price = ns.GetPrice(opt.i[1])
				if price then right = ns.FormatMoney(price) end
			end
			out[#out + 1] = ExtraRow(opt, { c4 = right, have = count > 0, hint = "Shift-click to link." })
		end
	end
	return "Green rows are in your bags or bank (with the count)." .. (hasTSM and " Others show the TSM price." or "")
end

-- ---------------------------------------------------------------------------
-- Refresh
-- ---------------------------------------------------------------------------
local function Refresh()
	if not main or not main:IsShown() then return end
	local class, specKey, spec = ns.GetSelection()
	accent[1], accent[2], accent[3] = ClassColor(class)
	local accentHex = Hex(accent[1], accent[2], accent[3])

	main.accentLine:SetColorTexture(accent[1], accent[2], accent[3], 1)
	main.subtitle:SetText("|c" .. accentHex .. spec.label .. "|r")
	main.classButton.label:SetText("|c" .. accentHex .. (CLASS_NAMES[class] or class) .. "|r")
	main.specButton.label:SetText(spec.label)
	main.hideCheck.mark:SetShown(BisListCharDB.hideDone and true or false)
	main.hideCheck.mark:SetColorTexture(accent[1], accent[2], accent[3], 1)

	local columns
	local gear = activeTop == "gear"
	local function Style(tab, active)
		tab.underline:SetShown(active)
		tab.underline:SetColorTexture(accent[1], accent[2], accent[3], 1)
		tab.label:SetTextColor(active and 1 or 0.65, active and 1 or 0.65, active and 1 or 0.65)
		tab.bg:SetColorTexture(0.13, 0.13, 0.17, active and 1 or 0)
		if active and tab.columns then columns = tab.columns end
	end
	for _, tab in ipairs(main.tabs) do Style(tab, tab.key == activeTop) end
	for _, tab in ipairs(main.subTabs) do
		tab:SetShown(gear)
		Style(tab, gear and tab.key == activeGear)
	end
	main.subTabLine:SetShown(gear)
	main.LayoutList(gear and SUBTAB_ROW or 0)
	for i = 1, 4 do main.columnLabels[i]:SetText(columns[i]) end

	-- Overall progress: slots with nothing left to get.
	local done, total = 0, #spec.slots
	for _, slot in ipairs(spec.slots) do
		ns.EvaluateSlot(slot)
		local needed = false
		for _, opt in ipairs(slot.o) do
			if opt.need and not opt.sit then needed = true break end
		end
		if not needed then done = done + 1 end
	end
	main.progressFill:SetWidth(math.max(1, main.progressWidth * (total > 0 and done / total or 0)))
	main.progressFill:SetColorTexture(accent[1], accent[2], accent[3], 0.85)
	main.progressText:SetText(("%d / %d slots finished"):format(done, total))

	local out = {}
	local note
	if activeTab == "bis" then
		note = BuildBisRows(spec, out)
	elseif activeTab == "dungeons" then
		note = BuildDungeonRows(spec, out)
	elseif activeTab == "quests" then
		note = BuildQuestRows(spec, out)
	elseif activeTab == "rep" then
		note = BuildRepRows(spec, out)
	elseif activeTab == "craft" then
		note = BuildCraftRows(spec, out)
	elseif activeTab == "enchants" then
		note = BuildEnchantRows(spec, out)
	elseif activeTab == "consumables" then
		note = BuildConsumableRows(spec, out)
	else
		note = BuildBoeRows(spec, out)
	end
	for i, d in ipairs(out) do LayoutRow(i, d) end
	for i = #out + 1, #rows do rows[i]:Hide() end
	content:SetHeight(math.max(1, #out * ROW_HEIGHT))
	footer:SetText(note or "")
	local extraTab = activeTab == "enchants" or activeTab == "consumables"
	main.source:SetText("Wowhead, exported " .. ((extraTab and spec.extraExported) or spec.exported or "?"))
	local allCollapsed = BisListCharDB.collapseAll and BisListCharDB.collapseAll[activeTab]
	main.foldButton.label:SetText(allCollapsed and "Expand all" or "Collapse all")
end

-- ---------------------------------------------------------------------------
-- Window
-- ---------------------------------------------------------------------------
local function SavePosition()
	local point, _, relPoint, x, y = main:GetPoint(1)
	if type(point) == "string" then
		BisListDB.pos = { point, relPoint, x, y }
	end
end

local function CreateMain()
	main = CreateFrame("Frame", "BisListFrame", UIParent)
	main:SetSize(WIDTH, HEIGHT)
	local pos = BisListDB.pos
	if pos and type(pos[1]) == "string" then
		main:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4])
	else
		main:SetPoint("CENTER")
	end
	main:SetFrameStrata("HIGH")
	main:SetMovable(true)
	main:EnableMouse(true)
	main:SetClampedToScreen(true)
	main:RegisterForDrag("LeftButton")
	main:SetScript("OnDragStart", main.StartMoving)
	main:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
		SavePosition()
	end)
	main:SetScript("OnHide", function() if menu then menu:Hide() end end)
	tinsert(UISpecialFrames, "BisListFrame")

	local bg = Fill(main, "BACKGROUND", 0.055, 0.055, 0.07, 0.97)
	bg:SetAllPoints()
	Outline(main, 0, 0, 0, 1)

	-- Title bar
	local titleBar = Fill(main, "BORDER", 0.1, 0.1, 0.13, 1)
	titleBar:SetPoint("TOPLEFT", 1, -1)
	titleBar:SetPoint("TOPRIGHT", -1, -1)
	titleBar:SetHeight(34)
	main.accentLine = Fill(main, "ARTWORK", 1, 0.82, 0, 1)
	main.accentLine:SetPoint("TOPLEFT", 1, -35)
	main.accentLine:SetPoint("TOPRIGHT", -1, -35)
	main.accentLine:SetHeight(2)

	local icon = main:CreateTexture(nil, "ARTWORK")
	icon:SetSize(22, 22)
	icon:SetPoint("TOPLEFT", 10, -7)
	icon:SetTexture(ADDON_ICON)
	icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)

	local title = main:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	title:SetPoint("LEFT", icon, "RIGHT", 8, 0)
	title:SetText("BiS List")
	main.subtitle = main:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	main.subtitle:SetPoint("LEFT", title, "RIGHT", 12, 0)

	local close = CreateFrame("Button", nil, main, "UIPanelCloseButton")
	close:SetPoint("TOPRIGHT", 0, 0)

	-- Controls
	local classButton = FlatButton(main, 120, 24)
	classButton:SetPoint("TOPLEFT", 12, -46)
	classButton:SetScript("OnClick", function(self)
		local current = ns.GetSelection()
		local entries, tokens = {}, {}
		for token in pairs(ns.CLASSES) do tokens[#tokens + 1] = token end
		table.sort(tokens)
		for _, token in ipairs(tokens) do
			local r, g, b = ClassColor(token)
			entries[#entries + 1] = {
				text = "|c" .. Hex(r, g, b) .. (CLASS_NAMES[token] or token) .. "|r",
				selected = token == current,
				func = function() ns.SetSelection(token, nil) end,
			}
		end
		ShowMenu(self, entries)
	end)
	main.classButton = classButton

	local specButton = FlatButton(main, 200, 24)
	specButton:SetPoint("LEFT", classButton, "RIGHT", 6, 0)
	specButton:SetScript("OnClick", function(self)
		local class, current = ns.GetSelection()
		local entries = {}
		for _, key in ipairs(ns.CLASSES[class].order) do
			entries[#entries + 1] = {
				text = ns.CLASSES[class].specs[key].label,
				selected = key == current,
				func = function() ns.SetSelection(class, key) end,
			}
		end
		ShowMenu(self, entries)
	end)
	main.specButton = specButton

	-- "Hide finished" toggle
	local hideCheck = CreateFrame("Button", nil, main)
	hideCheck:SetSize(120, 24)
	hideCheck:SetPoint("LEFT", specButton, "RIGHT", 14, 0)
	local box = CreateFrame("Frame", nil, hideCheck)
	box:SetSize(14, 14)
	box:SetPoint("LEFT", 0, 0)
	local boxBg = Fill(box, "BACKGROUND", 0.13, 0.13, 0.17, 1)
	boxBg:SetAllPoints()
	Outline(box, 0.35, 0.35, 0.4, 1)
	hideCheck.mark = Fill(box, "ARTWORK", 1, 0.82, 0, 1)
	hideCheck.mark:SetPoint("TOPLEFT", 3, -3)
	hideCheck.mark:SetPoint("BOTTOMRIGHT", -3, 3)
	local hideLabel = hideCheck:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	hideLabel:SetPoint("LEFT", box, "RIGHT", 6, 0)
	hideLabel:SetText("Hide finished")
	hideCheck:SetScript("OnClick", function()
		BisListCharDB.hideDone = not BisListCharDB.hideDone
		ns.Fire()
	end)
	main.hideCheck = hideCheck

	-- Progress bar
	main.progressWidth = 230
	local progress = CreateFrame("Frame", nil, main)
	progress:SetSize(main.progressWidth, 18)
	progress:SetPoint("TOPRIGHT", -14, -49)
	local progressBg = Fill(progress, "BACKGROUND", 0.13, 0.13, 0.17, 1)
	progressBg:SetAllPoints()
	Outline(progress, 0.25, 0.25, 0.3, 1)
	main.progressFill = Fill(progress, "ARTWORK", 1, 0.82, 0, 0.85)
	main.progressFill:SetPoint("TOPLEFT", 1, -1)
	main.progressFill:SetPoint("BOTTOMLEFT", 1, 1)
	main.progressFill:SetWidth(1)
	main.progressText = progress:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	main.progressText:SetPoint("CENTER")

	-- Tabs
	local function MakeTab(info, x, y, width, height, font, onClick)
		local tab = CreateFrame("Button", nil, main)
		tab:SetSize(width, height)
		tab:SetPoint("TOPLEFT", x, y)
		tab.bg = Fill(tab, "BACKGROUND", 0.13, 0.13, 0.17, 0)
		tab.bg:SetAllPoints()
		tab.label = tab:CreateFontString(nil, "OVERLAY", font)
		tab.label:SetPoint("CENTER")
		tab.label:SetText(info.label)
		tab.underline = Fill(tab, "ARTWORK", 1, 0.82, 0, 1)
		tab.underline:SetPoint("BOTTOMLEFT")
		tab.underline:SetPoint("BOTTOMRIGHT")
		tab.underline:SetHeight(2)
		local hl = tab:CreateTexture(nil, "HIGHLIGHT")
		hl:SetAllPoints()
		hl:SetColorTexture(1, 1, 1, 0.06)
		tab.key = info.key
		tab.columns = info.columns
		tab:SetScript("OnClick", function()
			onClick(info.key)
			activeTab = activeTop == "gear" and activeGear or activeTop
			main.scroll:SetVerticalScroll(0)
			Refresh()
		end)
		return tab
	end
	main.tabs, main.subTabs = {}, {}
	for i, info in ipairs(TABS) do
		main.tabs[i] = MakeTab(info, 12 + (i - 1) * 124, -80, 120, 26, "GameFontNormal", function(key) activeTop = key end)
	end
	local tabLine = Fill(main, "ARTWORK", 0.25, 0.25, 0.3, 1)
	tabLine:SetPoint("TOPLEFT", 12, -106)
	tabLine:SetPoint("TOPRIGHT", -12, -106)
	tabLine:SetHeight(1)
	-- Gear sub-tabs, one row lower; hidden on the other two tabs.
	for i, info in ipairs(GEAR_TABS) do
		main.subTabs[i] = MakeTab(info, 12 + (i - 1) * 94, -109, 92, 22, "GameFontHighlightSmall", function(key) activeGear = key end)
	end
	main.subTabLine = Fill(main, "ARTWORK", 0.2, 0.2, 0.24, 1)
	main.subTabLine:SetPoint("TOPLEFT", 12, -106 - SUBTAB_ROW)
	main.subTabLine:SetPoint("TOPRIGHT", -12, -106 - SUBTAB_ROW)
	main.subTabLine:SetHeight(1)

	main.source = main:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	main.source:SetPoint("TOPRIGHT", -36, -13)

	local foldButton = FlatButton(main, 96, 22, "Collapse all")
	foldButton:SetPoint("TOPRIGHT", -14, -82)
	foldButton:SetScript("OnClick", function()
		local allCollapsed = BisListCharDB.collapseAll and BisListCharDB.collapseAll[activeTab]
		SetAllCollapsed(not allCollapsed)
	end)
	main.foldButton = foldButton

	-- Column labels
	main.columnLabels = {}
	local xs = { COL.rankX, COL.nameX, COL.srcX }
	for i = 1, 4 do
		main.columnLabels[i] = main:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	end

	-- List
	local scroll = CreateFrame("ScrollFrame", "BisListScrollFrame", main, "UIPanelScrollFrameTemplate")
	-- Column labels and list sit `offset` lower when the Gear sub-tab row is showing.
	function main.LayoutList(offset)
		for i, fs in ipairs(main.columnLabels) do
			fs:ClearAllPoints()
			if i < 4 then
				fs:SetPoint("TOPLEFT", 12 + xs[i], -113 - offset)
			else
				fs:SetPoint("TOPRIGHT", -42, -113 - offset)
			end
		end
		scroll:ClearAllPoints()
		scroll:SetPoint("TOPLEFT", 12, -128 - offset)
		scroll:SetPoint("BOTTOMRIGHT", -32, 32)
	end
	main.LayoutList(SUBTAB_ROW)
	content = CreateFrame("Frame", nil, scroll)
	content:SetSize(WIDTH - 46, 1)
	scroll:SetScrollChild(content)
	main.scroll = scroll
	rows = {}

	-- Footer
	local footerBar = Fill(main, "BORDER", 0.1, 0.1, 0.13, 1)
	footerBar:SetPoint("BOTTOMLEFT", 1, 1)
	footerBar:SetPoint("BOTTOMRIGHT", -1, 1)
	footerBar:SetHeight(26)
	footer = main:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	footer:SetPoint("BOTTOMLEFT", 14, 8)
	footer:SetPoint("BOTTOMRIGHT", -14, 8)
	footer:SetJustifyH("LEFT")
	footer:SetWordWrap(false)
	footer:SetTextColor(0.75, 0.75, 0.78)

	main:Hide()
end

function ns.Toggle()
	if not main then CreateMain() end
	if main:IsShown() then
		main:Hide()
	else
		ns.ScanOwned()
		main:Show()
		Refresh()
	end
end

function ns.IsShown()
	return main ~= nil and main:IsShown()
end

ns.OnChange(Refresh)
