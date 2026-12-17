-- Cooldowns.lua — profession cooldowns of every character on the account: Mooncloth (Tailoring),
-- transmutes (Alchemy, one cooldown shared by all of them) and the Salt Shaker (Leatherworking).
-- The game only tells the cooldowns of the character you are playing, so they are saved as the
-- server time at which they end and keep counting down while you are on another character.
-- Shown in their own window (View/ui/CooldownPanel.lua) and sent along with Who can craft
-- answers (Crafters.lua). At login they are listed in chat, and a chat line tells when one ends.
--
-- ACC_AccountData.cooldowns[realm][character][kind] = server time it is ready at, 0 when it was
-- ready the last time that character was checked.

local DAY = 86400
-- Shorter cooldowns than this are the global cooldown, not a profession's.
local MIN_DURATION = 3600
-- Longest cooldown believed when another player sends it.
local MAX_REMAINING = 8 * DAY
-- Readings of one cooldown differ by a second or so; smaller changes than this are ignored.
local JITTER = 5
-- Wait after login before the first check, and between an event and the check it causes.
local LOGIN_DELAY, SCAN_DELAY = 4, 1
-- Seconds between two looks for a cooldown that just ended.
local ALERT_INTERVAL = 1

local SALT_SHAKER_ITEM = 15846
local ARTISAN_LEATHERWORKING = 10662

-- In display order. Transmute: Elemental Fire is left out: it does not share the long cooldown.
local KINDS = {
    {
        key = "mooncloth", label = "Mooncloth", profession = "Tailoring",
        icon = "Interface\\Icons\\inv_fabric_moonrag_01",
        spells = { 18560 },
    },
    {
        key = "transmute", label = "Transmute", profession = "Alchemy",
        icon = "Interface\\Icons\\inv_misc_stonetablet_05",
        spells = { 17187, 11479, 11480, 17559, 17560, 17561, 17562, 17563, 17564, 17565, 17566 },
    },
    {
        key = "salt", label = "Salt Shaker", profession = "Leatherworking",
        icon = "Interface\\Icons\\inv_egg_05",
        spells = {}, item = SALT_SHAKER_ITEM,
    },
}
ACC.COOLDOWN_KINDS = KINDS

local kindBySpell = {}
for _, kind in ipairs(KINDS) do
    for _, spellId in ipairs(kind.spells) do kindBySpell[spellId] = kind.key end
end

-- "mooncloth" or "transmute" for a recipe with a tracked cooldown, else nil.
function ACC.cooldownKindOf(spellId)
    return kindBySpell[spellId]
end

-- ── Text ──────────────────────────────────────────────────────────────────────

-- days:hours:minutes:seconds, e.g. "1:04:09:30".
function ACC.formatCooldown(seconds)
    seconds = math.max(0, math.floor(seconds))
    return string.format("%d:%02d:%02d:%02d", math.floor(seconds / DAY), math.floor(seconds / 3600) % 24,
        math.floor(seconds / 60) % 60, seconds % 60)
end

-- A character name in rare item blue, for names shown with a cooldown.
function ACC.cooldownName(name)
    return "|cff0070dd" .. name .. "|r"
end

-- Coloured state of a cooldown: green "ready" or the time left in red. readyAt false means the
-- character has not been checked yet; nil (nothing known) gives nil.
function ACC.cooldownStatus(readyAt)
    if readyAt == nil then return nil end
    if readyAt == false then return "|cffffe680cooldown unknown|r" end
    local left = readyAt - GetServerTime()
    if left <= 0 then return "|cff00ff00ready|r" end
    return "|cffff4040" .. ACC.formatCooldown(left) .. "|r"
end

-- ── Reading the game's cooldowns ──────────────────────────────────────────────

-- Seconds left of a cooldown that began at start (GetTime clock), 0 when there is none.
local function remaining(start, duration)
    if not start or not duration or start <= 0 or duration < MIN_DURATION then return 0 end
    local now = GetTime()
    -- A cooldown begun before the computer was restarted is reported 2^32 ms too late.
    if start > now then start = start - 2 ^ 32 / 1000 end
    return math.max(0, start + duration - now)
end

local function spellRemaining(spellId)
    if C_Spell and C_Spell.GetSpellCooldown then
        local info = C_Spell.GetSpellCooldown(spellId)
        return info and remaining(info.startTime, info.duration) or 0
    end
    return remaining(GetSpellCooldown(spellId))
end

local function itemRemaining(itemId)
    local getCooldown = (C_Container and C_Container.GetItemCooldown) or GetItemCooldown
    if not getCooldown then return 0 end
    return remaining(getCooldown(itemId))
end

