-- The whole addon against the stub game: login, a battleground from the loading screen to the leaving, the bars, the
-- page, the commands, the dump. Run: lua5.1 tools/test_load.lua
local here = (arg and arg[0] or ""):match("^(.*)/[^/]*$") or "."
local src = here .. "/../src/"
local W = dofile(here .. "/world.lua")
local pass, fail = 0, 0
local function check(ok, what) if ok then pass = pass + 1 else fail = fail + 1; print("FAIL: " .. what) end end
local function is(got, want, what) check(got == want, what .. " (got " .. tostring(got) .. ", want " .. tostring(want) .. ")") end

local AV_MAP = 1459

-- the points Garrison has read (the tracker's, in its order), one of them by name, and a capture row whose start was not
-- seen (an upper limit, or "?" once there is none)
local function points(world) local t = world.garrison.Sources.tracker(); return t and t.order or {} end
local function point(world, name) local t = world.garrison.Sources.tracker(); return t and t.objects[name] end
local function unsure(r) return r ~= nil and (r.bar.bound or r.bar.indeterminate) and true or false end
local function poi(id, name, texture, extra)
    local p = { id = id, name = name, textureIndex = texture }
    for k, v in pairs(extra or {}) do p[k] = v end
    return p
end
local function inAV(config)
    config = config or {}
    config.instanceID, config.isBattleground, config.parent = 30, true, config.parent or {}
    if config.map == nil and not config.noMap then config.map = AV_MAP end
    config.pois = config.pois or { [AV_MAP] = {} }
    config.matchState = config.matchState or 3
    -- the match clock runs, in whole seconds: 100 s in at the stub's start (1000), unless a test sets its own duration
    if config.matchDuration == nil and config.matchStartedAt == nil then config.matchStartedAt = 900 end
    config.secret, config.secretString = -987654.321, "<<secret>>" -- what the stub treats as secret
    return config
end

-- the toc lists files that exist, and the test knows how many
do
    local world = W.boot({}, src)
    is(#world.files, 10, "the toc lists 10 files")
    for _, f in ipairs(world.files) do
        local h = io.open(src .. f, "r"); check(h ~= nil, f .. " exists"); if h then h:close() end
    end
end

-- login outside a battleground: nothing shows, nothing runs
do
    local world = W.boot({}, src)
    world.boot()
    local g = world.garrison
    check(GarrisonDB == nil, "(the stub's global table is the env's)")
    check(world.env.GarrisonDB ~= nil, "saved settings were created")
    is(world.env.GarrisonDB.schema, 1, "schema 1")
    check(world.env.GarrisonDB.enabled.capture == true, "defaults filled")
    is(#world.rows(), 0, "no bars outside a battleground")
    check(world.driver.shown == false, "the poll is not running")
    check(world.env.SlashCmdList.GARRISON ~= nil and world.env.SLASH_GARRISON1 == "/garrison", "slash command registered")
    check(world.game.category ~= nil, "settings page registered")
    check(g.Bars.frame() ~= nil, "frame made")
    check(g.Bars.frame().mouse == false, "locked: the frame does not take the mouse")
    is(#world.printed, 0, "silent")
end

-- /garrison sample and unlock
do
    local world = W.boot({}, src)
    world.boot()
    local slash = world.env.SlashCmdList.GARRISON
    slash("sample")
    check(#world.rows() >= 5, "sample bars shown")
    check(world.garrison.Bars.frame().mouse == false, "samples alone leave the frame locked")
    slash("sample")
    is(#world.rows(), 0, "sample bars hidden again")
    slash("unlock")
    check(#world.rows() >= 5, "unlocked: samples show")
    check(world.garrison.Bars.frame().mouse == true, "and the frame takes the mouse to be dragged")
    -- dragging saves the position
    local frame = world.garrison.Bars.frame()
    frame.savedPoint = { "TOPLEFT", nil, "TOPLEFT", 50, -60 }
    frame.scripts.OnDragStop(frame)
    local pos = world.env.GarrisonDB.pos
    is(pos.point, "TOPLEFT", "dragged point saved"); is(pos.x, 50, "x"); is(pos.y, -60, "y")
    slash("lock")
    local last = W.last(frame, "SetPoint")
    is(last[1], "TOPLEFT", "applied the saved point"); is(last[3], "TOPLEFT", "relative to the same point"); is(last[4], 50, "x applied")
    is(#world.rows(), 0, "locked again: no samples")
    slash("reset")
    is(world.env.GarrisonDB.pos.point, "TOP", "reset puts the position back")
    slash("bogus"); check(world.printed[#world.printed]:find("/garrison"), "help line")
end

-- a battleground: first sight of an assault in progress, then a change, then the end of it
do
    local game = inAV({ pois = { [AV_MAP] = {
        poi(11, "Stonehearth Graveyard", 4),                  -- already being assaulted by the Alliance when we arrive
        poi(12, "Iceblood Tower", 8),
        poi(13, "Irondeep Mine", 2),
    } } })
    local world = W.boot(game, src)
    world.boot()
    check(world.driver.shown == true, "in a battleground the poll runs")
    local r = world.find("poi:Stonehearth Graveyard")
    check(r ~= nil, "the assault in progress has a bar")
    is(r and r.text, "\226\137\164 5:01", "with no time: it was under way when we came, so at most its length from now")
    check(r and r.bar.bound, "an upper limit")
    is(#points(world), 3, "and every point is read")
    check(world.find("npcbuff") ~= nil, "the NPC buff counts from the match's duration")
    is(world.find("npcbuff").label, "NPC buff in 18:20", "1200 - 100 = 18:20")
    is(world.find("npcbuff").text, "4 stacks", "an Alliance player, no tower down")

    world.tick(5)
    -- the Horde starts taking the tower: seen as a change between two readings
    game.pois[AV_MAP][2].textureIndex = 12
    world.fire("AREA_POIS_UPDATED")
    world.tick(1.5) -- the poll reads once the dirty flag is up, on the next tick
    r = world.find("poi:Iceblood Tower")
    check(r ~= nil, "the tower has a bar after it changed")
    check(r and not unsure(r), "a timed one")
    is(r and r.row.fill.value ~= nil, true, "its fill has a value")
    local before = r and r.text
    world.tick(60)
    r = world.find("poi:Iceblood Tower")
    check(r and r.text ~= before, "it counts down (" .. tostring(before) .. " -> " .. tostring(r and r.text) .. ")")
    local c = r.row.fill.barColor
    check(c and c[1] > 0.8, "Horde red")

    -- the game gives the seconds left: believed
    game.pois[AV_MAP][1].secondsLeft = 100
    game.pois[AV_MAP][1].timed = true
    world.fire("AREA_POIS_UPDATED")
    world.tick(1.5)
    r = world.find("poi:Stonehearth Graveyard")
    check(r and not unsure(r), "seconds left from the game make the unknown start known")

    -- the tower settles
    game.pois[AV_MAP][2].textureIndex = 8
    world.fire("AREA_POIS_UPDATED")
    world.tick(1.5)
    check(world.find("poi:Iceblood Tower") == nil, "no bar once it settles")

    -- a widget: score
    game.widgets = { { id = 7, set = "TopCenter", typeName = "DoubleStatusBar",
        info = { leftBarValue = 400, leftBarMax = 500, rightBarValue = 250, rightBarMax = 500, shownState = 1, orderIndex = 1 } } }
    world.fire("UPDATE_UI_WIDGET", { widgetID = 7 })
    world.tick(1.5)
    r = world.find("widget:7")
    check(r ~= nil, "the score widget has a bar")
    is(r and r.text, "400  250", "its numbers")
    check(r.row.fill.shown and r.row.right.shown, "two fills")
    is(r.row.fill.value, 0.8, "left fill 400/500"); is(r.row.right.value, 0.5, "right fill 250/500")
    check(W.count(r.row.right, "SetReverseFill") == 1, "the right fill grows leftwards")

    -- an unknown widget type is skipped quietly; a hidden one too
    game.widgets[#game.widgets + 1] = { id = 8, typeName = "Mystery", info = { text = "x" } }
    game.widgets[#game.widgets + 1] = { id = 9, typeName = "StatusBar", info = { barMin = 0, barMax = 10, barValue = 5, shownState = 0 } }
    world.fire("UPDATE_UI_WIDGET")
    world.tick(1.5)
    check(world.find("widget:8") == nil and world.find("widget:9") == nil, "unknown and hidden widgets draw nothing")
    is(#world.printed, 0, "and say nothing")
    check(world.env.GarrisonDB.dump and world.env.GarrisonDB.dump.unread and world.env.GarrisonDB.dump.unread.Mystery,
        "but a type with no reader is noted once in the dump")

    -- the gate countdown
    world.fire("START_TIMER", 0, 30, 120)
    world.tick(0.5)
    r = world.find("gate")
    check(r ~= nil, "the gate countdown shows"); is(r and r.text, "0:30", "30 s")
    world.tick(10)
    is(world.find("gate").text, "0:20", "and runs")
    world.fire("STOP_TIMER_OF_TYPE", 0)
    world.tick(0.5)
    check(world.find("gate") == nil, "stopped")
    world.fire("START_TIMER", 2, 30, 120)
    world.tick(0.5)
    check(world.find("gate") == nil, "another timer type is not the gate (1 is the challenge-mode countdown)")
    world.fire("START_TIMER", 1, 30, 120)
    world.tick(0.5)
    check(world.find("gate") == nil, "nor is the challenge-mode countdown")

    -- leaving: everything goes and the poll stops
    game.instanceID, game.isBattleground, game.map = 1, false, nil
    world.fire("PLAYER_ENTERING_WORLD")
    is(#world.rows(), 0, "left the battleground: no bars")
    check(world.driver.shown == false, "the poll stopped")
    -- and coming back is a fresh start (the seeding rule again)
    game.instanceID, game.isBattleground, game.map = 30, true, AV_MAP
    game.pois[AV_MAP][2].textureIndex = 12
    world.fire("PLAYER_ENTERING_WORLD")
    r = world.find("poi:Iceblood Tower")
    check(r and unsure(r), "re-entering with an assault under way: unknown again, not a full-length bar")
end

-- the map not known yet (a battleground whose maps Zones.lua does not know, 4000): no seeding until it is
do
    local game = inAV({ noMap = true, pois = { [4000] = { poi(11, "Stonehearth Graveyard", 8) } } })
    local world = W.boot(game, src)
    world.boot()
    check(#points(world) == 0, "no map: no POIs trusted")
    game.map = 4000
    world.tick(1.5)
    check(#points(world) > 0, "the map arrives: the POIs show without a new event")
    world.tick(3) -- (past the settle window)
    game.pois[4000][1].textureIndex = 4
    world.fire("AREA_POIS_UPDATED")
    world.tick(1.5)
    local r = world.find("poi:Stonehearth Graveyard")
    check(r and not unsure(r), "the first reading with a map was the seed: a later change is timed")
end

-- a mine's own map: the POIs stay on the first map that had any
do
    local game = inAV({ map = AV_MAP, pois = { [AV_MAP] = { poi(11, "Stonehearth Graveyard", 8) }, [2000] = {} } })
    game.parent[2000] = AV_MAP
    local world = W.boot(game, src)
    world.boot()
    game.map = 2000 -- the player walks into a mine whose map has no POIs
    world.fire("ZONE_CHANGED_NEW_AREA")
    world.tick(1.5)
    check(#points(world) > 0, "inside a sub-map the home map's POIs are still read")
    game.map = nil; game.pois[2000] = nil
    game.parent = {}
    world.tick(1.5)
    check(#points(world) > 0, "and when the player's map is unknown for a moment")
end

-- a sub-map with POIs of its own, found by walking up from the player's map (on a map Zones.lua does not know)
do
    local game = inAV({ map = 2000, pois = { [4000] = { poi(11, "Stonehearth Graveyard", 8) }, [2000] = {} } })
    game.parent[2000] = 4000
    local world = W.boot(game, src)
    world.boot()
    check(#points(world) > 0, "starting inside a sub-map: the parent's POIs are found")
    is(world.garrison.Sources.homeMapNow(), 4000, "the parent's map is the one read")
end

-- the battleground's known maps (Zones.lua) come first
do
    -- the player's map not told yet: AV's known map is read anyway
    local game = inAV({ noMap = true, pois = { [AV_MAP] = { poi(11, "Stonehearth Graveyard", 8) } } })
    local world = W.boot(game, src)
    world.boot()
    check(#points(world) > 0, "no player map: AV's known map is read")
    local map, why = world.garrison.Sources.homeMapNow()
    is(map, AV_MAP, "the known map"); check(type(why) == "string" and why:find("known", 1, true), "and the dump is told why")
    -- a stale map from before the loading screen, with points of its own, loses to the known map
    game = inAV({ map = 77, pois = { [AV_MAP] = { poi(11, "Stonehearth Graveyard", 8) }, [77] = { poi(90, "Elsewhere", 8) } } })
    world = W.boot(game, src)
    world.boot()
    is(world.garrison.Sources.homeMapNow(), AV_MAP, "a stale map with points loses to the known map")
    is(points(world)[1], "Stonehearth Graveyard", "the battleground's points are read")
end

-- secrets: dropped, noted once, nothing compared
do
    local game = inAV({ pois = { [AV_MAP] = { poi(11, "x", 8), poi(12, "Iceblood Tower", 8) } } })
    game.pois[AV_MAP][1].name = game.secretString
    game.pois[AV_MAP][2].textureIndex = game.secret
    game.widgets = { { id = 7, typeName = "StatusBar", info = { barMin = 0, barMax = 100, barValue = game.secret, text = game.secretString } } }
    local world = W.boot(game, src)
    world.boot()
    world.tick(1.5)
    check(world.find("note") ~= nil, "something secret: one note")
    check(world.find("widget:7") == nil, "a secret value makes no bar")
    is(#world.printed, 0, "and no error")
    game.pois[AV_MAP][1].name = "x"; game.pois[AV_MAP][2].textureIndex = 8
    game.widgets = {}
    world.fire("AREA_POIS_UPDATED")
    world.tick(1.5)
    check(world.find("note") == nil, "the note goes when nothing is secret any more")
end

-- missing APIs lose that source and nothing else
do
    local world = W.boot(inAV({ noWidgets = true, noPois = true }), src)
    world.boot()
    world.tick(2)
    is(#world.printed, 0, "no widget and no POI API: no error")
    check(world.find("npcbuff") ~= nil, "the match clock still works")
end

-- the switches
do
    local game = inAV({ pois = { [AV_MAP] = { poi(11, "Stonehearth Graveyard", 8) } } })
    local world = W.boot(game, src)
    world.boot()
    world.tick(3)
    game.pois[AV_MAP][1].textureIndex = 4
    world.fire("AREA_POIS_UPDATED")
    check(world.find("poi:Stonehearth Graveyard") ~= nil and world.find("npcbuff") ~= nil, "everything on")
    world.env.GarrisonDB.enabled.capture = false
    world.env.GarrisonDB.enabled.timer = false
    world.tick(1.5)
    check(world.find("poi:Stonehearth Graveyard") == nil and world.find("npcbuff") == nil, "the switches (kept by reference) take effect")
end

-- the stack grows up or down
do
    local game = inAV({ pois = { [AV_MAP] = { poi(11, "Stonehearth Graveyard", 8) } } })
    local world = W.boot(game, src)
    world.boot()
    local rows = world.garrison.Bars.rows()
    local first = W.last(rows[1].frame, "SetPoint")
    is(first[1], "TOPLEFT", "down: the row hangs from the handle's bottom"); is(first[3], "BOTTOMLEFT", "relative to its bottom-left")
    check(first[5] < 0, "below it")
    world.env.GarrisonDB.up = true
    world.garrison.Bars.applyLayout()
    first = W.last(rows[1].frame, "SetPoint")
    is(first[1], "BOTTOMLEFT", "up: the row stands on the handle"); is(first[3], "TOPLEFT", "its top"); check(first[5] > 0, "above it")
    world.env.GarrisonDB.scale = 1.5; world.env.GarrisonDB.width = 300
    world.garrison.Bars.applyLayout()
    is(world.garrison.Bars.frame().scale, 1.5, "scale"); is(world.garrison.Bars.frame().width, 300, "width")
end

-- a capture row: the map icon, the holder's mark, a solid fill for a known time, stripes for a limit; headers and the
-- buff line have no frame; nothing takes the mouse
do
    local game = inAV({ pois = { [AV_MAP] = { poi(11, "Stonehearth Graveyard", 15), poi(12, "Iceblood Tower", 12) } } })
    local world = W.boot(game, src)
    world.boot()
    world.tick(3)
    game.pois[AV_MAP][1].textureIndex = 14 -- the Horde takes our graveyard (seen to start)
    world.fire("AREA_POIS_UPDATED")
    local gy, tower = world.find("poi:Stonehearth Graveyard"), world.find("poi:Iceblood Tower")
    check(gy and tower, "both captures drawn")
    local icon = gy.row.icon
    check(icon.shown, "the map icon shows")
    local tc = W.last(icon, "SetTexCoord")
    check(tc and math.abs(tc[1] - 0.014) < 1e-9 and math.abs(tc[2] - 0.015) < 1e-9, "the crop of icon 14 on the game's icon sheet")
    is(W.last(icon, "SetTexture")[1], "Interface/Minimap/POIIcons", "the game's own icon sheet")
    check(gy.row.holder.shown, "the holder's mark shows (we saw the Alliance hold it)")
    local mark = W.last(gy.row.holder, "SetColorTexture")
    check(mark and mark[3] > 0.9, "in the Alliance's blue")
    check(not tower.row.holder.shown, "a point first seen being captured: no holder's mark")
    check(not gy.row.hatch.shown and gy.row.fill.shown, "a known time: a solid fill, no stripes")
    check(tower.row.hatch.shown, "a limit: stripes")
    is(W.last(tower.row.hatch, "SetTexture")[1], world.garrison.STRIPES, "our own stripes texture")
    local strong = W.last(gy.row.fill, "SetStatusBarColor")
    check(strong[4] and strong[4] > 0.7, "the enemy taking ours: at full strength")
    local losing = world.find("head:losing")
    check(losing and losing.row.words and losing.row.icon == nil, "a header is a row of words: no icon")
    is(losing and W.count(losing.row.frame, "SetBackdrop"), 0, "and no frame (none for a look to restyle)")
    local buff = world.find("npcbuff")
    check(buff.row.words and W.count(buff.row.frame, "SetBackdrop") == 0, "the buff line has no frame either")
    -- the stripes texture could not be loaded (before a restart): the dim fill alone
    W.failing = { [world.garrison.STRIPES] = true }
    local fresh = W.boot(inAV({ pois = { [AV_MAP] = { poi(12, "Iceblood Tower", 12) } } }), src)
    fresh.boot()
    W.failing = nil
    local t2 = fresh.find("poi:Iceblood Tower")
    check(t2 and not t2.row.hatch.shown and t2.row.fill.shown, "no stripes texture: no stripes, the dim fill shows")
    for _, r in ipairs(world.rows()) do
        if r.row.frame.mouse then check(false, r.key .. " takes the mouse") end
    end
    -- the game's own font may not have the "at most" sign: without Swatch's font it is "<"
    local plain = W.boot(inAV({ noMedia = true, pois = { [AV_MAP] = { poi(12, "Iceblood Tower", 12) } } }), src)
    plain.boot()
    is(plain.find("poi:Iceblood Tower").text, "< 5:01", "no Swatch font: < instead of the sign")
    check(tower.text:find("^\226\137\164 ") ~= nil, "with it: the sign (" .. tostring(tower.text) .. ")")
end

-- the page
do
    local world = W.boot({}, src)
    world.boot()
    local db = world.env.GarrisonDB
    local panel
    for _, f in ipairs(world.frames) do if f.name == "GarrisonSettingsPanel" then panel = f end end
    check(panel ~= nil, "panel made")
    panel.scripts.OnShow(panel)
    local checks = {}
    for _, f in ipairs(world.frames) do if f.kind == "CheckButton" then checks[#checks + 1] = f end end
    check(#checks >= 6, "checks: 3 kinds, lock, up, minimap")
    checks[1].checked = false; checks[1].scripts.OnClick(checks[1])
    is(db.enabled.capture, false, "first check switches capture off")
    checks[4].checked = false; checks[4].scripts.OnClick(checks[4])
    is(db.locked, false, "lock check")
    check(#world.rows() >= 5, "unlocking from the page shows samples")
    checks[5].checked = true; checks[5].scripts.OnClick(checks[5])
    is(db.up, true, "up check")
    panel.OnDefault()
    is(db.enabled.capture, true, "OnDefault resets"); is(db.locked, true, "locked again"); is(db.up, false, "down again")
    local button
    for _, f in ipairs(world.frames) do if f.kind == "Button" and f.text == "Show sample bars" then button = f end end
    check(button ~= nil, "the sample button")
    button.scripts.OnClick(button)
    check(#world.rows() >= 5, "the button shows samples")
    button.scripts.OnClick(button)
    is(#world.rows(), 0, "and hides them")
    world.garrison.openSettings()
    is(world.opened[1], 42, "openSettings opens the category")
end

-- saved settings: wrong types are repaired, a newer schema is left alone
do
    local world = W.boot({}, src)
    world.env.GarrisonDB = { schema = 7, scale = "big", enabled = { capture = "yes" }, pos = 5, foo = "kept" }
    world.fire("ADDON_LOADED", "Garrison")
    local db = world.env.GarrisonDB
    is(db.scale, 1, "a wrong type goes back to the default"); is(db.enabled.capture, true, "nested too")
    is(db.pos.point, "TOP", "a table put where a value was"); is(db.schema, 7, "a newer schema is not lowered"); is(db.foo, "kept", "unknown keys stay")
end

-- another addon's ADDON_LOADED is none of ours
do
    local world = W.boot({}, src)
    world.fire("ADDON_LOADED", "SomethingElse")
    check(world.env.GarrisonDB == nil, "other addons' loads are ignored")
    world.fire("PLAYER_LOGIN"); world.fire("PLAYER_ENTERING_WORLD")
    is(#world.printed, 0, "events before our own load do nothing and say nothing")
end

-- the minimap: Brassware takes the button when it is there
do
    local registered
    local brassware = { Register = function(id, spec) registered = { id = id, spec = spec }; return true end, SetShown = function() end }
    local world = W.boot({ brassware = brassware }, src)
    world.boot()
    check(registered and registered.id == "Garrison" and registered.spec.title == "Garrison", "registered with Brassware")
    check(registered.spec.icon == "Interface\\AddOns\\Garrison\\Media\\Garrison", "with the icon path")
    registered.spec.onClick()
    is(world.opened[1], 42, "its click opens the page")
    local world2 = W.boot({}, src)
    world2.boot()
    local rim
    for _, f in ipairs(world2.frames) do if f.name == "GarrisonMinimapButton" then rim = f end end
    check(rim ~= nil, "without Brassware the rim button is made")
end

-- the dump
do
    local game = inAV({ pois = { [AV_MAP] = { poi(11, "Stonehearth Graveyard", 4, { secondsLeft = 77, timed = true }), poi(12, "Odd", 555, { atlasName = "poi-horde" }) } } })
    game.widgets = { { id = 7, typeName = "DoubleStatusBar", info = { leftBarValue = 1, rightBarValue = 2, shownState = 1 } },
        { id = 8, typeName = "Mystery", info = { text = "?" } } }
    local world = W.boot(game, src)
    world.boot()
    world.tick(1.5)
    world.env.SlashCmdList.GARRISON("dump")
    local d = world.env.GarrisonDB.dump
    check(d and d.lines and #d.lines > 8, "the dump is saved")
    local text = table.concat(d.lines, "\n")
    check(text:find("instanceID=30", 1, true), "it says the instance id")
    check(text:find("map chain", 1, true) and text:find(tostring(AV_MAP), 1, true), "and the map")
    check(text:find("Stonehearth Graveyard", 1, true) and text:find("secondsLeft=77", 1, true), "the POIs with their seconds left")
    check(text:find("alliance, assault, graveyard", 1, true), "and how we classify them")
    check(text:find("NO: no reader for this type", 1, true), "an unread widget type is flagged")
    check(text:find("bar poi:Stonehearth Graveyard", 1, true), "the bars drawn")
    game.pois[AV_MAP][1].name = game.secretString
    world.env.SlashCmdList.GARRISON("dump")
    text = table.concat(world.env.GarrisonDB.dump.lines, "\n")
    check(text:find("<secret>", 1, true) and not text:find(game.secretString, 1, true), "a secret value is shown as <secret>")
    game.pois[AV_MAP][1].name = "Stonehearth Graveyard"

    -- watch
    world.env.SlashCmdList.GARRISON("watch")
    check(world.garrison.Sources.isWatching(), "watching")
    world.fire("AREA_POIS_UPDATED")
    game.pois[AV_MAP][1].textureIndex = 14
    world.fire("AREA_POIS_UPDATED")
    world.fire("UPDATE_UI_WIDGET")
    world.fire("START_TIMER", 0, 30, 30)
    world.fire("CHAT_MSG_BG_SYSTEM_HORDE", "The Horde flag was picked up")
    world.fire("CHAT_MSG_BG_SYSTEM_ALLIANCE", game.secretString)
    local log = table.concat(world.env.GarrisonDB.dump.watch, "\n")
    check(log:find("poi Stonehearth Graveyard: 14", 1, true), "an icon change is logged")
    check(log:find("widget 7", 1, true), "a widget is logged")
    check(log:find("START_TIMER", 1, true), "a timer event is logged")
    check(log:find("CHAT_MSG_BG_SYSTEM_HORDE \"The Horde flag was picked up\"", 1, true), "a battleground chat line is logged")
    check(log:find("CHAT_MSG_BG_SYSTEM_ALLIANCE <secret>", 1, true) and not log:find(game.secretString, 1, true), "a secret chat line is logged as <secret>")
    world.env.SlashCmdList.GARRISON("watch")
    check(not world.garrison.Sources.isWatching(), "watch off")
end

-- a failing handler is told once and the addon goes on
do
    local game = inAV({})
    local world = W.boot(game, src)
    world.boot()
    world.env.C_PvP = nil
    world.env.Enum = nil
    world.fire("PVP_MATCH_STATE_CHANGED")
    world.tick(1.5)
    is(#world.printed, 0, "missing C_PvP and Enum: no error")
end


--------------------------------------------------------------------------------
-- What the independent review found (each was a real bug)
--------------------------------------------------------------------------------

-- the icon rows are read with the client's own getter name (no "Widget" in it), and a hidden icon is not there
do
    local game = inAV({ pois = { [AV_MAP] = {} } })
    game.widgets = { { id = 20, typeName = "DoubleStateIconRow", info = { shownState = 1,
        leftIcons = { { iconState = 2, state1Tooltip = "one", state2Tooltip = "Held by us" }, { iconState = 0, state1Tooltip = "gone", state2Tooltip = "gone" } },
        rightIcons = { { iconState = 1, state1Tooltip = "Assaulted", state2Tooltip = "two" } } } },
        { id = 21, typeName = "IconAndText", info = { state = 0, text = "hidden words" } },
        { id = 22, typeName = "IconAndText", info = { state = 1, text = "Reinforcements 600" } } }
    local world = W.boot(game, src)
    world.boot()
    world.tick(1.5)
    local row
    for _, w in ipairs(world.garrison.Sources.snapshot().widgets) do if w.kind == "icons" then row = w end end
    check(row ~= nil, "an icon row is read through the client's own getter (not drawn: the ownership row is gone)")
    is(row and #row.left + #row.right, 2, "the hidden icon is dropped")
    is(row and row.left[1].tooltip, "Held by us", "state 2 uses state 2's tooltip")
    is(row and row.right[1].tooltip, "Assaulted", "state 1 uses state 1's tooltip")
    check(world.find("widget:21") == nil, "an IconAndText whose state is Hidden draws nothing")
    check(world.find("widget:22") ~= nil, "a shown one does")
    is(world.garrison.Widgets.getterName("DoubleStateIconRow"), "GetDoubleStateIconRowVisualizationInfo", "getter name without Widget")
    is(world.garrison.Widgets.getterName("StatusBar"), "GetStatusBarWidgetVisualizationInfo", "getter name with Widget")
end

-- a tug of war is read through the client's getter; a getter renamed to the other spelling is still found
do
    local game = inAV({ pois = { [AV_MAP] = {} } })
    game.widgets = { { id = 30, typeName = "TugOfWar", info = { minValue = 0, maxValue = 100, currentValue = 25, tooltip = "Mage Tower" } },
        { id = 31, typeName = "StatusBar", info = { barMin = 0, barMax = 10, barValue = 4, text = "Renamed" } } }
    local world = W.boot(game, src)
    local mgr = world.env.C_UIWidgetManager
    mgr.GetStatusBarVisualizationInfo, mgr.GetStatusBarWidgetVisualizationInfo = mgr.GetStatusBarWidgetVisualizationInfo, nil
    world.boot()
    world.tick(1.5)
    local tug = world.find("widget:30")
    check(tug ~= nil, "a tug of war is drawn")
    is(tug and tug.label, "Mage Tower", "with its tooltip's first line")
    check(tug and math.abs(tug.bar.leftFraction - 0.75) < 1e-6, "the marker a quarter from the left: three quarters the Alliance's")
    is(world.find("widget:31") and world.find("widget:31").label, "Renamed", "a getter under the other spelling is still found")
end

-- a settings reset makes new nested tables: the switches still work, and the dump survives
do
    local game = inAV({ pois = { [AV_MAP] = { poi(11, "Stonehearth Graveyard", 8) } } })
    local world = W.boot(game, src)
    world.boot()
    world.env.GarrisonDB.enabled.timer = false
    world.env.GarrisonDB.dump = { lines = { "kept" } }
    world.tick(1.5)
    check(world.find("npcbuff") == nil, "timers off")
    world.env.SlashCmdList.GARRISON("reset")
    world.tick(1.5)
    check(world.find("npcbuff") ~= nil, "after a reset the page's default (timers on) is what shows")
    world.env.GarrisonDB.enabled.timer = false
    world.tick(1.5)
    check(world.find("npcbuff") == nil, "and the switch still works afterwards (the tracker follows the new table)")
    is(world.env.GarrisonDB.dump.lines[1], "kept", "a reset keeps what the dump wrote")
end

-- the poll is four times a second, not every frame, however fast the frames come
do
    local game = inAV({ pois = { [AV_MAP] = { poi(11, "Stonehearth Graveyard", 8) } } })
    local world = W.boot(game, src)
    world.boot()
    local shows, reads = 0, 0
    local Bars = world.garrison.Bars
    local show = Bars.show
    Bars.show = function(...) shows = shows + 1; return show(...) end
    local api = world.env.C_AreaPoiInfo.GetAreaPOIForMap
    world.env.C_AreaPoiInfo.GetAreaPOIForMap = function(...) reads = reads + 1; return api(...) end
    for _ = 1, 120 do -- two seconds at 60 frames a second, with the game saying "changed" all the time
        game.time = game.time + 1 / 60
        world.fire("UPDATE_UI_WIDGET")
        world.driver.scripts.OnUpdate(world.driver, 1 / 60)
    end
    check(shows <= 9, "about 8 redraws in 2 s, not one a frame (got " .. shows .. ")")
    check(shows >= 6, "but it does draw (got " .. shows .. ")")
    check(reads <= 24, "and the game is read a few times, not every frame (got " .. reads .. " calls)")
end

-- an error while drawing is told once, and the next tick tries again
do
    local game = inAV({ pois = { [AV_MAP] = { poi(11, "Stonehearth Graveyard", 8) } } })
    local world = W.boot(game, src)
    world.boot()
    local Bars = world.garrison.Bars
    local show = Bars.show
    local broken = true
    Bars.show = function(...) if broken then error("boom") end return show(...) end
    world.tick(2)
    is(#world.printed, 1, "one line, not one per tick")
    check(world.printed[1]:find("boom", 1, true) ~= nil, "naming the error")
    broken = false
    world.tick(0.5)
    check(#points(world) > 0, "and it draws again once it can")
end

-- secret tables and keys: left out, noted, no error
do
    local game = inAV({ pois = { [AV_MAP] = { poi(11, "Hidden One", 4), poi(12, "Stonehearth Graveyard", 8) } } })
    game.pois[AV_MAP][1].secretInfo = true -- the whole info table is one we may not look inside
    local world = W.boot(game, src)
    world.boot()
    world.tick(1.5)
    check(world.find("note") ~= nil, "a table we may not read: the note")
    is(#points(world), 1, "the readable point is still read")
    is(#world.printed, 0, "no error")
    world.env.SlashCmdList.GARRISON("dump")
    is(#world.printed >= 1, true, "the dump runs over it")
    check(not table.concat(world.printed, "\n"):find("failed", 1, true), "without an error")
end

-- one unreadable icon in the middle of an assault must not restart it at full length
do
    local game = inAV({ pois = { [AV_MAP] = { poi(11, "Stonehearth Graveyard", 8) } } })
    local world = W.boot(game, src)
    world.boot()
    world.tick(3) -- (past the settle window)
    game.pois[AV_MAP][1].textureIndex = 4
    world.fire("AREA_POIS_UPDATED"); world.tick(1.5)
    local r = world.find("poi:Stonehearth Graveyard")
    check(r and not unsure(r), "timed after the change")
    world.tick(100)
    game.pois[AV_MAP][1].textureIndex = game.secret
    world.fire("AREA_POIS_UPDATED"); world.tick(1.5)
    game.pois[AV_MAP][1].textureIndex = 4
    world.fire("AREA_POIS_UPDATED"); world.tick(1.5)
    r = world.find("poi:Stonehearth Graveyard")
    check(r and r.text ~= "5:01" and r.text ~= "5:00" and r.text ~= "4:59", "an unreadable reading in between does not restart it (shows " .. tostring(r and r.text) .. ")")
end

-- the seed's icon is secret: the first readable one is not a change we saw
do
    local game = inAV({ pois = { [AV_MAP] = { poi(11, "Stonehearth Graveyard", 8) } } })
    game.pois[AV_MAP][1].textureIndex = nil
    game.pois[AV_MAP][1].atlasName = nil
    game.pois[AV_MAP][1].secretIcon = true
    local world = W.boot(game, src)
    world.boot() -- the POI is there, its icon could not be read
    world.env.C_AreaPoiInfo.GetAreaPOIInfo = function() return { name = "Stonehearth Graveyard", textureIndex = game.secret } end
    world.fire("AREA_POIS_UPDATED"); world.tick(1.5)
    check(#points(world) > 0, "a point whose icon cannot be read is still listed")
    world.env.C_AreaPoiInfo.GetAreaPOIInfo = function() return { name = "Stonehearth Graveyard", textureIndex = 4 } end
    world.fire("AREA_POIS_UPDATED"); world.tick(1.5)
    local r = world.find("poi:Stonehearth Graveyard")
    check(r and unsure(r), "icon 4 after an unreadable seed: unknown start, not a fresh 5:00 (shows " .. tostring(r and r.text) .. ")")
    check(r and r.bar.bound and r.text:find("^\226\137\164 ") ~= nil, "an upper limit (shows " .. tostring(r and r.text) .. ")")
end

-- the game's own seconds are believed even where our tables know nothing of the icon, and the fill does not snap back
do
    local game = inAV({ instanceID = 529, pois = { [AV_MAP] = { poi(11, "Farm", 77, { timed = true, secondsLeft = 40 }) } } })
    local world = W.boot(game, src)
    world.boot()
    local r = world.find("poi:Farm")
    check(r ~= nil and not unsure(r), "a timed point in a zone with no icon table still gets a bar")
    is(r and r.text, "0:40", "with the game's time")
    world.tick(10)
    game.pois[AV_MAP][1].secondsLeft = 30
    world.fire("AREA_POIS_UPDATED"); world.tick(1.5)
    r = world.find("poi:Farm")
    check(r and r.bar.fraction and r.bar.fraction > 0.2, "the fill does not snap back to empty on the next reading (" .. tostring(r and r.bar.fraction) .. ")")
end

-- a continent above the battleground is never taken for its map
do
    local game = inAV({ map = AV_MAP, pois = { [AV_MAP] = {}, [13] = { poi(99, "Somewhere Else", 8) } } })
    game.parent[AV_MAP] = 13
    game.mapType = { [AV_MAP] = 3, [13] = 2 }
    local world = W.boot(game, src)
    world.boot()
    world.tick(1.5)
    is(#points(world), 0, "the continent's points are not the battleground's")
    game.pois[AV_MAP] = { poi(11, "Stonehearth Graveyard", 8) }
    world.fire("AREA_POIS_UPDATED"); world.tick(1.5)
    is(points(world)[1], "Stonehearth Graveyard", "when the battleground's own points arrive they are the ones read")
end

-- a size change keeps the stack where it is; the position is set when it is changed, not on every redraw
do
    local game = inAV({ pois = { [AV_MAP] = { poi(11, "Stonehearth Graveyard", 8) } } })
    local world = W.boot(game, src)
    world.boot()
    local db = world.env.GarrisonDB
    db.pos.x, db.pos.y = 100, -50
    db.scale = 1
    world.garrison.Bars.setScale(2)
    is(db.pos.x, 50, "x halves when the size doubles"); is(db.pos.y, -25, "and y"); is(db.scale, 2, "scale set")
    local frame = world.garrison.Bars.frame()
    world.garrison.Bars.applyLayout()
    local before = W.count(frame, "SetPoint")
    world.tick(3)
    is(W.count(frame, "SetPoint"), before, "redraws do not re-anchor the frame (it may be being dragged)")
end

-- the clamp to the screen takes the rows in: the bottom edge widens (negative) when the stack hangs down, the top edge
-- (positive) when it grows up
do
    local game = inAV({ pois = { [AV_MAP] = { poi(1, "Stables", 4), poi(2, "Farm", 14), poi(3, "Mine", 8) } } })
    local world = W.boot(game, src)
    world.boot()
    world.tick(1.5)
    local frame = world.garrison.Bars.frame()
    local c = W.last(frame, "SetClampRectInsets")
    check(c ~= nil, "the clamp insets are set")
    if c then
        is(c[3], 0, "hanging down: no top inset"); check(c[4] < 0, "hanging down: the bottom edge widens")
    end
    world.env.GarrisonDB.up = true
    world.garrison.Bars.applyLayout()
    c = W.last(frame, "SetClampRectInsets")
    check(c[3] > 0 and c[4] == 0, "growing up: the top edge widens")
end

-- Warsong Gulch: a flag capture in the chat starts the respawn bar; a secret line, a pickup or another battleground does not
do
    local function inWSG(config)
        config = inAV(config)
        config.instanceID = 489
        return config
    end
    local game = inWSG({ pois = { [AV_MAP] = {} } })
    local world = W.boot(game, src)
    world.boot()
    world.tick(1.5)
    check(world.find("flag") == nil, "no flag bar before a capture")
    world.fire("CHAT_MSG_BG_SYSTEM_HORDE", "Bob has taken the flag!")
    world.tick(0.5)
    check(world.find("flag") == nil, "a pickup is not a capture")
    world.fire("CHAT_MSG_BG_SYSTEM_ALLIANCE", game.secretString)
    world.tick(0.5)
    check(world.find("flag") == nil, "a secret line is not a capture")
    world.fire("CHAT_MSG_BG_SYSTEM_HORDE", "The Horde captured the Alliance flag!")
    world.tick(0.5)
    local f = world.find("flag")
    check(f ~= nil, "a capture starts the flag bar")
    if f then is(f.bar.text, "0:12", "12 s at the start (0:12 rounds up)") end
    world.tick(5)
    f = world.find("flag")
    check(f ~= nil and f.bar.text ~= "0:12", "it counts down")
    world.tick(10)
    check(world.find("flag") == nil, "it ends")
    -- another battleground ignores the chat
    local av = W.boot(inAV({}), src)
    av.boot()
    av.fire("CHAT_MSG_BG_SYSTEM_HORDE", "The Horde captured the Alliance flag!")
    av.tick(1.5)
    check(av.find("flag") == nil, "Alterac Valley has no flag bar")
end

-- Atelier: every part is declared once and every row's parts are bound; the studio's sample builds
do
    local declared, bound, templates = {}, {}, {}
    local atelier = {
        TYPES = {},
        Declare = function(addon, key, spec) declared[key] = { addon = addon, spec = spec } end,
        Bind = function(_, key, object)
            check(declared[key] ~= nil, key .. " is declared before it is bound")
            bound[key] = (bound[key] or 0) + 1
            check(object ~= nil, key .. " is bound to an object")
        end,
        Template = function(_, key, spec) templates[key] = spec end,
    }
    local game = inAV({ atelier = atelier, pois = { [AV_MAP] = { poi(1, "Stables", 4), poi(2, "Farm", 14) } } })
    local world = W.boot(game, src)
    local n = 0; for _ in pairs(declared) do n = n + 1 end
    is(n, 7, "seven parts declared")
    is(declared.fill.spec.kind, "StatusBar", "the fill is a status bar"); is(declared.border.spec.kind, "Frame", "the border is a frame")
    world.boot()
    world.tick(1.5)
    local rows = #world.rows()
    check(rows >= 1, "bars are drawn with Atelier present")
    local framed = 0
    for _, row in ipairs(world.garrison.Bars.rows()) do if not row.words then framed = framed + 1 end end
    check(framed < #world.garrison.Bars.rows(), "(rows of words are drawn too)")
    is(bound.fill, 2 * framed, "each framed row's fill and right half are bound; rows of words are not offered")
    check(templates.sample ~= nil, "the studio sample is offered")
    local before = bound.fill
    local frame = templates.sample.build({ GetFrameLevel = function() return 1 end })
    check(frame ~= nil, "the sample frame builds")
    local samples = 0
    for _, bar in ipairs(world.garrison.Tracker.sample()) do
        if bar.kind ~= "header" and bar.kind ~= "line" then samples = samples + 1 end
    end
    is(bound.fill, before + 2 * samples, "a framed row for each sample bar but the words, each bound twice (fill and right half)")
    -- without Atelier nothing is declared or bound
    local plain = W.boot(inAV({}), src)
    plain.boot()
    check(plain.garrison.offer ~= nil, "offer exists without Atelier")
end

-- login: one failing step does not stop the others
do
    local world = W.boot({ noSettings = true }, src)
    world.env.Minimap = nil
    world.fire("ADDON_LOADED", "Garrison")
    world.fire("PLAYER_LOGIN")
    check(world.garrison.Bars.frame() ~= nil, "no minimap and no settings panel: the bars are made anyway")
end

--------------------------------------------------------------------------------
-- Starting over, the map, reading at the event, and failures (the second review)
--------------------------------------------------------------------------------

local function count(list, words)
    local n = 0
    for _, line in ipairs(list) do if line:find(words, 1, true) then n = n + 1 end end
    return n
end

-- Alterac Valley straight into another Alterac Valley: the new one's icons are not compared with the old one's
do
    local game = inAV({ pois = { [AV_MAP] = { poi(11, "Iceblood Tower", 10) } } })
    local world = W.boot(game, src)
    world.boot()
    world.tick(3)
    game.pois[AV_MAP][1].textureIndex = 12 -- in the new match the tower has been assaulted for minutes
    world.fire("PLAYER_ENTERING_WORLD")
    local r = world.find("poi:Iceblood Tower")
    check(r and unsure(r), "AV straight into AV: an assault under way is ?, not a full-length bar")
end

-- Warsong Gulch straight into Twin Peaks (the same zone key): the flag countdown does not come along
do
    local game = inAV({})
    game.instanceID = 489
    local world = W.boot(game, src)
    world.boot()
    world.tick(3)
    world.fire("CHAT_MSG_BG_SYSTEM_HORDE", "The Horde captured the Alliance flag!")
    world.tick(0.5)
    check(world.find("flag") ~= nil, "a flag countdown")
    game.instanceID = 726
    world.fire("PLAYER_ENTERING_WORLD")
    world.tick(0.5)
    check(world.find("flag") == nil, "gone in the next battleground")
end

-- another instance without a loading screen still starts over; a zone change inside the same instance does not
do
    local game = inAV({ pois = { [AV_MAP] = { poi(11, "Farm", 33) } } })
    game.instanceID = 529
    local world = W.boot(game, src)
    world.boot()
    world.tick(3)
    game.pois[AV_MAP][1].textureIndex = 34
    game.instanceID = 2107
    world.fire("ZONE_CHANGED_NEW_AREA")
    local r = world.find("poi:Farm")
    check(r and unsure(r), "Arathi Basin 529 to 2107: the new instance seeds again (?)")

    game = inAV({ pois = { [AV_MAP] = { poi(11, "Stonehearth Graveyard", 8) } } })
    world = W.boot(game, src)
    world.boot()
    world.tick(3)
    game.pois[AV_MAP][1].textureIndex = 4
    world.fire("AREA_POIS_UPDATED")
    world.tick(10)
    world.fire("ZONE_CHANGED_NEW_AREA") -- (walking into a cave)
    r = world.find("poi:Stonehearth Graveyard")
    check(r and not unsure(r) and r.text == "4:51", "a zone change inside the instance keeps the countdown (shows " .. tostring(r and r.text) .. ")")
    world.fire("START_TIMER", 0, 60, 120)
    world.tick(0.5)
    check(world.find("gate") ~= nil, "a gate countdown")
    world.fire("ZONE_CHANGED_NEW_AREA")
    check(world.find("gate") ~= nil, "kept through a zone change")
    world.fire("PLAYER_ENTERING_WORLD")
    check(world.find("gate") == nil, "gone at a loading screen, as the game's own timer goes")
end

-- a capture starts at its event, not at the next redraw; a second reading in the same frame counts
do
    local game = inAV({ pois = { [AV_MAP] = { poi(11, "Stonehearth Graveyard", 8) } } })
    local world = W.boot(game, src)
    world.boot()
    world.tick(3)
    game.pois[AV_MAP][1].textureIndex = 4
    world.fire("AREA_POIS_UPDATED") -- no tick: the game is read in the event
    local r = world.find("poi:Stonehearth Graveyard")
    is(r and r.text, "5:01", "the countdown is there at the event, from its full length")
    world.tick(1)
    is(world.find("poi:Stonehearth Graveyard").text, "5:00", "a second later")

    game = inAV({ pois = { [AV_MAP] = { poi(11, "Stonehearth Graveyard", 8) } } })
    world = W.boot(game, src)
    world.boot()                                   -- the seed, read at the loading screen's frame
    game.pois[AV_MAP][1].textureIndex = 15         -- and in that same frame the Alliance's flag goes up
    world.fire("AREA_POIS_UPDATED")
    local gy = point(world, "Stonehearth Graveyard")
    is(gy and gy.side, "alliance", "a reading in the same frame as the seed is not lost")
end

-- failures: told once in all, and a failed reading keeps the countdowns going
do
    local game = inAV({ pois = { [AV_MAP] = { poi(11, "Stonehearth Graveyard", 8) } } })
    local world = W.boot(game, src)
    world.boot()
    local Bars = world.garrison.Bars
    local show = Bars.show
    Bars.show = function() error("boom") end
    world.fire("AREA_POIS_UPDATED")
    world.tick(2)
    is(count(world.printed, "could not draw"), 1, "a drawing failure in the event and in the poll: one line in all")
    Bars.show = show

    game = inAV({ pois = { [AV_MAP] = { poi(11, "Stonehearth Graveyard", 8) } } })
    world = W.boot(game, src)
    world.boot()
    world.tick(3)
    game.pois[AV_MAP][1].textureIndex = 4
    world.fire("AREA_POIS_UPDATED")
    world.garrison.Sources.listWidgets = function() error("widgets broke") end
    world.tick(10)
    local r = world.find("poi:Stonehearth Graveyard")
    is(r and r.text, "4:51", "the widgets failing: the countdown goes on")
    is(count(world.printed, "could not read the widgets"), 1, "told once")
    game.pois[AV_MAP][1].textureIndex = 15
    world.fire("AREA_POIS_UPDATED")
    check(world.find("poi:Stonehearth Graveyard") == nil, "and the map points are still read: the capture landing is seen")
end

-- secret widget data: no error, and the dump says <secret>
do
    local game = inAV({ pois = { [AV_MAP] = { poi(11, "Stonehearth Graveyard", 8), poi(12, "Hidden", 4) } } })
    game.pois[AV_MAP][2].secretInfo = true
    local world = W.boot(game, src)
    game.widgets = { { id = 40, typeName = "StatusBar", info = game.secretTable }, -- (the stub's secret table, made at boot)
        { id = 41, typeName = "StatusBar", info = { barMin = 0, barMax = 10, barValue = 3, text = "Plain" } } }
    world.boot()
    world.tick(1.5)
    is(#world.printed, 0, "no error over a secret widget")
    check(world.find("widget:41") ~= nil, "the readable widget is drawn")
    check(world.find("note") ~= nil, "and the note says something is hidden")
    world.env.SlashCmdList.GARRISON("dump")
    local text = table.concat(world.env.GarrisonDB.dump.lines, "\n")
    check(text:find("poi #12 <secret>", 1, true) ~= nil, "the dump shows a secret point as <secret>")
    check(text:find("the game's answer is secret", 1, true) ~= nil, "and a secret widget")
    game.secretWidgetList = true
    world.tick(1.5)
    check(count(world.printed, "could not") == 0, "a secret widget list: no error")
end

-- the NPC buff, read at uneven moments against a clock in whole seconds: its fill and its text never go back up
do
    local game = inAV({ matchStartedAt = 1000 - 100.6 })
    local world = W.boot(game, src)
    world.boot()
    local lastFill, lastText, steady = nil, nil, true
    local function seconds(text) local m, sec = text:match("(%d+):(%d+)$"); return m * 60 + sec end
    for i = 1, 40 do
        game.time = game.time + (i % 3 == 0 and 0.07 or 0.31) -- reads in events at uneven moments
        world.fire("AREA_POIS_UPDATED")
        if i % 4 == 0 then world.tick(0.25) end
        local b = world.find("npcbuff")
        if not b then steady = false; break end
        if lastFill and b.bar.fraction > lastFill + 1e-9 then steady = false end
        if lastText and seconds(b.label) > seconds(lastText) then steady = false end
        lastFill, lastText = b.bar.fraction, b.label
    end
    check(steady, "the NPC buff never counts up (last " .. tostring(lastText) .. ")")
end

-- settling: a change just after the loading screen is first sight (?), a change later is timed
do
    local game = inAV({ pois = { [AV_MAP] = { poi(11, "Stonehearth Graveyard", 8) } } })
    local world = W.boot(game, src)
    world.boot()
    world.tick(1)
    game.pois[AV_MAP][1].textureIndex = 4
    world.fire("AREA_POIS_UPDATED")
    local r = world.find("poi:Stonehearth Graveyard")
    check(r and unsure(r), "a change 1 s after the loading screen: ?, not a full countdown")
end

-- a point whose info is secret for one reading mid-countdown: the countdown goes on
do
    local game = inAV({ pois = { [AV_MAP] = { poi(11, "Stonehearth Graveyard", 8), poi(12, "Iceblood Tower", 10) } } })
    local world = W.boot(game, src)
    world.boot()
    world.tick(3)
    game.pois[AV_MAP][1].textureIndex = 4
    world.fire("AREA_POIS_UPDATED")
    world.tick(20)
    game.pois[AV_MAP][1].secretInfo = true
    world.fire("AREA_POIS_UPDATED")
    world.tick(1)
    game.pois[AV_MAP][1].secretInfo = nil
    world.fire("AREA_POIS_UPDATED")
    local r = world.find("poi:Stonehearth Graveyard")
    check(r and not unsure(r), "still a countdown after a reading that could not see the point")
    is(r and r.text, "4:40", "and still counting from its start")
end

-- the match ends: the winning capture's flag countdown goes, no later line starts one, and a capture bar stops
do
    local game = inAV({})
    game.instanceID = 489
    local world = W.boot(game, src)
    world.boot()
    world.tick(3)
    world.fire("CHAT_MSG_BG_SYSTEM_ALLIANCE", "The Alliance captured the Horde flag!") -- the winning capture
    world.fire("PVP_MATCH_COMPLETE", 1, 600)
    world.tick(0.5)
    check(world.find("flag") == nil, "the match is over: no flag countdown")
    world.fire("CHAT_MSG_BG_SYSTEM_HORDE", "The Horde captured the Alliance flag!")
    world.tick(0.5)
    check(world.find("flag") == nil, "and a later line starts none")
    world.fire("PLAYER_ENTERING_WORLD") -- (the next match)
    world.tick(3)
    world.fire("CHAT_MSG_BG_SYSTEM_HORDE", "The Horde captured the Alliance flag!")
    world.tick(0.5)
    check(world.find("flag") ~= nil, "the next match has flag countdowns again")

    game = inAV({ pois = { [AV_MAP] = { poi(11, "Stonehearth Graveyard", 8) } } })
    world = W.boot(game, src)
    world.boot()
    world.tick(3)
    game.pois[AV_MAP][1].textureIndex = 4
    world.fire("AREA_POIS_UPDATED")
    check(world.find("poi:Stonehearth Graveyard") ~= nil, "a capture countdown")
    game.matchState = 5
    world.fire("PVP_MATCH_STATE_CHANGED")
    world.tick(0.5)
    check(world.find("poi:Stonehearth Graveyard") == nil, "the match complete: the capture countdown goes")
    is(#points(world), 1, "the points are still read")
end

-- the watch times every capture, from icon change to icon change, in a list of its own that nothing pushes out
do
    local game = inAV({ pois = { [AV_MAP] = { poi(11, "Stonehearth Graveyard", 8), poi(12, "Iceblood Tower", 12) } } })
    local world = W.boot(game, src)
    world.boot()
    world.tick(3)
    world.env.SlashCmdList.GARRISON("watch")
    world.fire("AREA_POIS_UPDATED")                  -- the watch's first look: the tower is already being assaulted
    game.time = game.time + 0.4
    game.pois[AV_MAP][1].textureIndex = 4            -- the graveyard: assaulted, seen to start
    world.fire("AREA_POIS_UPDATED")
    game.time = game.time + 300.9
    game.pois[AV_MAP][1].textureIndex = 15           -- taken
    game.pois[AV_MAP][2].textureIndex = 10           -- and the tower falls
    world.fire("AREA_POIS_UPDATED")
    local captures = world.env.GarrisonDB.dump.captures or {}
    local text = table.concat(captures, "\n")
    check(text:find("capture took 300.9 s: Stonehearth Graveyard (Alterac Valley graveyard, icon 4 -> 15)", 1, true) ~= nil,
        "a capture seen from start to end is timed (" .. text .. ")")
    check(text:find("capture took at least ", 1, true) and text:find("Iceblood Tower", 1, true), "one already under way: at least")
    check(text:find("first icon change", 1, true) ~= nil, "the first icon change after the loading screen is timed")
    -- a flood of widget updates fills the watch log, not the measurements
    for i = 1, 600 do
        game.widgets = { { id = 7, typeName = "StatusBar", info = { barMin = 0, barMax = 1000, barValue = i } } }
        world.fire("UPDATE_UI_WIDGET")
    end
    local watchText = table.concat(world.env.GarrisonDB.dump.watch, "\n")
    check(not watchText:find("capture took 300.9", 1, true), "(the watch log has let it go)")
    check(table.concat(world.env.GarrisonDB.dump.captures, "\n"):find("capture took 300.9", 1, true), "the measurement is still there")
    -- a loading screen: kept, and nothing is measured across it
    game.pois[AV_MAP][1].textureIndex = 4
    world.fire("AREA_POIS_UPDATED")                  -- assaulted again, seen to start
    world.fire("PLAYER_ENTERING_WORLD")
    game.time = game.time + 30
    game.pois[AV_MAP][1].textureIndex = 13
    world.fire("AREA_POIS_UPDATED")
    world.fire("AREA_POIS_UPDATED")
    captures = world.env.GarrisonDB.dump.captures
    check(table.concat(captures, "\n"):find("capture took 300.9", 1, true), "kept through a loading screen")
    local across = false
    for _, line in ipairs(captures) do if line:find("30.0 s", 1, true) then across = true end end
    check(not across, "no capture is measured across a loading screen")
end

-- the second review of the change: out of sight for longer, several known maps, an unreadable instance id, the watch
do
    -- a point whose info is secret for 4 s mid-countdown: hidden meanwhile, and back with the same icon it goes on
    local game = inAV({ pois = { [AV_MAP] = { poi(11, "Stonehearth Graveyard", 8), poi(12, "Iceblood Tower", 10) } } })
    local world = W.boot(game, src)
    world.boot()
    world.tick(3)
    game.pois[AV_MAP][1].textureIndex = 4
    world.fire("AREA_POIS_UPDATED")
    world.tick(10)
    game.pois[AV_MAP][1].secretInfo = true
    world.tick(4)
    check(world.find("poi:Stonehearth Graveyard") == nil, "out of sight for 4 s: hidden")
    game.pois[AV_MAP][1].secretInfo = nil
    world.fire("AREA_POIS_UPDATED")
    local r = world.find("poi:Stonehearth Graveyard")
    check(r and not unsure(r), "back with the same icon: still a countdown")
    is(r and r.text, "4:47", "from its start")

    -- an instance id that cannot be read at a zone change is not another instance
    game.instanceID = game.secret
    world.fire("ZONE_CHANGED_NEW_AREA")
    game.instanceID = 30
    world.fire("ZONE_CHANGED_NEW_AREA")
    r = world.find("poi:Stonehearth Graveyard")
    check(r and not unsure(r), "an unreadable instance id for a moment: the countdown is kept")
end
do
    -- Arathi Basin with points on two of its known maps and the player's map not told yet: wait, then take the player's
    local game = inAV({ noMap = true, pois = { [1461] = { poi(11, "Farm", 33) }, [93] = { poi(21, "Stables", 38) } } })
    game.instanceID = 529
    local world = W.boot(game, src)
    world.boot()
    world.tick(1.5)
    check(world.garrison.Sources.homeMapNow() == nil, "two known maps with points and no player map: no pick yet")
    game.map = 93
    world.tick(1.5)
    is(world.garrison.Sources.homeMapNow(), 93, "the player's map says which")
    is(points(world)[1], "Stables", "and its points are read")
end
do
    -- the watch: a change within 2 s of the loading screen is not a capture whose start was seen; two points of one name
    local game = inAV({ pois = { [AV_MAP] = { poi(11, "Stonehearth Graveyard", 8) } } })
    local world = W.boot(game, src)
    world.env.SlashCmdList.GARRISON("watch")
    world.boot()
    world.fire("AREA_POIS_UPDATED")
    game.time = game.time + 0.5
    game.pois[AV_MAP][1].textureIndex = 4      -- filled in just after the loading screen
    world.fire("AREA_POIS_UPDATED")
    game.time = game.time + 250
    game.pois[AV_MAP][1].textureIndex = 15
    world.fire("AREA_POIS_UPDATED")
    local text = table.concat(world.env.GarrisonDB.dump.captures or {}, "\n")
    check(text:find("capture took at least 250.0 s", 1, true) ~= nil, "a capture that began as the map filled in: at least (" .. text .. ")")
    game.pois[AV_MAP][2] = poi(19, "Stonehearth Graveyard", 4)
    world.fire("AREA_POIS_UPDATED")
    check(table.concat(world.env.GarrisonDB.dump.watch, "\n"):find("two points named Stonehearth Graveyard in one reading", 1, true),
        "two points of one name in a reading are noted")
end

-- the side the player is on in this match: the battlefield's (a mixed match), else the character's
do
    local game = inAV({ pois = { [AV_MAP] = { poi(11, "Stonehearth Graveyard", 15) } } })
    game.team = 0 -- an Alliance character playing for the Horde
    local world = W.boot(game, src)
    world.boot()
    world.tick(3)
    game.pois[AV_MAP][1].textureIndex = 14 -- the Horde takes the graveyard
    world.fire("AREA_POIS_UPDATED")
    check(world.find("head:taking") ~= nil and world.find("head:losing") == nil, "playing for the Horde: the Horde taking it is Taking")
    game.team = nil
    game.pois[AV_MAP][1].textureIndex = 4
    world.fire("AREA_POIS_UPDATED")
    check(world.find("head:taking") ~= nil, "no battlefield side: the character's (Alliance) and the Alliance taking it is Taking")
end

-- Arathi Basin: a point only the game times keeps counting through a reading with no time
do
    local game = inAV({ pois = { [AV_MAP] = { poi(11, "Gold Mine", 16) } } })
    game.instanceID = 529
    local world = W.boot(game, src)
    world.boot()
    world.tick(3)
    game.pois[AV_MAP][1].secondsLeft = 50
    world.fire("AREA_POIS_UPDATED")        -- read in the event: 50 s left
    game.pois[AV_MAP][1].secondsLeft = nil -- and from then on the game says nothing ("may return nothing")
    world.tick(10)
    local r = world.find("poi:Gold Mine")
    check(r and not unsure(r), "still a countdown when the game's time goes missing")
    is(r and r.text, "0:40", "counting from the game's last time")
end

print(pass .. " passed, " .. fail .. " failed")
os.exit(fail == 0 and 0 or 1)
