-- RecipeDetail.lua — layout engine for the RecipeDetail panel.
-- Frame construction and widget pool live in RecipeDetailFrame.lua (ACC_RecipeDetailState).
-- Utilities: RecipeDetailHelpers.lua  |  Sources: RecipeDetailSources.lua  |  Zone: RecipeDetailZone.lua
-- showRecipeDetail() flows top-to-bottom using a y cursor; each section is a local function.

local RDS = ACC_RecipeDetailState

-- Row 1: recipe item link if available, else spell link. Position is fixed at y = -40.
local function layoutSpellRow(recipe, spellLink)
    if recipe.recipeItemId then
        local link = ACC.resolveItemLink(recipe.recipeItemId, recipe.recipeItemName, recipe.recipeItemQuality)
        RDS.spellButton.text:SetText(link)
        RDS.spellButton.icon:SetTexture(ACC.resolveItemIcon(recipe.recipeItemId, recipe.recipeItemIcon))
        RDS.spellButton:SetScript("OnEnter", function()
            GameTooltip:SetOwner(RDS.spellButton, "ANCHOR_NONE")
            GameTooltip:SetPoint("BOTTOMLEFT", RDS.spellButton, "TOPLEFT", 0, 2)
            GameTooltip:SetHyperlink("item:" .. recipe.recipeItemId)
            GameTooltip:Show()
            local _, freshLink, _, _, _, _, _, _, _, freshTex = GetItemInfo(recipe.recipeItemId)
            if freshLink then RDS.spellButton.text:SetText(freshLink) end
            if freshTex  then RDS.spellButton.icon:SetTexture(freshTex) end
        end)
        RDS.spellButton:SetScript("OnLeave", function() GameTooltip:Hide() end)
        RDS.spellButton:SetScript("OnClick", function()
            local _, freshLink = GetItemInfo(recipe.recipeItemId)
            ACC.insertLink(freshLink or spellLink)
        end)
    else
        RDS.spellButton.text:SetText(spellLink)
        RDS.spellButton.icon:SetTexture(
            recipe.creates and recipe.creates.icon and ("Interface\\Icons\\" .. recipe.creates.icon) or nil)
        RDS.spellButton:SetScript("OnEnter", function()
            GameTooltip:SetOwner(RDS.spellButton, "ANCHOR_NONE")
            GameTooltip:SetPoint("BOTTOMLEFT", RDS.spellButton, "TOPLEFT", 0, 2)
            GameTooltip:SetHyperlink(spellLink)
            GameTooltip:Show()
        end)
        RDS.spellButton:SetScript("OnLeave", function() GameTooltip:Hide() end)
        RDS.spellButton:SetScript("OnClick", function() ACC.insertLink(spellLink) end)
    end
end

-- Specialization badge (Gnomish / Goblin Engineering). Returns updated y.
-- 4dc8ed = gnomish cyan-blue; ff6600 = goblin orange.
local function layoutSpecialization(recipe, y)
    if recipe.specialization == "gnomish" then
        RDS.specLabel:ClearAllPoints()
        RDS.specLabel:SetPoint("TOPLEFT", RDS.frame, "TOPLEFT", RDS.PADDING, y)
        RDS.specLabel:SetText("|cff4dc8ed[Gnomish Engineering]|r")
        RDS.specLabel:Show()
        return y - RDS.ROW_HEIGHT - 2
    elseif recipe.specialization == "goblin" then
        RDS.specLabel:ClearAllPoints()
        RDS.specLabel:SetPoint("TOPLEFT", RDS.frame, "TOPLEFT", RDS.PADDING, y)
        RDS.specLabel:SetText("|cffff6600[Goblin Engineering]|r")
        RDS.specLabel:Show()
        return y - RDS.ROW_HEIGHT - 2
    end
    RDS.specLabel:Hide()
    return y
end

