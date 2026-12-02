-- Garrison: small status bars for the caps and timers of a battleground (Alterac Valley first). Garrison holds the models
-- and the controllers; every bar, page, button and chat line is drawn by Swatch's Views (Swatch.Views), which draw with
-- Swatch's design tokens only. Garrison makes no frame that shows and holds no colour, size, font or file
-- (brassware/scripts/tests/test_mvc.lua checks that).
--   models       Garrison.lua   this file: the namespace and the saved settings
--                Zones.lua      what is known about each battleground: ids, capture lengths, icon states (pure data)
--                Widgets.lua    the game's UI widgets turned into plain tables (pure: no game calls)
--                Tracker.lua    snapshot of the game in, list of bars out; keeps the objectives' state (pure)
--   controllers  Display.lua    the bars and the chat lines, handed to Views.BarStack and Views.Chat
--                Sources.lua    reads the game into a snapshot, owns the events and the one-second poll
--                Dump.lua       /garrison dump and watch: what the game says in a match, to correct the tables with
--                Settings.lua   the settings page (Views.SettingsPage)
--                Minimap.lua    the minimap button (Views.MinimapButton)
--                Commands.lua   /garrison
-- Every file of the addon receives the same table as its second argument (`local _, Garrison = ...`); it is also the
-- global `Garrison`.

local _, Garrison = ...
_G.Garrison = Garrison

-- Saved in GarrisonDB. `dump` (what /garrison dump wrote) is kept there too but is not a setting. Nothing here says how
-- anything looks: the stack's place, size and width start from Swatch's tokens (the View fills `layout` in), and the
-- minimap button's place from its own.
Garrison.DEFAULTS = {
    schema = 2, -- the shape of the saved settings (MIGRATIONS below)
    enabled = { capture = true, timer = true, score = true }, -- the page's switches, one per kind of bar
    layout = { locked = true, up = false }, -- Views.BarStack's: point, rel, x, y, scale, width, up, locked
    minimap = { hide = false },             -- Views.MinimapButton's: hide, angle
}

Garrison.KINDS = { "capture", "timer", "score" } -- in the page's order

local MIGRATIONS = {}

-- 2 (Garrison 0.4.0): the stack's place and size, which were loose (pos, scale, width, up, locked), are one layout table,
-- the shape Views.BarStack keeps. A value of the wrong type is dropped (the View puts its own in).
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

-- Every setting back to a fresh install's, in place. The nested tables (enabled, layout, minimap) are new tables after
-- this, so anything holding one must ask db() again. What /garrison dump wrote is not a setting and is kept.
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
