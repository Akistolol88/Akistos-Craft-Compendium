-- Crafters.lua — "Who can craft": asks everyone online who uses ACC who can craft a recipe.
-- Every player running ACC joins a hidden chat channel (CHANNEL_NAME) a little after login. The
-- recipe detail panel has a "Who can craft:" line; clicking it sends the recipe's spell ID into
-- that channel (and to your guild, for players on older versions).
-- Everyone online whose characters know the recipe whispers back the names of those characters
-- (from their Tracker data, so alts count too). Only online players answer, so an answer also
-- means they are online. /acc craft turns asking and answering off.
--
-- Messages are short ";"-separated strings starting with the protocol version:
--   1;Q;spellId                  who can craft this?  (channel + guild, sent on the click)
--   1;A;spellId;Name,Alt,...     these characters of mine know it  (addon whisper to the asker;
--                                ACC 1.7.3/1.7.4 still answer on the guild channel)
--   1;A;spellId;Name,Alt,...;t,t,...   the same for a transmute or Mooncloth (ACC 1.8.0+): also
--                                when each character's cooldown is ready (server time, 0 = ready
--                                now, ? = unknown). Older versions ignore the extra field.

local PREFIX = "ACCRC"
local PROTOCOL = "1"
local SEP = ";"
local CHAT_PREFIX = "|cff00ccffACC:|r "

-- The hidden channel every ACC user on the realm joins.
local CHANNEL_NAME = "AkistosCraft"
-- Seconds after entering the world before joining, so the game's own channels (General, Trade)
-- keep their usual numbers; and between tries when joining fails.
local JOIN_DELAY = 15
local JOIN_RETRY = 30
local JOIN_TRIES = 10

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

-- results[spellId] = { askedAt = GetTime(), done = bool, answers = { [sender] = { names } },
--                     readyAt = { [sender] = { [name] = server time, false = unknown } } }
local results = {}
local repliedAt = {}
local senderCounts, senderWindowStart = {}, 0

local function say(msg)
    DEFAULT_CHAT_FRAME:AddMessage(CHAT_PREFIX .. msg)
end

-- /acc craft debug: prints every step of asking and answering to chat. Not saved; resets on reload.
local debugOn = false

local function debug(msg)
    if debugOn then DEFAULT_CHAT_FRAME:AddMessage("|cffff8800ACC craft debug:|r " .. msg) end
end

local function recipeName(spellId)
    local recipe = ACC_DataManager.recipeById[spellId]
    return recipe and recipe.name or tostring(spellId)
end

function ACC.craftersEnabled()
    return not (ACC_AccountData and ACC_AccountData.craftersOff)
end

-- ── The hidden channel ──────────────────────────────────────────────────────
-- Shared with Gather Timers (ACC.addonChannelNumber), which sends its timers through it too.

-- The channel's number, 0 while not joined.
local function channelNumber()
    return (GetChannelName(CHANNEL_NAME)) or 0
end
ACC.addonChannelNumber = channelNumber

-- The channel is needed while Who can craft or Gather Timers' sharing is on.
local function wantChannel()
    local gt = ACC.GatherTimers
    return ACC.craftersEnabled() or (gt and gt.sharingEnabled and gt.sharingEnabled()) or false
end

-- ── Sending and receiving through the channel ──
-- The game rejects hidden addon messages in a custom channel (tested), so these are ordinary
-- chat lines "TAG~message" in it, like GreenWall's. An addon may only send one during a click or
-- key press. The channel is taken out of every chat window and its lines are filtered out, so
-- they are never shown. Gather Timers uses this too (tag ACCGT).
local CHANNEL_SEP = "~"
local sendChat = (C_ChatInfo and C_ChatInfo.SendChatMessage) or SendChatMessage
-- channelListeners[tag] = function(message, sender)
local channelListeners = {}

-- Receives the channel's lines that start with tag.
function ACC.listenAddonChannel(tag, listener)
    channelListeners[tag] = listener
end

-- Sends message into the channel under tag; true when it went out. Only call it during a click
-- or key press, or the game blocks it with an error.
function ACC.sendAddonChannel(tag, message)
    local number = channelNumber()
    if number == 0 then return false end
    return (pcall(sendChat, tag .. CHANNEL_SEP .. message, "CHANNEL", nil, number))
end

