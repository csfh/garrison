-- Display: the controller between Garrison's bars and the screen. Sources.lua and the page say what to show; this hands it
-- to the stack of bars (Bars.lua, its place and size kept in GarrisonDB.layout) and writes Garrison's lines in the chat.
--
--   Garrison.createStack()     makes the stack's frame (once, at login: Sources.lua)
--   Garrison.redraw()          shows what there is: the battleground's bars, else the samples, else nothing
--   Garrison.changed()         the layout or a switch changed: place the stack again and draw
--   Garrison.toggleSamples()   shows or hides the sample bars; true when they show now
--   Garrison.shown()           the bars shown now (the list handed to the stack, for the dump)
--   Garrison.reply(text)       a line in the chat with Garrison's name; Garrison.replyLine(text) one under it, indented

local _, Garrison = ...

local stack = Garrison.Bars.new{
    name = "GarrisonFrame",
    layout = function() return Garrison.db().layout end, -- (asked each time: a reset makes a new table)
    title = "Garrison - drag to move",
}
Garrison.stack = stack

local shown = {}

local PREFIX = "|cff55ff55Garrison|r "
function Garrison.reply(text) print(PREFIX .. tostring(text)) end
function Garrison.replyLine(text) print("  " .. tostring(text)) end

function Garrison.createStack() stack:Create() end

function Garrison.shown() return shown end

-- The bars of the battleground we are in, else the samples (when asked for, or while the stack is unlocked and so can be
-- placed), else nothing.
function Garrison.redraw()
    local bars = Garrison.Sources and Garrison.Sources.bars()
    if bars then
        shown = bars
    elseif Garrison.sampling or (GarrisonDB and not stack:IsLocked()) then
        shown = Garrison.Tracker.sample()
    else
        shown = {}
    end
    if #shown > 0 then stack:Show(shown) else stack:Hide() end
end

function Garrison.changed()
    stack:Layout()
    Garrison.redraw()
end

function Garrison.toggleSamples()
    Garrison.sampling = not Garrison.sampling
    Garrison.redraw()
    return Garrison.sampling
end
