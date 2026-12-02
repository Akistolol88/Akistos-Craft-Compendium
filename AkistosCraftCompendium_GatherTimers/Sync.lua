-- Sync.lua — shares gather timers with your guild, and with allied guilds through GreenWall.
-- Timers go out as hidden addon messages: to your own guild over the guild addon channel and,
-- when GreenWall is loaded, to every guild of its confederation through GreenWallAPI.
-- Only players running Gather Timers see them. /accgt share turns sending and receiving off.
--
-- Messages are short ";"-separated strings starting with the protocol version:
--   1;T;kind;mapID;zone;subzone;at;x;y;by   a running timer
--   1;R                                     asks everyone online for their running timers
--   1;P;nonce / 1;Q;nonce                   /accgt ping and the answers to it

local GT = ACC.GatherTimers

local PREFIX = "ACCGT"
-- GreenWall checks this against the addon's folder name.
local ADDON_NAME = "AkistosCraftCompendium_GatherTimers"
local PROTOCOL = "1"
local SEP = ";"
local TIMER_FIELDS = 10

-- A vein takes several hits and each one restarts the timer; it is only sent again once it
-- moved by at least this many seconds (a new respawn cycle).
local RESEND_GAP = 60
-- Seconds between two outgoing messages, to stay under the chat throttle.
local SEND_INTERVAL = 1
-- Wait after login before asking for timers, so GreenWall has joined its channel.
local REQUEST_DELAY = 20
-- Random wait before answering a request, so not everyone online answers at once.
local REPLY_DELAY_MIN, REPLY_DELAY_MAX = 2, 12
-- Messages accepted from one sender per minute; the rest are dropped.
local SENDER_LIMIT = 30
-- Seconds a received timer may lie in the future, for small clock differences.
local CLOCK_SLACK = 60
-- Longest zone, subzone or player name accepted.
local MAX_FIELD = 60

local queue = {}
local sending = false
local senderCounts, senderWindowStart = {}, 0
-- heard[key] = { at, time }: the newest timer seen on the wire for a key and when (GetTime),
-- so a reply leaves out timers someone else has already answered with.
local heard = {}
local replyPending, requestTime = false, 0

function GT.sharingEnabled()
    return not (ACCGT_DB and ACCGT_DB.shareOff)
end

-- GreenWallAPI, when GreenWall is loaded and its API is new enough.
local function greenWall()
    local api = GreenWallAPI
    if type(api) == "table" and (tonumber(api.version) or 0) >= 1 then return api end
    return nil
end

-- ── Sending ───────────────────────────────────────────────────────────────────

