-- BiS List: adds "BiS List: <rank> <slot> - <spec>" lines to item tooltips for the player's class.
local ADDON, ns = ...

local index -- itemID -> { { spec = label, slot = label, opt = option } }

local function BuildIndex()
	index = {}
	local class = ns.CLASSES[ns.playerClass or ""]
	if not class then return end
	for _, key in ipairs(class.order) do
		local spec = class.specs[key]
		for _, slot in ipairs(spec.slots) do
			for _, opt in ipairs(slot.o) do
				for _, id in ipairs(opt.i) do
					index[id] = index[id] or {}
					table.insert(index[id], { spec = spec.label, slot = slot.l, opt = opt })
				end
			end
		end
	end
end

local function AddLines(tooltip, itemID)
	if type(itemID) ~= "number" then return end
	if not index then BuildIndex() end
	local hits = index[itemID]
	if not hits then return end
	for _, hit in ipairs(hits) do
		tooltip:AddLine(("|cff33ff99BiS List:|r |c%s%s|r %s - %s"):format(
			ns.TIER_COLOR[hit.opt.t] or "ffffffff", hit.opt.r, hit.slot, hit.spec), 1, 1, 1)
	end
end

local function OnTooltipItem(tooltip, data)
	if tooltip ~= GameTooltip and tooltip ~= ItemRefTooltip then return end
	local ok, id = pcall(function() return data and data.id end)
	if ok and id and not (issecretvalue and issecretvalue(id)) then
		pcall(AddLines, tooltip, id)
	end
end

if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
	pcall(TooltipDataProcessor.AddTooltipPostCall, Enum.TooltipDataType.Item, OnTooltipItem)
elseif GameTooltip and GameTooltip.HookScript then
	pcall(GameTooltip.HookScript, GameTooltip, "OnTooltipSetItem", function(tooltip)
		local _, link = tooltip:GetItem()
		local id = link and tonumber(link:match("item:(%d+)"))
		if id then AddLines(tooltip, id) end
	end)
end
