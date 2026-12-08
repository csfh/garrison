-- Garrison's page in the game's Settings and its line in the Addon Compartment (Settings.lua), and the toc that names
-- them, against the stub game of world.lua. The whole-addon story (the page's controls driving the bars, the report and
-- the recording in a match) is in test_load.lua. Run: lua5.1 tools/test_settings.lua
local here = (arg and arg[0] or ""):match("^(.*)/[^/]*$") or "."
local src = here .. "/../src/"
local W = dofile(here .. "/world.lua")
local pass, fail = 0, 0
local function check(ok, what) if ok then pass = pass + 1 else fail = fail + 1; print("FAIL: " .. what) end end
local function is(got, want, what) check(got == want, what .. " (got " .. tostring(got) .. ", want " .. tostring(want) .. ")") end

--------------------------------------------------------------------------------
-- The toc
--------------------------------------------------------------------------------
do
    local meta, files = {}, {}
    for line in io.lines(src .. "Garrison.toc") do
        local key, value = line:match("^## ([%w%-]+):%s*(.-)%s*$")
        if key then meta[key] = value elseif line:match("%.lua$") then files[#files + 1] = line end
    end
    is(meta.Version, "0.7.0", "version 0.7.0")
    is(meta.Dependencies, "Swatch", "it needs Swatch (the fonts), and nothing else")
    check(meta.Group == nil and meta.OptionalDeps == nil, "no group, no optional dependencies")
    is(meta.IconTexture, "Interface\\AddOns\\Garrison\\Media\\Garrison", "the icon stays")
    is(meta.AddonCompartmentFunc, "Garrison_OnAddonCompartmentClick", "the compartment's click")
    is(meta.AddonCompartmentFuncOnEnter, "Garrison_OnAddonCompartmentEnter", "its hover")
    is(meta.AddonCompartmentFuncOnLeave, "Garrison_OnAddonCompartmentLeave", "its leave")
    is(meta.SavedVariables, "GarrisonDB", "the same saved variable")
    check(not meta.Notes:find("/", 1, true), "the notes name no command")
    is(files[#files], "Settings.lua", "the page is built last, once everything it reaches is loaded")
end

--------------------------------------------------------------------------------
-- Building the page reads no saved setting (the compartment can be clicked before anything else)
--------------------------------------------------------------------------------
do
    local world = W.boot({}, src)
    -- a saved table that must not be looked at: indexing it fails
    world.env.GarrisonDB = setmetatable({}, { __index = function(_, k) error("GarrisonDB." .. tostring(k) .. " was read", 2) end })
    local ok, err = pcall(world.compartment.click, "LeftButton")
    check(ok, "a click before the login builds the page and opens it (" .. tostring(err) .. ")")
    is(#world.settings.categories, 1, "one page")
    is(world.settings.opened[1], world.settings.categories[1].id, "opened by its id, a number")
    world.env.GarrisonDB = nil
    world.boot()
    is(#world.settings.categories, 1, "the login does not add it twice")
    world.compartment.click("LeftButton")
    is(#world.settings.categories, 1, "nor does a second click")
end

-- the settings: one variable each, Garrison's, with a default of the right type (the game errors on a wrong one)
do
    local world = W.boot({}, src)
    world.boot()
    local seen = {}
    for _, s in ipairs(world.settings.settings) do
        check(s.variable:find("^Garrison_") ~= nil, s.variable .. ": Garrison's")
        check(not seen[s.variable], s.variable .. ": once")
        seen[s.variable] = true
        is(type(s:GetValue()), s.kind, s.name .. ": reads a " .. s.kind)
        is(s:GetValue(), s.default, s.name .. ": a fresh install's value is its default")
    end
    is(#world.settings.settings, 8, "eight settings: three kinds, move, up, size, width, record")
end

--------------------------------------------------------------------------------
-- No Settings API: nothing is built, and the click says nothing
--------------------------------------------------------------------------------
do
    local world = W.boot({}, src)
    world.env.Settings = nil
    world.boot()
    check(pcall(world.compartment.click, "LeftButton"), "a click without the game's Settings does not fail")
    is(#world.printed, 0, "and says nothing")
end

--------------------------------------------------------------------------------
-- The compartment line
--------------------------------------------------------------------------------
do
    local world = W.boot({}, src)
    world.boot()
    local line = {}
    world.compartment.enter(line)
    local t = world.tooltip
    check(t.shown and t.owner == line, "hovering: a tooltip at the line")
    is(t.title, "Garrison", "its title")
    local notes
    for l in io.lines(src .. "Garrison.toc") do notes = notes or l:match("^## Notes: (.*)$") end
    is(t.lines[1], notes, "then its notes, word for word")
    is(t.lines[3], "Click: settings", "then the left click")
    is(t.lines[4], "Right-click: sample bars", "and the right click")
    world.compartment.leave(line)
    is(t.shown, false, "leaving hides it")
    -- the right click: the samples, with a line in the chat; the left: the page
    world.compartment.click("RightButton")
    check(world.garrison.sampling and #world.rows() >= 5, "a right-click shows the samples")
    check(world.printed[#world.printed]:find("^|cff55ff55Garrison|r showing sample bars") ~= nil, "and says so, with Garrison's name")
    world.compartment.click("RightButton")
    check(not world.garrison.sampling and #world.rows() == 0, "again: hidden")
    check(world.printed[#world.printed]:find("sample bars hidden", 1, true) ~= nil, "and says so")
    is(#world.settings.opened, 0, "the right click opens nothing")
    world.compartment.click("LeftButton")
    is(world.settings.opened[1], world.settings.categories[1].id, "the left click opens the page")
end

--------------------------------------------------------------------------------
-- The capture times: Report, Record, Clear
--------------------------------------------------------------------------------
do
    local world = W.boot({}, src)
    world.boot()
    local record = world.control("Record capture times")
    is(record.kind, "checkboxButton", "the recording: a switch with a button beside it")
    is(record.item.buttonText, "Report", "the button: Report")
    is(record.item.requiresSet, false, "which works with the switch off")
    record.onClick()
    local db = world.env.GarrisonDB
    check(db.dump and db.dump.lines and #db.dump.lines > 0, "Report writes the report into GarrisonDB.dump.lines")
    record.set(true)
    check(world.garrison.Sources.isWatching(), "the switch starts the recording")
    local said = #world.printed
    world.garrison.Dump.setWatch(true)
    is(#world.printed, said, "set to what it is, nothing happens (the log is not started over)")
    record.set(false)
    check(not world.garrison.Sources.isWatching(), "and stops it")
    local clear = world.control("Clear the record")
    is(clear.item.buttonText, "Clear", "the clear button")
    clear.onClick()
    is(world.env.GarrisonDB.dump, nil, "empties GarrisonDB.dump")
    check(world.printed[#world.printed]:find("cleared", 1, true) ~= nil, "and says so")
end

-- the position: Move the bars is the saved lock, the other way round; Reset position moves it and nothing else
do
    local world = W.boot({}, src)
    world.env.GarrisonDB = { schema = 3, layout = { point = "LEFT", rel = "LEFT", x = 30, y = 40, scale = 1.5, width = 200, up = true, locked = false } }
    world.boot()
    local move = world.control("Move the bars")
    is(move.get(), true, "a saved unlocked layout: Move the bars is on")
    move.set(false)
    is(world.env.GarrisonDB.layout.locked, true, "off: locked, saved")
    world.control("Reset position").onClick()
    local L = world.env.GarrisonDB.layout
    check(L.point == "TOP" and L.x == 0 and math.abs(L.y - (-190 / 1.5)) < 1e-9, "Reset position: the top, 190 down on the screen")
    check(L.scale == 1.5 and L.width == 200 and L.up == true and L.locked == true, "the size, width, direction and lock stay")
end

-- Defaults, the game's way: every control to its default first, then the event; everything back, the record kept
do
    local world = W.boot({}, src)
    world.boot()
    local db = world.env.GarrisonDB
    db.layout.x, db.layout.y = 300, -400
    world.control("Size").set(1.5)
    world.control("Move the bars").set(true)
    world.control("Record capture times").set(true)
    db.enabled.score = false
    db.dump = db.dump or {}
    db.dump.captures = { "kept" }
    world.pressDefaults()
    db = world.env.GarrisonDB
    local L = db.layout
    check(L.point == "TOP" and L.x == 0 and L.y == -190 and L.scale == 1 and L.width == 240 and L.up == false and L.locked == true,
        "the layout is a fresh install's")
    is(db.enabled.score, true, "the switches too")
    is(db.dump.captures[1], "kept", "the record is kept")
    check(not world.garrison.Sources.isWatching(), "the recording is off")
    for _, s in ipairs(world.settings.settings) do
        is(s:GetValue(), s.default, s.name .. ": reads its default again")
        check(s.notified >= 1, s.name .. ": the page is told to read it again")
    end
end

-- the fonts without Swatch or CreateFont (a file loaded alone): no fonts, and the bars still draw
do
    local env = setmetatable({}, { __index = _G })
    env._G = env
    local G = {}
    local chunk = assert(loadfile(src .. "Style.lua"))
    setfenv(chunk, env)
    check(pcall(chunk, "Garrison", G), "Style.lua loads without CreateFont")
    check(G.FONTS and G.FONTS.bar == nil, "and makes no fonts")
    is(G.swatchFont(nil), false, "no font: not Swatch's")
end

print(pass .. " passed, " .. fail .. " failed")
os.exit(fail == 0 and 0 or 1)
