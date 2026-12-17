-- CooldownPanel.lua — a small movable window with the Mooncloth, transmute and Salt Shaker
-- cooldowns of all your characters on the realm, counting down live (see Model/core/Cooldowns.lua).
-- /acc cooldowns or the minimap button's right-click menu shows and hides it; its position and
-- whether it is open are saved in ACC_AccountData.

local WIDTH = 270
local ROW_HEIGHT = 16
local HEADER_HEIGHT = 20
local SECTION_GAP = 6
local TOP = 30
local MARGIN = 12
local ICON_SIZE = 16
local REFRESH = 1

local panel
-- Pools of the lines shown: a section title with its icon, and a character with its time.
local headers, rows = {}, {}

local function getHeader(index)
    local header = headers[index]
    if header then return header end
    header = {}
    header.icon = panel:CreateTexture(nil, "ARTWORK")
    header.icon:SetWidth(ICON_SIZE)
    header.icon:SetHeight(ICON_SIZE)
    header.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    header.text = panel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    header.text:SetPoint("LEFT", header.icon, "RIGHT", 5, 0)
    headers[index] = header
    return header
end

local function getRow(index)
    local row = rows[index]
    if row then return row end
    row = {}
    row.name = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.state = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    rows[index] = row
    return row
end

local function refresh()
    if not panel or not panel:IsShown() then return end
    local y = -TOP
    local usedRows = 0

    local function addRow(name, state)
        usedRows = usedRows + 1
        local row = getRow(usedRows)
        row.name:ClearAllPoints()
        row.name:SetPoint("TOPLEFT", panel, "TOPLEFT", MARGIN + ICON_SIZE + 5, y)
        row.name:SetText(name)
        row.state:ClearAllPoints()
        row.state:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -MARGIN, y)
        row.state:SetText(state)
        y = y - ROW_HEIGHT
    end

    for i, kind in ipairs(ACC.COOLDOWN_KINDS) do
        local header = getHeader(i)
        header.icon:ClearAllPoints()
        header.icon:SetPoint("TOPLEFT", panel, "TOPLEFT", MARGIN, y)
        header.icon:SetTexture(kind.icon)
        header.text:SetText(kind.label .. " " .. ACC.professionText("(" .. kind.profession .. ")"))
        y = y - HEADER_HEIGHT

        local list = ACC.listCooldowns(kind.key)
        for _, entry in ipairs(list) do addRow(ACC.cooldownName(entry.name), ACC.cooldownStatus(entry.readyAt)) end
        if #list == 0 then addRow("|cffffe680No character yet|r", "") end
        y = y - SECTION_GAP
    end
    for i = usedRows + 1, #rows do
        rows[i].name:SetText("")
        rows[i].state:SetText("")
    end

    local note = "Time left as days:hours:minutes:seconds."
    local unchecked = ACC.uncheckedCooldownCharacters()
    for i, name in ipairs(unchecked) do unchecked[i] = ACC.cooldownName(name) end
    if #unchecked > 0 then
        note = note .. "\nLog in once to check: " .. table.concat(unchecked, ", ")
    end
    panel.note:ClearAllPoints()
    panel.note:SetPoint("TOPLEFT", panel, "TOPLEFT", MARGIN, y)
    panel.note:SetText(note)
    panel:SetHeight(-y + panel.note:GetStringHeight() + MARGIN)
end
ACC.refreshCooldownPanel = refresh

local function setShown(shown)
    ACC_AccountData = ACC_AccountData or {}
    ACC_AccountData.cooldownPanelShown = shown or nil
end

local function createPanel()
    panel = CreateFrame("Frame", "ACCCooldownPanel", UIParent, "BasicFrameTemplate")
    panel:SetWidth(WIDTH)
    panel:SetHeight(200)
    panel:SetFrameStrata("MEDIUM")
    panel:SetClampedToScreen(true)
    panel:EnableMouse(true)
    panel:SetMovable(true)
    panel:RegisterForDrag("LeftButton")
    panel:SetScript("OnDragStart", panel.StartMoving)
    panel:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local point, _, relativePoint, x, y = self:GetPoint()
        ACC_AccountData = ACC_AccountData or {}
        ACC_AccountData.cooldownPanelPos = { point, relativePoint, x, y }
    end)

    local pos = ACC_AccountData and ACC_AccountData.cooldownPanelPos
    if pos then
        panel:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4])
    else
        panel:SetPoint("CENTER", UIParent, "CENTER", 0, 120)
    end

    local title = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    title:SetPoint("TOP", panel, "TOP", 0, -5)
    title:SetText("Profession Cooldowns")

    panel.note = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    panel.note:SetWidth(WIDTH - 2 * MARGIN)
    panel.note:SetJustifyH("LEFT")

    -- The template's close button hides the window; remember that like the command does.
    local close = panel.CloseButton or _G[panel:GetName() .. "CloseButton"]
    if close then close:HookScript("OnClick", function() setShown(false) end) end

    local sinceRefresh = 0
    panel:SetScript("OnUpdate", function(_, elapsed)
        sinceRefresh = sinceRefresh + elapsed
        if sinceRefresh >= REFRESH then
            sinceRefresh = 0
            refresh()
        end
    end)
    panel:Hide()
    panel:SetScript("OnShow", refresh)
end

-- Called by /acc cooldowns and by the minimap button menu.
function ACC.toggleCooldownPanel()
    if not panel then createPanel() end
    local show = not panel:IsShown()
    setShown(show)
    panel:SetShown(show)
end

local loginFrame = CreateFrame("Frame")
loginFrame:RegisterEvent("PLAYER_LOGIN")
loginFrame:SetScript("OnEvent", function()
    if ACC_AccountData and ACC_AccountData.cooldownPanelShown then
        createPanel()
        panel:Show()
    end
end)
