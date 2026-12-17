-- Core.lua — gather detection and respawn timer storage.
-- Timers live in the account-wide ACCGT_DB as server-time timestamps, so they keep
-- counting while logged out and are visible to every character on the same realm.

ACC.GatherTimers = {}
local GT = ACC.GatherTimers

local PREFIX = "|cff00ccffACC:|r "

-- How long a finished timer stays listed (and pinned on the map) before it is dropped.
local LINGER = 30 * 60
-- How long a "seen up" report is believed: after that someone may have gathered the node.
local SEEN_VALID = 15 * 60
GT.SEEN_VALID = SEEN_VALID
-- The same node seen again within this many seconds is not reported again.
local SEEN_GAP = 60
-- Sightings further apart than this (map fraction, x counted 1.5 times) are different spots.
local SEEN_MOVE = 0.01
-- Default warning before a node can respawn, in seconds (/accgt lead changes it).
local DEFAULT_LEAD = 2 * 60
-- Gathers of one node closer together than this are hits on the same vein, not a new cycle.
local RESTART_GAP = 60
local ALERT_SOUND = 8959 -- SOUNDKIT.RAID_WARNING

-- minRespawn = earliest possible respawn (nil when unknown), maxRespawn = latest.
-- perSubzone = one timer per subzone (see Groups.lua) instead of one per zone.
GT.KINDS = {
    lotus = {
        label      = "Black Lotus",
        dataTable  = "Herbalism",
        dataName   = "Black Lotus",
        -- Skill needed to gather it, and the profession's tracking spell (Find Herbs).
        minSkill   = 300,
        findSpell  = 2383,
        minRespawn = 5 * 60,
        maxRespawn = 45 * 60,
        perSubzone = false,
    },
    thorium = {
        label      = "RTV",
        dataTable  = "Mining",
        dataName   = "Rich Thorium Vein",
        minSkill   = 275,
        findSpell  = 2580, -- Find Minerals
        minRespawn = 5 * 60,
        maxRespawn = 25 * 60,
        perSubzone = true,
    },
}

-- Nodes that start a timer, by enUS name. UNIT_SPELLCAST_SENT reports the node's name in
-- the client's language, so every translation is listed too (deDE, esES/esMX, frFR, itIT,
-- koKR, ptBR, ruRU, zhCN, zhTW; taken from GatherMate2's locale files). The names differ
-- between languages, so they all go in one lookup and the client locale is never checked.
-- spawnOnly: Truesilver rarely takes the place of a Rich Thorium Vein, but it also has spawns
-- of its own, so it only starts a timer when mined on a known Rich Thorium spawn point.
local NODES = {
    ["Black Lotus"] = {
        kind = "lotus",
        names = {
            "Schwarzer Lotus", "Loto negro", "Lotus noir", "Fiore di Loto Nero", "검은 연꽃",
            "Lótus Preto", "Черный лотос", "黑莲花", "黑蓮花",
        },
    },
    ["Rich Thorium Vein"] = {
        kind = "thorium",
        names = {
            "Reiches Thoriumvorkommen", "Filón de torio enriquecido", "Riche filon de thorium",
            "Vena Ricca di Torio", "풍부한 토륨 광맥", "Veio de Tório Abundante",
            "Богатая ториевая жила", "富瑟银矿", "富瑟銀礦脈",
        },
    },
    ["Ooze Covered Rich Thorium Vein"] = {
        kind = "thorium",
        names = {
            "Brühschlammbedecktes reiches Thoriumvorkommen",
            "Filón de torio enriquecido cubierto de moco", "Riche filon de thorium couvert de limon",
            "진흙으로 덮인 풍부한 토륨 광맥", "Veio de Tório Abundante Coberto de Gosma",
            "Покрытая слизью богатая ториевая жила", "软泥覆盖的富瑟银矿脉", "軟泥覆蓋的富瑟銀礦脈",
        },
    },
    ["Truesilver Deposit"] = {
        kind = "thorium",
        spawnOnly = true,
        names = {
            "Echtsilbervorkommen", "Depósito de veraplata", "Gisement de vrai-argent",
            "Deposito di Verargento", "진은 광맥", "Depósito de Veraprata",
            "Залежи истинного серебра", "真银矿石", "真銀礦床",
        },
    },
    ["Ooze Covered Truesilver Deposit"] = {
        kind = "thorium",
        spawnOnly = true,
        names = {
            "Schlammbedecktes Echtsilbervorkommen", "Filón de veraplata cubierta de moco",
            "Gisement de vrai-argent couvert de vase", "Deposito di Verargento Coperto di Melma",
            "진흙으로 덮인 진은 광맥", "Depósito de Veraprata Coberto de Gosma",
            "Покрытые слизью залежи истинного серебра", "软泥覆盖的真银矿脉", "軟泥覆蓋的真銀礦床",
        },
    },
}

-- Profession names as the skill list shows them, in every client language (enUS, deDE,
-- esES/esMX, frFR, itIT, koKR, ptBR, ruRU, zhCN, zhTW), keyed by the kind's dataTable.
local PROFESSION_NAMES = {
    Herbalism = {
        "Herbalism", "Kräuterkunde", "Herboristería", "Herboristerie", "Erbalismo", "약초채집",
        "Herborismo", "Травничество", "草药学", "草藥學",
    },
    Mining = {
        "Mining", "Bergbau", "Minería", "Minage", "Estrazione", "채광",
        "Mineração", "Горное дело", "采矿", "採礦",
    },
}

-- Node name in any language -> timer kind, and the names that are spawnOnly.
local NODE_KIND, SPAWN_ONLY = {}, {}
for enName, node in pairs(NODES) do
    for _, name in ipairs({ enName, unpack(node.names) }) do
        NODE_KIND[name] = node.kind
        SPAWN_ONLY[name] = node.spawnOnly
    end
end

local FALLBACK_ICON = "Interface\\Icons\\INV_Misc_QuestionMark"

-- ── Helpers ───────────────────────────────────────────────────────────────────

local function say(msg)
    DEFAULT_CHAT_FRAME:AddMessage(PREFIX .. "|cffffff00" .. msg .. "|r")
