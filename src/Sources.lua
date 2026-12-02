-- Sources: reads the game into the snapshot Tracker.lua wants, and owns the events and the poll.
--
-- What is read, and why these (none of it is hooked: we only ask):
--   widgets    C_UIWidgetManager: the sets the game puts the battleground's score, timers and icon rows in
--   POIs       C_AreaPoiInfo on the battleground's map: graveyards, towers, mines, bases (name, icon, seconds left)
--   the match  C_PvP.GetActiveMatchState / GetActiveMatchDuration, START_TIMER for the "battle begins" countdown
-- NOT read, because this client makes them secret during a match: the scoreboard (C_PvP.GetScoreInfo), CHAT_MSG_SYSTEM,
-- CHAT_MSG_MONSTER_YELL, unit health, the combat log. Whatever else turns out secret is dropped, never compared, and
-- shown as one line ("some data is hidden").
--
-- Every call is behind pcall: a name this client lacks (or changes) loses that one source, not the addon.
--
-- The poll: the game pushes events when a POI or a widget changes, but a widget's own timer ticks without one, so while
-- we are in a battleground the game is read once a second (and soon after an event), and the bars are redrawn four
-- times a second from the last reading, so a countdown runs smoothly. Outside a battleground nothing runs.
--
-- A map point's change is read IN its event (AREA_POIS_UPDATED), not at the next redraw: a capture's countdown starts
-- at that moment, which is how its length was measured (Zones.lua). The event fires at most once a frame.
--
-- Every loading screen (PLAYER_ENTERING_WORLD), and a new instance id, starts over: the next reading seeds again (the
-- seeding rule, Tracker.lua). Going from one Alterac Valley straight into another must not compare the new one's icons
-- with the old one's.

local _, Garrison = ...
local Zones, Widgets, Tracker = Garrison.Zones, Garrison.Widgets, Garrison.Tracker
local readable = Garrison.readable

local Sources = {}
Garrison.Sources = Sources

local READ_EVERY = 1     -- seconds between readings of the game
local DRAW_EVERY = 0.25  -- seconds between redraws
local MAX_PARENTS = 4    -- how far up from the player's map the POIs are looked for

