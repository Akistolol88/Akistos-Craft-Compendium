-- Sync.lua — shares gather timers with your guild, and with allied guilds through GreenWall.
-- Timers go out as hidden addon messages: to your own guild over the guild addon channel and,
-- when GreenWall is loaded, to every guild of its confederation through GreenWallAPI.
-- GreenWall messages are chat channel messages, which the game blocks unless sent during a click
-- or key press, so they wait in an outbox until your next one (see flushGreenWall). Answers to a
-- GreenWall player (timers for their login request, pongs) go back as addon whispers.
-- Only players running Gather Timers see them. /accgt share turns sending and receiving off.
--
-- Messages are short ";"-separated strings starting with the protocol version:
--   1;T;kind;mapID;zone;subzone;at;x;y;by        a running timer
--   1;S;kind;mapID;zone;subzone;seenAt;x;y;by    a node seen up (Gather Timers 1.3.1+)
--   1;R[;version]                                asks everyone online for their running timers
--   1;P;nonce[;version] / 1;Q;nonce[;version]    /accgt ping and the answers to it
-- Older versions ignore message types and trailing fields they do not know.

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

-- ── GreenWall outbox ──
-- GreenWall messages are chat channel messages, which the game only lets an addon send during a
-- click or key press; sent at any other time they are blocked with an error. So they wait here
-- and go out on your next key press, one per press, from the OnKeyDown script of a frame of our
-- own that passes every key on to the game (a hook on the game's movement functions does NOT
-- count: tested, blocked). If the game blocks one anyway, the outbox turns itself off for the
-- session, so you see that error once at most.
local GW_OUTBOX_MAX = 20
local GW_INPUT_GAP = 1
local gwOutbox = {}
local lastGwFlush = 0
local gwBlocked = false
-- For /accgt ping: outbox messages sent on a key press, and your own GreenWall messages that
-- came back (GreenWall returns what it really put on its channel).
local gwSent, gwEchoes = 0, 0

