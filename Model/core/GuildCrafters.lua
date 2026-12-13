-- GuildCrafters.lua — "Who can craft": asks other players who use ACC who can craft a recipe.
-- The recipe detail panel has a "Who can craft:" line; clicking it sends the recipe's spell ID out as
-- a hidden addon message: to your guild, through GreenWall to its co-guilds, and as a whisper to
-- every player with ACC met before (any guild, same realm). Everyone online whose characters know
-- the recipe answers by whisper with the names of those characters (from their Tracker data, so
-- alts count too). /acc craft (or the old /acc guild) turns asking and answering off.
--
-- Messages are short ";"-separated strings starting with the protocol version:
--   1;Q;spellId                  who can craft this?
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
-- Players with ACC met before are asked directly; the most recently met first, at most this many.
local MAX_DIRECT = 40
-- Players not heard from for this long are forgotten.
local PEER_FORGET = 30 * 24 * 3600
-- A whisper to someone offline makes the game print "No player named ..."; those lines are hidden
-- for this many seconds after asking.
local OFFLINE_HIDE = 10

-- results[spellId] = { askedAt = GetTime(), done = bool, answers = { [sender] = { names } } }
local results = {}
local repliedAt = {}
-- whisperedAt[name] = GetTime() of the last direct question to that player.
local whisperedAt = {}
local senderCounts, senderWindowStart = {}, 0

local function say(msg)
    DEFAULT_CHAT_FRAME:AddMessage(CHAT_PREFIX .. msg)
end

-- /acc craft debug: prints every step of asking and answering to chat. Not saved; resets on reload.
local debugOn = false

local function debug(msg)
    if debugOn then DEFAULT_CHAT_FRAME:AddMessage("|cffff8800ACC craft debug:|r " .. msg) end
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

-- ── Players with ACC met before ──
-- Saved per realm in ACC_AccountData.craftPeers[realm][name] = server time last heard from, so
-- every character of the account can ask them (an alt in their guild meets them, your main asks).

local function realmPeers()
    ACC_AccountData = ACC_AccountData or {}
    ACC_AccountData.craftPeers = ACC_AccountData.craftPeers or {}
    local realm = (GetNormalizedRealmName and GetNormalizedRealmName()) or GetRealmName() or "?"
    ACC_AccountData.craftPeers[realm] = ACC_AccountData.craftPeers[realm] or {}
    return ACC_AccountData.craftPeers[realm]
end

local function rememberPeer(name)
    name = Ambiguate(name, "short")
    if name == "" or #name > MAX_NAME then return end
    realmPeers()[name] = GetServerTime()
end

-- Players to ask directly, most recently met first: ACC's own list plus the players Gather
-- Timers has heard from (it comes with ACC). Your own characters are left out.
local function directPeers()
    local now = GetServerTime()
    local seen = {}
    local peers = realmPeers()
    for name, at in pairs(peers) do
        if now - at > PEER_FORGET then peers[name] = nil else seen[name] = at end
    end
    local gtPeers = ACCGT_DB and ACCGT_DB.peers and ACCGT_DB.peers[GetRealmName() or ""]
    for name, peer in pairs(gtPeers or {}) do
        local at = type(peer) == "table" and peer.seen
        if at and now - at <= PEER_FORGET and (not seen[name] or seen[name] < at) then seen[name] = at end
    end
    local own = (ACC_AccountData and ACC_AccountData.characters) or {}
    local list = {}
    for name, at in pairs(seen) do
        if not own[name] and name ~= UnitName("player") then list[#list + 1] = { name = name, at = at } end
    end
    table.sort(list, function(a, b) return a.at > b.at end)
    local names = {}
    for i = 1, math.min(#list, MAX_DIRECT) do names[i] = list[i].name end
    return names
end

-- /acc craft add Name: a player with ACC to ask from now on, e.g. a friend in another guild.
function ACC.addCraftPeer(name)
    name = name and name:match("^%s*(.-)%s*$") or ""
    if name == "" or name:find("[%s,;]") then
        say("Usage: /acc craft add Name (a player on your realm who uses this addon).")
        return
    end
    name = name:sub(1, 1):upper() .. name:sub(2)
    rememberPeer(name)
    say(name .. " will be asked directly when you ask who can craft a recipe.")
end

-- True when a question can reach anyone: in a guild, GreenWall is loaded, or players are known.
function ACC.canAskGuild()
    return IsInGuild() or greenWall() ~= nil or #directPeers() > 0
end

-- Hides "No player named X is currently playing." for players just asked directly.
local offlinePattern
local function hideOfflineNotice(_, _, msg)
    if not offlinePattern then
        local text = ERR_CHAT_PLAYER_NOT_FOUND_S or "No player named '%s' is currently playing."
        local escaped = text:gsub("[%(%)%.%+%-%*%?%[%]%^%$]", "%%%0")
        offlinePattern = "^" .. escaped:gsub("%%s", "(.+)") .. "$"
    end
    local name = type(msg) == "string" and msg:match(offlinePattern)
    local at = name and whisperedAt[Ambiguate(name, "short")]
    return at ~= nil and GetTime() - at < OFFLINE_HIDE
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
        say("Nobody to ask yet: you are not in a guild and know no other players with this addon."
            .. " Add one with /acc craft add Name.")
        return
    end
    local previous = results[spellId]
    if previous and GetTime() - previous.askedAt < ASK_AGAIN then return end

    local request = { askedAt = GetTime(), done = false, answers = {} }
    results[spellId] = request
    say("Asking who can craft " .. recipeName(spellId) .. "...")
    local question = PROTOCOL .. SEP .. "Q" .. SEP .. spellId
    send(question)
    local now = GetTime()
    local peers = directPeers()
    for _, name in ipairs(peers) do
        whisperedAt[name] = now
        C_ChatInfo.SendAddonMessage(PREFIX, question, "WHISPER", name)
    end
    debug("asked directly: " .. (#peers > 0 and table.concat(peers, ", ") or "nobody known yet"))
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
    -- The same question can arrive more than once (guild, GreenWall, whisper); answer each asker once.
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
    rememberPeer(sender)
    if fields[2] == "Q" then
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
    say("Who can craft (asking other players who use this addon, and answering them) "
        .. (ACC_AccountData.guildCraftersOff and "turned off." or "turned on."))
end

-- ── Events ────────────────────────────────────────────────────────────────────

local eventFrame = CreateFrame("Frame")
eventFrame:RegisterEvent("PLAYER_LOGIN")
eventFrame:RegisterEvent("CHAT_MSG_ADDON")
eventFrame:SetScript("OnEvent", function(_, event, ...)
    if event == "PLAYER_LOGIN" then
        local registered = C_ChatInfo.RegisterAddonMessagePrefix(PREFIX)
        ChatFrame_AddMessageEventFilter("CHAT_MSG_SYSTEM", hideOfflineNotice)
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
