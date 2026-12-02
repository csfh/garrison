-- Page: Garrison's settings page, in the game's Settings panel (Options > AddOns > Garrison), and the /garrison command.
--
-- The widgets (button, tooltip, check, slider) are copies of Tether's Page.lua, which are Tally's and Toaster's: no addon
-- may need another, so each carries its own and they are kept in step by hand.
--
--   Page.button(parent, width, text)
--   Page.check(parent, text, tooltip)    a checkbox with its label; :SetOn(enabled) greys it out (and its label)
--   Page.slider(parent, width, spec, format, onChange)   the game's minimal slider with steppers; :Set(value) moves it
--                                        without calling onChange. spec = { min, max, step }, format(value) its label
--
--   /garrison                opens this page         /garrison sample     shows or hides sample bars
--   /garrison unlock | lock  drag the bars or fix them        /garrison reset     the position and settings back
--   /garrison dump | watch   what the game says in a match (Dump.lua)         /garrison minimap   the button

local _, Garrison = ...
local Page = {}
Garrison.Page = Page

local L = { GAP = 8, GROUP = 16, CONTROL = 22 }
Page.L = L
local PAD = 16
local MUTED = { 0.6, 0.6, 0.65 }

function Page.button(parent, width, text)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(width, L.CONTROL)
    b:SetText(text or "")
    return b
end

local function tooltip(frame, title, text)
    if not text or text == "" then return end
    frame:HookScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if title then GameTooltip:SetText(title) end
        GameTooltip:AddLine(text, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    frame:HookScript("OnLeave", function() GameTooltip:Hide() end)
end
Page.tooltip = tooltip

function Page.check(parent, text, tip)
    local c = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
    c:SetSize(24, 24)
    c.Text:SetText(text)
    c.Text:SetFontObject("GameFontHighlight")
    function c:SetOn(enabled)
        self:SetEnabled(enabled and true or false)
        self.Text:SetAlpha(enabled and 1 or 0.45)
    end
    tooltip(c, text, tip)
    return c
end

-- The slider the Settings panel itself uses; if this client lacks it, the older one.
function Page.slider(parent, width, spec, format, onChange)
    local holder = CreateFrame("Frame", nil, parent)
    holder:SetSize(width, 26)
    local quiet = false
    local ok, slider = pcall(CreateFrame, "Frame", nil, holder, "MinimalSliderWithSteppersTemplate")
    if ok and slider and slider.Init then
        slider:SetPoint("LEFT")
        slider:SetPoint("RIGHT")
        slider:SetHeight(20)
        local mixin = MinimalSliderWithSteppersMixin
        local right = mixin and mixin.Label and mixin.Label.Right
        slider:Init(spec.min, spec.min, spec.max, math.floor((spec.max - spec.min) / spec.step + 0.5),
            right and { [right] = format } or nil)
        local event = mixin and mixin.Event
        if event and slider.RegisterCallback then
            slider:RegisterCallback(event.OnValueChanged, function(_, value)
                if not quiet then onChange(value) end
            end, holder)
        end
        function holder:Set(value)
            quiet = true
            slider.Slider:SetValue(value)
            if slider.FormatValue then slider:FormatValue(value) end
            quiet = false
        end
        function holder:SetOn(enabled) if slider.SetEnabled then slider:SetEnabled(enabled and true or false) end end
    else
        local plain = CreateFrame("Slider", nil, holder, "OptionsSliderTemplate")
        plain:SetPoint("LEFT"); plain:SetPoint("RIGHT")
        plain:SetMinMaxValues(spec.min, spec.max)
        plain:SetValueStep(spec.step)
        plain:SetObeyStepOnDrag(true)
        plain.Text:SetText(""); plain.Low:SetText(""); plain.High:SetText("")
        plain:SetScript("OnValueChanged", function(_, value)
            if not quiet then onChange(value) end
        end)
        function holder:Set(value) quiet = true; plain:SetValue(value); quiet = false end
        function holder:SetOn(enabled) plain:SetEnabled(enabled and true or false) end
    end
    return holder
end

--------------------------------------------------------------------------------
-- The page
--------------------------------------------------------------------------------

local SCALE = { min = 0.5, max = 2, step = 0.05 }
local WIDTH = { min = 160, max = 400, step = 10 }

local KIND_TEXT = {
    capture = { "Capture progress", "A bar for every graveyard, tower or base being captured, counting down from the moment its icon changed; and the game's own capture bars. A bar with a question mark means it was already being captured when you arrived, so the start is not known." },
    timer = { "Countdown timers", "The countdown to the battle's start, Alterac Valley's NPC buff, the next flag after a capture (Warsong Gulch, Darkspear Islands), and the game's own timers." },
    score = { "Score and reinforcements", "The game's own score bars and counters, shown as small bars. The Alliance is on the left, the Horde on the right." },
    owners = { "Who holds what", "One row of dots for the towers, graveyards, mines and bases: blue for the Alliance, red for the Horde, grey where Garrison cannot tell. Hover it for the names." },
}

local category, panel
local kindChecks = {}
local lockCheck, upCheck, scaleSlider, widthSlider, minimapCheck

local function muted(text) text:SetTextColor(MUTED[1], MUTED[2], MUTED[3]) end

local function refresh()
    if not panel then return end
    local db = Garrison.db()
    for _, kind in ipairs(Garrison.KINDS) do kindChecks[kind]:SetChecked(db.enabled[kind] ~= false) end
    lockCheck:SetChecked(db.locked == true)
    upCheck:SetChecked(db.up == true)
    scaleSlider:Set(db.scale)
    widthSlider:Set(db.width)
    minimapCheck:SetChecked(Garrison.isMinimapButtonShown()) -- (Minimap.lua)
end

local function heading(text, anchor, gap)
    local h = panel:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    h:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -gap)
    h:SetText(text)
    return h