end
GT.say = say

-- Icon comes from the main addon's node data, so the pin matches the browser.
function GT.getIcon(kind)
    local def = GT.KINDS[kind]
    if not def then return FALLBACK_ICON end
    if not def.icon then
        def.icon = FALLBACK_ICON
        for _, node in ipairs((ACC_Data and ACC_Data[def.dataTable]) or {}) do
            if node.name == def.dataName and node.icon then
                def.icon = "Interface\\Icons\\" .. node.icon
                break
            end
        end
    end
    return def.icon
end

function GT.formatTime(seconds)
    if seconds < 0 then seconds = 0 end
    return string.format("%d:%02d", math.floor(seconds / 60), seconds % 60)
end

local function realmTimers()
    local realm = GetRealmName() or "Unknown"
    ACCGT_DB.realms[realm] = ACCGT_DB.realms[realm] or {}
    return ACCGT_DB.realms[realm]
end
GT.realmTimers = realmTimers

local function timerKey(kind, mapID, subzone)
    if GT.KINDS[kind].perSubzone then
        return kind .. ":" .. mapID .. ":" .. subzone
    end
    return kind .. ":" .. mapID
end
GT.timerKey = timerKey

-- "Lake Kel'Theril, Winterspring" for subzone timers, "Winterspring" for zone timers.
function GT.describePlace(entry)
    if GT.KINDS[entry.kind].perSubzone and entry.subzone ~= entry.zone then
        return entry.subzone .. ", " .. entry.zone
    end
    return entry.zone
end

-- Feralas. Black Lotus has no ordinary spawns there: the only one is in the Dire Maul arena and
-- comes with a boss that spawns there, not after a fixed time.
local ARENA_LOTUS_MAP = 1444

-- True for a node that stays with your own characters: never sent to others, ignored when an
-- older version sends it, and without respawn alerts.
function GT.isPrivateNode(kind, mapID)
    return kind == "lotus" and mapID == ARENA_LOTUS_MAP
end

-- ── Timer state ───────────────────────────────────────────────────────────────

-- Returns phase, untilMin, untilMax (seconds, may be negative once passed):
--   "waiting" — cannot have respawned yet
--   "window"  — past the earliest respawn, not yet at the latest
--   "up"      — past the latest respawn
function GT.getState(entry, now)
    local def = GT.KINDS[entry.kind]
    local elapsed = (now or GetServerTime()) - entry.at
    local untilMin = (def.minRespawn or def.maxRespawn) - elapsed
    local untilMax = def.maxRespawn - elapsed
    if untilMax <= 0 then
        return "up", untilMin, untilMax
    elseif untilMin <= 0 then
        return "window", untilMin, untilMax
    end
    return "waiting", untilMin, untilMax
end

-- True while someone reported the node up after the timer started, and not too long ago.
function GT.isSeenUp(entry, now)
    return entry.seenAt ~= nil and entry.seenAt >= entry.at
        and (now or GetServerTime()) - entry.seenAt <= SEEN_VALID
end

-- "3m ago", "45s ago".
function GT.formatAgo(seconds)
    if seconds < 60 then return math.max(0, seconds) .. "s ago" end
    return math.floor(seconds / 60) .. "m ago"
end

-- Short countdown text shared by the map pins, the panel and /accgt.
function GT.formatState(entry, now)
    now = now or GetServerTime()
    if GT.isSeenUp(entry, now) then
        return "seen up " .. GT.formatAgo(now - entry.seenAt)
    end
    local phase, untilMin, untilMax = GT.getState(entry, now)
    if phase == "up" then
        return "up"
    elseif phase == "window" then
        return "may be up, " .. GT.formatTime(untilMax) .. " at most"
    elseif GT.KINDS[entry.kind].minRespawn then
        return GT.formatTime(untilMin) .. " - " .. GT.formatTime(untilMax)
    end
    return GT.formatTime(untilMax)
end

