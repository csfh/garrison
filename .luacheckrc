-- Luacheck settings for Garrison: from the addon's root, `luacheck .`. Lua 5.1 is the client's language. Lines are not
-- limited: the addon's calls and comments run long on purpose. Unused, shadowed and accidental names are still reported;
-- the lists below only say which globals are the game's (read-only here) and which ones the addon itself writes.
std = "lua51"
max_line_length = false
ignore = { "212/self" }

-- Written by the addon: its saved settings and the compartment line's functions.
globals = {
    "GarrisonDB",
    "Garrison_OnAddonCompartmentClick", "Garrison_OnAddonCompartmentEnter", "Garrison_OnAddonCompartmentLeave",
}

read_globals = { "InCombatLockdown",
    -- Swatch (a dependency): the fonts
    "Swatch", "STANDARD_TEXT_FONT",

    -- the game's Settings and the addon compartment
    "Settings", "CreateSettingsCheckboxWithButtonInitializer", "CreateSettingsButtonInitializer",
    "CreateSettingsListSectionHeaderInitializer", "MinimalSliderWithSteppersMixin", "EventRegistry", "C_AddOns",
    "GameTooltip",

    -- frames and fonts (Bars.lua, Style.lua; Sources.lua's two plain frames: its events and its poll)
    "CreateFrame", "CreateFont", "UIParent",

    -- the battleground
    "C_AreaPoiInfo", "C_Map", "C_Minimap", "C_PvP", "C_RestrictedActions", "C_UIWidgetManager", "Enum",
    "GetBattlefieldArenaFaction", "GetInstanceInfo", "GetTime", "IsActiveBattlefieldArena", "UnitFactionGroup",
    "canaccesstable", "date", "issecrettable", "issecretvalue",
}

-- The tests' stub objects take `self` whether they use it or not, and set the stub game's globals.
files["tools/"] = { ignore = { "212/self" }, globals = { "GarrisonDB" } }