-- Cooldowns the open profession window shows: { [kind] = seconds left }.
local function windowCooldowns()
    local found = {}
    if not GetTradeSkillCooldown then return found end
    -- The window lists names in the client's language, as GetSpellInfo does.
    local kindByName = {}
    for spellId, kind in pairs(kindBySpell) do
        local name = GetSpellInfo(spellId)
        if name then kindByName[name] = kind end
    end
    for i = 1, GetNumTradeSkills() do
        local name, skillType = GetTradeSkillInfo(i)
        local kind = name and skillType ~= "header" and kindByName[name]
        local left = kind and GetTradeSkillCooldown(i)
        if left and left > (found[kind] or 0) then found[kind] = left end
    end
    return found
end

-- Whether the current character can use the cooldown at all.
local function hasKind(kind)
    for _, spellId in ipairs(kind.spells) do
        if ACC_Tracker.IsKnown(spellId) then return true end
    end
    if kind.item then
        -- In the bags or the bank, on a character with the skill to use it (not a bank alt).
        local getCount = (C_Item and C_Item.GetItemCount) or GetItemCount
        return IsSpellKnown(ARTISAN_LEATHERWORKING) == true and (getCount(kind.item, true) or 0) > 0
    end
    return false
end

-- ── Saved cooldowns ───────────────────────────────────────────────────────────

local function realmCooldowns()
    local realm = GetRealmName() or "Unknown"
    ACC_AccountData = ACC_AccountData or {}
    ACC_AccountData.cooldowns = ACC_AccountData.cooldowns or {}
    ACC_AccountData.cooldowns[realm] = ACC_AccountData.cooldowns[realm] or {}
    return ACC_AccountData.cooldowns[realm]
end

-- Checks the current character and saves what it finds. The character is saved even without any
-- of the cooldowns, so it counts as checked.
function ACC.scanCooldowns()
    local me = UnitName("player")
    if not me then return end
    local all = realmCooldowns()
    all[me] = all[me] or {}
    local saved = all[me]
    local now = GetServerTime()
    local window = windowCooldowns()

    for _, kind in ipairs(KINDS) do
        local left = window[kind.key] or 0
        for _, spellId in ipairs(kind.spells) do left = math.max(left, spellRemaining(spellId)) end
        if kind.item then left = math.max(left, itemRemaining(kind.item)) end

        local old = saved[kind.key]
        if left > 0 then
            local readyAt = now + math.floor(left + 0.5)
            if not old or math.abs(readyAt - old) > JITTER then saved[kind.key] = readyAt end
        elseif not old or old <= now then
            -- Not running. A saved cooldown that has not ended yet is kept: right after login the
            -- game can still report none, and nothing makes one end early.
            saved[kind.key] = hasKind(kind) and 0 or nil
        end
    end
    if ACC.refreshCooldownPanel then ACC.refreshCooldownPanel() end
end

-- When one of your characters on this realm has the cooldown ready: server time (0 or past =
-- ready), or nil when that character has not been checked.
function ACC.getCooldown(name, kind)
    local saved = realmCooldowns()[name]
    return saved and saved[kind]
end

