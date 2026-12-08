-- Settings: Garrison's page in the game's Settings (Options > AddOns > Garrison), built from the game's own controls in a
-- vertical layout, as the game's own pages are, and its line in the game's Addon Compartment. One page, top to bottom:
--
--   Bars                 a switch per kind of bar: captures, countdowns, score
--   Position and size    Move the bars (a handle shows to drag the stack by; sample bars show outside a battleground),
--                        Reset position, Stack the bars upwards, Size, Width, Sample bars (show or hide)
--   Capture times        Record capture times (with a Report button beside it), Clear the record (Dump.lua)
--
-- Everything is applied as it is clicked and kept in GarrisonDB (Garrison.lua), but the recording, which lasts the
-- session as it always did. The game's Defaults button (it asks first) puts every setting back, the position too;
-- what the report and the recording wrote is kept.
--
--   Garrison.registerSettings()   builds the page and adds it to the game's Settings (at login: Sources.lua; and at the
--                                 first click of the compartment line, if that comes first)
--   Garrison.openSettings()       opens it
--   Garrison.refreshSettings()    every control reads its setting again (after a reset)

local _, Garrison = ...

local KIND_TEXT = {
    capture = { "Capture progress", "A bar for every graveyard, tower or base being captured, counting down from the moment its icon changed, in two groups: Losing (the enemy is taking it) and Taking (your side is). A capture already under way when you arrived shows the latest it can land (\"at most\"), since its start is not known." },
    timer = { "Countdown timers", "The countdown to the battle's start, Alterac Valley's NPC buff, the next flag after a capture (Warsong Gulch, Darkspear Islands), and the game's own timers." },
    score = { "Score and reinforcements", "The game's own score bars and counters, shown as small bars. The Alliance is on the left, the Horde on the right." },
}

local Bars = Garrison.Bars
local category, layout -- the page, once registered
local settings = {}    -- every proxy setting, to tell them when their values changed under them

-- A setting the page's controls read and write through `get` and `set` (Settings.RegisterProxySetting). Its default is
-- a constant: nothing here reads the saved settings until a control asks.
local function setting(key, name, kind, default, get, set)
    local s = Settings.RegisterProxySetting(category, "Garrison_" .. key, kind, name, default, get, set)
    settings[#settings + 1] = s
    return s
end

local function checkbox(key, name, tooltip, default, get, set)
    local s = setting(key, name, Settings.VarType.Boolean, default, get, set)
    return Settings.CreateCheckbox(category, s, tooltip), s
end

local function heading(name)
    layout:AddInitializer(CreateSettingsListSectionHeaderInitializer(name))
end

local function button(name, text, tooltip, onClick)
    layout:AddInitializer(CreateSettingsButtonInitializer(name, text, onClick, tooltip, true))
end

local function slider(key, name, tooltip, default, range, format, get, set)
    local s = setting(key, name, Settings.VarType.Number, default, get, set)
    local options = Settings.CreateSliderOptions(range.min, range.max, range.step)
    options:SetLabelFormatter(MinimalSliderWithSteppersMixin.Label.Right, format)
    Settings.CreateSlider(category, s, options, tooltip)
end

-- Everything back to a fresh install's, the position too (the game's Defaults button).
local function resetAll()
    Garrison.resetSettings()
    if Garrison.Dump then Garrison.Dump.setWatch(false) end
    Garrison.changed()
    Garrison.refreshSettings()
end
Garrison.resetAll = resetAll

