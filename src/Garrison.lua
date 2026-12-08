-- Garrison: small status bars for the caps and timers of a battleground (Alterac Valley first). The models are pure
-- logic, the controllers read the game and say what to show, and the views draw it with the game's own art.
--   models       Garrison.lua   this file: the namespace and the saved settings
--                Zones.lua      what is known about each battleground: ids, capture lengths, icon states (pure data)
--                Widgets.lua    the game's UI widgets turned into plain tables (pure: no game calls)
--                Tracker.lua    snapshot of the game in, list of bars out; keeps the objectives and the match clock (pure)
--   views        Style.lua      the words' fonts (Swatch's look)
--                Bars.lua       the stack of bars: the game's cooldown-bar art, the map's icons, a drag handle
--   controllers  Display.lua    the bars handed to the stack, and Garrison's lines in the chat
--                Sources.lua    reads the game into a snapshot, owns the events and the one-second poll
--                Dump.lua       the page's Report and "Record capture times": what the game says in a match
--                Settings.lua   the page in the game's Settings and the line in the Addon Compartment
-- Every file of the addon receives the same table as its second argument (`local _, Garrison = ...`); it is also the
-- global `Garrison`.

local _, Garrison = ...
_G.Garrison = Garrison

-- Saved in GarrisonDB. `dump` (what the page's Report and the recording wrote) is kept there too but is not a setting. The
-- stack's place, size and width start from Bars.lua's defaults (the stack fills `layout` in).
Garrison.DEFAULTS = {
    schema = 3, -- the shape of the saved settings (MIGRATIONS below)
    enabled = { capture = true, timer = true, score = true }, -- the page's switches, one per kind of bar
    layout = { locked = true, up = false }, -- the stack's (Bars.lua): point, rel, x, y, scale, width, up, locked
}

Garrison.KINDS = { "capture", "timer", "score" } -- in the page's order

local MIGRATIONS = {}

-- 2 (Garrison 0.4.0): the stack's place and size, which were loose (pos, scale, width, up, locked), are one layout table,
-- the shape the stack keeps (Bars.lua since 0.7.0). A value of the wrong type is dropped (the stack puts its own in).
MIGRATIONS[2] = function(db)
    local layout = type(db.layout) == "table" and db.layout or {}
    local pos = type(db.pos) == "table" and db.pos or {}
    for _, key in ipairs({ "point", "rel" }) do
        if type(pos[key]) == "string" then layout[key] = pos[key] end
    end
    for _, key in ipairs({ "x", "y" }) do
        if type(pos[key]) == "number" then layout[key] = pos[key] end
    end
    for _, key in ipairs({ "scale", "width" }) do
        if type(db[key]) == "number" then layout[key] = db[key] end
    end
    for _, key in ipairs({ "up", "locked" }) do
        if type(db[key]) == "boolean" then layout[key] = db[key] end
    end
    db.layout = layout
    db.pos, db.scale, db.width, db.up, db.locked = nil, nil, nil, nil, nil
end

-- 3 (Garrison 0.6.0): the minimap button is gone. Its saved place is dropped.
MIGRATIONS[3] = function(db)
    db.minimap = nil
end

-- A value of the wrong type (hand-edited, or corrupt) is put back to the default, as a missing one is.
local function fill(into, from)
    for key, value in pairs(from) do
        if type(value) == "table" then
            if type(into[key]) ~= "table" then into[key] = {} end
            fill(into[key], value)
        elseif type(into[key]) ~= type(value) then
            into[key] = value
        end
    end
end

-- The table that has been through the checks below: db() is called for every row of every redraw, so only a table it has
-- not seen yet is checked (the saved one at load, or a new one made by a reset).
local checked

-- The saved settings, with the migrations they are owed and whatever is missing put in. Valid once the addon has loaded
-- (ADDON_LOADED for "Garrison"). The table is kept in place, so a reference to it stays valid.
function Garrison.db()
    if type(GarrisonDB) == "table" and GarrisonDB == checked then return GarrisonDB end
    GarrisonDB = type(GarrisonDB) == "table" and GarrisonDB or {}
    local stored = type(GarrisonDB.schema) == "number" and GarrisonDB.schema or 1
    for version = stored + 1, Garrison.DEFAULTS.schema do
        if MIGRATIONS[version] then MIGRATIONS[version](GarrisonDB) end
    end
    if stored < Garrison.DEFAULTS.schema then GarrisonDB.schema = Garrison.DEFAULTS.schema end -- (a newer one is left as it is)
    fill(GarrisonDB, Garrison.DEFAULTS)
    checked = GarrisonDB
    return GarrisonDB
end

-- Every setting back to a fresh install's, in place. The nested tables (enabled, layout) are new tables after
-- this, so anything holding one must ask db() again. What the report and the recording wrote is not a setting and is kept.
function Garrison.resetSettings()
    local db = Garrison.db()
    local dump = db.dump
    for key in pairs(db) do db[key] = nil end
    checked = nil
    db = Garrison.db()
    db.dump = dump
    return db
end

-- Is this a value the client will not let us read: a secret scalar, or a table we may not look inside?
function Garrison.secret(value)
    if issecretvalue and issecretvalue(value) then return true end
    if type(value) == "table" then
        if issecrettable and issecrettable(value) then return true end
        if canaccesstable and not canaccesstable(value) then return true end
    end
    return false
end

-- A value that may be secret (a match's restrictions): nil when it is, so it counts as not read.
function Garrison.readable(value)
    if Garrison.secret(value) then return nil end
    return value
end
