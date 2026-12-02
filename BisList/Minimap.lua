-- BiS List: minimap button. Left-click toggles the window; drag moves it around the minimap.
local ADDON, ns = ...

local button
local atan2 = math.atan2 or math.atan -- Lua 5.1 has atan2; newer Lua takes two arguments to atan

local function Settings()
	BisListDB.minimap = BisListDB.minimap or {}
	if type(BisListDB.minimap.angle) ~= "number" then BisListDB.minimap.angle = 215 end
	return BisListDB.minimap
end

local function UpdatePosition()
	local angle = math.rad(Settings().angle)
	local width = Minimap:GetWidth()
	local radius = (type(width) == "number" and width or 140) / 2 + 6
	button:ClearAllPoints()
	button:SetPoint("CENTER", Minimap, "CENTER", math.cos(angle) * radius, math.sin(angle) * radius)
end

local function OnDragUpdate()
	local mx, my = Minimap:GetCenter()
	local px, py = GetCursorPosition()
	local scale = Minimap:GetEffectiveScale()
	if type(mx) ~= "number" or type(px) ~= "number" or type(scale) ~= "number" then return end
	Settings().angle = math.deg(atan2(py / scale - my, px / scale - mx))
	UpdatePosition()
end

local function Create()
	button = CreateFrame("Button", "BisListMinimapButton", Minimap)
	button:SetSize(31, 31)
	button:SetFrameStrata("MEDIUM")
	button:SetFrameLevel(8)
	button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	button:RegisterForDrag("LeftButton")
	button:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

	local background = button:CreateTexture(nil, "BACKGROUND")
	background:SetSize(20, 20)
	background:SetPoint("TOPLEFT", 7, -5)
	background:SetTexture("Interface\\Minimap\\UI-Minimap-Background")

	local icon = button:CreateTexture(nil, "ARTWORK")
	icon:SetSize(17, 17)
	icon:SetPoint("TOPLEFT", 7, -6)
	icon:SetTexture("Interface\\Icons\\INV_Misc_Note_01")
	icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)

	local border = button:CreateTexture(nil, "OVERLAY")
	border:SetSize(53, 53)
	border:SetPoint("TOPLEFT")
	border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")

	button:SetScript("OnClick", function(_, mouseButton)
		if mouseButton == "RightButton" then
			ns.Print("drag this button to move it. |cffffff00/bis minimap|r hides it.")
		else
			ns.Toggle()
		end
	end)
	button:SetScript("OnDragStart", function(self) self:SetScript("OnUpdate", OnDragUpdate) end)
	button:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
	button:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_LEFT")
		GameTooltip:SetText("BiS List")
		GameTooltip:AddLine("Left-click to open.", 1, 1, 1)
		GameTooltip:AddLine("Drag to move.", 0.7, 0.7, 0.7)
		GameTooltip:Show()
	end)
	button:SetScript("OnLeave", function() GameTooltip:Hide() end)
	UpdatePosition()
end

function ns.UpdateMinimapButton()
	local hide = Settings().hide
	if not button then
		if hide then return end
		Create()
	end
	button:SetShown(not hide)
end

function ns.ToggleMinimapButton()
	local settings = Settings()
	settings.hide = not settings.hide
	ns.UpdateMinimapButton()
	ns.Print(settings.hide and "minimap button hidden." or "minimap button shown.")
end

local loader = CreateFrame("Frame")
loader:RegisterEvent("PLAYER_LOGIN")
loader:SetScript("OnEvent", function()
	ns.UpdateMinimapButton()
end)
