-- GuildCrafters.lua — asks your guild (and GreenWall co-guilds) who can craft a recipe.
-- The recipe detail panel has a "Who can craft:" line; clicking it sends the recipe's spell ID out as a
-- hidden addon message. Everyone online running ACC whose characters know the recipe answers
-- with the names of those characters (from their Tracker data, so alts count too).
-- /acc craft (or the old /acc guild) turns asking and answering off.
--
-- Messages are short ";"-separated strings starting with the protocol version:
--   1;Q;spellId                  who can craft this?  (guild + GreenWall, sent on the click)
--   1;A;spellId;Name,Alt,...     these characters of mine know it  (addon whisper to the asker;
--                                ACC 1.7.3/1.7.4 still answer on the guild channel)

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

-- /acc guild debug: prints every step of asking and answering to chat. Not saved; resets on reload.
local debugOn = false

local function debug(msg)
    if debugOn then DEFAULT_CHAT_FRAME:AddMessage("|cffff8800ACC guild debug:|r " .. msg) end
end

function ACC.toggleGuildDebug()
    debugOn = not debugOn
    say("Who can craft debug messages " .. (debugOn and "on (until you reload)." or "off."))
end

local function recipeName(spellId)
    local recipe = ACC_DataManager.recipeById[spellId]
    return recipe and recipe.name or tostring(spellId)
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
    if IsInGuild() then
        local ok, result = pcall(C_ChatInfo.SendAddonMessage, PREFIX, msg, "GUILD")
        debug("sent to guild: " .. msg .. " (" .. (ok and tostring(result) or ("error: " .. tostring(result))) .. ")")
    end
    local api = greenWall()
    if api then
        local ok = pcall(api.SendMessage, ADDON_NAME, msg)
        debug("sent through GreenWall: " .. msg .. (ok and "" or " (failed)"))
    end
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

    local request = { askedAt = GetTime(), done = false, answers = {} }
    results[spellId] = request
    say("Asking who can craft " .. recipeName(spellId) .. "...")
    send(PROTOCOL .. SEP .. "Q" .. SEP .. spellId)
    if ACC.updateGuildLine then ACC.updateGuildLine(spellId) end
    C_Timer.After(ANSWER_WAIT, function()
        if results[spellId] ~= request then return end
        request.done = true
        if next(request.answers) == nil then
            say("Nobody online answered that they can craft " .. recipeName(spellId) .. ".")
        end
        if ACC.updateGuildLine then ACC.updateGuildLine(spellId) end
    end)
end

-- ── Answering ─────────────────────────────────────────────────────────────────

-- Answers go straight back to the asker as an addon whisper. A GreenWall message is a chat
-- channel message, which the game only lets an addon send during a click or key press; an
-- answer sent a few seconds after the question arrived would be blocked. Addon whispers have no
-- such limit and reach anyone on the realm, whatever their guild.
local function whisper(msg, target)
    local ok, result = pcall(C_ChatInfo.SendAddonMessage, PREFIX, msg, "WHISPER", target)
    debug("whispered to " .. target .. ": " .. msg .. " ("
        .. (ok and tostring(result) or ("error: " .. tostring(result))) .. ")")
end

