-- Tests for Gather Timers: marking a Far Sight sighting, the Dire Maul arena lotus and the
-- versions in /accgt ping. Run with: lua tests/test_gathertimers.lua

local WINTERSPRING, FERALAS = 1452, 1444
local FAR_SIGHT = 6196

-- ── WoW API stubs ─────────────────────────────────────────────────────────────

local frames, timers, sent, chat = {}, {}, {}, {}
local serverTime, uptime = 1800000000, 5000
local mapID = WINTERSPRING
local mapOpened, tooltipText, channelling

unpack = unpack or table.unpack -- luacheck: ignore 143

local function newFrame()
    local frame = { events = {}, hooks = {} }
    function frame:RegisterEvent(event) self.events[event] = true end
    function frame:SetScript(name, handler) self[name] = handler end
    function frame:HookScript(name, handler) self.hooks[name] = handler end
    function frame.SetPropagateKeyboardInput() end
    function frame.EnableKeyboard() end
    frames[#frames + 1] = frame
    return frame
end
function CreateFrame() return newFrame() end

local function fire(event, ...)
    for _, frame in ipairs(frames) do
        if frame.events[event] then frame.OnEvent(frame, event, ...) end
    end
end

-- Runs everything scheduled, including what that schedules in turn.
local function runTimers()
    while #timers > 0 do table.remove(timers, 1)() end
end

Minimap, GameTooltip, WorldMapFrame = newFrame(), newFrame(), newFrame()
WorldMapFrame.ScrollContainer = newFrame()
function WorldMapFrame:IsShown() return self.shown end
function WorldMapFrame:SetMapID(id) self.mapID = id end
function WorldMapFrame:GetMapID() return self.mapID end
function ShowUIPanel(frame)
    frame.shown = true
    mapOpened = mapOpened + 1
end
function GameTooltip.GetUnit() return nil end
function GameTooltip.GetItem() return nil end
function GameTooltip.GetName() return "GameTooltip" end
function GameTooltip.GetOwner() return nil end
GameTooltipTextLeft1 = { GetText = function() return tooltipText end }

C_Timer = {
    After = function(_, callback) timers[#timers + 1] = callback end,
    NewTicker = function() end,
}
C_Map = {
    GetBestMapForUnit = function() return mapID end,
    GetMapInfo = function(id) return { mapType = 3, name = "Zone" .. id } end,
    GetPlayerMapPosition = function() return { GetXY = function() return 0.5, 0.5 end } end,
}
C_ChatInfo = {
    RegisterAddonMessagePrefix = function() return true end,
    SendAddonMessage = function(_, msg) sent[#sent + 1] = msg end,
}
DEFAULT_CHAT_FRAME = { AddMessage = function(_, msg) chat[#chat + 1] = msg end }
SlashCmdList = {}
function GetServerTime() return serverTime end
function GetTime() return uptime end
function GetRealmName() return "Nek'Rosh" end
function GetNormalizedRealmName() return "Nek'Rosh" end
function GetRealZoneText() return "Zone" .. mapID end
function GetSubZoneText() return "" end
function UnitName() return "Me" end
function UnitChannelInfo()
    if channelling then return "Far Sight", nil, nil, nil, nil, nil, nil, FAR_SIGHT end
end
function GetSpellInfo(id) return "spell" .. id end
function GetNumSkillLines() return 0 end
function IsSpellKnown() return false end
function IsInGuild() return true end
function IsInRaid() return false end
function InCombatLockdown() return false end
function Ambiguate(name) return name end
function IsAltKeyDown() return true end
function GetAddOnMetadata() return "1.3.7" end
function PlaySound() end

ACC = {
    worldPosition = function() return nil end,
    playerWorldPosition = function() return nil end,
    addonChannelNumber = function() return 0 end,
    listenAddonChannel = function() end,
}
ACCGT_DB = nil

dofile("AkistosCraftCompendium_GatherTimers/Core.lua")
dofile("AkistosCraftCompendium_GatherTimers/Sync.lua")
local GT = ACC.GatherTimers
fire("ADDON_LOADED", "AkistosCraftCompendium_GatherTimers")
fire("PLAYER_LOGIN")
runTimers()

luaunit = require("tests.luaunit")

local function pass(seconds)
    serverTime, uptime = serverTime + seconds, uptime + seconds
end

-- Points at a node in the world for three seconds, then looks away and closes the map.
local function lookAt(name, throughFarSight)
    tooltipText, channelling = name, throughFarSight
    GameTooltip.hooks.OnShow(GameTooltip)
    for _ = 1, 12 do
        pass(0.25)
        GameTooltip.hooks.OnUpdate(GameTooltip, 0.25)
    end
    GameTooltip.hooks.OnHide()
    channelling = false
end

local function chatText() return table.concat(chat, "\n") end

TestGatherTimers = {}

function TestGatherTimers.setUp()
    runTimers()
    pass(3600)
    serverTime = math.floor(serverTime)
    GT.clearTimers()
    sent, chat, timers = {}, {}, {}
    mapID, mapOpened = WINTERSPRING, 0
    WorldMapFrame.shown = false
end

-- The map opens once for a lotus seen through Far Sight, and not again once it is marked.
function TestGatherTimers.testMapDoesNotReopenForMarkedLotus()
    lookAt("Black Lotus", true)
    luaunit.assertEquals(mapOpened, 1)
    luaunit.assertTrue(GT.placeSighting(WINTERSPRING, 0.3, 0.4))
    WorldMapFrame.shown = false
    -- Still looking at it every four minutes, well past the 15 minutes a sighting is believed.
    for _ = 1, 6 do
        pass(240)
        lookAt("Black Lotus", true)
        luaunit.assertFalse(WorldMapFrame.shown)
    end
    luaunit.assertEquals(mapOpened, 1)
    luaunit.assertEquals(#GT.getTimers(), 1)
    luaunit.assertEquals(GT.getTimers()[1].x, 0.3)
    luaunit.assertEquals(sent, {})
end

-- A lotus that came up elsewhere can still be moved, by Alt+clicking the new spot.
function TestGatherTimers.testMarkedLotusCanBeMoved()
    lookAt("Black Lotus", true)
    GT.placeSighting(WINTERSPRING, 0.3, 0.4)
    pass(240)
    lookAt("Black Lotus", true)
    luaunit.assertStrContains(chatText(), "already on your map")
    pass(5)
    luaunit.assertTrue(GT.placeSighting(WINTERSPRING, 0.7, 0.8))
    luaunit.assertEquals(GT.getTimers()[1].x, 0.7)
end

-- Once it was gathered, the next one is asked about as before.
function TestGatherTimers.testMapOpensForNextLotus()
    lookAt("Black Lotus", true)
    GT.placeSighting(WINTERSPRING, 0.3, 0.4)
    WorldMapFrame.shown = false
    pass(60)
    GT.startTimer("lotus")
    pass(600)
    lookAt("Black Lotus", true)
    luaunit.assertEquals(mapOpened, 2)
end

function TestGatherTimers.testArenaLotusIsNotShared()
    mapID = FERALAS
    GT.startTimer("lotus")
    GT.clearTimers()
    lookAt("Black Lotus", false)
    luaunit.assertEquals(#GT.getTimers(), 1)
    fire("CHAT_MSG_ADDON", "ACCGT", "1;R", "GUILD", "Bob")
    runTimers()
    luaunit.assertEquals(sent, {})
    -- The same elsewhere does go out.
    mapID = WINTERSPRING
    GT.startTimer("lotus")
    runTimers()
    luaunit.assertEquals(#sent, 1)
end

function TestGatherTimers.testArenaLotusFromOthersIsIgnored()
    local function receive(kind, map)
        fire("CHAT_MSG_ADDON", "ACCGT",
            table.concat({ "1", kind, "lotus", map, "Zone", "Zone", serverTime, "0.5", "0.5", "Bob" }, ";"),
            "GUILD", "Bob")
    end
    receive("T", FERALAS)
    receive("S", FERALAS)
    luaunit.assertEquals(#GT.getTimers(), 0)
    receive("T", WINTERSPRING)
    luaunit.assertEquals(#GT.getTimers(), 1)
end

function TestGatherTimers.testPingShowsVersions()
    GT.pingSync()
    local nonce = sent[1]:match("^1;P;(%d+);")
    local function pong(name, version)
        fire("CHAT_MSG_ADDON", "ACCGT", "1;Q;" .. nonce .. (version and ";" .. version or ""), "GUILD", name)
    end
    pong("Older", "1.3.6")
    pong("Same", "1.3.7")
    pong("Newer", "1.10")
    pong("Ancient")
    runTimers()
    local text = chatText()
    luaunit.assertStrContains(text, "4 other players")
    luaunit.assertStrContains(text, "Older |cffff88001.3.6|r")
    luaunit.assertStrContains(text, "Same |cff1eff001.3.7|r")
    luaunit.assertStrContains(text, "Newer |cff1eff001.10|r")
    luaunit.assertStrContains(text, "Ancient |cffff8800(version unknown)|r")
end

os.exit(luaunit.LuaUnit.run())
