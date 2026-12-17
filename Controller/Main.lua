-- Main.lua — addon entry point.
-- Runs after all data, DataManager, Tracker, and UI files have loaded.
-- Responsibilities: register the /acc slash command and trigger browser frame construction.

-- SLASH_ACC1 is the global variable WoW reads to register the "/acc" slash command.
-- The "1" suffix allows multiple aliases (SLASH_ACC2 = "/compendium" etc.) if needed later.
SLASH_ACC1 = "/acc"

-- browserInit() builds all frames at load time so they exist before the player ever types /acc.
-- Doing it here (rather than inside the slash handler) means the first /acc has no setup delay.
ACC.browserInit()
local function helpLine(command, text)
    DEFAULT_CHAT_FRAME:AddMessage("|cffff0000" .. command .. "|r |cffffff00— " .. text .. "|r")
end

local function helpTitle(text)
    DEFAULT_CHAT_FRAME:AddMessage("|cff00ccff" .. text .. "|r")
end

function ACC.helpCommand()
    DEFAULT_CHAT_FRAME:AddMessage("|cff00ccffACC:|r |cffffff00Available commands:|r")
    helpLine("/acc", "open the browser window")
    helpLine("/acc unmark", "remove the vendor/trainer mark, its arrow and drop spawn points")

    -- Every on/off switch, also in the minimap button's right-click menu.
    helpTitle("Toggles (each turns its feature on or off):")
    helpLine("/acc minimap", "the minimap button")
    helpLine("/acc vendors", "recipe vendor pins on the world map")
    helpLine("/acc vendors minimap", "recipe vendor pins on the minimap")
    helpLine("/acc drops", "recipe drops in creature tooltips")
    helpLine("/acc drops combat", "recipe drops in tooltips while in combat")
    helpLine("/acc droppins", "clicking a drop source to show its spawn points on the map")
    helpLine("/acc craft", "\"Who can craft\": asking everyone online who uses this addon, and answering them")
    helpLine("/acc cooldowns", "the window with the Mooncloth, transmute and Salt Shaker cooldowns of all"
        .. " your characters")
    helpLine("/acc cooldowns alerts", "listing those cooldowns in chat at login, and a message when one is ready")
    helpLine("/acc cooldowns share", "including your cooldowns when you answer \"Who can craft\"")
    helpLine("/acc craft debug", "chat messages showing each step of \"Who can craft\"")

    -- Gather Timers is an optional sub-addon; /accgt help lists the rest of its commands.
    if ACC.GatherTimers and ACC.GatherTimers.toggleMap then
        helpTitle("Gather Timers toggles (/accgt help for all its commands):")
        helpLine("/accgt panel", "the timer panel")
        helpLine("/accgt map", "gather timers on the world map")
        helpLine("/accgt subzones", "Rich Thorium subzone markers")
        helpLine("/accgt alerts [lotus|thorium]", "respawn alerts, for all nodes or one")
        helpLine("/accgt sound", "alert sound and on-screen message")
        helpLine("/accgt raid", "holding back the alert sound and on-screen message in raid groups")
        helpLine("/accgt seen", "\"seen up\" reports")
        helpLine("/accgt automap", "opening the world map by itself after a Far Sight / Eagle Eye sighting")
        helpLine("/accgt outlines", "filing veins by the subzone outline you stand in")
        helpLine("/accgt share", "sharing timers with everyone on the realm who runs ACC")
    end
end

local loginFrame = CreateFrame("Frame")
loginFrame:RegisterEvent("PLAYER_LOGIN")
loginFrame:SetScript("OnEvent", function()
    DEFAULT_CHAT_FRAME:AddMessage("|cff00ccffACC:|r |cffffff00Akistos Craft Compendium loaded.|r")
    DEFAULT_CHAT_FRAME:AddMessage("|cffff0000/acc|r |cffffff00— open the browser window|r")
    DEFAULT_CHAT_FRAME:AddMessage("|cffff0000/acc help|r |cffffff00— show all commands|r")
end)

-- SlashCmdList["ACC"] is the function WoW calls when the player types /acc.
-- Supports "/acc minimap" to restore a hidden minimap button; bare "/acc" opens the browser.
SlashCmdList["ACC"] = function(msg)
    if msg == "minimap" then
        ACC.showMinimapButton()
    elseif msg == "vendors" then
        ACC.toggleVendorPins()
    elseif msg == "drops" then
        ACC.toggleDropTooltips()
    elseif msg == "drops combat" then
        ACC.toggleDropTooltipsInCombat()
    elseif msg == "vendors minimap" then
        ACC.toggleVendorMinimapPins()
    elseif msg == "droppins" then
        ACC.toggleDropPins()
    elseif msg == "craft" then
        ACC.toggleCrafters()
    elseif msg == "craft debug" then
        ACC.toggleCraftersDebug()
    elseif msg == "cooldowns" or msg == "cd" then
        ACC.toggleCooldownPanel()
    elseif msg == "cooldowns share" or msg == "cd share" then
        ACC.toggleCooldownSharing()
    elseif msg == "cooldowns alerts" or msg == "cd alerts" then
        ACC.toggleCooldownAlerts()
    elseif msg == "unmark" then
        ACC.clearVendorWaypoint()
        ACC.clearDropPins()
    elseif msg == "help" then
        ACC.helpCommand()
    else
        ACC.showBrowser()
    end
end
