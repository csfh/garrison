-- Luacheck settings for Garrison: from the addon's root, `luacheck --std lua51 src tools`.
-- Lua 5.1 is the client's language. Lines are not limited: the addon's calls and comments run long on purpose.
std = "lua51"
max_line_length = false
ignore = { "212/self" }

-- the names the addon itself sets: its saved settings and its slash command
globals = {
    "GarrisonDB",
    "SLASH_GARRISON1",
    SlashCmdList = { fields = { GARRISON = { read_only = false } } }, -- (the one field the addon adds)
}

-- the game's own names, which the addon only reads (the client's API, frames and globals)
read_globals = {
    "Atelier", -- (another addon's, optional)
    "C_AreaPoiInfo",
    "C_Minimap",
    "C_Map",
    "C_PvP",
    "C_RestrictedActions",
    "C_UIWidgetManager",
    "CreateFrame",
    "Enum",
    "GameTooltip",
    "GetBattlefieldArenaFaction",
    "GetCursorPosition",
    "GetInstanceInfo",
    "GetMinimapShape",
    "GetTime",
    "IsActiveBattlefieldArena",
    "LibStub",
    "Minimap",
    "MinimalSliderWithSteppersMixin",
    "Settings",
    "STANDARD_TEXT_FONT",
    "UIParent",
    "UnitFactionGroup",
    "canaccesstable",
    "date",
    "issecrettable",
    "issecretvalue",
}
