-- Garrison's minimap button: Swatch.Views.MinimapButton (Swatch's ViewMinimap.lua), on the rim or, with Brassware
-- installed, in its flyout. Left-click opens the settings. Where it sits and whether it shows are kept in
-- GarrisonDB.minimap; its place to start from, its icon and its look are the View's.
--
--   Garrison.createMinimapButton()        at login (Sources.lua), once GarrisonDB is loaded
--   Garrison.setMinimapButtonShown(on)    Garrison.isMinimapButtonShown()     (the settings page, /garrison minimap)
--   Garrison.refreshMinimapButton()       after a reset: the saved place and switch again

local _, Garrison = ...

local button = Swatch.Views.MinimapButton{
    owner = "Garrison",
    state = function() return Garrison.db().minimap end, -- (asked each time: a reset makes a new table)
    onClick = function() Garrison.openSettings() end,
    lines = { "Left-click: settings" },
}

function Garrison.createMinimapButton() button:Create() end

function Garrison.isMinimapButtonShown()
    return not (GarrisonDB and GarrisonDB.minimap and GarrisonDB.minimap.hide)
end

function Garrison.setMinimapButtonShown(on)
    if not GarrisonDB then return end
    button:SetShown(on)
end

function Garrison.refreshMinimapButton() button:Refresh() end
