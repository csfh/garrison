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

-- the names the addon only reads: the client's API for the battleground (its models and controllers read the game; they
-- draw nothing), and Swatch (a dependency), whose Views draw everything. A drawing name of the game's (CreateTexture is a
-- method, but UIParent, Minimap, GameTooltip, Settings ...) is not listed, so luacheck stops it too, beside
-- brassware/scripts/tests/test_mvc.lua.
read_globals = {
    "Swatch",
    "C_AreaPoiInfo",
    "C_Map",
    "C_PvP",
    "C_RestrictedActions",
    "C_UIWidgetManager",
    "CreateFrame", -- (only for Sources.lua's two plain frames: its events and its poll)
    "Enum",
    "GetBattlefieldArenaFaction",
    "GetInstanceInfo",
    "GetTime",
    "IsActiveBattlefieldArena",
    "UnitFactionGroup",
    "canaccesstable",
    "date",
    "issecrettable",
    "issecretvalue",
}
