-- Garrison: small status bars for the caps and timers of a battleground (Alterac Valley first).
--   Garrison.lua   this file: the namespace, the saved settings, the names of the media it asks Swatch for
--   Zones.lua      what is known about each battleground: ids, capture lengths, icon states (pure data: no game calls)
--   Widgets.lua    the game's UI widgets turned into plain tables (pure: no game calls)
--   Tracker.lua    snapshot of the game in, list of bars out; keeps the objectives' state (pure: tools/test_tracker.lua)
--   Sources.lua    reads the game into a snapshot, owns the events and the one-second poll
--   Bars.lua       draws the bars in one movable frame
--   Dump.lua       /garrison dump and watch: what the game says in a match, to correct the tables with
--   Page.lua, Minimap.lua   the settings page and the minimap button (copies of Toaster's kit: see their headers)
-- Every file of the addon receives the same table as its second argument (`local _, Garrison = ...`); it is also the
-- global `Garrison`.

local _, Garrison = ...
_G.Garrison = Garrison

-- The media the bars ask Swatch for, { LibSharedMedia type, name }. One table, so brassware/scripts/tests/test_media.lua
-- can check each is registered and nothing else spells these names. Swatch is optional: every kind has a plain Blizzard
-- stand-in (Bars.lua).
Garrison.MEDIA = {
    fill = { "statusbar", "Swatch Satin" },    -- greyscale: tinted per side
    face = { "background", "Swatch Inset" },   -- the dark trough behind the fill
    border = { "border", "Swatch Bevel" },     -- a backdrop edge, drawn at edgeSize 8
    gloss = { "swatchsheen", "Swatch Sheen" }, -- light and shade over the fill
    spark = { "swatchglint", "Swatch Glint" }, -- the glow on the fill's leading edge
    font = { "font", "Fira Sans Bold" },
}

-- Saved in GarrisonDB. `dump` (what /garrison dump wrote) is kept there too but is not a setting.
Garrison.DEFAULTS = {
    schema = 1, -- the shape of the saved settings (MIGRATIONS below)
    enabled = { capture = true, timer = true, score = true }, -- the page's switches, one per kind of bar
    locked = true,                                       -- false: the bars can be dragged (and sample bars show)
    scale = 1,
    width = 240,                                         -- pixels, before the scale
    up = false,                                          -- false: new bars stack downwards from the anchor, true: upwards
    pos = { point = "TOP", x = 0, y = -190 },            -- where the stack's anchor sits, from UIParent's same point
    minimap = { hide = false, angle = 20 }, -- (Toaster's button sits at 200, Atelier's at 245, Tally's at 290, Automaton's at 320, Tether's at 350)
}

Garrison.KINDS = { "capture", "timer", "score" } -- in the page's order

-- Our own texture (not Swatch's): the diagonal stripes of a capture whose time is only an upper limit (src/Media; the
-- client learns of a new file only at a restart, and the bars then show a plain dim fill under it)
Garrison.STRIPES = "Interface\\AddOns\\Garrison\\Media\\Stripes"

local MIGRATIONS = {}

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

-- Every setting back to a fresh install's, in place. The nested tables (enabled, pos, minimap) are new tables after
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

-- One of the media above as a path, or nil if Swatch has not registered it (it registers only the files the client
-- knows, and the client learns of new files only at a restart): the bars then use a plain Blizzard one.
function Garrison.media(kind)
    local want = Garrison.MEDIA[kind]
    local lsm = LibStub and LibStub("LibSharedMedia-3.0", true)
    return want and lsm and lsm:Fetch(want[1], want[2], true) or nil
end

-- One line in the chat, in answer to the user's own command.
function Garrison.reply(text)
    print("|cff55ff55Garrison|r " .. text)
end