end

local function percent(value) return ("%d%%"):format(math.floor(value * 100 + 0.5)) end
local function pixels(value) return ("%d px"):format(math.floor(value + 0.5)) end

-- The layout or a switch changed: draw again.
local function changed()
    if Garrison.Bars then Garrison.Bars.applyLayout() end
    if Garrison.redraw then Garrison.redraw() end
end

local function createPanel()
    panel = CreateFrame("Frame", "GarrisonSettingsPanel")
    panel:Hide()

    local title = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", PAD, -PAD)
    title:SetText("Garrison")
    local sub = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    sub:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -4)
    sub:SetText("Small bars for the captures, timers and score of a battleground. They show only inside one.")
    muted(sub)

    local barsHeading = heading("Bars", sub, L.GROUP)
    local anchor = barsHeading
    for _, kind in ipairs(Garrison.KINDS) do
        local check = Page.check(panel, KIND_TEXT[kind][1], KIND_TEXT[kind][2])
        check:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, anchor == barsHeading and -6 or -2)
        check:SetScript("OnClick", function(self)
            Garrison.db().enabled[kind] = self:GetChecked() and true or false
            changed()
        end)
        kindChecks[kind] = check
        anchor = check
    end

    local layout = heading("Layout", anchor, L.GROUP)
    lockCheck = Page.check(panel, "Lock the position",
        "Locked, the bars cannot be dragged and nothing of ours catches the mouse (except the dots row's tooltip). Unlocked, a handle shows above the bars and the stack can be dragged; sample bars show so there is something to see.")
    lockCheck:SetPoint("TOPLEFT", layout, "BOTTOMLEFT", 0, -6)
    lockCheck:SetScript("OnClick", function(self) Garrison.db().locked = self:GetChecked() and true or false; changed() end)
    upCheck = Page.check(panel, "Stack the bars upwards",
        "Off: the bars hang below the anchor. On: they rise above it, so the stack can sit at the bottom of the screen.")
    upCheck:SetPoint("TOPLEFT", lockCheck, "BOTTOMLEFT", 0, -2)
    upCheck:SetScript("OnClick", function(self) Garrison.db().up = self:GetChecked() and true or false; changed() end)

    local scaleLabel = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    scaleLabel:SetPoint("TOPLEFT", upCheck, "BOTTOMLEFT", 0, -L.GAP)
    scaleLabel:SetText("Size")
    scaleSlider = Page.slider(panel, 260, SCALE, percent, function(value)
        Garrison.Bars.setScale(math.floor(value * 20 + 0.5) / 20)
        changed()
    end)
    scaleSlider:SetPoint("TOPLEFT", scaleLabel, "BOTTOMLEFT", 0, -4)
    local widthLabel = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    widthLabel:SetPoint("TOPLEFT", scaleSlider, "BOTTOMLEFT", 0, -L.GAP)
    widthLabel:SetText("Width")
    widthSlider = Page.slider(panel, 260, WIDTH, pixels, function(value)
        Garrison.db().width = math.floor(value / 10 + 0.5) * 10
        changed()
    end)
    widthSlider:SetPoint("TOPLEFT", widthLabel, "BOTTOMLEFT", 0, -4)

    local sample = Page.button(panel, 160, "Show sample bars")
    sample:SetPoint("TOPLEFT", widthSlider, "BOTTOMLEFT", 0, -L.GROUP)
    sample:SetScript("OnClick", function() Page.toggleSamples() end)
    Page.tooltip(sample, "Sample bars", "Shows made-up bars of every kind, so you can place and size the stack outside a battleground. Press again to hide them.")

    local minimap = heading("Minimap", sample, L.GROUP)
    minimapCheck = Page.check(panel, "Show the minimap button", "A button on the minimap's rim that opens this page.")
    minimapCheck:SetPoint("TOPLEFT", minimap, "BOTTOMLEFT", 0, -6)
    minimapCheck:SetScript("OnClick", function(self) Garrison.setMinimapButtonShown(self:GetChecked()) end)

    panel.OnRefresh = refresh
    panel.OnCommit = function() end
    panel.OnDefault = function()
        Garrison.resetSettings()
        Garrison.refreshMinimapButton()
        changed()
        refresh()
    end
    panel:SetScript("OnShow", refresh)