local function answer(spellId, asker)
    local names = ACC_Tracker.WhoKnows(spellId)
    -- The saved list only fills when a profession window is opened, so also check the
    -- character that is logged in right now.
    local me = UnitName("player")
    if ACC_Tracker.IsKnown(spellId) then
        local listed = false
        for _, name in ipairs(names) do
            if name == me then listed = true end
        end
        if not listed then table.insert(names, 1, me) end
    end
    if #names == 0 then
        debug("none of your characters know " .. recipeName(spellId)
            .. ", so no answer. (Saved recipes only update when you open a profession window.)")
        return
    end
    -- The same question can arrive twice (guild and GreenWall); answer each asker once.
    local key = asker .. SEP .. spellId
    local now = GetTime()
    if repliedAt[key] and now - repliedAt[key] < REPLY_GAP then
        debug("already answered " .. asker .. " about " .. recipeName(spellId) .. " a moment ago")
        return
    end
    debug("answering " .. asker .. " for " .. recipeName(spellId) .. ": " .. table.concat(names, ", "))
    repliedAt[key] = now
    C_Timer.After(math.random(REPLY_DELAY_MIN, REPLY_DELAY_MAX), function()
        local msg = PROTOCOL .. SEP .. "A" .. SEP .. spellId .. SEP
        local list = {}
        for _, name in ipairs(names) do
            -- Stay inside the 255 byte message limit.
            if #msg + #table.concat(list, ",") + #name + 1 > 250 then break end
            list[#list + 1] = name
        end
        whisper(msg .. table.concat(list, ","), asker)
    end)
end

local function receiveAnswer(spellId, nameList, sender)
    local result = results[spellId]
    if not result then
        debug("answer from " .. sender .. " for a recipe you did not ask about")
        return
    end
    local names = {}
    for name in nameList:gmatch("[^,]+") do
        if #name <= MAX_NAME then names[#names + 1] = name end
    end
    if #names == 0 then return end
    local short = Ambiguate(sender, "short")
    local firstAnswer = result.answers[short] == nil
    result.answers[short] = names
    if firstAnswer then
        say(table.concat(names, ", ") .. " can craft " .. recipeName(spellId) .. ".")
    end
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

-- route: "guild", "greenwall" or "whisper", the way the message arrived.
local function onMessage(text, sender, route)
    if type(text) ~= "string" or type(sender) ~= "string" then return end
    if not ACC.guildCraftersEnabled() then
        debug("ignored " .. text .. " from " .. sender .. ": /acc guild is turned off")
        return
    end
    if #text > 255 then return end
    local fields = split(text)
    if fields[1] ~= PROTOCOL then
        debug("ignored " .. text .. " from " .. sender .. ": different protocol version")
        return
    end
    if ignoredSender(sender) then
        debug("ignored " .. text .. " from " .. sender .. ": yourself or another realm (your realm: "
            .. tostring(GetNormalizedRealmName and GetNormalizedRealmName()) .. ")")
        return
    end
    if not allowSender(sender) then
        debug("ignored " .. text .. " from " .. sender .. ": too many messages")
        return
    end

    local spellId = tonumber(fields[3])
    if not spellId or not ACC_DataManager.recipeById[spellId] then
        debug("ignored " .. text .. " from " .. sender .. ": unknown recipe")
        return
    end
    debug("received " .. (fields[2] == "Q" and "question" or "answer") .. " from " .. sender
        .. " about " .. recipeName(spellId) .. " (" .. route .. ")")
    -- Questions only count when asked of everyone, never whispered.
    if fields[2] == "Q" and route ~= "whisper" then
        answer(spellId, sender)
    elseif fields[2] == "A" and fields[4] then
        receiveAnswer(spellId, fields[4], sender)
    end
end

-- ── Toggle ────────────────────────────────────────────────────────────────────

-- Called by /acc guild and by the minimap button menu.
function ACC.toggleGuildCrafters()
    ACC_AccountData = ACC_AccountData or {}
    ACC_AccountData.guildCraftersOff = not ACC_AccountData.guildCraftersOff
    say("Who can craft (asking your guild and GreenWall co-guilds, and answering them) "
        .. (ACC_AccountData.guildCraftersOff and "turned off." or "turned on."))
end

-- ── Events ────────────────────────────────────────────────────────────────────

local eventFrame = CreateFrame("Frame")
eventFrame:RegisterEvent("PLAYER_LOGIN")
eventFrame:RegisterEvent("CHAT_MSG_ADDON")
eventFrame:SetScript("OnEvent", function(_, event, ...)
    if event == "PLAYER_LOGIN" then
        local registered = C_ChatInfo.RegisterAddonMessagePrefix(PREFIX)
        debug("message prefix registered: " .. tostring(registered))
        local api = greenWall()
        if api then
            -- The priority must be given: GreenWall documents it as optional but fails without it.
            local ok, err = pcall(api.AddMessageHandler,
                function(_, sender, message) onMessage(message, sender, "greenwall") end, ADDON_NAME, 0)
            debug("GreenWall listener " .. (ok and "added" or ("failed: " .. tostring(err))))
        end
    else
        local prefix, text, channel, sender = ...
        if prefix ~= PREFIX then return end
        if channel == "GUILD" then
            onMessage(text, sender, "guild")
        elseif channel == "WHISPER" then
            onMessage(text, sender, "whisper")
        else
            debug("ignored " .. tostring(text) .. " from " .. tostring(sender) .. " on " .. tostring(channel))
        end
    end
end)
