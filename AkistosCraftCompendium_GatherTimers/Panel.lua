-- Panel.lua — a small movable window listing every running gather timer, so they can be
-- followed without opening the world map. One row per timer: node icon, place, countdown and
-- who gathered (or saw) it; clicking a row opens the world map on its zone.
-- /accgt panel shows or hides it; position and visibility are saved in ACCGT_DB.

local GT = ACC.GatherTimers

local WIDTH = 330
local ROW_HEIGHT = 18
local MAX_ROWS = 15
local TOP = 30
local BOTTOM = 26
local ICON_SIZE = 16
local REFRESH = 1
-- Rare item blue, for player names.
local NAME_COLOR = "ff0070dd"

local panel
local rows = {}

local function playerName(name)
    return "|c" .. NAME_COLOR .. name .. "|r"
end

local function createRow(index)
    local row = CreateFrame("Button", nil, panel)
    row:SetHeight(ROW_HEIGHT)
    row:SetPoint("TOPLEFT", panel, "TOPLEFT", 10, -TOP - (index - 1) * ROW_HEIGHT)
    row:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -10, -TOP - (index - 1) * ROW_HEIGHT)

    local highlight = row:CreateTexture(nil, "HIGHLIGHT")
    highlight:SetAllPoints(row)
    highlight:SetColorTexture(1, 1, 1, 0.1)

    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetWidth(ICON_SIZE)
    row.icon:SetHeight(ICON_SIZE)
    row.icon:SetPoint("LEFT", row, "LEFT", 0, 0)
    row.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)

    row.state = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.state:SetPoint("RIGHT", row, "RIGHT", 0, 0)
    row.state:SetJustifyH("RIGHT")

    row.place = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    row.place:SetPoint("LEFT", row.icon, "RIGHT", 4, 0)
    row.place:SetPoint("RIGHT", row.state, "LEFT", -6, 0)
    row.place:SetJustifyH("LEFT")
    row.place:SetWordWrap(false)

    row:SetScript("OnClick", function(self)
        if not self.entry or not WorldMapFrame then return end
        if not WorldMapFrame:IsShown() then ShowUIPanel(WorldMapFrame) end
        WorldMapFrame:SetMapID(self.entry.mapID)
    end)
    row:SetScript("OnEnter", function(self)
        local entry = self.entry
        if not entry then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(GT.KINDS[entry.kind].label .. " - " .. GT.describePlace(entry), 1, 1, 1)
        GameTooltip:AddLine(GT.formatState(entry), 1, 0.82, 0)
        if entry.by then GameTooltip:AddLine("Gathered by " .. playerName(entry.by), 1, 0.9, 0.5) end
        if GT.isSeenUp(entry) then
            GameTooltip:AddLine("Seen up by " .. playerName(entry.seenBy or "?"), 1, 0.9, 0.5)
        end
        if entry.shared then GameTooltip:AddLine("Shared by another player", 1, 0.9, 0.5) end
        if entry.localOnly and GT.isSeenUp(entry) then
            GameTooltip:AddLine("Seen through Far Sight / Eagle Eye / Mind Vision: on your characters' maps only",
                1, 0.9, 0.5, true)
        end
        GameTooltip:AddLine("Click to open the map on this zone.", 0.12, 1, 0)
        GameTooltip:Show()
    end)
    row:SetScript("OnLeave", function() GameTooltip:Hide() end)

    rows[index] = row
    return row
end