end

function Page.toggleSamples()
    Garrison.sampling = not Garrison.sampling
    changed()
    return Garrison.sampling
end

function Garrison.registerSettings()
    if not (Settings and Settings.RegisterCanvasLayoutCategory and GarrisonDB) then return end
    createPanel()
    category = Settings.RegisterCanvasLayoutCategory(panel, "Garrison")
    Settings.RegisterAddOnCategory(category)
end

function Garrison.openSettings()
    if category and Settings and Settings.OpenToCategory then
        Settings.OpenToCategory(category:GetID())
    end
end

SLASH_GARRISON1 = "/garrison"
SlashCmdList.GARRISON = function(msg)
    msg = tostring(msg or ""):lower():match("^%s*(.-)%s*$")
    local db = Garrison.db()
    if msg == "" then
        Garrison.openSettings()
    elseif msg == "sample" then
        Garrison.reply(Page.toggleSamples() and "showing sample bars" or "sample bars hidden")
    elseif msg == "unlock" or msg == "lock" then
        db.locked = msg == "lock"
        changed()
        refresh()
        Garrison.reply(db.locked and "locked" or "unlocked: drag the handle; sample bars show")
    elseif msg == "reset" then
        Garrison.resetSettings()
        Garrison.refreshMinimapButton()
        changed()
        refresh()
        Garrison.reply("settings and position back to the defaults")
    elseif msg == "minimap" then
        Garrison.setMinimapButtonShown(not Garrison.isMinimapButtonShown())
        refresh()
    elseif msg == "dump" then
        if Garrison.Dump then Garrison.Dump.run() end
    elseif msg == "watch" then
        if Garrison.Dump then Garrison.Dump.toggleWatch() end
    else
        Garrison.reply("/garrison - settings; sample - sample bars; unlock / lock - drag the bars; reset - defaults; dump - what the game says here; watch - log changes; minimap - the button")
    end
end
