-- RecipeDetailSources.lua — source section builder and renderer for the RecipeDetail panel.

local RDS          = ACC_RecipeDetailState
local DROP_LIMIT   = 8
-- Set to true by the "show more" button before re-calling showRecipeDetail; reset to false
-- at the end of layoutSources so every fresh recipe open starts collapsed again.
local showAllDrops = false

-- Collects all recipe sources into an ordered list of {header, lines} sections for display.
local function buildSourceSections(recipe)
    local sections = {}
    local sources  = recipe.sources or {}

    -- targets[i] is the vendor or trainer behind lines[i], for lines that can be clicked to mark
    -- them; targetKind is "trainer" when the targets are trainers.
    local function addSection(header, lines, targets, targetKind)
        if #lines > 0 then
            sections[#sections + 1] = { header = header, lines = lines, targets = targets, targetKind = targetKind }
        end
    end

    local vendorLines = {}
    local vendorTargets = {}
    for _, src in ipairs(sources) do
        if src.type == "vendor" and src.vendors then
            if src.reputation then
                vendorLines[#vendorLines + 1] = "|cffffff00" .. src.reputation.faction .. " — " .. src.reputation.level .. " required|r"
            end
            for _, v in ipairs(src.vendors) do
                -- v.cost was already in the data but never rendered here; MissingRecipes.lua's
                -- tooltip showed it, this panel didn't. Reuses that file's formatCopper, now
                -- shared via ACC.formatCopper (RecipeDetailHelpers.lua) instead of duplicated.
                local name  = v.name
                -- Light blue marks a vendor whose position is known: the line is clickable.
                if ACC.hasVendorCoords(v) then name = "|cff66bbff" .. name .. "|r" end
                local line  = name .. "  —  " .. (v.zone or "")
                local price = ACC.formatCopper(v.cost)
                if price then line = line .. "  —  " .. price end
                if v.limited_stock then line = line .. "  |cffff4040(Limited Supply)|r" end
                vendorLines[#vendorLines + 1] = line
                if ACC.hasVendorCoords(v) then vendorTargets[#vendorLines] = v end
            end
        end
    end
    addSection("Sold by:", vendorLines, vendorTargets)

    local trainerLines = {}
    local trainerTargets = {}
    for _, src in ipairs(sources) do
        local teachers = (src.type == "trainer" and src.trainers) or (src.type == "npc" and src.npcs)
        for _, t in ipairs(teachers or {}) do
            local name = t.name
            -- Light blue as for vendors: the trainer's position is known and the line is clickable.
            local known = ACC.hasTrainerCoords(t)
            if known then name = "|cff66bbff" .. name .. "|r" end
            trainerLines[#trainerLines + 1] = name .. "  —  " .. (t.zone or "")
            if known then trainerTargets[#trainerLines] = t end
        end
    end
    addSection("Taught by:", trainerLines, trainerTargets, "trainer")

    local drops = {}
    for _, src in ipairs(sources) do
        if src.type == "drop" and src.creatures then
            for _, c in ipairs(src.creatures) do drops[#drops + 1] = c end
        end
    end
    table.sort(drops, function(a, b) return (a.rate or 0) > (b.rate or 0) end)
    local limit    = (showAllDrops or #drops <= DROP_LIMIT) and #drops or DROP_LIMIT
    local dropLines = {}
    local dropTargets = {}
    for i = 1, limit do
        local c    = drops[i]
        local line = c.name
        -- Light blue as for vendors: the spawn points are known and the line is clickable.
        local known = ACC.hasDropCoords(c)
        if known then line = "|cff66bbff" .. line .. "|r" end
        if c.zone then
            local z = type(c.zone) == "table" and table.concat(c.zone, ", ") or c.zone
            line = line .. "  —  " .. z
        end
        if c.rate then line = line .. "  |cffffe680(" .. string.format("%.2f", c.rate) .. "%)|r" end
        dropLines[#dropLines + 1] = line
        if known then dropTargets[#dropLines] = c end
    end
    addSection("Drops from:", dropLines, dropTargets, "drop")
    local hiddenDrops = #drops - limit

    local containerLines = {}
    local CONTAINER = { chest = true, lockbox = true, other = true, decoded = true }
    for _, src in ipairs(sources) do
        if CONTAINER[src.type] and src.containers then
            for _, c in ipairs(src.containers) do
                local line = c.name
                if c.rate then line = line .. "  |cffffe680(" .. string.format("%.2f", c.rate) .. "%)|r" end
                containerLines[#containerLines + 1] = line
            end
        end
    end
    if #containerLines > 0 then table.sort(containerLines) end
    addSection("Found in:", containerLines)

    local miscLines = {}
    for _, src in ipairs(sources) do
        if src.type == "world_drop" then
            local line = "World drop"
            if src.level_range then
                line = line .. "  |cffffe680(level " .. src.level_range[1] .. "–" .. src.level_range[2] .. ")|r"
            end
            miscLines[#miscLines + 1] = line
        elseif src.type == "holiday" then
            miscLines[#miscLines + 1] = "Holiday: " .. (src.event or "")
        elseif src.type == "object" then
            miscLines[#miscLines + 1] = "Clickable object" .. (src.zone and ("  —  " .. src.zone) or "")
        elseif src.type == "note" then
            miscLines[#miscLines + 1] = src.text or ""
        elseif src.type == "starter" then
            miscLines[#miscLines + 1] = "Learned with the profession"
        end
    end
    addSection("Also from:", miscLines)

    return sections, hiddenDrops or 0
end

-- Source sections (Sold by, Taught by, Drops from, etc.). Returns updated y.
function ACC.layoutSources(recipe, y)
    local sections, hiddenDrops = buildSourceSections(recipe)
    local hdrIdx, lblIdx        = 0, 0
    local clickIdx              = 0
    local buttonShown           = false

    for _, sec in ipairs(sections) do
        hdrIdx = hdrIdx + 1
        if hdrIdx > RDS.MAX_SOURCE_HEADERS then break end
        local hdr = RDS.sourceHeaders[hdrIdx]
        hdr:ClearAllPoints()
        hdr:SetPoint("TOPLEFT", RDS.frame, "TOPLEFT", RDS.PADDING, y)
        hdr:SetText(sec.header)
        hdr:Show()
        y = y - RDS.ROW_HEIGHT - 2
        for i, line in ipairs(sec.lines) do
            lblIdx = lblIdx + 1
            if lblIdx > RDS.MAX_SOURCE_LINES then break end
            local lbl = RDS.sourceLabels[lblIdx]
            lbl:ClearAllPoints()
            lbl:SetPoint("TOPLEFT", RDS.frame, "TOPLEFT", RDS.INDENT, y)
            lbl:SetText(line)
            lbl:Show()
            if sec.targets and sec.targets[i] then
                clickIdx = clickIdx + 1
                ACC.showVendorClick(clickIdx, lbl, sec.targets[i], recipe, sec.targetKind)
            end
            y = y - RDS.ROW_HEIGHT
        end
        -- After drop lines, show "… N more" button if some were hidden.
        if sec.header == "Drops from:" and hiddenDrops > 0 then
            RDS.showMoreDropsButton:ClearAllPoints()
            RDS.showMoreDropsButton:SetPoint("TOPLEFT", RDS.frame, "TOPLEFT", RDS.INDENT, y)
            RDS.showMoreDropsButton:SetWidth(RDS.frame:GetWidth() - RDS.INDENT - RDS.PADDING)
            RDS.showMoreDropsButton.text:SetText("|cff00ccff… " .. hiddenDrops .. " more — click to show all|r")
            RDS.showMoreDropsButton:SetScript("OnClick", function()
                showAllDrops = true
                ACC.showRecipeDetail(RDS.currentRecipe, RDS.currentBtn)
            end)
            RDS.showMoreDropsButton:Show()
            buttonShown = true
            y = y - RDS.ROW_HEIGHT
        end
        y = y - RDS.ROW_GAP
    end

    for i = hdrIdx + 1, RDS.MAX_SOURCE_HEADERS do RDS.sourceHeaders[i]:Hide() end
    for i = lblIdx + 1, RDS.MAX_SOURCE_LINES   do RDS.sourceLabels[i]:Hide()  end
    if not buttonShown then RDS.showMoreDropsButton:Hide() end
    ACC.hideVendorClicks(clickIdx + 1)

    showAllDrops = false
    return y
end