local function queueGreenWall(msg)
    if gwBlocked then return end
    if #gwOutbox >= GW_OUTBOX_MAX then table.remove(gwOutbox, 1) end
    gwOutbox[#gwOutbox + 1] = msg
end

-- Runs during one of your own key presses (see the key frame at login).
local function flushGreenWall()
    if gwBlocked or #gwOutbox == 0 then return end
    local now = GetTime()
    if now - lastGwFlush < GW_INPUT_GAP then return end
    lastGwFlush = now
    local api = greenWall()
    if not api then
        gwOutbox = {}
        return
    end
    local msg = table.remove(gwOutbox, 1)
    -- A GreenWall error must not stop the rest.
    if pcall(api.SendMessage, ADDON_NAME, msg) then gwSent = gwSent + 1 end
end

-- The game reports a blocked GreenWall send with ADDON_ACTION_BLOCKED; one right after our
-- flush means key presses do not count either, so stop trying.
local function onActionBlocked(addon)
    if addon ~= "GreenWall" or gwBlocked or GetTime() - lastGwFlush > 1 then return end
    gwBlocked = true
    gwOutbox = {}
    GT.say("The game blocked sending timers through GreenWall, so they go to your own guild only"
        .. " this session. Please tell the addon author.")
end

-- An invisible frame that sees every key press first and passes it on to the game unchanged.
-- It cannot be set up in combat (a /reload mid-fight), so then it waits until the fight ends.
local function createKeyFrame()
    if InCombatLockdown() then
        local waiter = CreateFrame("Frame")
        waiter:RegisterEvent("PLAYER_REGEN_ENABLED")
        waiter:SetScript("OnEvent", function(self)
            self:UnregisterAllEvents()
            createKeyFrame()
        end)
        return
    end
    local frame = CreateFrame("Frame", nil, UIParent)
    -- Pass every key on; must be set before the keyboard is enabled, and out of combat.
    frame:SetPropagateKeyboardInput(true)
    frame:EnableKeyboard(true)
    frame:SetScript("OnKeyDown", flushGreenWall)
end

-- Sends the queued messages one per SEND_INTERVAL. An item with a note (the timer's name and
-- place) gets a chat line saying where it went, or why it went nowhere. An item with whisperTo
-- goes to that one player only.
local function flush(direct)
    local item = table.remove(queue, 1)
    if not item then
        sending = false
        return
    end
    if item.whisperTo then
        C_ChatInfo.SendAddonMessage(PREFIX, item.msg, "WHISPER", item.whisperTo)
        C_Timer.After(SEND_INTERVAL, flush)
        return
    end
    local targets = {}
    if IsInGuild() then
        C_ChatInfo.SendAddonMessage(PREFIX, item.msg, "GUILD")
        targets[#targets + 1] = "your guild"
    end
    local api = greenWall()
    if api and not item.guildOnly then
        if direct == true and item.byPlayer then
            -- Typed or clicked just now, so it may go through GreenWall at once.
            pcall(api.SendMessage, ADDON_NAME, item.msg)
        else
            queueGreenWall(item.msg)
        end
        targets[#targets + 1] = "GreenWall co-guilds"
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

-- msg goes to your guild and GreenWall co-guilds. opts (all optional):
--   note      shown in chat once the message has gone out
--   byPlayer  sent because you typed or clicked something, so GreenWall may take it at once
--   guildOnly not passed on to GreenWall
--   whisperTo goes to that one player only, as an addon whisper
local function send(msg, opts)
    if not GT.sharingEnabled() then return end
    local item = { msg = msg }
    for key, value in pairs(opts or {}) do item[key] = value end
    queue[#queue + 1] = item
    if not sending then
        sending = true
        flush(true)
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

local function encodeSeen(entry)
    return table.concat({
        PROTOCOL, "S", entry.kind, entry.mapID, entry.zone, entry.subzone, entry.seenAt,
        coord(entry.x), coord(entry.y), entry.seenBy or "",
    }, SEP)
end

local function addonVersion()
    local getMetadata = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
    return (getMetadata and getMetadata(ADDON_NAME, "Version")) or "?"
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
    send(encodeTimer(entry), { note = note })
end

-- Called by Core when you see a node up. Sightings made through Far Sight, Eagle Eye or
-- Mind Vision are kept to your own characters (entry.localOnly) and never go out.
function GT.shareSeen(entry)
    if not GT.seenOn() or not GT.sharingEnabled() or entry.localOnly then return end
    send(encodeSeen(entry), { note = GT.KINDS[entry.kind].label .. " sighting in " .. GT.describePlace(entry) })
end

local function requestTimers(byPlayer)
    send(PROTOCOL .. SEP .. "R" .. SEP .. addonVersion(), { byPlayer = byPlayer == true })
end

-- Answers a request with every running timer, quietly apart from one line saying how many went
-- out. A guildmate's request is answered on the guild channel, leaving out timers someone else
-- has already answered with; a GreenWall co-guild player's request is answered by whisper.
local function reply(target)
    if not target then replyPending = false end
    local opts = target and { whisperTo = target } or { guildOnly = true }
    local now = GetServerTime()
    local count = 0
    for _, entry in ipairs(GT.getTimers()) do
        local def = GT.KINDS[entry.kind]
        local seen = heard[GT.timerKey(entry.kind, entry.mapID, entry.subzone)]
        local answered = not target and seen and seen.time > requestTime and seen.at >= entry.at
        if not entry.test and not answered and now - entry.at <= def.maxRespawn then
            send(encodeTimer(entry), opts)
            count = count + 1
        end
        if not entry.test and not entry.localOnly and GT.seenOn() and GT.isSeenUp(entry, now) then
            send(encodeSeen(entry), opts)
            count = count + 1
        end
    end
    if count > 0 then
        GT.say("Sent " .. count .. " running timer" .. (count == 1 and "" or "s")
            .. " to " .. (target and Ambiguate(target, "short") or "a guildmate") .. ", who just logged in.")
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

-- 1;S;... from someone else: the node is up, as they saw it.
local function receiveSeen(fields, sender)
    if not GT.seenOn() then return end
    local kind, mapID, zone, subzone = fields[3], tonumber(fields[4]), fields[5], fields[6]
    local seenAt, by = tonumber(fields[7]), fields[10]
    local x, y = validCoord(tonumber(fields[8])), validCoord(tonumber(fields[9]))
    local def = GT.KINDS[kind]
    if not def or not mapID or not seenAt or zone == "" or subzone == "" then return end
    if #zone > MAX_FIELD or #subzone > MAX_FIELD or #by > MAX_FIELD then return end

    local now = GetServerTime()
    if seenAt > now + CLOCK_SLACK or now - seenAt > GT.SEEN_VALID then return end

    if def.perSubzone then
        local group = findGroupByName(mapID, subzone)
        if group then x, y = group.x / 100, group.y / 100 end
    end
    if not (x and y) then x, y = nil, nil end
    if by == "" then by = Ambiguate(sender, "short") end

    local entry = GT.markSeen(kind, mapID, zone, subzone, x, y, seenAt, by)
    if not entry then return end
    -- Someone else's sighting replaced a map-only one of yours, so it may be passed on.
    entry.shared, entry.localOnly = true, nil
    GT.alert(kind, def.label .. " seen up in " .. GT.describePlace(entry) .. " by " .. by
        .. " (" .. GT.formatAgo(now - seenAt) .. ").", true)
end

local function onRequest(sender, route)
    if route == "greenwall" then
        C_Timer.After(math.random(REPLY_DELAY_MIN, REPLY_DELAY_MAX), function() reply(sender) end)
        return
    end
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
    if greenWall() then
        line("GreenWall outbox: " .. (gwBlocked and "|cffff1a1ablocked by the game this session|r, "
            or "") .. gwSent .. " sent on key presses, " .. #gwOutbox .. " waiting; " .. gwEchoes
            .. " of your GreenWall messages came back this session.")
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
    send(PROTOCOL .. SEP .. "P" .. SEP .. ping.nonce .. SEP .. addonVersion(), { byPlayer = true })
    GT.say("Testing timer sharing, results in " .. PING_WAIT .. " seconds...")
    C_Timer.After(PING_WAIT, reportPing)
end

-- ── Peers (/accgt who) ────────────────────────────────────────────────────────
-- Everyone a message came from, with when it was and the version they run when they said,
-- saved per realm: ACCGT_DB.peers[realm][name] = { seen = server time, version = "1.3.1" }.

-- Players not heard from for this long are forgotten.
local PEER_FORGET = 30 * 24 * 3600
-- The panel counts players heard from within this long.
local PEER_RECENT = 7 * 24 * 3600

local function realmPeers()
    local realm = GetRealmName() or "Unknown"
    ACCGT_DB.peers = ACCGT_DB.peers or {}
    ACCGT_DB.peers[realm] = ACCGT_DB.peers[realm] or {}
    return ACCGT_DB.peers[realm]
end

local function rememberPeer(name, version)
    if not name or name == "" or #name > MAX_FIELD then return end
    local peers = realmPeers()
    local peer = peers[name] or {}
    peer.seen = GetServerTime()
    if version and version ~= "" and #version <= 20 then peer.version = version end
    peers[name] = peer
end

-- Players heard from within maxAge seconds (PEER_RECENT when left out), most recent first:
-- { { name, seen, version }, ... }. Forgets the ones gone silent for a month.
function GT.getPeers(maxAge)
    local now = GetServerTime()
    local peers = realmPeers()
    local list = {}
    for name, peer in pairs(peers) do
        local age = now - (peer.seen or 0)
        if age > PEER_FORGET then
            peers[name] = nil
        elseif age <= (maxAge or PEER_RECENT) then
            list[#list + 1] = { name = name, seen = peer.seen, version = peer.version }
        end
    end
    table.sort(list, function(a, b) return a.seen > b.seen end)
    return list
end

local function formatAge(seconds)
    if seconds < 3600 then return GT.formatAgo(seconds) end
    if seconds < 2 * 86400 then return math.floor(seconds / 3600) .. "h ago" end
    return math.floor(seconds / 86400) .. "d ago"
end

function GT.listPeers()
    local now = GetServerTime()
    local list = GT.getPeers(PEER_FORGET)
    if #list == 0 then
        GT.say("Nobody has shared timers with you yet. /accgt ping asks who is online.")
        return
    end
    GT.say("Players running Gather Timers (you run " .. addonVersion() .. "):")
    for _, peer in ipairs(list) do
        DEFAULT_CHAT_FRAME:AddMessage("  |cffffffff" .. peer.name .. "|r"
            .. (peer.version and (" |cff888888" .. peer.version .. "|r") or "")
            .. " - " .. formatAge(now - peer.seen))
    end
end

-- ── Dispatch ──────────────────────────────────────────────────────────────────

-- route is "guild", "greenwall" or "whisper", the way the message arrived.
local function onMessage(text, sender, route)
    if not GT.sharingEnabled() or type(text) ~= "string" or type(sender) ~= "string" then return end
    if #text > 255 then return end
    local fields = split(text)
    if fields[1] ~= PROTOCOL then return end

    local isSelf, foreign = checkSender(sender)
    if isSelf then
        if route == "greenwall" then gwEchoes = gwEchoes + 1 end
        -- Our own ping coming back is the only message of ours worth looking at.
        if fields[2] == "P" and ping and fields[3] == ping.nonce and not ping.echoes[route] then
            ping.echoes[route] = GetTime() - ping.started
        end
        return
    end
    if foreign or not allowSender(sender) then return end
    -- Only answers come as whispers: timers and sightings for a request, and pongs.
    if route == "whisper" and fields[2] ~= "Q" and fields[2] ~= "T" and fields[2] ~= "S" then return end

    local nonce = fields[3] and fields[3]:match("^%d+$")
    -- Only these carry the sender's version.
    local version = (fields[2] == "R" and fields[3]) or ((fields[2] == "P" or fields[2] == "Q") and fields[4])
    rememberPeer(Ambiguate(sender, "short"), version)

    if fields[2] == "T" and #fields == TIMER_FIELDS then
        receiveTimer(fields, sender)
    elseif fields[2] == "S" and #fields == TIMER_FIELDS then
        receiveSeen(fields, sender)
    elseif fields[2] == "R" then
        onRequest(sender, route)
    elseif fields[2] == "P" and nonce then
        local pong = PROTOCOL .. SEP .. "Q" .. SEP .. nonce .. SEP .. addonVersion()
        C_Timer.After(math.random(1, PONG_DELAY_MAX), function()
            if route == "greenwall" then
                -- A GreenWall reply would be blocked (not sent during a click or key press), so
                -- the pinger from another guild gets an addon whisper instead.
                C_ChatInfo.SendAddonMessage(PREFIX, pong, "WHISPER", sender)
            else
                send(pong, { guildOnly = true })
            end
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
    if not ACCGT_DB.shareOff then requestTimers(true) end
end

-- ── Events ────────────────────────────────────────────────────────────────────

local eventFrame = CreateFrame("Frame")
eventFrame:RegisterEvent("PLAYER_LOGIN")
eventFrame:RegisterEvent("CHAT_MSG_ADDON")
eventFrame:RegisterEvent("ADDON_ACTION_BLOCKED")
eventFrame:SetScript("OnEvent", function(_, event, ...)
    if event == "ADDON_ACTION_BLOCKED" then
        onActionBlocked(...)
    elseif event == "PLAYER_LOGIN" then
        C_ChatInfo.RegisterAddonMessagePrefix(PREFIX)
        local api = greenWall()
        if api then
            -- Echoes (our own messages) are passed on too, for /accgt ping. The priority must be
            -- given: GreenWall documents it as optional but fails without it.
            local ok, err = pcall(api.AddMessageHandler, function(_, sender, message, echo, sameGuild)
                -- Your own guild's messages also come on the guild channel; take them from there.
                if sameGuild and not echo and IsInGuild() then return end
                onMessage(message, sender, "greenwall")
            end, ADDON_NAME, 0)
            if not ok then GT.say("Could not listen to GreenWall: " .. tostring(err)) end
            createKeyFrame()
        end
        C_Timer.After(REQUEST_DELAY, function() requestTimers(false) end)
    else
        local prefix, text, channel, sender = ...
        if prefix ~= PREFIX then return end
        if channel == "GUILD" then
            onMessage(text, sender, "guild")
        elseif channel == "WHISPER" then
            onMessage(text, sender, "whisper")
        end
    end
end)
