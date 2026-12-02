-- Display: the controller between Garrison's bars and Swatch's Views. Sources.lua and the page say what to show; this
-- hands it to Views.BarStack (the stack of bars, its place and size kept in GarrisonDB.layout) and Views.Chat (the lines
-- in the chat). How any of it looks is the Views'.
--
--   Garrison.createStack()     makes the stack's frame (once, at login: Sources.lua)
--   Garrison.redraw()          shows what there is: the battleground's bars, else the samples, else nothing
--   Garrison.changed()         the layout or a switch changed: place the stack again and draw
--   Garrison.toggleSamples()   shows or hides the sample bars; true when they show now
--   Garrison.shown()           the bars shown now (the list handed to the stack, for the dump)
--   Garrison.reply(text)       a line in the chat, in answer to the user's own command; Garrison.replyLine(text) one under it

local _, Garrison = ...
local Views = Swatch.Views

local chat = Views.Chat{ owner = "Garrison" }
local stack = Views.BarStack{
    owner = "Garrison",
    layout = function() return Garrison.db().layout end, -- (asked each time: a reset makes a new table)
    sample = function() return Garrison.Tracker.sample() end, -- (Atelier's studio shows these)
}
Garrison.stack = stack

local shown = {}

function Garrison.reply(text) chat:Say(text) end
function Garrison.replyLine(text) chat:Line(text) end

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