local db
local tracker
local zone               -- the Zones key we are in, or nil
local instance           -- the instance id we are in, or nil
local enteredAt          -- GetTime() at the last start-over (a loading screen), for the watch log
local homeMap            -- the map the POIs are read from, once found (it stays: a mine's own map must not lose the rest)
local homeWhy            -- why that map (for the dump)
local gate               -- { endsAt, total }: the "battle begins" countdown
local flag               -- { endsAt, total }: the next flag, after a capture (Warsong Gulch)
local ended              -- the match is over (PVP_MATCH_COMPLETE): no flag countdowns any more
local reading            -- the last snapshot
local serial = 0         -- the number of the last reading (Tracker.lua tells readings apart by it)
local readAt = -1000
local dirty = true
local acc = 0
local lastBars, lastInfo
local watching = false

local driver = CreateFrame("Frame")
driver:Hide()

--------------------------------------------------------------------------------
-- Reading the game
--------------------------------------------------------------------------------

local sawSecret = false

-- A copy of `value` with every secret in it left out (and the fact noted): a secret value, a table we may not look
-- inside (the whole of it is left out), a secret key (that entry is).
local function scrub(value, depth)
    if Garrison.secret(value) then sawSecret = true; return nil end
    if type(value) ~= "table" then return value end
    if (depth or 0) > 3 then return nil end
    local copy = {}
    for k, v in pairs(value) do
        if Garrison.secret(k) then
            sawSecret = true
        else
            local clean = scrub(v, (depth or 0) + 1)
            if clean ~= nil then copy[k] = clean end
        end
    end
    return copy
end
Sources.scrub = scrub

local function call(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b, c, d, e, f, g, h = pcall(fn, ...)
    if ok then return a, b, c, d, e, f, g, h end
    return nil
end

local typeNames
local function widgetTypeName(value)
    if not typeNames then
        typeNames = {}
        local enum = Enum and Enum.UIWidgetVisualizationType
        if type(enum) == "table" then
            for name, number in pairs(enum) do typeNames[number] = name end
        end
    end
    return typeNames[value]
end

-- { name, id } of the widget sets a battleground uses
local function widgetSets()
    local mgr = C_UIWidgetManager
    local sets = {}
    if not mgr then return sets end
    for _, name in ipairs({ "TopCenter", "BelowMinimap", "ObjectiveTracker" }) do
        local id = call(mgr["Get" .. name .. "WidgetSetID"])
        id = readable(id)
        if type(id) == "number" then sets[#sets + 1] = { name = name, id = id } end
    end
    return sets
end

-- Every widget in those sets, raw: { set, setID, id, widgetType, typeName, order, info }.
function Sources.listWidgets()
    local out, seen = {}, {}
    local mgr = C_UIWidgetManager
    if not mgr then return out end
    for _, set in ipairs(widgetSets()) do
        local list = call(mgr.GetAllWidgetsBySetID, set.id)
        if Garrison.secret(list) then sawSecret = true; list = nil end -- (a table we may not look inside)
        for _, w in ipairs(type(list) == "table" and list or {}) do
            local id = type(w) == "table" and not Garrison.secret(w) and readable(w.widgetID) or nil
            if type(w) == "table" and type(id) ~= "number" then sawSecret = true end
            if type(id) == "number" and not seen[id] then
                seen[id] = true
                local typeName = widgetTypeName(readable(w.widgetType))
                local getter
                for _, name in ipairs(typeName and Widgets.getterNames(typeName) or {}) do
                    if type(mgr[name]) == "function" then getter = mgr[name]; break end
                end
                local info = getter and call(getter, id) or nil
                local secretInfo = Garrison.secret(info) or nil
                if secretInfo then sawSecret, info = true, nil end
                out[#out + 1] = { set = set.name, setID = set.id, id = id, widgetType = readable(w.widgetType),
                    typeName = typeName, info = type(info) == "table" and info or nil, secretInfo = secretInfo }
            end
        end
    end
    table.sort(out, function(a, b)
        local ao = a.info and readable(a.info.orderIndex) or 0
        local bo = b.info and readable(b.info.orderIndex) or 0
        if ao ~= bo then return ao < bo end
        return a.id < b.id
    end)
    return out
end

-- A widget type we have no reader for is not drawn, but it is noted once in GarrisonDB.dump.unread, so that the next look
-- at the saved variables (or /garrison dump) shows there is something to teach the addon.
local unread = {}
local function noteUnread(w)
    local key = tostring(w.typeName or w.widgetType)
    if unread[key] or not db then return end
    unread[key] = true
    db.dump = type(db.dump) == "table" and db.dump or {}
    db.dump.unread = type(db.dump.unread) == "table" and db.dump.unread or {}
    db.dump.unread[key] = ("widget #%s in the %s set"):format(tostring(w.id), tostring(w.set))
end

local function readWidgets()
    local out = {}
    for _, w in ipairs(Sources.listWidgets()) do
        if not (w.typeName and Widgets.reads(w.typeName)) then noteUnread(w) end
        if w.typeName and Widgets.reads(w.typeName) and w.info then
            local normal = Widgets.normalize(w.typeName, scrub(w.info), w.id)
            if normal then out[#out + 1] = normal end
        end
    end
    return out
end

-- The player's map and its parents, nearest first.
function Sources.mapChain()
    local chain = {}
    local map = readable(call(C_Map and C_Map.GetBestMapForUnit, "player"))
    while type(map) == "number" and #chain <= MAX_PARENTS do
        chain[#chain + 1] = map
        local info = call(C_Map.GetMapInfo, map)
        map = info and readable(info.parentMapID) or nil
        if map == 0 then map = nil end
    end
    return chain
end

local function poiIds(map)
    local ids = call(C_AreaPoiInfo and C_AreaPoiInfo.GetAreaPOIForMap, map)
    if Garrison.secret(ids) then sawSecret = true; return {} end
    return type(ids) == "table" and ids or {}
end

-- The map the POIs are read from: the first on the chain that has any, kept once found. nil: not told yet (the loading
-- screen is only just gone); the Tracker then does not seed, and the next reading tries again.
local function zoneLevel(map)
    local info = call(C_Map and C_Map.GetMapInfo, map)
    local mapType = info and readable(info.mapType)
    local continent = Enum and Enum.UIMapType and Enum.UIMapType.Continent
    -- a map of the world or a continent holds other zones' points: never the battleground's own
    return not (type(mapType) == "number" and continent and mapType <= continent)
end

-- The order:
--   1. a known map of the battleground (Zones.lua) that the player is on;
--   2. without that, the battleground's only known map that has points (the player's map not told yet, or still the
--      one from before the loading screen, which is not a known one). Several known maps with points (Arathi Basin has
--      four variants) and the player's map not told yet: wait for it, rather than pick a variant's map for the match;
--   3. the player's own map and its parents.
-- A map is kept only when it has points.
local function pickMap()
    if homeMap then return homeMap end
    local def = Zones.def(zone)
    local known = def and def.maps or {}
    local chain = Sources.mapChain()
    local onChain = {}
    for _, map in ipairs(chain) do onChain[map] = true end
    local function keep(map, why) homeMap, homeWhy = map, why; return map end
    for _, map in ipairs(known) do
        if onChain[map] and #poiIds(map) > 0 then return keep(map, "a known map of this battleground, and the player's") end
    end
    local withPoints = {}
    for _, map in ipairs(known) do
        if #poiIds(map) > 0 then withPoints[#withPoints + 1] = map end
    end
    if #withPoints == 1 then return keep(withPoints[1], "the only known map of this battleground with points") end
    if #withPoints > 1 and #chain == 0 then return nil end
    for _, map in ipairs(chain) do
        if zoneLevel(map) and #poiIds(map) > 0 then return keep(map, "the player's map (or a parent)") end
    end
    return nil
end

-- The POIs on a map, raw (for the dump): { id, info, timed, secondsLeft }
function Sources.listPois(map)
    local out = {}
    local api = C_AreaPoiInfo
    if not (api and map) then return out end
    for _, id in ipairs(poiIds(map)) do
        local info = call(api.GetAreaPOIInfo, map, id)
        if Garrison.secret(info) then
            sawSecret = true
            out[#out + 1] = { id = readable(id), secret = true } -- (the dump shows it; the Tracker does not get it)
        elseif type(info) == "table" then
            local timed = readable(call(api.IsAreaPOITimed, id))
            local left = readable(call(api.GetAreaPOISecondsLeft, id))
            out[#out + 1] = { id = readable(id), info = info, timed = timed, secondsLeft = left }
        end
    end
    return out
end

local function readPois(map)
    local out = {}
    for _, p in ipairs(Sources.listPois(map)) do
        local info = not p.secret and scrub(p.info) or {}
        local left = type(p.secondsLeft) == "number" and p.secondsLeft > 0 and p.secondsLeft or nil
        local name = type(info.name) == "string" and info.name or nil
        if not p.secret and (name or p.id) then -- (a point we can neither name nor number cannot be told apart from another)
            out[#out + 1] = { id = p.id, name = name,
                textureIndex = type(info.textureIndex) == "number" and info.textureIndex or nil,
                atlas = type(info.atlasName) == "string" and info.atlasName or nil, secondsLeft = left }
        end
    end
    return out
end

local MATCH_STATES = { [0] = "inactive", [1] = "waiting", [2] = "startup", [3] = "engaged", [4] = "postround", [5] = "complete" }
local function matchState()
    local value = readable(call(C_PvP and C_PvP.GetActiveMatchState))
    if type(value) ~= "number" then return nil end
    local enum = Enum and Enum.PvPMatchState
    if type(enum) == "table" then
        for name, number in pairs(enum) do
            if number == value then return (tostring(name):lower()) end
        end
    end
    return MATCH_STATES[value]
end

local function matchDuration()
    local value = readable(call(C_PvP and C_PvP.GetActiveMatchDuration))
    return type(value) == "number" and value or nil
end

-- The side the player is on in this match. As Blizzard's own GetPlayerFactionGroup (Timer.lua): on a PvP map other than
-- an arena, the battlefield's own side (GetBattlefieldArenaFaction: 0 the Horde, 1 the Alliance), which can differ from
-- the character's in a mixed match; else the character's faction.
local function faction()
    local name
    if readable(call(C_PvP and C_PvP.IsPVPMap)) == true and readable(call(IsActiveBattlefieldArena)) ~= true then
        local index = readable(call(GetBattlefieldArenaFaction))
        if index == 0 then name = "Horde" elseif index == 1 then name = "Alliance" end
    end
    name = name or readable(call(UnitFactionGroup, "player"))
    if name == "Alliance" then return "alliance" elseif name == "Horde" then return "horde" end
    return nil
end

-- One part of a reading, guarded: a part that fails gives nothing this time (the map points then count as out of sight,
-- Tracker.lua) and is told once, and the other parts are still read.
local partFailed = {}
local function part(name, fn, ...)
    local ok, result = pcall(fn, ...)
    if ok then return result end
    if not partFailed[name] then
        partFailed[name] = true
        Garrison.reply("could not read the " .. name .. ": " .. tostring(result))
    end
    return nil
end

-- The snapshot of the game now. `stamp` is when it was read.
function Sources.snapshot()
    sawSecret = false
    local now = GetTime()
    serial = serial + 1
    local snap = { now = now, stamp = now, serial = serial, zone = zone, pois = {}, gate = gate, flag = flag }
    local map = zone and pickMap() or nil
    snap.mapID = map
    if map then snap.pois = part("map points", readPois, map) or {} end
    snap.widgets = zone and part("widgets", readWidgets) or {}
    snap.matchState = zone and (ended and "complete" or matchState()) or nil
    snap.matchDuration = zone and matchDuration() or nil
    snap.faction = faction()
    snap.limited = sawSecret
    return snap
end

--------------------------------------------------------------------------------
-- Where we are
--------------------------------------------------------------------------------

-- The zone key and the instance id we are in.
local function detectZone()
    local instanceID = readable(select(8, call(GetInstanceInfo)))
    local isBattleground = readable(call(C_PvP and C_PvP.IsBattleground)) == true
    if type(instanceID) ~= "number" then instanceID = nil end
    return Zones.zoneFor(instanceID, isBattleground), instanceID
end

function Sources.zone() return zone end
function Sources.enteredAt() return enteredAt end
function Sources.homeMapNow() return homeMap, homeWhy end -- (for the dump: the map the POIs are read from, and why)
function Sources.tracker() return tracker end

-- Draw what there is: the bars of the battleground we are in, else the samples (when asked for or the stack is unlocked),
-- else nothing.
function Garrison.redraw()
    local Bars = Garrison.Bars
    if not Bars then return end
    if zone and lastBars then
        Bars.show(lastBars, lastInfo)
    elseif Garrison.sampling or (db and not db.locked) then
        Bars.show(Tracker.sample(), { sample = true })
    else
        Bars.hide()
    end
end

-- One tick: read the game if it is time (or something said it changed), update the tracker, draw.
-- A reading that fails keeps the last one: the countdowns go on and the bars are drawn, and it is told once.
local readFailed = false
function Sources.tick()
    if not (zone and tracker) then return end
    tracker.enabled = Garrison.db().enabled -- (a reset makes a new table: ask each time)
    local now = GetTime()
    if dirty or now - readAt >= READ_EVERY then
        readAt, dirty = now, false
        local ok, snap = pcall(Sources.snapshot)
        if ok then
            reading = snap
        elseif not readFailed then
            readFailed = true
            Garrison.reply("could not read the game: " .. tostring(snap))
        end
    end
    if reading then
        reading.now = now
        reading.gate = gate
        reading.flag = flag
        lastBars, lastInfo = tracker:update(reading)
    end
    Garrison.redraw()
end

-- Where we are now. `fresh` (a loading screen, a login): start over whatever it is. Otherwise (a zone change inside an
-- instance) start over only when the battleground or the instance is another one.
local function evaluate(fresh)
    local now, id = detectZone()
    -- (an instance id that cannot be read for a moment, inside a battleground, is not another instance)
    if not fresh and zone and id == nil then now, id = zone, instance end
    if fresh or now ~= zone or id ~= instance then
        zone, instance, enteredAt = now, id, GetTime()
        homeMap, homeWhy, gate, flag, ended, reading, lastBars, lastInfo = nil, nil, nil, nil, nil, nil, nil, nil
        tracker:reset()
        if Garrison.Dump and Garrison.Dump.onReset then pcall(Garrison.Dump.onReset) end
        if zone then driver:Show() else driver:Hide() end
    end
    dirty = true
    if zone then Sources.tick() else Garrison.redraw() end
end

-- One tick, guarded: a failure is told once (the next tick tries again).
local tickFailed = false
local function safeTick()
    local ok, err = pcall(Sources.tick)
    if not ok and not tickFailed then
        tickFailed = true
        Garrison.reply("could not draw the bars: " .. tostring(err))
    end
end

-- Every frame is too often: the bars are redrawn four times a second.
driver:SetScript("OnUpdate", function(_, elapsed)
    acc = acc + elapsed
    if acc < DRAW_EVERY then return end
    acc = 0
    safeTick()
end)

--------------------------------------------------------------------------------
-- Events
--------------------------------------------------------------------------------

local PVP_BEGIN = (Enum and Enum.StartTimerType and Enum.StartTimerType.PvPBeginTimer) or 0 -- (0 in the client; 1 is the challenge-mode countdown)

local handlers = {}

function handlers.ADDON_LOADED(name)
    if name ~= "Garrison" then return end
    db = Garrison.db()
    tracker = Tracker.new(db.enabled)
end

function handlers.PLAYER_LOGIN()
    if not db then return end
    -- each step on its own: the button or the page failing must not leave the bars dead for the session
    local function start() evaluate(true) end
    for _, step in ipairs({ Garrison.createMinimapButton, Garrison.registerSettings, Garrison.Bars.create, start }) do
        local ok, err = pcall(step)
        if not ok then Garrison.reply("login: " .. tostring(err)) end
    end
end

function handlers.PLAYER_ENTERING_WORLD() if db then evaluate(true) end end
function handlers.ZONE_CHANGED_NEW_AREA() if db then evaluate(false) end end

-- read at once: a capture starts at this moment (see the top of this file)
function handlers.AREA_POIS_UPDATED()
    dirty = true
    if zone then safeTick() end
end
function handlers.UPDATE_UI_WIDGET() dirty = true end
function handlers.UPDATE_ALL_UI_WIDGETS() dirty = true end
function handlers.PVP_MATCH_STATE_CHANGED() dirty = true end
function handlers.PVP_MATCH_ACTIVE() dirty = true end
-- The match is over. The winning capture's chat line came just before this, so its flag countdown goes now, and no
-- later line starts one.
function handlers.PVP_MATCH_COMPLETE()
    ended, flag, dirty = true, nil, true
end
function handlers.ADDON_RESTRICTION_STATE_CHANGED() dirty = true end

function handlers.START_TIMER(timerType, timeRemaining, totalTime)
    timerType, timeRemaining, totalTime = readable(timerType), readable(timeRemaining), readable(totalTime)
    if timerType ~= PVP_BEGIN then return end
    if type(timeRemaining) == "number" and timeRemaining > 0 then
        gate = { endsAt = GetTime() + timeRemaining, total = type(totalTime) == "number" and totalTime or timeRemaining }
    end
end

-- A flag capture in the battleground chat starts the next flag's countdown. The text is read only when the game lets us
-- (a secret line is no capture); zones without a `flagRespawn` ignore it.
local function onFlagLine(text)
    local def = Garrison.Zones.def(zone)
    if ended or not (def and def.flagRespawn) then return end
    text = readable(text)
    if Garrison.Zones.isFlagCapture(text) then
        flag = { endsAt = GetTime() + def.flagRespawn, total = def.flagRespawn }
        dirty = true
    end
end
handlers.CHAT_MSG_BG_SYSTEM_ALLIANCE = onFlagLine
handlers.CHAT_MSG_BG_SYSTEM_HORDE = onFlagLine

function handlers.STOP_TIMER_OF_TYPE(timerType)
    if readable(timerType) == PVP_BEGIN then gate = nil end
end

-- Each handler is guarded: a failure is told once, in a line, and the rest of the addon goes on.
local told = {}
local function guarded(event, ...)
    local handler = handlers[event]
    if handler then
        local ok, err = pcall(handler, ...)
        if not ok and not told[event] then
            told[event] = true
            Garrison.reply(event .. " failed: " .. tostring(err))
        end
    end
    if watching and Garrison.Dump and Garrison.Dump.watchEvent then pcall(Garrison.Dump.watchEvent, event, ...) end
end

-- Events only the watch log listens to: the neutral battleground chat line (the Alliance's and the Horde's go to the flag
-- timer; the log records all three, and whether the text is a secret value). Registered while watching only.
local WATCH_ONLY = { "CHAT_MSG_BG_SYSTEM_NEUTRAL" }
local events = CreateFrame("Frame")
function Sources.setWatching(on)
    watching = on and true or false
    for _, event in ipairs(WATCH_ONLY) do
        pcall(watching and events.RegisterEvent or events.UnregisterEvent, events, event)
    end
end
function Sources.isWatching() return watching end

for event in pairs(handlers) do pcall(events.RegisterEvent, events, event) end -- (a missing event must not break the rest)
events:SetScript("OnEvent", function(_, event, ...) guarded(event, ...) end)
Sources.events = events