-- Known / Not Known label + per-character list. Returns updated y.
local function layoutKnownStatus(recipe, y)
    if not recipe.spellId then
        RDS.knownLabel:Hide()
        for i = 1, RDS.MAX_CHARS do RDS.charLabels[i]:Hide() end
        return y
    end
    local known    = ACC_Tracker.IsKnown(recipe.spellId)
    local whoKnows = ACC_Tracker.WhoKnows(recipe.spellId)
    RDS.knownLabel:ClearAllPoints()
    RDS.knownLabel:SetPoint("TOPLEFT", RDS.frame, "TOPLEFT", RDS.PADDING, y)
    RDS.knownLabel:SetText(known and "|cff00ff00Known|r" or "|cffff0000Not Known|r")
    RDS.knownLabel:Show()
    y = y - RDS.ROW_HEIGHT - 2
    for i = 1, RDS.MAX_CHARS do
        local name = whoKnows[i]
        if name then
            RDS.charLabels[i]:ClearAllPoints()
            RDS.charLabels[i]:SetPoint("TOPLEFT", RDS.frame, "TOPLEFT", RDS.INDENT, y)
            RDS.charLabels[i]:SetText("|cff00ff00Known on:|r |cffffff00" .. name .. "|r")
            RDS.charLabels[i]:Show()
            y = y - RDS.ROW_HEIGHT
        else
            RDS.charLabels[i]:Hide()
        end
    end
    return y - RDS.ROW_GAP
end

-- Most players named on the "Who can craft:" line; the rest are in its tooltip.
local CRAFTERS_LINE_LIMIT = 5
-- Fewer when their cooldowns are shown too, which makes each one longer.
local CRAFTERS_LINE_LIMIT_COOLDOWN = 3