-- Sends the queued messages one per SEND_INTERVAL. An item with a note (the timer's name and
-- place) gets a chat line saying where it went, or why it went nowhere.
local function flush()
    local item = table.remove(queue, 1)
    if not item then
        sending = false
        return
    end
    local targets = {}
    if IsInGuild() then
        C_ChatInfo.SendAddonMessage(PREFIX, item.msg, "GUILD")
        targets[#targets + 1] = "your guild"
    end
    local api = greenWall()
    if api then
        -- A GreenWall error must not stop the queue.
        local ok, err = pcall(api.SendMessage, ADDON_NAME, item.msg)
        if ok then
            targets[#targets + 1] = "GreenWall co-guilds"
        elseif item.note then
            GT.say("GreenWall could not send the timer: " .. tostring(err))
        end
    end
    if item.note then
        if #targets > 0 then
            GT.say(item.note .. " shared with " .. table.concat(targets, " and ") .. ".")
        else
            GT.say(item.note .. " not shared: you are not in a guild and GreenWall is not loaded.")
        end
    end
    C_Timer.After(SEND_INTERVAL, flush)
end

-- note: shown in chat once the message has gone out; nil for messages sent quietly.
local function send(msg, note)
    if not GT.sharingEnabled() then return end
    queue[#queue + 1] = { msg = msg, note = note }
    if not sending then
        sending = true
        flush()
    end
end

local function coord(value)
    return value and string.format("%.3f", value) or ""
end

local function encodeTimer(entry)
    return table.concat({
        PROTOCOL, "T", entry.kind, entry.mapID, entry.zone, entry.subzone, entry.at,
        coord(entry.x), coord(entry.y), entry.by or "",
    }, SEP)
end

-- Called by GT.startTimer for every timer you start yourself (test timers excluded).
-- previousAt is the start time of the timer it replaced, if any.
function GT.shareTimer(entry, previousAt)
    if previousAt and entry.at - previousAt < RESEND_GAP then return end
    local note = GT.KINDS[entry.kind].label .. " timer for " .. GT.describePlace(entry)
    if not GT.sharingEnabled() then
        GT.say(note .. " not shared: sharing is off (/accgt share).")
        return
    end
    send(encodeTimer(entry), note)
end

local function requestTimers()
    send(PROTOCOL .. SEP .. "R")
end

-- Answers a request with every running timer nobody else has answered with yet, quietly
-- apart from one line saying how many went out.
local function reply()
    replyPending = false
    local now = GetServerTime()
    local count = 0
    for _, entry in ipairs(GT.getTimers()) do
        local def = GT.KINDS[entry.kind]
        local seen = heard[GT.timerKey(entry.kind, entry.mapID, entry.subzone)]
        local answered = seen and seen.time > requestTime and seen.at >= entry.at
        if not entry.test and not answered and now - entry.at <= def.maxRespawn then
            send(encodeTimer(entry))
            count = count + 1
        end
    end
    if count > 0 then
        GT.say("Sent " .. count .. " running timer" .. (count == 1 and "" or "s")
            .. " to a guildmate who just logged in.")
    end
end

-- ── Receiving ─────────────────────────────────────────────────────────────────

local function split(text)
    local fields = {}
    for field in (text .. SEP):gmatch("([^" .. SEP .. "]*)" .. SEP) do
        fields[#fields + 1] = field
    end
    return fields
end

-- Returns whether a sender ("Name" or "Name-Realm") is this character or plays on another
-- realm, whose nodes are not ours.
local function checkSender(sender)
    local name, realm = sender:match("^([^-]+)-?(.*)$")
    if not name then return true, true end
    local ownRealm = GetNormalizedRealmName and GetNormalizedRealmName()
    local foreign = realm ~= "" and ownRealm ~= nil and realm ~= ownRealm
    return name == UnitName("player") and not foreign, foreign
end

local function allowSender(sender)
    local now = GetTime()
    if now - senderWindowStart > 60 then
        senderCounts, senderWindowStart = {}, now
    end
    senderCounts[sender] = (senderCounts[sender] or 0) + 1
    return senderCounts[sender] <= SENDER_LIMIT
end

local function findGroupByName(mapID, name)
    for _, group in ipairs((GT.GROUPS and GT.GROUPS[mapID]) or {}) do
        if group.name == name then return group end
    end
    return nil
end

local function validCoord(value)
    return value and value >= 0 and value <= 1 and value or nil
end

local function receiveTimer(fields, sender)
    local kind, mapID, zone, subzone = fields[3], tonumber(fields[4]), fields[5], fields[6]
    local at, by = tonumber(fields[7]), fields[10]
    local x, y = validCoord(tonumber(fields[8])), validCoord(tonumber(fields[9]))
    local def = GT.KINDS[kind]
    if not def or not mapID or not at or zone == "" or subzone == "" then return end
    if #zone > MAX_FIELD or #subzone > MAX_FIELD or #by > MAX_FIELD then return end

    -- Finished timers are not taken over; ones from the future are bogus.
    local now = GetServerTime()
    if at > now + CLOCK_SLACK or now - at > def.maxRespawn then return end

    -- A known Rich Thorium group keeps its own marker position.
    if def.perSubzone then
        local group = findGroupByName(mapID, subzone)
        if group then x, y = group.x / 100, group.y / 100 end
    end
    if not (x and y) then x, y = nil, nil end

    local key = GT.timerKey(kind, mapID, subzone)
    if not heard[key] or heard[key].at < at then
        heard[key] = { at = at, time = GetTime() }
    else
        heard[key].time = GetTime()
    end

    -- The newest timer for a node wins.
    local timers = GT.realmTimers()
    local old = timers[key]
    if old and old.at >= at then return end
    if by == "" then by = Ambiguate(sender, "short") end
    timers[key] = {
        kind    = kind,
        mapID   = mapID,
        zone    = zone,
        subzone = subzone,
        x       = x,
        y       = y,
        at      = at,
        by      = by,
        shared  = true,
    }
    if not old or at - old.at >= RESEND_GAP then
        GT.say(def.label .. " timer for " .. GT.describePlace(timers[key]) .. " from " .. by
            .. " (" .. GT.formatState(timers[key]) .. ").")
    end
    GT.notifyChanged()
end

local function onRequest()
    if replyPending then return end
    replyPending = true
    requestTime = GetTime()
    C_Timer.After(math.random(REPLY_DELAY_MIN, REPLY_DELAY_MAX), reply)
end

-- ── Ping (/accgt ping) ────────────────────────────────────────────────────────
-- Tests sharing with nobody else around: the server sends your own guild addon messages back
-- to you, and GreenWall does the same, so seeing the ping come back proves each route works.
-- Everyone online with Gather Timers answers with a pong, which shows who else has it.

local PING_WAIT = 15
local PONG_DELAY_MAX = 5

-- { nonce, started, echoes = { [route] = seconds }, players = { [name] = true } }
local ping

local function reportPing()
    local p = ping
    GT.say("Timer sharing test:")
    local function line(text)
        DEFAULT_CHAT_FRAME:AddMessage("  " .. text)
    end
    if not IsInGuild() then
        line("Guild: you are not in a guild.")
    elseif p.echoes.guild then
        line(string.format("Guild: |cff1eff00working|r (came back after %.1fs).", p.echoes.guild))
    else
        line("Guild: |cffff1a1asent, but it never came back.|r")
    end
    if not greenWall() then
        line("GreenWall: not loaded.")
    elseif p.echoes.greenwall then
        line(string.format("GreenWall: |cff1eff00working|r (came back after %.1fs).", p.echoes.greenwall))
    else
        line("GreenWall: |cffff1a1asent, but it never came back.|r Is GreenWall connected to its channel?")
    end
    local names = {}
    for name in pairs(p.players) do names[#names + 1] = name end
    table.sort(names)
    if #names == 0 then
        line("Nobody else online answered, so nobody else is running Gather Timers right now.")
    else
        line(#names .. " other player" .. (#names == 1 and "" or "s") .. " with Gather Timers: "
            .. table.concat(names, ", "))
    end
end

function GT.pingSync()
    if not GT.sharingEnabled() then
        GT.say("Sharing is off; turn it on with /accgt share first.")
        return
    end
    if ping and GetTime() - ping.started < PING_WAIT then
        GT.say("A sharing test is already running.")
        return
    end
    ping = { nonce = tostring(math.random(100000, 999999)), started = GetTime(), echoes = {}, players = {} }
    send(PROTOCOL .. SEP .. "P" .. SEP .. ping.nonce)
    GT.say("Testing timer sharing, results in " .. PING_WAIT .. " seconds...")
    C_Timer.After(PING_WAIT, reportPing)
end

-- ── Dispatch ──────────────────────────────────────────────────────────────────

-- route is "guild" or "greenwall", the way the message arrived.
local function onMessage(text, sender, route)
    if not GT.sharingEnabled() or type(text) ~= "string" or type(sender) ~= "string" then return end
    if #text > 255 then return end
    local fields = split(text)
    if fields[1] ~= PROTOCOL then return end

    local isSelf, foreign = checkSender(sender)
    if isSelf then
        -- Our own ping coming back is the only message of ours worth looking at.
        if fields[2] == "P" and ping and fields[3] == ping.nonce and not ping.echoes[route] then
            ping.echoes[route] = GetTime() - ping.started
        end
        return
    end
    if foreign or not allowSender(sender) then return end

    local nonce = fields[3] and fields[3]:match("^%d+$")
    if fields[2] == "T" and #fields == TIMER_FIELDS then
        receiveTimer(fields, sender)
    elseif fields[2] == "R" then
        onRequest()
    elseif fields[2] == "P" and nonce then
        C_Timer.After(math.random(1, PONG_DELAY_MAX), function()
            send(PROTOCOL .. SEP .. "Q" .. SEP .. nonce)
        end)
    elseif fields[2] == "Q" and nonce and ping and nonce == ping.nonce then
        ping.players[Ambiguate(sender, "short")] = true
    end
end

-- ── Toggle ────────────────────────────────────────────────────────────────────

-- Called by /accgt share and by the ACC minimap button menu.
function GT.toggleSharing()
    ACCGT_DB.shareOff = not ACCGT_DB.shareOff
    GT.say("Sharing gather timers with your guild" .. (greenWall() and " and GreenWall co-guilds" or "")
        .. (ACCGT_DB.shareOff and " turned off." or " turned on."))
    if not ACCGT_DB.shareOff then requestTimers() end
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
            -- Echoes (our own messages) are passed on too, for /accgt ping.
            api.AddMessageHandler(function(_, sender, message)
                onMessage(message, sender, "greenwall")
            end, ADDON_NAME)
        end
        C_Timer.After(REQUEST_DELAY, requestTimers)
    else
        local prefix, text, channel, sender = ...
        if prefix == PREFIX and channel == "GUILD" then
            onMessage(text, sender, "guild")
        end
    end
end)
