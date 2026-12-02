-- Settings: Garrison's settings page (Options > AddOns > Garrison), a Swatch.Views.SettingsPage. What is on it and what
-- each control reads and changes is here; how it looks and how it is laid out are the View's.
--
--   Garrison.registerSettings()   adds the page to the Settings panel (at login: Sources.lua)
--   Garrison.openSettings()       opens it (the minimap button, /garrison)
--   Garrison.refreshSettings()    every control reads its setting again (after /garrison changed one)

local _, Garrison = ...

local KIND_TEXT = {
    capture = { "Capture progress", "A bar for every graveyard, tower or base being captured, counting down from the moment its icon changed, in two groups: Losing (the enemy is taking it) and Taking (your side is). A capture already under way when you arrived shows the latest it can land, since its start is not known." },
    timer = { "Countdown timers", "The countdown to the battle's start, Alterac Valley's NPC buff, the next flag after a capture (Warsong Gulch, Darkspear Islands), and the game's own timers." },
    score = { "Score and reinforcements", "The game's own score bars and counters, shown as small bars. The Alliance is on the left, the Horde on the right." },
}

local page = Swatch.Views.SettingsPage{
    owner = "Garrison",
    subtitle = "Small bars for the captures, timers and score of a battleground. They show only inside one.",
    onDefault = function()
        Garrison.resetSettings()
        Garrison.refreshMinimapButton()
        Garrison.changed()
    end,
}

page:Heading("Bars")
for _, kind in ipairs(Garrison.KINDS) do
    page:Check{
        text = KIND_TEXT[kind][1], tooltip = KIND_TEXT[kind][2],
        get = function() return Garrison.db().enabled[kind] ~= false end,
        set = function(on)
            Garrison.db().enabled[kind] = on
            Garrison.changed()
        end,
    }
end

page:Heading("Layout")
page:Check{
    text = "Lock the position",
    tooltip = "Locked, the bars cannot be dragged and nothing of ours catches the mouse. Unlocked, a handle shows above the bars and the stack can be dragged; sample bars show so there is something to see.",
    get = function() return Garrison.stack:IsLocked() end,
    set = function(on)
        Garrison.stack:SetLocked(on)
        Garrison.redraw()
    end,
}
page:Check{
    text = "Stack the bars upwards",
    tooltip = "Off: the bars hang below the anchor. On: they rise above it, so the stack can sit at the bottom of the screen.",
    get = function() return Garrison.stack:IsUp() end,
    set = function(on)
        Garrison.stack:SetUp(on)
        Garrison.redraw()
    end,
}
page:Slider{
    label = "Size", preset = "Scale",
    get = function() return Garrison.stack:Scale() end,
    set = function(value)
        Garrison.stack:SetScale(value)
        Garrison.redraw()
    end,
}
page:Slider{
    label = "Width", preset = "StackWidth",
    get = function() return Garrison.stack:Width() end,
    set = function(value)
        Garrison.stack:SetWidth(value)
        Garrison.redraw()
    end,
}
page:Button{
    text = "Show sample bars", tooltipTitle = "Sample bars",
    tooltip = "Shows made-up bars of every kind, so you can place and size the stack outside a battleground. Press again to hide them.",
    onClick = function() Garrison.toggleSamples() end,
}

page:Heading("Minimap")
page:Check{
    text = "Show the minimap button", tooltip = "A button on the minimap's rim that opens this page.",
    get = function() return Garrison.isMinimapButtonShown() end,
    set = function(on) Garrison.setMinimapButtonShown(on) end,
}

Garrison.settingsPage = page

function Garrison.registerSettings()
    if not GarrisonDB then return end
    page:Register()
end

function Garrison.openSettings() page:Open() end

function Garrison.refreshSettings() page:Refresh() end
