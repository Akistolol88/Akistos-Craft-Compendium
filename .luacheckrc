std = "lua51"

exclude_files = { "tests/luaunit.lua" }

globals = {
    "ACC", "AkistosCraftCompendium",
    "ACC_Data", "ACC_BrowserConfig", "ACC_BrowserState", "ACC_DataManager",
    "ACC_RecipeDetailState",
    "ACC_Tracker", "ACC_AccountData", "ACC_CharacterData", "ACC_VendorCoords", "ACC_TrainerCoords", "ACC_DropCoords",
    "SLASH_ACC1", "SlashCmdList",
    "StaticPopupDialogs",
    "ACCGT_DB", "SLASH_ACCGT1",
    -- TradeSkillFilter replaces these globals temporarily during filtered renders
    "GetNumTradeSkills", "GetTradeSkillInfo", "GetTradeSkillSelectionIndex",
    "GetNumCrafts", "GetCraftInfo", "GetCraftSelectionIndex",
    "TradeSkillFrame_Update", "CraftFrame_Update",
}

read_globals = {
    "CreateFrame", "UIParent",
    "JoinTemporaryChannel", "LeaveChannelByName", "GetChannelName", "ChatFrame_RemoveChannel",
    "SendChatMessage", "ChatFrame_AddMessageEventFilter",
    "NUM_CHAT_WINDOWS",
    "GameTooltip", "ItemRefTooltip",
    "GetItemInfo", "GetSpellInfo",
    "GetNumSpellTabs", "GetSpellTabInfo", "GetSpellBookItemInfo",
    "GetTradeSkillRecipeLink",
    "GetCraftRecipeLink",
    "GetTradeSkillNumReagents", "GetTradeSkillReagentInfo",
    "GetCraftNumReagents", "GetCraftReagentInfo",
    "C_Timer",
    "IsSpellKnown", "GetSpellCooldown", "C_Spell", "GetItemCooldown", "C_Container",
    "GetItemCount", "C_Item", "GetTradeSkillCooldown",
    "GetTradeSkillLine",
    "GetNumSkillLines", "GetSkillLineInfo",
    "TradeSkillFrame", "CraftFrame",
    "TradeSkillListScrollFrame", "CraftListScrollFrame",
    "TradeSkillHighlightFrame",
    "TRADE_SKILLS_DISPLAYED", "TRADE_SKILL_HEIGHT",
    "CRAFTS_DISPLAYED",
    "FauxScrollFrame_GetOffset", "FauxScrollFrame_Update",
    "FauxScrollFrame_OnVerticalScroll", "FauxScrollFrame_SetOffset",
    "UnitName", "UnitFactionGroup", "UnitAffectingCombat",
    "ITEM_QUALITY_COLORS",
    "hooksecurefunc",
    "UIDropDownMenu_Initialize", "UIDropDownMenu_AddButton", "UIDropDownMenu_SetText",
    "UIDropDownMenu_CreateInfo", "UIDROPDOWNMENU_OPEN_MENU",
    "ToggleDropDownMenu", "CloseDropDownMenus",
    "IsShiftKeyDown", "ChatEdit_InsertLink", "DEFAULT_CHAT_FRAME",
    "StaticPopup_Show",
    "Minimap", "GetCursorPosition",
    "tinsert", "UISpecialFrames",
    -- Gather Timers sub-addon
    "WorldMapFrame", "C_Map", "GetServerTime", "GetRealmName",
    "GetRealZoneText", "GetSubZoneText",
    "GetPlayerFacing", "CreateVector2D",
    "InCombatLockdown", "GetRaidTargetIndex", "SetRaidTarget",
    "IsIndoors", "GetCVar", "UnitIsPlayer",
    "WorldMapZoomOutButton", "ZOOM_OUT",
    "C_ChatInfo", "IsInGuild", "Ambiguate", "GetNormalizedRealmName", "GetTime",
    "PlaySound", "RaidNotice_AddMessage", "RaidWarningFrame", "ChatTypeInfo",
    "C_AddOns", "GetAddOnMetadata", "UnitChannelInfo", "IsAltKeyDown", "IsInRaid", "ShowUIPanel", "GetMinimapShape", "WorldFrame", "GatherMate2",
}

-- These replace the WoW API with stubs of their own.
files["tests/test_cooldowns.lua"] = { allow_defined = true, ignore = { "121", "122" } }
files["tests/test_gathertimers.lua"] = { allow_defined = true, ignore = { "121", "122", "131" } }

files["tests/test_tracker.lua"] = {
    globals = {
        "luaunit", "TestTracker",
        "CreateFrame", "hooksecurefunc", "GameTooltip", "ItemRefTooltip",
    }
}

files["Model/data"] = { max_line_length = false }
files["View/ui"] = { max_line_length = false }
files["AkistosCraftCompendium_GatherTimers/Groups.lua"] = { max_line_length = false }