-- "Bob", "Bob (also Bobalt)" or "Bob (on Bobalt)": one player's answer. For a transmute or
-- Mooncloth each character is followed by its cooldown: "Bob ready (also Bobalt 1:04:09:30)".
local function describeAnswer(sender, names, readyAt)
    local function withCooldown(name)
        local status = ACC.cooldownStatus(readyAt[name])
        -- The answers are written in yellow, so go back to it after the name and status colours.
        return status and (ACC.cooldownName(name) .. " " .. status .. "|cffffff00") or name
    end
    local alts, senderKnows = {}, false
    for _, name in ipairs(names) do
        if name == sender then senderKnows = true else alts[#alts + 1] = withCooldown(name) end
    end
    local first = senderKnows and withCooldown(sender) or sender
    if #alts == 0 then return first end
    return first .. " (" .. (senderKnows and "also " or "on ") .. table.concat(alts, ", ") .. ")"
end

-- Every answer as text, whoever can craft it soonest first, then by name.
local function craftersAnswers(result)
    local now = GetServerTime()
    local list = {}
    for sender, names in pairs(result.answers) do
        local readyAt = result.readyAt[sender] or {}
        local soonest = math.huge
        for _, time in pairs(readyAt) do
            if time then soonest = math.min(soonest, math.max(time, now)) end
        end
        list[#list + 1] = { sender = sender, soonest = soonest, text = describeAnswer(sender, names, readyAt) }
    end
    table.sort(list, function(a, b)
        if a.soonest ~= b.soonest then return a.soonest < b.soonest end
        return a.sender < b.sender
    end)
    local texts = {}
    for i, entry in ipairs(list) do texts[i] = entry.text end
    return texts
end

-- Text of the "Who can craft:" line for the state of the question about this recipe.
local function craftersLineText(spellId)
    local result = ACC.getCrafters(spellId)
    if not result then
        return "|cff66bbffWho can craft: click to ask|r"
    end
    local answers = craftersAnswers(result)
    if #answers == 0 then
        return result.done and "|cffffe680Who can craft: nobody online answered (click to ask again)|r"
            or "|cffffe680Who can craft: asking...|r"
    end
    local shown = {}
    local limit = ACC.cooldownKindOf(spellId) and CRAFTERS_LINE_LIMIT_COOLDOWN or CRAFTERS_LINE_LIMIT
    for i = 1, math.min(#answers, limit) do shown[i] = answers[i] end
    local text = "|cff00ff00Who can craft:|r |cffffff00" .. table.concat(shown, ", ") .. "|r"
    if #answers > limit then
        text = text .. " |cffffe680+" .. (#answers - limit) .. " more|r"
    end
    return text
end

-- Called by Crafters.lua when answers come in. Only the text changes (the line keeps its
-- place), so the panel is widened if needed rather than laid out again, which would move it.
function ACC.updateCraftersLine(spellId)
    local recipe = RDS.currentRecipe
    if not RDS.frame:IsShown() or not RDS.craftersButton:IsShown() or not recipe or recipe.spellId ~= spellId then
        return
    end
    RDS.craftersButton.text:SetText(craftersLineText(spellId))
    local needed = RDS.INDENT + RDS.craftersButton.text:GetStringWidth() + RDS.PADDING + 20
    if needed > RDS.frame:GetWidth() then RDS.frame:SetWidth(needed) end
end

-- "Who can craft:" line: who of the players online with ACC can craft the recipe, asked on click. Returns updated y.
local function layoutCrafters(recipe, y)
    local button = RDS.craftersButton
    if not recipe.spellId or not ACC.craftersEnabled() or not ACC.canAskCrafters() then
        button:Hide()
        return y
    end
    local spellId = recipe.spellId
    button:ClearAllPoints()
    button:SetPoint("TOPLEFT", RDS.frame, "TOPLEFT", RDS.PADDING, y)
    button:SetPoint("TOPRIGHT", RDS.frame, "TOPRIGHT", -(RDS.PADDING + 20), y)
    button.text:SetText(craftersLineText(spellId))
    button:SetScript("OnClick", function() ACC.askCrafters(spellId) end)
    local function showTooltip(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Who can craft this?", 1, 1, 1)
        local result = ACC.getCrafters(spellId)
        local answers = result and craftersAnswers(result) or {}
        for _, line in ipairs(answers) do GameTooltip:AddLine(line, 1, 1, 0) end
        if #answers == 0 then
            GameTooltip:AddLine("Click to ask everyone online who uses this addon. Whoever can craft it"
                .. " answers, with the character that knows it.", 1, 0.82, 0, true)
        end
        GameTooltip:AddLine("Turn off with /acc craft.", 0.12, 1, 0)
        GameTooltip:Show()
    end
    button:SetScript("OnEnter", showTooltip)
    -- Cooldowns in the answers count down while you look at them.
    local sinceUpdate = 0
    button:SetScript("OnUpdate", ACC.cooldownKindOf(spellId) and function(self, elapsed)
        sinceUpdate = sinceUpdate + elapsed
        if sinceUpdate < 1 then return end
        sinceUpdate = 0
        local result = ACC.getCrafters(spellId)
        if not result or next(result.answers) == nil then return end
        ACC.updateCraftersLine(spellId)
        if GameTooltip:IsOwned(self) then showTooltip(self) end
    end or nil)
    button:SetScript("OnLeave", function() GameTooltip:Hide() end)
    button:Show()
    return y - RDS.ROW_HEIGHT - RDS.ROW_GAP
end

-- Creates row (what the recipe produces). Returns updated y.
local function layoutCreates(recipe, spellLink, y)
    if not recipe.creates then
        RDS.createsButton:Hide()
        return y
    end
    local link = ACC.resolveItemLink(recipe.creates.id, recipe.creates.name, recipe.creates.quality)
    local displayText = "Creates: " .. link
    if recipe.creates.count and recipe.creates.count > 1 then
        displayText = displayText .. " x" .. recipe.creates.count
    end
    RDS.createsButton:ClearAllPoints()
    RDS.createsButton:SetPoint("TOPLEFT",  RDS.frame, "TOPLEFT",  RDS.PADDING, y)
    RDS.createsButton:SetPoint("TOPRIGHT", RDS.frame, "TOPRIGHT", -(RDS.PADDING + 20), y)
    RDS.createsButton.icon:SetTexture(ACC.resolveItemIcon(recipe.creates.id, recipe.creates.icon))
    RDS.createsButton.text:SetText(displayText)
    RDS.createsButton:SetScript("OnEnter", function()
        GameTooltip:SetOwner(RDS.createsButton, "ANCHOR_NONE")
        GameTooltip:SetPoint("BOTTOMLEFT", RDS.createsButton, "TOPLEFT", 0, 2)
        GameTooltip:SetHyperlink("item:" .. recipe.creates.id)
        GameTooltip:Show()
    end)
    RDS.createsButton:SetScript("OnLeave", function() GameTooltip:Hide() end)
    RDS.createsButton:SetScript("OnClick", function()
        local _, freshLink = GetItemInfo(recipe.creates.id)
        ACC.insertLink(freshLink or spellLink)
    end)
    RDS.createsButton:Show()
    return y - RDS.ROW_HEIGHT - RDS.ROW_GAP
end

-- Materials header + reagent rows. Returns updated y.
local function layoutMaterials(recipe, y)
    local reagents = recipe.reagents or {}
    if #reagents == 0 then
        RDS.materialsHeader:Hide()
        for i = 1, 16 do
            RDS.reagentButtons[i]:SetScript("OnEnter", nil)
            RDS.reagentButtons[i]:SetScript("OnLeave", nil)
            RDS.reagentButtons[i]:SetScript("OnClick", nil)
            RDS.reagentButtons[i].icon:SetTexture(nil)
            RDS.reagentButtons[i]:Hide()
        end
        return y
    end
    RDS.materialsHeader:ClearAllPoints()
    RDS.materialsHeader:SetPoint("TOPLEFT", RDS.frame, "TOPLEFT", RDS.PADDING, y)
    RDS.materialsHeader:Show()
    y = y - RDS.ROW_HEIGHT - 2
    for i = 1, 16 do
        local reagent = reagents[i]
        local rbtn    = RDS.reagentButtons[i]
        if reagent then
            local link = ACC.resolveItemLink(reagent.id, reagent.name, reagent.quality)
            rbtn:ClearAllPoints()
            rbtn:SetPoint("TOPLEFT",  RDS.frame, "TOPLEFT",  RDS.PADDING + 4, y)
            rbtn:SetPoint("TOPRIGHT", RDS.frame, "TOPRIGHT", -(RDS.PADDING + 20), y)
            rbtn.icon:SetTexture(ACC.resolveItemIcon(reagent.id, reagent.icon))
            rbtn.text:SetText(link .. " x" .. reagent.count)
            local r = reagent
            rbtn:SetScript("OnEnter", function()
                GameTooltip:SetOwner(rbtn, "ANCHOR_NONE")
                GameTooltip:SetPoint("BOTTOMLEFT", rbtn, "TOPLEFT", 0, 2)
                GameTooltip:SetHyperlink("item:" .. r.id)
                GameTooltip:Show()
            end)
            rbtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
            rbtn:SetScript("OnClick", function()
                local _, freshLink = GetItemInfo(r.id)
                if freshLink then ACC.insertLink(freshLink) end
            end)
            rbtn:Show()
            y = y - RDS.ROW_HEIGHT
        else
            rbtn:SetScript("OnEnter", nil)
            rbtn:SetScript("OnLeave", nil)
            rbtn:SetScript("OnClick", nil)
            rbtn.icon:SetTexture(nil)
            rbtn:Hide()
        end
    end
    return y
end

-- Quest buttons (smelt quest + recipe quest sources). Returns updated y.
local function layoutQuests(recipe, y)
    local quests = {}
    local smelt  = recipe._smelt
    if smelt and smelt.questId and smelt.quest then
        quests[#quests + 1] = { id = smelt.questId, name = smelt.quest, level = smelt.questLevel or 60 }
    end
    for _, src in ipairs(recipe.sources or {}) do
        if src.type == "quest" and src.quests then
            for _, q in ipairs(src.quests) do
                quests[#quests + 1] = { id = q.id, name = q.name, level = q.level or 60, faction = q.faction, wowheadUrl = q.wowheadUrl }
            end
        end
    end
    for i = 1, 4 do
        local qbtn = RDS.questButtons[i]
        local q    = quests[i]
        if q then
            -- Display text uses only colour codes — |H...|h hyperlink markup is invisible on regular
            -- FontStrings and causes raw pipe chars to appear.
            local displayText = "|cffffff00Quest: [" .. q.name .. "]|r"
            if q.faction then displayText = displayText .. "  |cffffe680(" .. q.faction .. ")|r" end
            -- Full hyperlink used only inside the click handler for chat insertion.
            local questLink = q.id
                and ("|cffffff00|Hquest:" .. q.id .. ":" .. q.level .. "|h[" .. q.name .. "]|h|r")
                or  ("|cffffff00[" .. q.name .. "]|r")
            qbtn:ClearAllPoints()
            qbtn:SetPoint("TOPLEFT",  RDS.frame, "TOPLEFT",  RDS.PADDING, y)
            qbtn:SetPoint("TOPRIGHT", RDS.frame, "TOPRIGHT", -(RDS.PADDING + 20), y)
            qbtn.text:SetText(displayText)
            qbtn:SetScript("OnEnter", function()
                GameTooltip:SetOwner(qbtn, "ANCHOR_NONE")
                GameTooltip:SetPoint("BOTTOMLEFT", qbtn, "TOPLEFT", 0, 2)
                GameTooltip:SetText(q.name, 1, 1, 0)
                GameTooltip:AddLine(q.wowheadUrl and "Click to open Wowhead URL" or "Click to link in chat", 0, 1, 0)
                GameTooltip:Show()
            end)
            qbtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
            qbtn:SetScript("OnClick", function()
                if q.wowheadUrl then
                    RDS.urlPromptUrl = q.wowheadUrl
                    StaticPopup_Show("ACC_URL")
                else
                    ACC.insertLink(questLink)
                end
            end)
            qbtn:Show()
            y = y - RDS.ROW_HEIGHT
        else
            qbtn:SetScript("OnEnter", nil)
            qbtn:SetScript("OnLeave", nil)
            qbtn:SetScript("OnClick", nil)
            qbtn:Hide()
        end
    end
    if #quests > 0 then y = y - RDS.ROW_GAP end
    return y
end

-- Measures the widest visible text element and resizes the frame to fit.
-- "When to fish:" + "Fished in:" sections for fish-category entries. Returns updated y.
-- Safe to reuse sourceHeaders/Labels starting at index 1 because layoutSources (called
-- before this) hides all of them when a recipe has no sources — which fish never do.
local function layoutFishInfo(recipe, y)
    if not recipe._fish then return y end
    local catch = recipe._catch
    if not catch then return y end

    local hdrIdx, lblIdx = 0, 0

    -- "When to fish:" section — only shown when there is time/season/note data.
    local timeLines = {}
    if catch.timeOfDay == "night" then
        -- Hard restriction: impossible to catch 12:00–18:00 server time.
        timeLines[#timeLines + 1] = "|cff4488ffNight only|r  |cffffe680(best 00:00–06:00; not found 12:00–18:00)|r"
    elseif catch.timeOfDay == "day" then
        -- Hard restriction: impossible to catch 00:00–06:00 server time.
        timeLines[#timeLines + 1] = "|cffffff00Day only|r  |cffffe680(best 12:00–18:00; not found 00:00–06:00)|r"
    end
    if catch.season then
        -- Split "Name (dates)" so the season name uses catch.season.color and the date range stays orange.
        local sCol = catch.season.color or "ff6600"
        local sName, sDates = catch.season.label:match("^(.-)%s*%((.-)%)$")
        if sName then
            timeLines[#timeLines + 1] = "|cff" .. sCol .. sName .. "|r  |cffff6600(" .. sDates .. ") only|r"
        else
            timeLines[#timeLines + 1] = "|cff" .. sCol .. catch.season.label .. " only|r"
        end
    end
    if catch.note then
        -- Soft time preference (e.g. Stonescale Eel, Glossy Mightfish): catchable all day but rates vary.
        timeLines[#timeLines + 1] = "|cffffff00" .. catch.note .. "|r"
    end

    if #timeLines > 0 then
        hdrIdx = hdrIdx + 1
        local hdr = RDS.sourceHeaders[hdrIdx]
        hdr:ClearAllPoints()
        hdr:SetPoint("TOPLEFT", RDS.frame, "TOPLEFT", RDS.PADDING, y)
        hdr:SetText("When to fish:")
        hdr:Show()
        y = y - RDS.ROW_HEIGHT - 2
        for _, line in ipairs(timeLines) do
            lblIdx = lblIdx + 1
            local lbl = RDS.sourceLabels[lblIdx]
            lbl:ClearAllPoints()
            lbl:SetPoint("TOPLEFT", RDS.frame, "TOPLEFT", RDS.INDENT, y)
            lbl:SetText(line)
            lbl:Show()
            y = y - RDS.ROW_HEIGHT
        end
        y = y - RDS.ROW_GAP
    end

    -- "Fished in:" section — zones sorted by catch rate descending.
    local zoneList = {}
    for _, z in ipairs(catch.zones or {}) do
        zoneList[#zoneList + 1] = { zone = z, rate = catch.zoneRates and catch.zoneRates[z] }
    end
    table.sort(zoneList, function(a, b)
        if a.rate and b.rate then return a.rate > b.rate end
        if a.rate then return true end
        if b.rate then return false end
        return a.zone < b.zone
    end)

    if #zoneList > 0 then
        hdrIdx = hdrIdx + 1
        local hdr = RDS.sourceHeaders[hdrIdx]
        hdr:ClearAllPoints()
        hdr:SetPoint("TOPLEFT", RDS.frame, "TOPLEFT", RDS.PADDING, y)
        hdr:SetText("Fished in:")
        hdr:Show()
        y = y - RDS.ROW_HEIGHT - 2
        for _, entry in ipairs(zoneList) do
            lblIdx = lblIdx + 1
            if lblIdx > RDS.MAX_SOURCE_LINES then break end
            local lbl = RDS.sourceLabels[lblIdx]
            lbl:ClearAllPoints()
            lbl:SetPoint("TOPLEFT", RDS.frame, "TOPLEFT", RDS.INDENT, y)
            local line = entry.zone
            if entry.rate then
                line = line .. "  |cff40ff40" .. string.format("%.1f%%", entry.rate) .. "|r"
            end
            lbl:SetText(line)
            lbl:Show()
            y = y - RDS.ROW_HEIGHT
        end
        y = y - RDS.ROW_GAP
    end

    for i = hdrIdx + 1, RDS.MAX_SOURCE_HEADERS do RDS.sourceHeaders[i]:Hide() end
    for i = lblIdx + 1, RDS.MAX_SOURCE_LINES   do RDS.sourceLabels[i]:Hide()  end

    return y
end

local function autoSize(recipe)
    local maxTextW = 0
    local function measure(fs)
        local w = fs:GetStringWidth()
        if w > maxTextW then maxTextW = w end
    end
    measure(RDS.spellButton.text)
    if RDS.specLabel:IsShown()  then measure(RDS.specLabel)  end
    if recipe.spellId           then measure(RDS.knownLabel) end
    if RDS.craftersButton:IsShown() then measure(RDS.craftersButton.text) end
    for i = 1, RDS.MAX_CHARS do
        if RDS.charLabels[i]:IsShown() then measure(RDS.charLabels[i]) end
    end
    if recipe.creates then measure(RDS.createsButton.text) end
    -- Check IsShown() rather than iterating by reagent count: layoutZone reuses
    -- reagentButtons for fish rows which have no recipe.reagents entry.
    for i = 1, 16 do
        if RDS.reagentButtons[i]:IsShown() then measure(RDS.reagentButtons[i].text) end
    end
    for i = 1, RDS.MAX_SOURCE_HEADERS do
        if RDS.sourceHeaders[i]:IsShown() then measure(RDS.sourceHeaders[i]) end
    end
    for i = 1, RDS.MAX_SOURCE_LINES do
        if RDS.sourceLabels[i]:IsShown() then measure(RDS.sourceLabels[i]) end
    end
    for i = 1, 4 do
        if RDS.questButtons[i]:IsShown() then measure(RDS.questButtons[i].text) end
    end
    RDS.frame:SetWidth(math.max(200, RDS.ROW_HEIGHT + 2 + maxTextW + RDS.PADDING * 2 + 20))
end

-- Positions the frame, populates every section in order, then auto-sizes.
-- Positions the detail frame relative to the clicked row button, flipping the anchor
-- when the panel would clip off the bottom or right edge of the screen.
-- Must be called AFTER SetHeight/autoSize so GetHeight()/GetWidth() return final values.
local function anchorDetailFrame(btn)
    if not btn then
        RDS.frame:SetPoint("CENTER", UIParent, "CENTER", 320, 0)
        return
    end
    local h         = RDS.frame:GetHeight()
    local w         = RDS.frame:GetWidth()
    local btnBottom = btn:GetBottom() or 0
    local btnLeft   = btn:GetLeft()   or 0
    local screenW   = UIParent:GetWidth()
    local flipUp    = (btnBottom - h) < 0
    local flipRight = (btnLeft + w) > screenW
    if flipUp and flipRight then
        RDS.frame:SetPoint("BOTTOMRIGHT", btn, "TOPRIGHT",    0,  2)
    elseif flipUp then
        RDS.frame:SetPoint("BOTTOMLEFT",  btn, "TOPLEFT",     0,  2)
    elseif flipRight then
        RDS.frame:SetPoint("TOPRIGHT",    btn, "BOTTOMRIGHT", 0, -2)
    else
        RDS.frame:SetPoint("TOPLEFT",     btn, "BOTTOMLEFT",  0, -2)
    end
end

function ACC.showRecipeDetail(recipe, btn)
    -- Store refs so the "show more drops" button can re-trigger this function.
    RDS.currentRecipe = recipe
    RDS.currentBtn    = btn
    if recipe._zone then
        ACC.hideVendorClicks(1)
        local y = ACC.layoutZone(recipe)
        RDS.frame:SetHeight(math.abs(y) + RDS.PADDING)
        autoSize(recipe)
        RDS.frame:ClearAllPoints()
        anchorDetailFrame(btn)
        RDS.frame:Show()
        return
    end

    local spellLink = ACC.makeSpellLink(recipe)
    layoutSpellRow(recipe, spellLink)

    local y = -40 - RDS.ROW_HEIGHT - RDS.ROW_GAP
    y = layoutSpecialization(recipe, y)
    y = layoutKnownStatus(recipe, y)
    y = layoutCrafters(recipe, y)
    y = layoutCreates(recipe, spellLink, y)
    y = layoutMaterials(recipe, y)
    y = ACC.layoutSources(recipe, y)
    y = layoutFishInfo(recipe, y)
    y = layoutQuests(recipe, y)

    RDS.frame:SetHeight(math.abs(y) + RDS.PADDING)
    autoSize(recipe)
    RDS.frame:ClearAllPoints()
    anchorDetailFrame(btn)
    RDS.frame:Show()
end
