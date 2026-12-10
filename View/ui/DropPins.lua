-- DropPins.lua — where a recipe's drop source spawns, on the world map.
-- Clicking a light blue "Drops from" line in the recipe detail panel opens the world map on the
-- creature's zone with a red dot on every spawn point (from ACC_DropCoords). One creature is
-- shown at a time; clicking a dot, the same line again, or /acc unmark removes them.

local PIN_SIZE = 10
-- Above the vendor pins (VendorPins.lua), below the marked vendor (VendorWaypoint.lua).
local PIN_LEVEL_OFFSET = 3000
local PREFIX = "|cff00ccffACC:|r "

local pins = {}
-- { name, zones = { ... }, rate, recipe } of the creature shown, or nil.
local shown

local function zonesOf(creature)
    if type(creature.zone) == "table" then return creature.zone end
    return { creature.zone }
end

-- Spawn data for the creature in one zone: { uiMapID, x1, y1, ... } or nil.
local function coordsFor(name, zone)
    return ACC_DropCoords and zone and ACC_DropCoords[name .. "|" .. zone]
end

function ACC.dropPinsEnabled()
    return not (ACC_AccountData and ACC_AccountData.dropPinsOff)
end

-- True when the creature (a recipe drop source entry) spawns somewhere outside instances,
-- and drop spawn points are turned on.
function ACC.hasDropCoords(creature)
    if not ACC.dropPinsEnabled() then return false end
    for _, zone in ipairs(zonesOf(creature)) do
        if coordsFor(creature.name, zone) then return true end
    end
    return false
end

-- ── Pins ──────────────────────────────────────────────────────────────────────

local function showTooltip(pin)
    if not shown then return end
    GameTooltip:SetOwner(pin, "ANCHOR_RIGHT")
    GameTooltip:SetText(shown.name, 1, 1, 1)
    if shown.recipe then
        local r, g, b = ACC.recipeColor(shown.recipe)
        GameTooltip:AddLine(shown.recipe.recipeItemName or shown.recipe.name, r, g, b)
    end
    if shown.rate then
        GameTooltip:AddLine(string.format("Drop chance: %.2f%%", shown.rate), 1, 0.82, 0)
    end
    GameTooltip:AddLine("Click to remove these spawn points.", 0.5, 0.5, 0.5)
    GameTooltip:Show()
end

local function getPin(index)
    local pin = pins[index]
    if pin then return pin end

    local canvas = WorldMapFrame:GetCanvas()
    pin = CreateFrame("Frame", nil, canvas)
    pin:SetWidth(PIN_SIZE)
    pin:SetHeight(PIN_SIZE)
    pin:SetFrameLevel(math.min(canvas:GetFrameLevel() + PIN_LEVEL_OFFSET, 9000))

    -- Black edge so the dot stays visible on red map art.
    local border = pin:CreateTexture(nil, "BACKGROUND")
    border:SetPoint("TOPLEFT", pin, "TOPLEFT", -1, 1)
    border:SetPoint("BOTTOMRIGHT", pin, "BOTTOMRIGHT", 1, -1)
    border:SetColorTexture(0, 0, 0)
    local dot = pin:CreateTexture(nil, "ARTWORK")
    dot:SetAllPoints(pin)
    dot:SetColorTexture(1, 0.15, 0.15)

    pin:EnableMouse(true)
    if pin.SetPassThroughButtons then pin:SetPassThroughButtons("RightButton") end
    pin:SetScript("OnMouseUp", function(_, button)
        if button == "LeftButton" then ACC.clearDropPins() end
    end)
    pin:SetScript("OnEnter", showTooltip)
    pin:SetScript("OnLeave", function() GameTooltip:Hide() end)

    pins[index] = pin
    return pin
end

local function refreshPins()
    if not WorldMapFrame or not WorldMapFrame:IsShown() then return end
    local used = 0
    if shown then
        local mapID = WorldMapFrame:GetMapID()
        local canvas = WorldMapFrame:GetCanvas()
        local width, height = canvas:GetWidth(), canvas:GetHeight()
        for _, zone in ipairs(shown.zones) do
            local coords = coordsFor(shown.name, zone)
            if coords and coords[1] == mapID then
                for i = 2, #coords - 1, 2 do
                    used = used + 1
                    local pin = getPin(used)
                    pin:ClearAllPoints()
                    pin:SetPoint("CENTER", canvas, "TOPLEFT", coords[i] / 100 * width, -coords[i + 1] / 100 * height)
                    pin:Show()
                end
            end
        end
    end
    for i = used + 1, #pins do
        pins[i]:Hide()
    end
end

-- ── Showing and clearing ──────────────────────────────────────────────────────

function ACC.clearDropPins(silent)
    if not shown then return false end
    local name = shown.name
    shown = nil
    refreshPins()
    if not silent then
        DEFAULT_CHAT_FRAME:AddMessage(PREFIX .. "Spawn points of |cffffffff" .. name .. "|r removed from the map.")
    end
    return true
end

-- creature is a recipe drop source entry ({ name, zone, rate }); recipe is the recipe it drops.
-- Clicking the creature already shown removes it again.
function ACC.showDropOnMap(creature, recipe)
    if shown and shown.name == creature.name then
        ACC.clearDropPins()
        return
    end

    local firstMap, count = nil, 0
    for _, zone in ipairs(zonesOf(creature)) do
        local coords = coordsFor(creature.name, zone)
        if coords then
            firstMap = firstMap or coords[1]
            count = count + (#coords - 1) / 2
        end
    end
    if not firstMap then return end

    shown = { name = creature.name, zones = zonesOf(creature), rate = creature.rate, recipe = recipe }
    if WorldMapFrame then
        if not WorldMapFrame:IsShown() then ShowUIPanel(WorldMapFrame) end
        WorldMapFrame:SetMapID(firstMap)
    end
    refreshPins()
    DEFAULT_CHAT_FRAME:AddMessage(PREFIX .. "Showing " .. count .. " spawn point" .. (count == 1 and "" or "s")
        .. " of |cffffffff" .. creature.name .. "|r on the world map. Click one to remove them.")
end

-- Called by /acc droppins and by the minimap button menu. Off, drop lines are plain text again.
function ACC.toggleDropPins()
    ACC_AccountData = ACC_AccountData or {}
    ACC_AccountData.dropPinsOff = not ACC_AccountData.dropPinsOff
    if ACC_AccountData.dropPinsOff then ACC.clearDropPins(true) end
    DEFAULT_CHAT_FRAME:AddMessage(PREFIX .. "Clickable drop sources (spawn points on the map) "
        .. (ACC.dropPinsEnabled() and "turned on." or "turned off.") .. " Type |cffffffff/acc droppins|r to toggle.")
end

-- ── Events ────────────────────────────────────────────────────────────────────

local loginFrame = CreateFrame("Frame")
loginFrame:RegisterEvent("PLAYER_LOGIN")
loginFrame:SetScript("OnEvent", function()
    if not WorldMapFrame then return end
    hooksecurefunc(WorldMapFrame, "OnMapChanged", refreshPins)
    WorldMapFrame:HookScript("OnShow", refreshPins)
end)