-- True for our channel, by its number or its name (the game may change the name's capitals).
local function isOurChannelId(channelIndex, channelBaseName)
    local number = channelNumber()
    if number > 0 and channelIndex == number then return true end
    return type(channelBaseName) == "string" and channelBaseName:lower() == CHANNEL_NAME:lower()
end

local function onChannelLine(text, sender, channelIndex, channelBaseName)
    if not isOurChannelId(channelIndex, channelBaseName) or type(text) ~= "string" then return end
    local tag, message = text:match("^(%w+)" .. CHANNEL_SEP .. "(.*)$")
    local listener = tag and channelListeners[tag]
    if listener then listener(message, sender) end
end

-- Hides the channel's lines and join notices from every chat window, even one it was added to.
local function isOurChannel(_, _, ...)
    return isOurChannelId(select(8, ...), select(9, ...))
end
ChatFrame_AddMessageEventFilter("CHAT_MSG_CHANNEL", isOurChannel)
ChatFrame_AddMessageEventFilter("CHAT_MSG_CHANNEL_NOTICE", isOurChannel)
ChatFrame_AddMessageEventFilter("CHAT_MSG_CHANNEL_JOIN", isOurChannel)
ChatFrame_AddMessageEventFilter("CHAT_MSG_CHANNEL_LEAVE", isOurChannel)

-- Takes the channel out of every chat window, so nothing of it is ever shown.
local function hideChannel()
    for i = 1, NUM_CHAT_WINDOWS or 10 do
        local frame = _G["ChatFrame" .. i]
        if frame then pcall(ChatFrame_RemoveChannel, frame, CHANNEL_NAME) end
    end
end

local function joinChannel(triesLeft)
    if not wantChannel() then return end
    if channelNumber() == 0 then JoinTemporaryChannel(CHANNEL_NAME) end
    local number = channelNumber()
    debug("channel " .. CHANNEL_NAME .. ": " .. (number > 0 and ("joined as " .. number) or "not joined yet"))
    if number > 0 then
        hideChannel()
    elseif triesLeft > 1 then
        C_Timer.After(JOIN_RETRY, function() joinChannel(triesLeft - 1) end)
    end
end

-- Called when Who can craft or timer sharing is turned on or off: joins or leaves the channel.
function ACC.updateAddonChannel()
    if wantChannel() then
        joinChannel(JOIN_TRIES)
    elseif channelNumber() > 0 then
        LeaveChannelByName(CHANNEL_NAME)
    end
end

-- /acc craft debug: also says whether the channel is joined.
function ACC.toggleCraftersDebug()
    debugOn = not debugOn
    say("Who can craft debug messages " .. (debugOn and "on (until you reload)." or "off."))
    local number = channelNumber()
    debug("channel " .. CHANNEL_NAME .. ": " .. (number > 0 and ("joined as " .. number) or "not joined"))
end

-- True when a question can reach anyone: the channel is joined, or you are in a guild.
function ACC.canAskCrafters()
    return channelNumber() > 0 or IsInGuild()
end

local function describeResult(ok, result)
    return " (" .. (ok and tostring(result) or ("error: " .. tostring(result))) .. ")"
end

-- Sent during the click on the "Who can craft:" line, which the game requires for channel messages.
local function send(msg)
    if channelNumber() > 0 then
        debug("sent to the channel: " .. msg .. (ACC.sendAddonChannel(PREFIX, msg) and "" or " (failed)"))
    end
    if IsInGuild() then
        local ok, result = pcall(C_ChatInfo.SendAddonMessage, PREFIX, msg, "GUILD")
        debug("sent to guild: " .. msg .. describeResult(ok, result))
    end
end

-- ── Asking ────────────────────────────────────────────────────────────────────

-- The answers so far for a recipe: nil when never asked, else { done, answers }.
function ACC.getCrafters(spellId)
    return results[spellId]
end

function ACC.askCrafters(spellId)
    if not spellId or not ACC.craftersEnabled() then return end
    if not ACC.canAskCrafters() then
        say("Not connected to the other players yet; try again in a moment.")
        joinChannel(1)
        return
    end
    local previous = results[spellId]
    if previous and GetTime() - previous.askedAt < ASK_AGAIN then return end

    local request = { askedAt = GetTime(), done = false, answers = {}, readyAt = {} }
    results[spellId] = request
    say("Asking who can craft " .. recipeName(spellId) .. "...")
    send(PROTOCOL .. SEP .. "Q" .. SEP .. spellId)
    if ACC.updateCraftersLine then ACC.updateCraftersLine(spellId) end
    C_Timer.After(ANSWER_WAIT, function()
        if results[spellId] ~= request then return end
        request.done = true
        if next(request.answers) == nil then
            say("Nobody online answered that they can craft " .. recipeName(spellId) .. ".")
        end
        if ACC.updateCraftersLine then ACC.updateCraftersLine(spellId) end
    end)
end

-- ── Answering ─────────────────────────────────────────────────────────────────

-- Answers go straight back to the asker as an addon whisper: it reaches anyone on the realm,
-- whatever their guild, and unlike a channel message it may be sent without a click.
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
    -- The same question can arrive twice (channel and guild); answer each asker once.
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
        local kind = ACC.cooldownSharingOn() and ACC.cooldownKindOf(spellId)
        if kind then ACC.scanCooldowns() end
        local list, times = {}, {}
        local length = #msg
        for _, name in ipairs(names) do
            local time = kind and ACC.encodeCooldown(name, kind)
            -- Stay inside the 255 byte message limit.
            length = length + #name + 1 + (time and #time + 1 or 0)
            if length > 250 then break end
            list[#list + 1] = name
            times[#times + 1] = time or nil
        end
        msg = msg .. table.concat(list, ",")
        if kind then msg = msg .. SEP .. table.concat(times, ",") end
        whisper(msg, asker)
    end)
end

-- timeList holds the cooldown of each name, in the same order; nil from older versions.
local function receiveAnswer(spellId, nameList, timeList, sender)
    local result = results[spellId]
    if not result then
        debug("answer from " .. sender .. " for a recipe you did not ask about")
        return
    end
    local times = {}
    for time in (timeList or ""):gmatch("[^,]+") do times[#times + 1] = time end
    local names, readyAt, described = {}, {}, {}
    local index = 0
    for name in nameList:gmatch("[^,]+") do
        index = index + 1
        if #name <= MAX_NAME then
            names[#names + 1] = name
            if ACC.cooldownKindOf(spellId) then readyAt[name] = ACC.decodeCooldown(times[index]) end
            local status = ACC.cooldownStatus(readyAt[name])
            described[#described + 1] = status and (ACC.cooldownName(name) .. " (" .. status .. ")") or name
        end
    end
    if #names == 0 then return end
    local short = Ambiguate(sender, "short")
    local firstAnswer = result.answers[short] == nil
    result.answers[short] = names
    result.readyAt[short] = readyAt
    if firstAnswer then
        say(table.concat(described, ", ") .. " can craft " .. recipeName(spellId) .. ".")
    end
    if ACC.updateCraftersLine then ACC.updateCraftersLine(spellId) end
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

-- route: "channel", "guild" or "whisper", the way the message arrived.
local function onMessage(text, sender, route)
    if type(text) ~= "string" or type(sender) ~= "string" then return end
    if not ACC.craftersEnabled() then
        debug("ignored " .. text .. " from " .. sender .. ": /acc craft is turned off")
        return
    end
    if #text > 255 then return end
    local fields = split(text)
    if fields[1] ~= PROTOCOL then
        debug("ignored " .. text .. " from " .. sender .. ": different protocol version")
        return
    end
    if ignoredSender(sender) then
        debug("ignored " .. text .. " from " .. sender .. " (" .. route .. "): yourself or another realm (your realm: "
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
        receiveAnswer(spellId, fields[4], fields[5], sender)
    end
end

-- ── Toggle ────────────────────────────────────────────────────────────────────

-- Called by /acc craft and by the minimap button menu. Off also leaves the channel, unless
-- Gather Timers still shares timers through it.
function ACC.toggleCrafters()
    ACC_AccountData = ACC_AccountData or {}
    ACC_AccountData.craftersOff = not ACC_AccountData.craftersOff
    say("Who can craft (asking everyone online who uses this addon, and answering them) "
        .. (ACC_AccountData.craftersOff and "turned off." or "turned on."))
    ACC.updateAddonChannel()
end

-- ── Events ────────────────────────────────────────────────────────────────────

local joinScheduled = false
local eventFrame = CreateFrame("Frame")
eventFrame:RegisterEvent("PLAYER_LOGIN")
eventFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
eventFrame:RegisterEvent("CHAT_MSG_ADDON")
eventFrame:RegisterEvent("CHAT_MSG_CHANNEL")
eventFrame:SetScript("OnEvent", function(_, event, ...)
    if event == "CHAT_MSG_CHANNEL" then
        local text, sender = ...
        onChannelLine(text, sender, select(8, ...))
    elseif event == "PLAYER_LOGIN" then
        -- The setting was called guildCraftersOff up to 1.7.5; carry it over once.
        if ACC_AccountData and ACC_AccountData.guildCraftersOff ~= nil then
            ACC_AccountData.craftersOff = ACC_AccountData.guildCraftersOff or nil
            ACC_AccountData.guildCraftersOff = nil
        end
        local registered = C_ChatInfo.RegisterAddonMessagePrefix(PREFIX)
        debug("message prefix registered: " .. tostring(registered))
        ACC.listenAddonChannel(PREFIX, function(message, sender) onMessage(message, sender, "channel") end)
    elseif event == "PLAYER_ENTERING_WORLD" then
        if not joinScheduled then
            joinScheduled = true
            C_Timer.After(JOIN_DELAY, function() joinChannel(JOIN_TRIES) end)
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
