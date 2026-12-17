-- Tests for the profession cooldown tracker (Cooldowns.lua) and for cooldowns in Who can craft
-- answers (Crafters.lua). Run with: lua tests/test_cooldowns.lua

local ARCANITE, MOONCLOTH, OTHER = 17187, 18560, 12609
local DAY = 86400

-- ── WoW API stubs ─────────────────────────────────────────────────────────────

local frames, timers, whispers, chat = {}, {}, {}, {}
local serverTime, uptime = 1800000000, 5000
local me, known, spellCooldowns, saltCount, saltCooldown

function CreateFrame()
    local frame = { events = {} }
    function frame:RegisterEvent(event) self.events[event] = true end
    function frame:SetScript(_, handler) self.handler = handler end
    frames[#frames + 1] = frame
    return frame
end

local function fire(event, ...)
    for _, frame in ipairs(frames) do
        if frame.events[event] then frame.handler(frame, event, ...) end
    end
end

local function runTimers()
    local due = timers
    timers = {}
    for _, callback in ipairs(due) do callback() end
end

local tick
C_Timer = {
    After = function(_, callback) timers[#timers + 1] = callback end,
    NewTicker = function(_, callback) tick = callback end,
}
C_ChatInfo = {
    RegisterAddonMessagePrefix = function() return true end,
    SendAddonMessage = function(_, msg, _, target) whispers[#whispers + 1] = { msg = msg, target = target } end,
}
C_Container = { GetItemCooldown = function() return saltCooldown[1], saltCooldown[2], 1 end }
DEFAULT_CHAT_FRAME = { AddMessage = function(_, msg) chat[#chat + 1] = msg end }
function GetServerTime() return serverTime end
function GetTime() return uptime end
function GetRealmName() return "Nek'Rosh" end
function GetNormalizedRealmName() return "Nek'Rosh" end
function UnitName() return me end
function GetSpellCooldown(id)
    local cooldown = spellCooldowns[id] or { 0, 0 }
    return cooldown[1], cooldown[2], 1
end
function GetItemCount() return saltCount end
function IsSpellKnown(id) return known[id] == true end
function GetSpellInfo(id) return "spell" .. id end
function GetNumTradeSkills() return 0 end
function GetTradeSkillCooldown() return nil end
function GetChannelName() return 0 end
function IsInGuild() return true end
function Ambiguate(name) return name end
function ChatFrame_AddMessageEventFilter() end

ACC = {}
ACC_AccountData = {}
ACC_DataManager = { recipeById = {
    [ARCANITE] = { name = "Transmute: Arcanite" }, [MOONCLOTH] = { name = "Mooncloth" }, [OTHER] = { name = "Elixir" },
} }
local whoKnows = {}
ACC_Tracker = {
    IsKnown = function(id) return known[id] == true end,
    WhoKnows = function(id)
        local copy = {}
        for i, name in ipairs(whoKnows[id] or {}) do copy[i] = name end
        return copy
    end,
}

dofile("Model/core/Cooldowns.lua")
dofile("Model/core/Crafters.lua")

luaunit = require("tests.luaunit")

-- Plays name, with the given known spells, spell cooldowns and Salt Shakers carried.
local function play(name, spells, cooldowns, salt, itemCooldown)
    me, known, spellCooldowns = name, spells, cooldowns or {}
    saltCount, saltCooldown = salt or 0, itemCooldown or { 0, 0 }
    ACC.scanCooldowns()
end

TestCooldowns = {}

function TestCooldowns.setUp()
    ACC_AccountData = {}
    timers, whispers, chat, whoKnows = {}, {}, {}, {}
    serverTime, uptime = 1800000000, 5000
end

function TestCooldowns.testFormat()
    luaunit.assertEquals(ACC.formatCooldown(0), "0:00:00:00")
    luaunit.assertEquals(ACC.formatCooldown(DAY + 4 * 3600 + 9 * 60 + 30), "1:04:09:30")
    luaunit.assertEquals(ACC.formatCooldown(-5), "0:00:00:00")
end

-- A cooldown keeps running while you play someone else, and turns ready by itself.
function TestCooldowns.testRunsWhileOnAnotherCharacter()
    play("Alch", { [ARCANITE] = true }, { [ARCANITE] = { uptime - 100, 2 * DAY } })
    play("Other", {})
    luaunit.assertEquals(ACC.listCooldowns("transmute"), { { name = "Alch", readyAt = serverTime + 2 * DAY - 100 } })
    luaunit.assertEquals(ACC.listCooldowns("mooncloth"), {})
    serverTime = serverTime + 2 * DAY
    luaunit.assertStrContains(ACC.cooldownStatus(ACC.getCooldown("Alch", "transmute")), "ready")
end

-- After a computer restart the game reports the start 2^32 ms ahead.
function TestCooldowns.testStartedBeforeReboot()
    uptime = 60
    play("Alch", { [ARCANITE] = true }, { [ARCANITE] = { 2 ^ 32 / 1000 - DAY, 2 * DAY } })
    luaunit.assertAlmostEquals(ACC.getCooldown("Alch", "transmute") - serverTime, DAY - 60, 1)
end

function TestCooldowns.testGlobalCooldownIsIgnored()
    play("Alch", { [ARCANITE] = true }, { [ARCANITE] = { uptime, 1.5 } })
    luaunit.assertEquals(ACC.getCooldown("Alch", "transmute"), 0)
end

-- The game can report nothing right after login; a running cooldown must survive that.
function TestCooldowns.testRunningCooldownIsNotWiped()
    play("Tailor", { [MOONCLOTH] = true }, { [MOONCLOTH] = { uptime, 4 * DAY } })
    play("Tailor", { [MOONCLOTH] = true })
    luaunit.assertEquals(ACC.getCooldown("Tailor", "mooncloth"), serverTime + 4 * DAY)
end

-- The Salt Shaker counts only on a leatherworker who can use it.
function TestCooldowns.testSaltShaker()
    play("Bank", {}, {}, 1)
    luaunit.assertNil(ACC.getCooldown("Bank", "salt"))
    play("Leather", { [10662] = true }, {}, 1)
    luaunit.assertEquals(ACC.getCooldown("Leather", "salt"), 0)
    play("Leather", { [10662] = true }, {}, 1, { uptime, 3 * DAY })
    luaunit.assertEquals(ACC.getCooldown("Leather", "salt"), serverTime + 3 * DAY)
end

function TestCooldowns.testUncheckedCharacters()
    whoKnows[ARCANITE] = { "Alch", "Old" }
    play("Alch", { [ARCANITE] = true })
    luaunit.assertEquals(ACC.uncheckedCooldownCharacters(), { "Old" })
end

-- Logging in lists every character's cooldowns; one ending later is announced once, also when a
-- scan has already reset its saved time.
function TestCooldowns.testChatMessages()
    play("Alt", { [ARCANITE] = true }, { [ARCANITE] = { uptime, DAY } })
    play("Tailor", { [MOONCLOTH] = true }, { [MOONCLOTH] = { uptime, 2 * DAY } })
    play("Alch", { [ARCANITE] = true })
    fire("PLAYER_LOGIN")
    runTimers()
    luaunit.assertEquals(chat, {
        "|cff00ccffACC:|r |cffffff00Profession cooldowns:|r",
        "  |cff1eff00Mooncloth|r: |cff0070ddTailor|r |cffffff002:00:00:00|r",
        "  |cff1eff00Transmute|r: |cff0070ddAlch|r |cffff4040ready|r, |cff0070ddAlt|r |cffffff001:00:00:00|r",
    })
    chat = {}
    tick()
    luaunit.assertEquals(chat, {})
    serverTime = serverTime + DAY
    play("Alt", { [ARCANITE] = true })
    luaunit.assertEquals(ACC.getCooldown("Alt", "transmute"), 0)
    tick()
    tick()
    luaunit.assertEquals(chat, { "|cff00ccffACC:|r |cff1eff00Transmute|r is |cffff4040ready|r on |cff0070ddAlt|r." })
    -- Turned off: nothing at login and nothing when the Mooncloth ends.
    ACC.toggleCooldownAlerts()
    chat = {}
    serverTime = serverTime + DAY
    tick()
    ACC.reportCooldowns()
    luaunit.assertEquals(chat, {})
end

-- A cooldown ending on another character is announced while you play this one.
function TestCooldowns.testReadyOnAnotherCharacter()
    play("Tailor", { [MOONCLOTH] = true }, { [MOONCLOTH] = { uptime, DAY } })
    play("Alch", { [ARCANITE] = true })
    ACC.checkCooldownAlerts()
    serverTime = serverTime + DAY - 1
    ACC.checkCooldownAlerts()
    luaunit.assertEquals(chat, {})
    serverTime = serverTime + 1
    ACC.checkCooldownAlerts()
    luaunit.assertEquals(chat, { "|cff00ccffACC:|r |cff1eff00Mooncloth|r is |cffff4040ready|r on |cff0070ddTailor|r." })
end

function TestCooldowns.testNoChatWithoutCooldowns()
    play("Other", {})
    ACC.reportCooldowns()
    luaunit.assertEquals(chat, {})
end

-- Someone asks about a spell; returns the answer whispered back.
local function ask(spellId, asker)
    fire("CHAT_MSG_ADDON", "ACCRC", "1;Q;" .. spellId, "GUILD", asker)
    runTimers()
    return whispers[#whispers]
end

function TestCooldowns.testAnswerCarriesCooldowns()
    whoKnows[ARCANITE] = { "Alch", "Alt", "Old" }
    play("Alt", { [ARCANITE] = true }, { [ARCANITE] = { uptime, DAY } })
    play("Alch", { [ARCANITE] = true })
    local answer = ask(ARCANITE, "Asker1")
    luaunit.assertEquals(answer.target, "Asker1")
    luaunit.assertEquals(answer.msg, "1;A;17187;Alch,Alt,Old;0," .. (serverTime + DAY) .. ",?")
end

function TestCooldowns.testAnswerWithoutCooldowns()
    whoKnows[OTHER], whoKnows[ARCANITE] = { "Alch" }, { "Alch" }
    play("Alch", { [OTHER] = true, [ARCANITE] = true })
    luaunit.assertEquals(ask(OTHER, "Asker2").msg, "1;A;12609;Alch")
    ACC.toggleCooldownSharing()
    luaunit.assertEquals(ask(ARCANITE, "Asker2").msg, "1;A;17187;Alch")
end

function TestCooldowns.testLongAnswerFitsOneMessage()
    local names = {}
    for i = 1, 40 do names[i] = string.format("Alchemist%02d", i) end
    whoKnows[ARCANITE] = names
    play("Alchemist01", { [ARCANITE] = true })
    luaunit.assertTrue(#ask(ARCANITE, "Asker3").msg <= 255)
end

function TestCooldowns.testReceiveAnswer()
    play("Me", {})
    uptime = uptime + 1000
    ACC.askCrafters(ARCANITE)
    local soon = serverTime + DAY
    fire("CHAT_MSG_ADDON", "ACCRC", "1;A;17187;Bob,Bobalt,Boblow;0," .. soon .. ",?", "WHISPER", "Bob")
    -- From a version without cooldowns, and one with nonsense in the field.
    fire("CHAT_MSG_ADDON", "ACCRC", "1;A;17187;Old", "WHISPER", "Old")
    fire("CHAT_MSG_ADDON", "ACCRC", "1;A;17187;Bad;99999999999999", "WHISPER", "Bad")
    local result = ACC.getCrafters(ARCANITE)
    luaunit.assertEquals(result.answers.Bob, { "Bob", "Bobalt", "Boblow" })
    luaunit.assertEquals(result.readyAt.Bob, { Bob = 0, Bobalt = soon, Boblow = false })
    luaunit.assertEquals(result.readyAt.Old, {})
    luaunit.assertEquals(result.readyAt.Bad, {})
    luaunit.assertStrContains(table.concat(chat, "\n"), "|cff0070ddBobalt|r (|cffff40401:00:00:00|r)")
end

os.exit(luaunit.LuaUnit.run())