-- Drops expired timers and returns the rest for this realm: nodes seen up first, then
-- soonest first.
function GT.getTimers()
    local now = GetServerTime()
    local timers = realmTimers()
    local list = {}
    for key, entry in pairs(timers) do
        local def = GT.KINDS[entry.kind]
        -- A fresh sighting keeps the entry. Without one, a sighting nobody gathered goes at once,
        -- a real timer once it has been up for LINGER.
        local expired = not def or not GT.isSeenUp(entry, now)
            and (entry.sightingOnly or now - entry.at > def.maxRespawn + LINGER)
        if expired then
            timers[key] = nil
        else
            list[#list + 1] = entry
        end
    end
    table.sort(list, function(a, b)
        local aSeen, bSeen = GT.isSeenUp(a, now), GT.isSeenUp(b, now)
        if aSeen ~= bSeen then return aSeen end
        local _, _, aMax = GT.getState(a, now)
        local _, _, bMax = GT.getState(b, now)
        return aMax < bMax
    end)
    return list
end

-- A vein mined further than this from every known spawn point is not matched by position (% of map height).
local GROUP_RANGE = 5
-- Tighter range for nodes that only count when standing on a known spawn point.
local SPAWN_RANGE = 1.5

-- The group owning the known spawn point nearest to x, y (0-1), if one lies within range.
local function nearestGroup(groups, x, y, range)
    local best, bestDist = nil, range
    if x and y then
        for _, group in ipairs(groups) do
            for _, spawn in ipairs(group.spawns) do
                -- Zone maps are 3:2, so one x percent is 1.5 times as long as one y percent.
                local dx, dy = (x * 100 - spawn[1]) * 1.5, y * 100 - spawn[2]
                local dist = math.sqrt(dx * dx + dy * dy)
                if dist < bestDist then
                    best, bestDist = group, dist
                end
            end
        end
    end
    return best
end

-- /accgt outlines turns step 1 of GT.findGroup off, leaving only the nearest spawn point.
function GT.outlineMatchOn()
    return not (ACCGT_DB and ACCGT_DB.outlineMatchOff)
end

-- True when x, y (0-100) lies inside the closed outline (even-odd rule).
local function insideOutline(outline, x, y)
    local inside = false
    local j = #outline
    for i = 1, #outline do
        local xi, yi = outline[i][1], outline[i][2]
        local xj, yj = outline[j][1], outline[j][2]
        if (yi > y) ~= (yj > y) and x < (xj - xi) * (y - yi) / (yj - yi) + xi then
            inside = not inside
        end
        j = i
    end
    return inside
end

-- The groups whose drawn outline contains x, y (0-1).
local function groupsAround(groups, x, y)
    local found = {}
    if x and y then
        for _, group in ipairs(groups) do
            if group.outline and #group.outline >= 3 and insideOutline(group.outline, x * 100, y * 100) then
                found[#found + 1] = group
            end
        end
    end
    return found
end

-- Finds the spawn group ("subzone") a gather at x, y (0-1) belongs to:
--   1. the group whose outline on the map you stand in (the nearest spawn decides between
--      overlapping outlines), as the outlines are what you see and some were drawn by hand;
--   2. else the group owning the nearest known spawn point;
--   3. else the group named like the subzone the player stands in.
-- spawnOnly only accepts a gather on a known spawn point.
function GT.findGroup(mapID, subzone, x, y, spawnOnly)
    local groups = GT.GROUPS and GT.GROUPS[mapID]
    if not groups then return nil end

    if spawnOnly then
        return nearestGroup(groups, x, y, SPAWN_RANGE)
    end

    if GT.outlineMatchOn() then
        local around = groupsAround(groups, x, y)
        if #around == 1 then return around[1] end
        if #around > 1 then return nearestGroup(around, x, y, math.huge) end
    end

    local best = nearestGroup(groups, x, y, GROUP_RANGE)
    if best then return best end

    for _, group in ipairs(groups) do
        if group.name == subzone then return group end
    end
    return nil
end

local function notifyChanged()
    if GT.refreshMap then GT.refreshMap() end
    if GT.refreshPanel then GT.refreshPanel() end
end
GT.notifyChanged = notifyChanged

-- Where the player stands (or the node is, when atX, atY on the player's zone map are given),
-- as the place a timer of the kind is filed under: mapID, zone, subzone, x, y (0-1).
-- Subzone timers are filed under their spawn group and pinned on its map marker.
-- Nil when there is no map, or spawnOnly finds no spawn point.
local function locate(kind, spawnOnly, atX, atY)
    local mapID = C_Map.GetBestMapForUnit("player")
    if not mapID then return nil end

    local zone = GetRealZoneText() or ""
    local subzone = GetSubZoneText() or ""
    if subzone == "" then subzone = zone end

    local x, y = atX, atY
    if not x then
        local pos = C_Map.GetPlayerMapPosition(mapID, "player")
        if pos then x, y = pos:GetXY() end
    end

    if GT.KINDS[kind].perSubzone then
        local group = GT.findGroup(mapID, subzone, x, y, spawnOnly)
        if group then
            subzone, x, y = group.name, group.x / 100, group.y / 100
        elseif spawnOnly then
            return nil
        end
    end
    return mapID, zone, subzone, x, y
end

-- spawnOnly: do nothing unless the player stands on a known spawn point of the kind.
-- isTest: a /accgt test timer, which is never shared with the guild.
function GT.startTimer(kind, spawnOnly, isTest)
    local mapID, zone, subzone, x, y = locate(kind, spawnOnly)
    if not mapID then return end

    local key = timerKey(kind, mapID, subzone)
    local timers = realmTimers()
    local previousAt = timers[key] and timers[key].at
    -- A vein takes several hits and each one restarts the timer; only the first is news.
    local isNew = not previousAt or GetServerTime() - previousAt >= RESTART_GAP
    timers[key] = {
        kind    = kind,
        mapID   = mapID,
        zone    = zone,
        subzone = subzone,
        x       = x,
        y       = y,
        at      = GetServerTime(),
        by      = UnitName("player"),
        test    = isTest or nil,
    }

    if isNew then
        say(GT.KINDS[kind].label .. " timer started for " .. GT.describePlace(timers[key])
            .. " (" .. GT.formatState(timers[key]) .. ").")
    end
    if not isTest and GT.shareTimer then GT.shareTimer(timers[key], previousAt) end
    notifyChanged()
end

function GT.clearTimers()
    local realm = GetRealmName() or "Unknown"
    ACCGT_DB.realms[realm] = {}
    notifyChanged()
end

-- ── Alerts ────────────────────────────────────────────────────────────────────

function GT.alertsOn(kind)
    return not (ACCGT_DB.alertsOff and ACCGT_DB.alertsOff[kind])
end

function GT.alertSoundOn()
    return not ACCGT_DB.alertSoundOff
end

function GT.alertLead()
    return ACCGT_DB.alertLead or DEFAULT_LEAD
end

-- /accgt raid: whether the raid warning style alerts are held back while in a raid group,
-- where they could be mistaken for the raid leader's warnings. The chat line still shows.
function GT.raidQuietOn()
    return not ACCGT_DB.raidQuietOff
end

-- A chat line for the kind, unless its alerts are off. loud adds a sound and the message in
-- the middle of the screen (raid warning style), unless /accgt sound turned those off or you
-- are in a raid group (see GT.raidQuietOn).
function GT.alert(kind, msg, loud)
    if not GT.alertsOn(kind) then return end
    say(msg)
    if loud and GT.alertSoundOn() and not (GT.raidQuietOn() and IsInRaid()) then
        PlaySound(ALERT_SOUND, "Master")
        if RaidNotice_AddMessage and RaidWarningFrame then
            RaidNotice_AddMessage(RaidWarningFrame, msg, ChatTypeInfo["RAID_WARNING"])
        end
    end
end

-- entry.alerted ("soon", "window", "up") is saved with the timer so each alert fires once,
-- whichever character happens to be online when the phase changes.
local function checkAlerts()
    local now = GetServerTime()
    local lead = GT.alertLead()
    for _, entry in ipairs(GT.getTimers()) do
        local def = GT.KINDS[entry.kind]
        local phase, untilMin = GT.getState(entry, now)
        local place = GT.describePlace(entry)
        if GT.isSeenUp(entry, now) or entry.test or GT.isPrivateNode(entry.kind, entry.mapID) then
            -- A sighting already said everything; test timers stay quiet, and the Dire Maul arena
            -- lotus does not follow its timer.
            entry.alerted = entry.alerted or "up"
        elseif phase == "up" and entry.alerted ~= "up" then
            entry.alerted = "up"
            GT.alert(entry.kind, def.label .. " in " .. place .. " should be up.")
        elseif phase == "window" and entry.alerted ~= "window" and entry.alerted ~= "up" then
            entry.alerted = "window"
            GT.alert(entry.kind, def.label .. " in " .. place .. " can respawn from now.", true)
        elseif phase == "waiting" and not entry.alerted and lead > 0 and untilMin <= lead then
            entry.alerted = "soon"
            GT.alert(entry.kind, def.label .. " in " .. place .. " can respawn in "
                .. GT.formatTime(untilMin) .. ".", true)
        end
    end
end

-- ── Seen up ───────────────────────────────────────────────────────────────────
-- /accgt seen turns sightings off both ways: yours are not noticed or shared, and the ones
-- shared with you are ignored.

function GT.seenOn()
    return not (ACCGT_DB and ACCGT_DB.seenOff)
end

-- True when x, y (0-1) is somewhere else than the entry's position.
local function movedFrom(entry, x, y)
    if not (x and y) then return false end
    if not (entry.x and entry.y) then return true end
    return math.abs(x - entry.x) * 1.5 + math.abs(y - entry.y) > SEEN_MOVE
end

-- Records that a node was seen up, by you or by someone who shared it. Returns the entry when
-- the sighting is news, nil when it is not (gathered since, already known, or a vein just mined).
-- Only one node of a timer (a zone's Black Lotus, a Rich Thorium group's vein) can be up at a
-- time, so a newer sighting replaces the older one, position included.
function GT.markSeen(kind, mapID, zone, subzone, x, y, seenAt, seenBy)
    local def = GT.KINDS[kind]
    local key = timerKey(kind, mapID, subzone)
    local timers = realmTimers()
    local entry = timers[key]
    if entry then
        if entry.at > seenAt then return nil end
        -- A vein stays up between hits, so while its timer cannot have run out yet the vein you
        -- see is the one just mined, not a respawn. A Black Lotus vanishes when picked, so
        -- seeing one always means one is up, whatever its timer says.
        if def.perSubzone and GT.getState(entry, seenAt) == "waiting" then return nil end
        if entry.seenAt and seenAt < entry.seenAt then return nil end
        -- The same spot seen again shortly after is not news; another spot always is.
        if entry.seenAt and seenAt - entry.seenAt < SEEN_GAP and not movedFrom(entry, x, y) then
            return nil
        end
        if x and y then entry.x, entry.y = x, y end
        entry.zone = zone
    else
        -- Without a timer the node is filed as one that has run out, so it simply reads as up.
        entry = {
            kind    = kind,
            mapID   = mapID,
            zone    = zone,
            subzone = subzone,
            x       = x,
            y       = y,
            at      = seenAt - def.maxRespawn,
            -- Only a sighting: removed when it expires (a gather replaces the whole entry).
            sightingOnly = true,
        }
        timers[key] = entry
    end
    entry.seenAt, entry.seenBy = seenAt, seenBy
    entry.alerted = "up"
    notifyChanged()
    return entry
end

-- True when this character could gather the node itself: it has the profession with enough
-- skill (gear bonuses count). Such a character would simply take the node, so only characters
-- that cannot gather it report a sighting. When the profession is known but its skill cannot
-- be read (its skill list header is collapsed), the character counts as a gatherer.
function GT.canGather(kind)
    local def = GT.KINDS[kind]
    local wanted = {}
    for _, name in ipairs(PROFESSION_NAMES[def.dataTable] or {}) do wanted[name] = true end
    for i = 1, GetNumSkillLines() do
        local name, isHeader, _, rank, _, modifier = GetSkillLineInfo(i)
        if not isHeader and wanted[name] then
            return (rank or 0) + (modifier or 0) >= def.minSkill
        end
    end
    return IsSpellKnown(def.findSpell) == true
end

-- Seconds the cursor has to stay on a node before it counts as seen, so passing over one with
-- the mouse does not report it.
local HOVER_TIME = 2
-- A node pointed at in the world is put on the nearest known spawn point this many yards from
-- the player at most (the node is in sight, so close by).
local SNAP_RANGE = 200
-- A spot you mark on the map (see placeSighting) moves to a known spawn point this close to it.
local PLACE_SNAP = 60
-- Seconds you have to mark a Far Sight / Eagle Eye / Mind Vision sighting on the map.
local PLACE_TIME = 120
-- GatherMate2's node ID for Black Lotus.
local GATHERMATE_BLACK_LOTUS = 431

-- Known spawn points (x, y 0-1) of the kind on a map: the Rich Thorium groups' own, and for
-- Black Lotus the ones GatherMate2 has recorded, when it is loaded.
local function knownSpawns(kind, mapID)
    local list = {}
    if GT.KINDS[kind].perSubzone then
        for _, group in ipairs((GT.GROUPS and GT.GROUPS[mapID]) or {}) do
            for _, spawn in ipairs(group.spawns) do
                list[#list + 1] = { spawn[1] / 100, spawn[2] / 100 }
            end
        end
    elseif kind == "lotus" then
        local gatherMate = GatherMate2
        if type(gatherMate) == "table" and gatherMate.GetNodesForZone and gatherMate.DecodeLoc then
            -- Another addon's data: a change on its side must not break the sighting.
            pcall(function()
                for coord, nodeID in gatherMate:GetNodesForZone(mapID, "Herb Gathering", true) do
                    if nodeID == GATHERMATE_BLACK_LOTUS then
                        list[#list + 1] = { gatherMate:DecodeLoc(coord) }
                    end
                end
            end)
        end
    end
    return list
end

-- The known spawn point of the kind on the map nearest to a world position (continent, north,
-- west), within range yards: x, y.
local function nearestKnownSpawn(kind, mapID, continent, north, west, range)
    if not continent then return nil end
    local bestX, bestY, bestDist
    for _, spawn in ipairs(knownSpawns(kind, mapID)) do
        local c, n, w = ACC.worldPosition(mapID, spawn[1], spawn[2])
        if c == continent then
            local dist = math.sqrt((n - north) ^ 2 + (w - west) ^ 2)
            if dist <= range and (not bestDist or dist < bestDist) then
                bestX, bestY, bestDist = spawn[1], spawn[2], dist
            end
        end
    end
    return bestX, bestY
end

-- Where the mouse cursor on the minimap points, on the player's map: mapID, x, y (0-1).
-- Used for a hovered node blip and for a ping. Nil when it lies over the zone border.
local function minimapCursorPosition()
    local mapID = C_Map.GetBestMapForUnit("player")
    local continent, north, west = ACC.playerWorldPosition()
    if not mapID or not continent then return nil end
    local dNorth, dWest = ACC.minimapCursorOffset()
    local _, pos = C_Map.GetMapPosFromWorldPos(continent, CreateVector2D(north + dNorth, west + dWest), mapID)
    if not pos then return nil end
    local x, y = pos:GetXY()
    if x < 0 or x > 1 or y < 0 or y > 1 then return nil end
    return mapID, x, y
end

-- Far Sight (shaman), Eagle Eye (hunter) and Mind Vision (priest, ranks 1 and 2): channelled
-- spells that move your view away.
local FAR_VISION_SPELLS = { [6196] = true, [6197] = true, [2096] = true, [10909] = true }

-- True while you channel Far Sight, Eagle Eye or Mind Vision. Checked by spell ID, and by
-- spell name as a fallback for clients that do not return the ID.
local function usingFarVision()
    local name, _, _, _, _, _, _, spellID = UnitChannelInfo("player")
    if not name then return false end
    if spellID and FAR_VISION_SPELLS[spellID] then return true end
    for id in pairs(FAR_VISION_SPELLS) do
        if name == GetSpellInfo(id) then return true end
    end
    return false
end

-- Files a sighting and tells chat; it is shared unless localOnly (seen through Far Sight,
-- Eagle Eye or Mind Vision: on your own characters' maps only).
local function recordSighting(kind, mapID, zone, subzone, x, y, localOnly)
    local entry = GT.markSeen(kind, mapID, zone, subzone, x, y, GetServerTime(), UnitName("player"))
    if not entry then return end
    localOnly = localOnly or GT.isPrivateNode(kind, mapID)
    entry.localOnly = localOnly or nil
    if localOnly then
        say(GT.KINDS[kind].label .. " seen up in " .. GT.describePlace(entry) .. " (on your map only, not shared).")
        return
    end
    say(GT.KINDS[kind].label .. " seen up in " .. GT.describePlace(entry) .. ".")
    if GT.shareSeen then GT.shareSeen(entry) end
end

-- onMinimap: the node's blip on the minimap was pointed at, so the cursor marks where it is.
-- Otherwise the node was pointed at in the world, close by: it is put on the known spawn
-- point nearest to the player, or where the player stands when none is near.
local function reportSeen(kind, onMinimap, localOnly)
    local atX, atY
    if onMinimap then
        -- Over the zone border: skipped rather than filed in the wrong zone.
        local _
        _, atX, atY = minimapCursorPosition()
        if not atX then return end
    else
        local mapID = C_Map.GetBestMapForUnit("player")
        if mapID then
            local continent, north, west = ACC.playerWorldPosition()
            atX, atY = nearestKnownSpawn(kind, mapID, continent, north, west, SNAP_RANGE)
        end
    end
    local mapID, zone, subzone, x, y = locate(kind, false, atX, atY)
    if not mapID then return end
    recordSighting(kind, mapID, zone, subzone, x, y, localOnly)
end

-- ── Marking a Far Sight / Eagle Eye / Mind Vision sighting on the map ──────────
-- Through Far Sight, Eagle Eye or Mind Vision the node can be far from your character (a chain of casts
-- reaches hundreds of yards), and addons cannot tell where the view or the cursor is. So such
-- a sighting waits (pending) until you show where it is: the world map opens on your zone with
-- every known spawn point of the node as a marker to click (Map.lua), or Alt+click any spot on
-- the world map, or ping it on the minimap.

-- { kind, localOnly, mapID, untilTime, quiet } or nil. quiet: the node is already marked, so
-- only an Alt+click on the world map moves it (no spots to click, no minimap ping).
local pending

-- After you are asked to mark a node, or have marked it, the same kind is not asked about
-- again for this long. You usually keep looking at the node after closing the map, and its
-- tooltip coming back would otherwise open the map a second time.
local FAR_REPEAT = 3 * 60
-- lastFarAsk[kind] = GetTime() of the last ask or mark.
local lastFarAsk = {}
-- lastFarPlaced[kind] = timer key of the last spot marked, which can lie in a neighbouring zone.
local lastFarPlaced = {}

GT.knownSpawns = knownSpawns

-- The pending sighting while it can still be placed, else nil.
function GT.getPendingSighting()
    if pending and GetTime() > pending.untilTime then pending = nil end
    return pending
end

-- The zone map (not a city or dungeon level map) the player is on.
local function playerZoneMap()
    local mapID = C_Map.GetBestMapForUnit("player")
    for _ = 1, 5 do
        local info = mapID and C_Map.GetMapInfo(mapID)
        if not info then return nil end
        if info.mapType == 3 then return mapID end -- Enum.UIMapType.Zone
        mapID = info.parentMapID
    end
    return nil
end

local function refreshPlaceMarkers()
    if GT.refreshPlaceMarkers then GT.refreshPlaceMarkers() end
end

-- Places the pending sighting at x, y (0-1) on a zone map, snapped to a known spawn point
-- near the spot. Returns true when there was one to place.
local function placeSighting(mapID, x, y)
    if not GT.getPendingSighting() then return false end
    local info = C_Map.GetMapInfo(mapID)
    if not info or info.mapType ~= 3 then -- Enum.UIMapType.Zone
        say("Open the zone's own map to mark where the node is.")
        return true
    end
    local kind, localOnly = pending.kind, pending.localOnly
    pending = nil
    lastFarAsk[kind] = GetTime()
    refreshPlaceMarkers()

    local continent, north, west = ACC.worldPosition(mapID, x, y)
    local snapX, snapY = nearestKnownSpawn(kind, mapID, continent, north, west, PLACE_SNAP)
    if snapX then x, y = snapX, snapY end

    local zone, subzone = info.name, info.name
    if GT.KINDS[kind].perSubzone then
        local group = GT.findGroup(mapID, nil, x, y)
        if group then subzone, x, y = group.name, group.x / 100, group.y / 100 end
    end
    lastFarPlaced[kind] = timerKey(kind, mapID, subzone)
    recordSighting(kind, mapID, zone, subzone, x, y, localOnly)
    return true
end

GT.placeSighting = placeSighting

-- /accgt automap: whether the world map opens by itself after such a sighting.
function GT.autoMapOn()
    return not (ACCGT_DB and ACCGT_DB.autoMapOff)
end

function GT.toggleAutoMap()
    ACCGT_DB.autoMapOff = not ACCGT_DB.autoMapOff
    say(ACCGT_DB.autoMapOff
        and "The world map no longer opens by itself after a Far Sight / Eagle Eye / Mind Vision sighting;"
            .. " open it to mark the spot."
        or "The world map opens by itself after a Far Sight / Eagle Eye / Mind Vision sighting.")
end

-- The sighting already on your map for a node with one spawn per zone (Black Lotus): looking at
-- the same one again must not ask for its place again. Sightings are saved, so this also holds
-- after a relog or /reload. Nil once it was gathered or the sighting is too old.
local function alreadyMarked(kind, mapID)
    if GT.KINDS[kind].perSubzone then return nil end
    local timers = realmTimers()
    local entry = timers[timerKey(kind, mapID)]
    if entry and GT.isSeenUp(entry) then return entry end
    entry = lastFarPlaced[kind] and timers[lastFarPlaced[kind]]
    return entry and GT.isSeenUp(entry) and entry or nil
end

-- Opens the world map on your zone (unless /accgt automap is off) so you can click where the
-- node is. Not for a Black Lotus already on the map: that only gets a chat line.
local function askForPlace(kind, localOnly)
    local mapID = playerZoneMap()
    if not mapID then return end
    local marked = alreadyMarked(kind, mapID)
    if marked and marked.localOnly then
        -- Still up, so the sighting stays believed for another while.
        marked.seenAt = GetServerTime()
        notifyChanged()
    end
    local current = GT.getPendingSighting()
    if current and current.kind == kind then return end
    if lastFarAsk[kind] and GetTime() - lastFarAsk[kind] < FAR_REPEAT then return end
    lastFarAsk[kind] = GetTime()
    if marked then
        pending = {
            kind = kind, localOnly = localOnly, mapID = mapID, untilTime = GetTime() + PLACE_TIME, quiet = true,
        }
        say(GT.KINDS[kind].label .. " in " .. GT.describePlace(marked) .. " is already on your map. If this one"
            .. " is somewhere else, Alt+click its spot on the world map within " .. GT.formatTime(PLACE_TIME) .. ".")
        return
    end
    local request = { kind = kind, localOnly = localOnly, mapID = mapID, untilTime = GetTime() + PLACE_TIME }
    pending = request
    local label = GT.KINDS[kind].label
    local open = GT.autoMapOn() and "" or "open the world map and "
    if #knownSpawns(kind, mapID) > 0 then
        say(label .. " seen through Far Sight / Eagle Eye / Mind Vision: " .. open
            .. "click where it is (known spots are marked), or Alt+click any other spot. You have "
            .. GT.formatTime(PLACE_TIME) .. ".")
    else
        say(label .. " seen through Far Sight / Eagle Eye / Mind Vision: " .. open .. "Alt+click where it is within "
            .. GT.formatTime(PLACE_TIME) .. ".")
    end
    if WorldMapFrame and GT.autoMapOn() then
        if not WorldMapFrame:IsShown() then ShowUIPanel(WorldMapFrame) end
        WorldMapFrame:SetMapID(mapID)
    end
    refreshPlaceMarkers()
    C_Timer.After(PLACE_TIME + 0.1, function()
        if pending == request then
            pending = nil
            say(label .. " sighting not marked in time, so it was dropped.")
            refreshPlaceMarkers()
        end
    end)
end

-- A left-click on the minimap pings it; that spot marks the pending sighting.
local function onMinimapClick(_, button)
    if button ~= "LeftButton" or not pending or pending.quiet then return end
    local mapID, x, y = minimapCursorPosition()
    if mapID then placeSighting(mapID, x, y) end
end

local function onWorldMapClick(container, button)
    if button ~= "LeftButton" or not IsAltKeyDown() or not pending then return end
    local x, y = container:GetNormalizedCursorPosition()
    if x and y and x >= 0 and x <= 1 and y >= 0 and y <= 1 then
        placeSighting(WorldMapFrame:GetMapID(), x, y)
    end
end

-- True for a frame of a map addon's pin: on the world map, or a child of the minimap.
-- GatherMate2 and the like show node names on pins for where a node once was, which says
-- nothing about it being up now.
local function isMapPin(owner)
    if not owner or owner == Minimap or not owner.GetParent then return false end
    if owner:GetParent() == Minimap then return true end
    local frame = owner
    for _ = 1, 10 do
        if not frame or not frame.GetParent then return false end
        if frame == WorldMapFrame then return true end
        frame = frame:GetParent()
    end
    return false
end

-- Node names show in the tooltip when you point at the node in the world, or at its blip on
-- the minimap (several names, one per line, when blips overlap). Truesilver is left out, as
-- it is a Rich Thorium Vein only on some of its spawn points.
-- The same text has to stay in the tooltip for HOVER_TIME seconds; it is then handled once.
local hoverText, hoverStart, hoverDone
local function checkTooltip(tooltip)
    if not GT.seenOn() or tooltip:GetUnit() or tooltip:GetItem() then
        hoverText = nil
        return
    end
    local line = _G[tooltip:GetName() .. "TextLeft1"]
    local text = line and line:GetText()
    if not text then
        hoverText = nil
        return
    end
    if text ~= hoverText then
        hoverText, hoverStart, hoverDone = text, GetTime(), false
        return
    end
    if hoverDone or GetTime() - hoverStart < HOVER_TIME then return end
    hoverDone = true
    text = text:gsub("|T.-|t", ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    for name in text:gmatch("[^\n]+") do
        name = name:match("^%s*(.-)%s*$")
        local kind = NODE_KIND[name]
        local owner = tooltip:GetOwner()
        if kind and not SPAWN_ONLY[name] and not isMapPin(owner) then
            -- Through Far Sight / Eagle Eye / Mind Vision a node goes on your own characters'
            -- maps only, never shared. Without them, a node you could pick yourself is not
            -- reported at all, and one you cannot pick is shared.
            if usingFarVision() then
                if owner == Minimap then
                    reportSeen(kind, true, true)
                else
                    askForPlace(kind, true)
                end
            elseif not GT.canGather(kind) then
                reportSeen(kind, owner == Minimap)
            end
        end
    end
end

-- The tooltip is checked when it appears and while it stays up: that is how long you point at
-- the node is measured, and pointing at the next thing can change its text without hiding it.
local TOOLTIP_CHECK_INTERVAL = 0.25
local sinceTooltipCheck = 0
local function onTooltipUpdate(tooltip, elapsed)
    sinceTooltipCheck = sinceTooltipCheck + elapsed
    if sinceTooltipCheck < TOOLTIP_CHECK_INTERVAL then return end
    sinceTooltipCheck = 0
    checkTooltip(tooltip)
end

local function onTooltipShow(tooltip)
    sinceTooltipCheck = 0
    checkTooltip(tooltip)
end

local function onTooltipHide()
    hoverText = nil
end

-- ── Gather detection ──────────────────────────────────────────────────────────

-- UNIT_SPELLCAST_SENT is the only event that carries the node's name, so remember
-- the cast there and start the timer once the same cast succeeds.
local pendingCast, pendingKind, pendingSpawnOnly

local function onSpellcastSent(unit, target, castGUID)
    if unit ~= "player" then return end
    local kind = target and NODE_KIND[target]
    if kind then
        pendingCast, pendingKind, pendingSpawnOnly = castGUID, kind, SPAWN_ONLY[target]
    else
        pendingCast, pendingKind, pendingSpawnOnly = nil, nil, nil
    end
end

local function onSpellcastSucceeded(unit, castGUID)
    if unit ~= "player" or not pendingCast or castGUID ~= pendingCast then return end
    local kind, spawnOnly = pendingKind, pendingSpawnOnly
    pendingCast, pendingKind, pendingSpawnOnly = nil, nil, nil
    GT.startTimer(kind, spawnOnly)
end

local function onSpellcastFailed(unit, castGUID)
    if unit == "player" and castGUID == pendingCast then
        pendingCast, pendingKind, pendingSpawnOnly = nil, nil, nil
    end
end

-- ── Slash command ─────────────────────────────────────────────────────────────

local function listTimers()
    local list = GT.getTimers()
    if #list == 0 then
        say("No gather timers running.")
        return
    end
    say("Gather timers:")
    for _, entry in ipairs(list) do
        DEFAULT_CHAT_FRAME:AddMessage("  |cffffffff" .. GT.KINDS[entry.kind].label .. "|r - "
            .. GT.describePlace(entry) .. ": " .. GT.formatState(entry)
            .. " |cffffe680(" .. (GT.whoText(entry) or "?") .. ")|r")
    end
end

-- Who gathered the node and, when it was seen up since, who saw it.
function GT.whoText(entry)
    if GT.isSeenUp(entry) then return entry.seenBy end
    return entry.by
end

-- Called by /accgt alerts [kind] and by the ACC minimap button menu. Without a kind, all
-- alerts go off when any is on, else all go on.
function GT.toggleAlerts(kind)
    ACCGT_DB.alertsOff = ACCGT_DB.alertsOff or {}
    local kinds = {}
    if kind then
        kinds[1] = kind
    else
        for k in pairs(GT.KINDS) do kinds[#kinds + 1] = k end
    end
    local anyOn = false
    for _, k in ipairs(kinds) do
        if GT.alertsOn(k) then anyOn = true end
    end
    for _, k in ipairs(kinds) do
        ACCGT_DB.alertsOff[k] = anyOn or nil
    end
    local what = kind and (GT.KINDS[kind].label .. " alerts") or "Gather timer alerts"
    say(what .. (anyOn and " turned off." or " turned on."))
end

-- Called by /accgt outlines and by the ACC minimap button menu.
function GT.toggleOutlineMatch()
    ACCGT_DB.outlineMatchOff = not ACCGT_DB.outlineMatchOff
    say(ACCGT_DB.outlineMatchOff
        and "Veins are filed under the group with the nearest spawn point, not the outline you stand in."
        or "Veins are filed under the group whose outline you stand in.")
end

-- Called by /accgt seen and by the ACC minimap button menu.
function GT.toggleSeen()
    ACCGT_DB.seenOff = not ACCGT_DB.seenOff
    say("\"Seen up\" reports " .. (ACCGT_DB.seenOff and "turned off." or "turned on."))
end

-- Called by /accgt raid and by the ACC minimap button menu.
function GT.toggleRaidQuiet()
    ACCGT_DB.raidQuietOff = not ACCGT_DB.raidQuietOff
    say(ACCGT_DB.raidQuietOff
        and "Alert sound and on-screen message also show in raid groups."
        or "Alert sound and on-screen message are held back in raid groups (the chat line still shows).")
end

-- Called by /accgt sound and by the ACC minimap button menu.
function GT.toggleAlertSound()
    ACCGT_DB.alertSoundOff = not ACCGT_DB.alertSoundOff
    say("Alert sound and on-screen message " .. (ACCGT_DB.alertSoundOff and "turned off." or "turned on."))
end

local function setLead(text)
    local minutes = tonumber(text)
    if not minutes or minutes < 0 or minutes > 30 then
        say("Give the warning time in minutes, 0 to 30, e.g. /accgt lead 3 (0 turns it off).")
        return
    end
    ACCGT_DB.alertLead = math.floor(minutes * 60)
    if minutes == 0 then
        say("No warning before a node can respawn.")
    else
        say("You are warned " .. GT.formatTime(ACCGT_DB.alertLead) .. " before a node can respawn.")
    end
end

-- Called by /accgt map and by the ACC minimap button menu.
function GT.toggleMap()
    ACCGT_DB.hideMap = not ACCGT_DB.hideMap
    say("Gather timers on the world map " .. (ACCGT_DB.hideMap and "hidden" or "shown") .. ".")
    notifyChanged()
end

-- Called by /accgt subzones and by the ACC minimap button menu.
function GT.toggleSubzones()
    ACCGT_DB.hideSubzones = not ACCGT_DB.hideSubzones
    say("Rich Thorium subzone markers " .. (ACCGT_DB.hideSubzones and "hidden" or "shown") .. ".")
    notifyChanged()
end

SLASH_ACCGT1 = "/accgt"
SlashCmdList["ACCGT"] = function(msg)
    msg = (msg or ""):lower()
    local command, arg = msg:match("^(%S*)%s*(.-)$")
    if command == "clear" then
        GT.clearTimers()
        say("Gather timers cleared.")
    elseif command == "map" then
        GT.toggleMap()
    elseif command == "subzones" then
        GT.toggleSubzones()
    elseif command == "panel" and GT.togglePanel then
        GT.togglePanel()
    elseif command == "alerts" and (arg == "" or GT.KINDS[arg]) then
        GT.toggleAlerts(arg ~= "" and arg or nil)
    elseif command == "sound" then
        GT.toggleAlertSound()
    elseif command == "raid" then
        GT.toggleRaidQuiet()
    elseif command == "lead" then
        setLead(arg)
    elseif command == "seen" and arg == "" then
        GT.toggleSeen()
    elseif command == "seen" and GT.KINDS[arg] then
        -- For a node the tooltip cannot catch, e.g. one spotted from a flight path.
        if GT.seenOn() then reportSeen(arg) else say("\"Seen up\" reports are off (/accgt seen).") end
    elseif command == "outlines" then
        GT.toggleOutlineMatch()
    elseif command == "automap" then
        GT.toggleAutoMap()
    elseif command == "share" and GT.toggleSharing then
        GT.toggleSharing()
    elseif command == "ping" and GT.pingSync then
        GT.pingSync()
    elseif command == "who" and GT.listPeers then
        GT.listPeers()
    elseif command == "test" and GT.KINDS[arg] then
        -- Starts a timer where you stand without needing the real node.
        GT.startTimer(arg, false, true)
    elseif command == "" then
        listTimers()
    else
        say("Gather timer commands:")
        local function help(cmd, text)
            DEFAULT_CHAT_FRAME:AddMessage("|cffff0000" .. cmd .. "|r |cffffff00— " .. text .. "|r")
        end
        help("/accgt", "list running timers")
        help("/accgt panel", "show or hide the timer panel")
        help("/accgt clear", "remove all timers on this realm")
        help("/accgt map", "show or hide everything on the world map")
        help("/accgt subzones", "show or hide the subzone markers (timers stay)")
        help("/accgt alerts [lotus|thorium]", "respawn alerts on or off, for all nodes or one")
        help("/accgt sound", "alert sound and on-screen message on or off")
        help("/accgt raid", "hold back the alert sound and on-screen message in raid groups, on or off")
        help("/accgt lead <minutes>", "how long before a node can respawn you are warned (0 = off)")
        help("/accgt seen", "\"seen up\" reports on or off (point at a node for 2s; through Far Sight /"
            .. " Eagle Eye / Mind Vision, then Alt+click its spot on the world map or ping it on the"
            .. " minimap; those stay on your own map)")
        help("/accgt seen lotus|thorium", "report the node where you stand as up")
        help("/accgt automap", "open the world map by itself after a Far Sight / Eagle Eye / Mind Vision"
            .. " sighting, on or off")
        help("/accgt outlines", "file veins by the subzone outline you stand in, on or off")
        help("/accgt test lotus|thorium", "start a test timer where you stand (not shared)")
        help("/accgt share", "share timers with everyone on the realm who runs ACC, on or off")
        help("/accgt ping", "test sharing and see who else is online with Gather Timers, and their version")
        help("/accgt who", "everyone who shared timers with you lately")
    end
end

-- ── Events ────────────────────────────────────────────────────────────────────

local eventFrame = CreateFrame("Frame")
eventFrame:RegisterEvent("ADDON_LOADED")
eventFrame:RegisterEvent("PLAYER_LOGIN")
eventFrame:RegisterEvent("UNIT_SPELLCAST_SENT")
eventFrame:RegisterEvent("UNIT_SPELLCAST_SUCCEEDED")
eventFrame:RegisterEvent("UNIT_SPELLCAST_FAILED")
eventFrame:RegisterEvent("UNIT_SPELLCAST_INTERRUPTED")
eventFrame:SetScript("OnEvent", function(_, event, ...)
    if event == "ADDON_LOADED" then
        if ... ~= "AkistosCraftCompendium_GatherTimers" then return end
        ACCGT_DB = ACCGT_DB or {}
        ACCGT_DB.realms = ACCGT_DB.realms or {}

    elseif event == "PLAYER_LOGIN" then
        if #GT.getTimers() > 0 then listTimers() end
        C_Timer.NewTicker(1, checkAlerts)
        GameTooltip:HookScript("OnShow", onTooltipShow)
        GameTooltip:HookScript("OnUpdate", onTooltipUpdate)
        GameTooltip:HookScript("OnHide", onTooltipHide)
        Minimap:HookScript("OnMouseUp", onMinimapClick)
        if WorldMapFrame and WorldMapFrame.ScrollContainer then
            WorldMapFrame.ScrollContainer:HookScript("OnMouseUp", onWorldMapClick)
        end

    elseif event == "UNIT_SPELLCAST_SENT" then
        onSpellcastSent(...)

    elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
        onSpellcastSucceeded(...)

    else
        onSpellcastFailed(...)
    end
end)
