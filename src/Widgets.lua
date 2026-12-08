-- Widgets: the game's UI widgets (the score, the timers and the icon rows a battleground puts at the top of the screen)
-- turned into plain tables that Tracker.lua can read. Pure: Sources.lua makes the calls, this only reads what came back
-- (tools/test_zones.lua).
--
--   Widgets.normalize(typeName, info, id) -> nil | one of
--     { kind = "bar",     id, min, max, value, text }                  a status bar
--     { kind = "double",  id, left, leftMax, right, rightMax, text }   two sides, the left one the Alliance's
--     { kind = "tug",     id, value, min, max, fromRight, label }      a capture bar or a tug of war: where the marker
--                                                                      stands (fromRight: the game draws it from the right)
--     { kind = "zones",   id, zones = { {value, min, max, state, tooltip} } }   a zone-control widget: one tug per entry
--     { kind = "timer",   id, min, max, value, text }                  a header timer: value - min is the time left (as
--                                                                      Blizzard_UIWidgetTemplateScenarioHeaderTimer shows it)
--     { kind = "text",    id, text }                                   any widget that is just words
--     { kind = "icons",   id, left = { {state, tooltip} }, right = { ... } }   an icon row, one list per side
--   nil: the widget is hidden, has no usable fields, or is a type we do not read (the dump still lists it).
-- `typeName` is the name of Enum.UIWidgetVisualizationType's value ("StatusBar", "DoubleStatusBar", ...).

local _, Garrison = ...
local Widgets = {}
Garrison.Widgets = Widgets

local HIDDEN = 0 -- Enum.WidgetShownState.Hidden, and IconAndTextWidgetState.Hidden

local function number(v) return type(v) == "number" and v or nil end
local function str(v) return type(v) == "string" and v ~= "" and v or nil end

-- iconState: 0 hidden, 1 "state 1", 2 "state 2" (Enum IconState); each state has its own tooltip. A hidden icon is not
-- there. What states 1 and 2 MEAN is secondhand (DBM-PvP: 1 = being assaulted, 2 = held) and shown by the page's Report.
local function icons(list)
    local out = {}
    if type(list) == "table" then
        for _, icon in ipairs(list) do
            local state = type(icon) == "table" and number(icon.iconState)
            if state and state ~= 0 then
                local tip = state == 1 and str(icon.state1Tooltip) or state == 2 and str(icon.state2Tooltip) or nil
                out[#out + 1] = { state = state, tooltip = tip }
            end
        end
    end
    return out
end

-- One ZoneEntry (Enum ZoneControlState: 0 State1, 1 State2; which side each is, is unverified).
local function zoneEntry(entry)
    if type(entry) ~= "table" then return nil end
    local min, max, value = number(entry.min), number(entry.max), number(entry.current)
    if not (min and max and value and max > min) then return nil end
    return { value = value, min = min, max = max, state = number(entry.state), tooltip = str(entry.tooltip) }
end

local READERS = {
    StatusBar = function(info, id)
        local max, value = number(info.barMax), number(info.barValue)
        if not (max and value) then return nil end
        return { kind = "bar", id = id, min = number(info.barMin) or 0, max = max, value = value,
            text = str(info.overrideBarText) or str(info.text) }
    end,
    DoubleStatusBar = function(info, id)
        local left, right = number(info.leftBarValue), number(info.rightBarValue)
        if not (left and right) then return nil end
        return { kind = "double", id = id, left = left, leftMax = number(info.leftBarMax) or math.max(left, 1),
            right = right, rightMax = number(info.rightBarMax) or math.max(right, 1) }
    end,
    CaptureBar = function(info, id)
        local min, max, value = number(info.barMinValue), number(info.barMaxValue), number(info.barValue)
        if not (min and max and value and max > min) then return nil end
        -- Enum CaptureBarWidgetFillDirectionType: 0 RightToLeft, 1 LeftToRight (what each does to a side is unverified)
        local tip = str(info.tooltip)
        return { kind = "tug", id = id, min = min, max = max, value = value, fromRight = info.fillDirectionType == 0,
            label = tip and tip:match("^[^\n]+") or nil }
    end,
    TugOfWar = function(info, id)
        local min, max, value = number(info.minValue), number(info.maxValue), number(info.currentValue)
        if not (min and max and value and max > min) then return nil end
        local tip = str(info.tooltip)
        return { kind = "tug", id = id, min = min, max = max, value = value, fromRight = false,
            label = tip and tip:match("^[^\n]+") or nil }
    end,
    CaptureZone = function(info, id)
        local zone = zoneEntry(info.zoneInfo)
        if not zone then return nil end
        return { kind = "zones", id = id, zones = { zone } }
    end,
    ZoneControl = function(info, id)
        local zones = {}
        if type(info.zoneEntries) == "table" then
            for _, entry in ipairs(info.zoneEntries) do
                local zone = zoneEntry(entry)
                if zone then zones[#zones + 1] = zone end
            end
        end
        if #zones == 0 then return nil end
        return { kind = "zones", id = id, zones = zones }
    end,
    ScenarioHeaderTimer = function(info, id)
        local max, value = number(info.timerMax), number(info.timerValue)
        if not (max and value) then return nil end
        return { kind = "timer", id = id, min = number(info.timerMin) or 0, max = max, value = value,
            text = str(info.headerText) }
    end,
    DoubleIconAndText = function(info, id)
        local left, right = str(info.leftText), str(info.rightText)
        local text = left and right and (left .. "  " .. right) or left or right
        if not text then return nil end
        return { kind = "text", id = id, text = text, label = str(info.label) }
    end,
    DoubleStateIconRow = function(info, id)
        local left, right = icons(info.leftIcons), icons(info.rightIcons)
        if #left == 0 and #right == 0 then return nil end
        return { kind = "icons", id = id, left = left, right = right }
    end,
}
for _, name in ipairs({ "IconAndText", "TextWithState", "TextureAndText", "IconTextAndBackground", "TextWithSubtext" }) do
    READERS[name] = function(info, id)
        if name == "IconAndText" and info.state == HIDDEN then return nil end -- (this type has `state`, not `shownState`)
        local text = str(info.text)
        if not text then return nil end
        return { kind = "text", id = id, text = text }
    end
end

function Widgets.reads(typeName) return READERS[typeName] ~= nil end

-- The C_UIWidgetManager getter's name for a type. Most are Get<Type>WidgetVisualizationInfo, but not all of them:
-- Blizzard's own names have no "Widget" for these (the client's API docs, 1.60.1).
local NO_WIDGET = { CaptureZone = true, DiscreteProgressSteps = true, DoubleStateIconRow = true, ItemDisplay = true,
    Spacer = true, SpellDisplay = true, TextColumnRow = true, TextureAndTextRow = true, TextureAndText = true,
    TextureWithAnimation = true, ZoneControl = true }
function Widgets.getterName(typeName)
    return "Get" .. typeName .. (NO_WIDGET[typeName] and "" or "Widget") .. "VisualizationInfo"
end

-- Both spellings, the client's first: a getter renamed in a later client is still found (Sources.lua takes the first
-- that exists).
function Widgets.getterNames(typeName)
    local with, without = "Get" .. typeName .. "WidgetVisualizationInfo", "Get" .. typeName .. "VisualizationInfo"
    if NO_WIDGET[typeName] then return { without, with } end
    return { with, without }
end

function Widgets.normalize(typeName, info, id)
    local read = READERS[typeName]
    if not read or type(info) ~= "table" then return nil end
    if info.shownState == HIDDEN then return nil end
    return read(info, id)
end