local function build()
    category, layout = Settings.RegisterVerticalLayoutCategory("Garrison")

    heading("Bars")
    for _, kind in ipairs(Garrison.KINDS) do
        checkbox("enabled_" .. kind, KIND_TEXT[kind][1], KIND_TEXT[kind][2], true,
            function() return Garrison.db().enabled[kind] ~= false end,
            function(on)
                Garrison.db().enabled[kind] = on and true or false
                Garrison.changed()
            end)
    end

    heading("Position and size")
    checkbox("move", "Move the bars",
        "Shows a handle above the bars: drag it to move them. Outside a battleground sample bars show, so there is " ..
            "something to place. Off again, the bars stay where they are and nothing of Garrison's catches the mouse.",
        false,
        function() return not Garrison.stack:IsLocked() end,
        function(on)
            Garrison.stack:SetLocked(not on)
            Garrison.redraw()
        end)
    button("Reset position", "Reset", "Puts the bars back at the top of the screen. Their size, width and direction stay.",
        function()
            Garrison.stack:ResetPosition()
            Garrison.redraw()
        end)
    checkbox("up", "Stack the bars upwards",
        "Off: the bars hang below their place. On: they rise above it, so the stack can sit at the bottom of the screen.",
        false,
        function() return Garrison.stack:IsUp() end,
        function(on)
            Garrison.stack:SetUp(on)
            Garrison.redraw()
        end)
    slider("scale", "Size", "How big the bars are, words and all. 100% is the default size. The stack stays where it is.",
        Bars.DEFAULTS.scale, Bars.SCALE,
        function(value) return ("%d%%"):format(math.floor(value * 100 + 0.5)) end,
        function() return Garrison.stack:Scale() end,
        function(value)
            Garrison.stack:SetScale(value)
            Garrison.redraw()
        end)
    slider("width", "Width", "How wide the bars are, in pixels at 100% size.",
        Bars.DEFAULTS.width, Bars.WIDTH,
        function(value) return ("%d px"):format(math.floor(value + 0.5)) end,
        function() return Garrison.stack:Width() end,
        function(value)
            Garrison.stack:SetWidth(value)
            Garrison.redraw()
        end)
    button("Sample bars", "Show or hide",
        "Shows made-up bars of every kind, so you can place and size the stack outside a battleground. Press again to " ..
            "hide them. Right-clicking Garrison's line in the Addon Compartment does the same.",
        function() Garrison.toggleSamples() end)

    heading("Capture times")
    local record = setting("record", "Record capture times", Settings.VarType.Boolean, false,
        function() return Garrison.Dump.isWatching() end,
        function(on) Garrison.Dump.setWatch(on) end)
    layout:AddInitializer(CreateSettingsCheckboxWithButtonInitializer(record, "Report",
        function() Garrison.Dump.run() end, nil, false,
        "On: every map point change, widget update and battleground chat line is logged in GarrisonDB.dump.watch, " ..
            "and every capture is timed from start to end in GarrisonDB.dump.captures, to correct Garrison's capture " ..
            "lengths. For this session only. Report writes what the game says here (widgets, map points, how Garrison " ..
            "reads them) to GarrisonDB.dump.lines, with a summary in the chat. The game writes them to " ..
            "WTF/Account/<account>/SavedVariables/Garrison.lua when you /reload or log out."))
    button("Clear the record", "Clear",
        "Empties GarrisonDB.dump: the report, the log and the capture times. A recording under way goes on.",
        function() Garrison.Dump.clear() end)

    Settings.RegisterAddOnCategory(category)

    -- The game's Defaults button for this page (it sets each control to its default first): everything back.
    EventRegistry:RegisterCallback("Settings.CategoryDefaulted", function(_, defaulted)
        if defaulted == category then resetAll() end
    end, Garrison)
    -- ... and its "All Settings" choice.
    EventRegistry:RegisterCallback("Settings.Defaulted", function() resetAll() end, Garrison)
end

function Garrison.registerSettings()
    if category or not (Settings and Settings.RegisterVerticalLayoutCategory) then return end
    build()
end

-- The game will not open its Settings for an addon in combat (ShowUIPanel refuses and says an addon was blocked), so a
-- click in combat opens the page once combat ends.
local combatWait
local function openWhenFree(id)
    if not (InCombatLockdown and InCombatLockdown() == true) then return Settings.OpenToCategory(id) end
    if not combatWait then
        combatWait = CreateFrame("Frame")
        combatWait:SetScript("OnEvent", function(self)
            self:UnregisterEvent("PLAYER_REGEN_ENABLED")
            if self.id then Settings.OpenToCategory(self.id) end
        end)
    end
    combatWait.id = id
    combatWait:RegisterEvent("PLAYER_REGEN_ENABLED")
    print("|cff55ff55Garrison|r settings open when combat ends")
end

function Garrison.openSettings()
    if category then openWhenFree(category:GetID()) end
end

function Garrison.refreshSettings()
    for _, s in ipairs(settings) do
        if s.NotifyUpdate then s:NotifyUpdate() end
    end
end

--------------------------------------------------------------------------------
-- The line in the game's Addon Compartment (the TOC names these three): a click opens the page, a right-click shows or
-- hides the sample bars; hovering says what the addon does (its Notes) and what the clicks do.
--------------------------------------------------------------------------------

function Garrison_OnAddonCompartmentClick(_, mouseButton)
    if mouseButton == "RightButton" then
        local on = Garrison.toggleSamples()
        if on and Garrison.Sources and Garrison.Sources.bars() then
            Garrison.reply("sample bars on: they show once you leave the battleground")
        else
            Garrison.reply(on and "showing sample bars" or "sample bars hidden")
        end
    else
        Garrison.registerSettings() -- (normally done already, at login)
        Garrison.openSettings()
    end
end

function Garrison_OnAddonCompartmentEnter(addonName, line)
    local meta = C_AddOns and C_AddOns.GetAddOnMetadata
    GameTooltip:SetOwner(line, "ANCHOR_LEFT")
    GameTooltip:SetText(meta and meta(addonName, "Title") or addonName)
    local notes = meta and meta(addonName, "Notes")
    if notes then GameTooltip:AddLine(notes, 1, 1, 1, true) end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Click: settings", 1, 0.82, 0)
    GameTooltip:AddLine("Right-click: sample bars", 1, 0.82, 0)
    GameTooltip:Show()
end

function Garrison_OnAddonCompartmentLeave()
    GameTooltip:Hide()
end
