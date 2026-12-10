-- GuildCrafters.lua — asks your guild (and GreenWall co-guilds) who can craft a recipe.
-- The recipe detail panel has a "Guild:" line; clicking it sends the recipe's spell ID out as a
-- hidden addon message. Everyone online running ACC whose characters know the recipe answers
-- with the names of those characters (from their Tracker data, so alts count too).
-- /acc guild turns asking and answering off.
--
-- Messages are short ";"-separated strings starting with the protocol version:
--   1;Q;spellId                  who can craft this?
--   1;A;spellId;Name,Alt,...     these characters of mine know it

local PREFIX = "ACCRC"
-- GreenWall checks this against the addon's folder name.
local ADDON_NAME = "AkistosCraftCompendium"
local PROTOCOL = "1"
local SEP = ";"
local CHAT_PREFIX = "|cff00ccffACC:|r "

-- Seconds to collect answers before saying nobody knows it.
local ANSWER_WAIT = 6
-- Seconds before the same recipe can be asked about again.
local ASK_AGAIN = 10
-- Random wait before answering, so not everyone answers at once.
local REPLY_DELAY_MIN, REPLY_DELAY_MAX = 1, 4
-- A recipe already answered for within this many seconds is not answered again.
local REPLY_GAP = 20
-- Messages accepted from one sender per minute; the rest are dropped.
local SENDER_LIMIT = 20
local MAX_NAME = 40

-- results[spellId] = { askedAt = GetTime(), done = bool, answers = { [sender] = { names } } }
local results = {}
local repliedAt = {}
local senderCounts, senderWindowStart = {}, 0

local function say(msg)
    DEFAULT_CHAT_FRAME:AddMessage(CHAT_PREFIX .. msg)
end

function ACC.guildCraftersEnabled()
    return not (ACC_AccountData and ACC_AccountData.guildCraftersOff)
end

local function greenWall()
    local api = GreenWallAPI
    if type(api) == "table" and (tonumber(api.version) or 0) >= 1 then return api end
    return nil
end

-- True when a message can reach anyone: in a guild, or GreenWall is loaded.
function ACC.canAskGuild()
    return IsInGuild() or greenWall() ~= nil
end

local function send(msg)
    if IsInGuild() then C_ChatInfo.SendAddonMessage(PREFIX, msg, "GUILD") end
    local api = greenWall()
    if api then pcall(api.SendMessage, ADDON_NAME, msg) end
end

-- ── Asking ────────────────────────────────────────────────────────────────────

-- The answers so far for a recipe: nil when never asked, else { done, answers }.
function ACC.getGuildCrafters(spellId)
    return results[spellId]
end

function ACC.askGuildCrafters(spellId)
    if not spellId or not ACC.guildCraftersEnabled() then return end
    if not ACC.canAskGuild() then
        say("You are not in a guild, so there is nobody to ask.")
        return
    end
    local previous = results[spellId]
    if previous and GetTime() - previous.askedAt < ASK_AGAIN then return end

    results[spellId] = { askedAt = GetTime(), done = false, answers = {} }
    send(PROTOCOL .. SEP .. "Q" .. SEP .. spellId)
    if ACC.updateGuildLine then ACC.updateGuildLine(spellId) end
    C_Timer.After(ANSWER_WAIT, function()
        local result = results[spellId]
        if result then
            result.done = true
            if ACC.updateGuildLine then ACC.updateGuildLine(spellId) end
        end
    end)
end

-- ── Answering ─────────────────────────────────────────────────────────────────

local function answer(spellId)
    local names = ACC_Tracker.WhoKnows(spellId)
    if #names == 0 then return end
    local now = GetTime()
    if repliedAt[spellId] and now - repliedAt[spellId] < REPLY_GAP then return end
    repliedAt[spellId] = now
    C_Timer.After(math.random(REPLY_DELAY_MIN, REPLY_DELAY_MAX), function()
        local msg = PROTOCOL .. SEP .. "A" .. SEP .. spellId .. SEP
        local list = {}
        for _, name in ipairs(names) do
            -- Stay inside the 255 byte message limit.
            if #msg + #table.concat(list, ",") + #name + 1 > 250 then break end
            list[#list + 1] = name
        end
        send(msg .. table.concat(list, ","))
    end)
end

local function receiveAnswer(spellId, nameList, sender)
    local result = results[spellId]
    if not result then return end
    local names = {}
    for name in nameList:gmatch("[^,]+") do
        if #name <= MAX_NAME then names[#names + 1] = name end
    end
    if #names == 0 then return end
    result.answers[Ambiguate(sender, "short")] = names
    if ACC.updateGuildLine then ACC.updateGuildLine(spellId) end
end

-- ── Dispatch ──────────────────────────────────────────────────────────────────

local function split(text)
    local fields = {}
    for field in (text .. SEP):gmatch("([^" .. SEP .. "]*)" .. SEP) do
        fields[#fields + 1] = field
    end
    return fields
end

local function allowSender(sender)
    local now = GetTime()
    if now - senderWindowStart > 60 then
        senderCounts, senderWindowStart = {}, now
    end
    senderCounts[sender] = (senderCounts[sender] or 0) + 1
    return senderCounts[sender] <= SENDER_LIMIT
end

-- Our own messages come back to us, and players of other realms can craft nothing for us.
local function ignoredSender(sender)
    local name, realm = sender:match("^([^-]+)-?(.*)$")
    if not name then return true end
    local ownRealm = GetNormalizedRealmName and GetNormalizedRealmName()
    if realm ~= "" and ownRealm and realm ~= ownRealm then return true end
    return name == UnitName("player")
end

local function onMessage(text, sender)
    if not ACC.guildCraftersEnabled() or type(text) ~= "string" or type(sender) ~= "string" then return end
    if #text > 255 then return end
    local fields = split(text)
    if fields[1] ~= PROTOCOL or ignoredSender(sender) or not allowSender(sender) then return end

    local spellId = tonumber(fields[3])
    if not spellId or not ACC_DataManager.recipeById[spellId] then return end
    if fields[2] == "Q" then
        answer(spellId)
    elseif fields[2] == "A" and fields[4] then
        receiveAnswer(spellId, fields[4], sender)
    end
end

-- ── Toggle ────────────────────────────────────────────────────────────────────

-- Called by /acc guild and by the minimap button menu.
function ACC.toggleGuildCrafters()
    ACC_AccountData = ACC_AccountData or {}
    ACC_AccountData.guildCraftersOff = not ACC_AccountData.guildCraftersOff
    say("Asking your guild who can craft a recipe, and answering when they ask, "
        .. (ACC_AccountData.guildCraftersOff and "turned off." or "turned on."))
end

-- ── Events ────────────────────────────────────────────────────────────────────

local eventFrame = CreateFrame("Frame")
eventFrame:RegisterEvent("PLAYER_LOGIN")
eventFrame:RegisterEvent("CHAT_MSG_ADDON")
eventFrame:SetScript("OnEvent", function(_, event, ...)
    if event == "PLAYER_LOGIN" then
        C_ChatInfo.RegisterAddonMessagePrefix(PREFIX)
        local api = greenWall()
        if api then
            api.AddMessageHandler(function(_, sender, message) onMessage(message, sender) end, ADDON_NAME)
        end
    else
        local prefix, text, channel, sender = ...
        if prefix == PREFIX and channel == "GUILD" then onMessage(text, sender) end
    end
end)