-- Your characters on this realm with the cooldown, soonest ready first: { { name, readyAt }, ... }.
function ACC.listCooldowns(kind)
    local now = GetServerTime()
    local list = {}
    for name, saved in pairs(realmCooldowns()) do
        if saved[kind] then list[#list + 1] = { name = name, readyAt = saved[kind] } end
    end
    table.sort(list, function(a, b)
        local aReady, bReady = math.max(a.readyAt, now), math.max(b.readyAt, now)
        if aReady ~= bReady then return aReady < bReady end
        return a.name < b.name
    end)
    return list
end

-- Characters known to have Mooncloth or a transmute whose cooldowns were never checked, as they
-- have not logged in since the tracker was added: sorted names.
function ACC.uncheckedCooldownCharacters()
    local checked, names, listed = {}, {}, {}
    -- The recipe list is not split by realm, so a character checked on any realm is left out.
    for _, characters in pairs((ACC_AccountData and ACC_AccountData.cooldowns) or {}) do
        for name in pairs(characters) do checked[name] = true end
    end
    for spellId in pairs(kindBySpell) do
        for _, name in ipairs(ACC_Tracker.WhoKnows(spellId)) do
            if not checked[name] and not listed[name] then
                listed[name] = true
                names[#names + 1] = name
            end
        end
    end
    table.sort(names)
    return names
end

-- ── Sharing with Who can craft ────────────────────────────────────────────────

function ACC.cooldownSharingOn()
    return not (ACC_AccountData and ACC_AccountData.cooldownShareOff)
end

-- Called by /acc cooldowns share and by the minimap button menu.
function ACC.toggleCooldownSharing()
    ACC_AccountData = ACC_AccountData or {}
    ACC_AccountData.cooldownShareOff = not ACC_AccountData.cooldownShareOff
    DEFAULT_CHAT_FRAME:AddMessage("|cff00ccffACC:|r " .. (ACC_AccountData.cooldownShareOff
        and "Your Who can craft answers no longer include your transmute and Mooncloth cooldowns."
        or "Your Who can craft answers include your transmute and Mooncloth cooldowns."))
end

-- A cooldown as it goes in an answer: the server time it is ready at, 0 when ready, ? when unknown.
function ACC.encodeCooldown(name, kind)
    local readyAt = ACC.getCooldown(name, kind)
    if not readyAt then return "?" end
    return readyAt <= GetServerTime() and "0" or tostring(readyAt)
end

-- The reverse: a number, false for unknown, nil when it makes no sense.
function ACC.decodeCooldown(text)
    if text == "?" then return false end
    local readyAt = text and text:match("^%d+$") and tonumber(text)
    if not readyAt or readyAt > GetServerTime() + MAX_REMAINING then return nil end
    return readyAt
end

-- ── Chat messages ─────────────────────────────────────────────────────────────

local CHAT_PREFIX = "|cff00ccffACC:|r "

function ACC.cooldownAlertsOn()
    return not (ACC_AccountData and ACC_AccountData.cooldownAlertsOff)
end

-- Called by /acc cooldowns alerts and by the minimap button menu.
function ACC.toggleCooldownAlerts()
    ACC_AccountData = ACC_AccountData or {}
    ACC_AccountData.cooldownAlertsOff = not ACC_AccountData.cooldownAlertsOff
    DEFAULT_CHAT_FRAME:AddMessage(CHAT_PREFIX .. (ACC_AccountData.cooldownAlertsOff
        and "Profession cooldowns are no longer shown in chat."
        or "Profession cooldowns are shown in chat at login and when one is ready."))
end

-- One chat line per cooldown with all your characters on the realm that have it: "ready" in red,
-- else the time left in yellow. Nothing when no character has any.
function ACC.reportCooldowns()
    if not ACC.cooldownAlertsOn() then return end
    local now = GetServerTime()
    local lines = {}
    for _, kind in ipairs(KINDS) do
        local parts = {}
        for _, entry in ipairs(ACC.listCooldowns(kind.key)) do
            local left = entry.readyAt - now
            parts[#parts + 1] = ACC.cooldownName(entry.name) .. " "
                .. (left <= 0 and "|cffff4040ready|r" or "|cffffff00" .. ACC.formatCooldown(left) .. "|r")
        end
        if #parts > 0 then
            lines[#lines + 1] = "  |cff1eff00" .. kind.label .. "|r: " .. table.concat(parts, ", ")
        end
    end
    if #lines == 0 then return end
    DEFAULT_CHAT_FRAME:AddMessage(CHAT_PREFIX .. "|cffffff00Profession cooldowns:|r")
    for _, line in ipairs(lines) do DEFAULT_CHAT_FRAME:AddMessage(line) end
end

-- waiting[kind][character] = true while that cooldown was still running at the last look. Going
-- by this and not by the saved time works even if a scan has already reset that time to 0.
local waiting = {}

-- Says which cooldowns ended since the last look, on any of your characters on the realm.
function ACC.checkCooldownAlerts()
    local now = GetServerTime()
    for _, kind in ipairs(KINDS) do
        local before, running = waiting[kind.key] or {}, {}
        for _, entry in ipairs(ACC.listCooldowns(kind.key)) do
            if entry.readyAt > now then
                running[entry.name] = true
            elseif before[entry.name] and ACC.cooldownAlertsOn() then
                DEFAULT_CHAT_FRAME:AddMessage(CHAT_PREFIX .. "|cff1eff00" .. kind.label .. "|r is |cffff4040ready|r on "
                    .. ACC.cooldownName(entry.name) .. ".")
            end
        end
        waiting[kind.key] = running
    end
end

-- ── Events ────────────────────────────────────────────────────────────────────

local scanScheduled, ready = false, false

-- The events come in bursts (every spell you cast), so they are gathered into one check.
local function scheduleScan()
    if scanScheduled or not ready then return end
    scanScheduled = true
    C_Timer.After(SCAN_DELAY, function()
        scanScheduled = false
        ACC.scanCooldowns()
    end)
end

local eventFrame = CreateFrame("Frame")
eventFrame:RegisterEvent("PLAYER_LOGIN")
eventFrame:RegisterEvent("SPELL_UPDATE_COOLDOWN")
eventFrame:RegisterEvent("BAG_UPDATE_COOLDOWN")
eventFrame:RegisterEvent("TRADE_SKILL_SHOW")
eventFrame:RegisterEvent("TRADE_SKILL_UPDATE")
eventFrame:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_LOGIN" then
        C_Timer.After(LOGIN_DELAY, function()
            ready = true
            ACC.scanCooldowns()
            ACC.reportCooldowns()
            C_Timer.NewTicker(ALERT_INTERVAL, ACC.checkCooldownAlerts)
        end)
    else
        scheduleScan()
    end
end)