local function refresh()
    if not panel or not panel:IsShown() then return end
    local now = GetServerTime()
    -- A node only seen through Far Sight / Eagle Eye / Mind Vision stays off the panel; it is
    -- marked on your world map only. A real timer for the same node is still listed.
    local list = {}
    for _, entry in ipairs(GT.getTimers()) do
        if not (entry.sightingOnly and entry.localOnly) then list[#list + 1] = entry end
    end
    local shown = math.min(#list, MAX_ROWS)

    for i = 1, shown do
        local entry = list[i]
        local row = rows[i] or createRow(i)
        row.entry = entry
        row.icon:SetTexture(GT.getIcon(entry.kind))
        row.place:SetText(GT.describePlace(entry))
        local who = GT.whoText(entry)
        row.state:SetText(GT.stateText(entry, now) .. (who and (" " .. playerName(who)) or ""))
        row:Show()
    end
    for i = shown + 1, #rows do
        rows[i].entry = nil
        rows[i]:Hide()
    end

    -- The line under the rows: nothing running, or how many did not fit.
    if #list == 0 then
        panel.empty:SetText("No gather timers running.")
    elseif #list > MAX_ROWS then
        panel.empty:SetText("... and " .. (#list - MAX_ROWS) .. " more (/accgt lists all)")
    end
    panel.empty:SetShown(#list == 0 or #list > MAX_ROWS)

    -- How many others share timers: everyone heard from in the last week.
    local peers = GT.getPeers and #GT.getPeers() or 0
    local sharing = GT.sharingEnabled and GT.sharingEnabled()
    if not sharing then
        panel.footer:SetText("|cffffe680Sharing is off (/accgt share)|r")
    elseif peers == 0 then
        panel.footer:SetText("|cffffe680Nobody else has shared timers this week|r")
    else
        panel.footer:SetText("|cffffe680Shared with " .. peers .. " player" .. (peers == 1 and "" or "s")
            .. " this week (/accgt who)|r")
    end

    local lines = math.max(shown, 1) + ((#list > MAX_ROWS) and 1 or 0)
    panel:SetHeight(TOP + lines * ROW_HEIGHT + BOTTOM)
end
GT.refreshPanel = refresh

local function savePosition()
    local point, _, relativePoint, x, y = panel:GetPoint()
    ACCGT_DB.panelPos = { point, relativePoint, x, y }
end

local function createPanel()
    panel = CreateFrame("Frame", "ACCGatherTimersPanel", UIParent, "BasicFrameTemplate")
    panel:SetWidth(WIDTH)
    panel:SetHeight(TOP + ROW_HEIGHT + BOTTOM)
    panel:SetFrameStrata("MEDIUM")
    panel:SetClampedToScreen(true)
    panel:EnableMouse(true)
    panel:SetMovable(true)
    panel:RegisterForDrag("LeftButton")
    panel:SetScript("OnDragStart", panel.StartMoving)
    panel:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        savePosition()
    end)

    local pos = ACCGT_DB.panelPos
    if pos then
        panel:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4])
    else
        panel:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", -220, -220)
    end

    local title = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    title:SetPoint("TOP", panel, "TOP", 0, -5)
    title:SetText("Gather Timers")

    panel.empty = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    panel.empty:SetPoint("BOTTOMLEFT", panel, "BOTTOMLEFT", 12, BOTTOM)
    panel.empty:SetHeight(ROW_HEIGHT)

    panel.footer = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    panel.footer:SetPoint("BOTTOMLEFT", panel, "BOTTOMLEFT", 12, 8)

    -- The template's close button hides the panel; remember that like /accgt panel does.
    local close = panel.CloseButton or _G[panel:GetName() .. "CloseButton"]
    if close then
        close:HookScript("OnClick", function() ACCGT_DB.panelShown = nil end)
    end
    panel:SetScript("OnShow", refresh)

    local sinceRefresh = 0
    panel:SetScript("OnUpdate", function(_, elapsed)
        sinceRefresh = sinceRefresh + elapsed
        if sinceRefresh >= REFRESH then
            sinceRefresh = 0
            refresh()
        end
    end)
    panel:Hide()
end

-- Called by /accgt panel and by the ACC minimap button menu.
function GT.togglePanel()
    if not panel then createPanel() end
    if panel:IsShown() then
        ACCGT_DB.panelShown = nil
        panel:Hide()
    else
        ACCGT_DB.panelShown = true
        panel:Show()
    end
end

function GT.panelShown()
    return panel ~= nil and panel:IsShown()
end

local loginFrame = CreateFrame("Frame")
loginFrame:RegisterEvent("PLAYER_LOGIN")
loginFrame:SetScript("OnEvent", function()
    if ACCGT_DB.panelShown then
        createPanel()
        panel:Show()
    end
end)
