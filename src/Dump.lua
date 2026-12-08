-- Dump: what the game says about the battleground you are in, so the tables in Zones.lua can be checked and corrected
-- from what really is there instead of from other addons' numbers. Both are on Garrison's page in the game's Settings,
-- under "Capture times":
--
--   Dump.run()          the Report button: one report of the instance and map, the match, every widget in the sets we
--                       read, every POI (with its icon index, atlas and seconds left, and how Zones.lua classifies it),
--                       and the bars we draw
--   Dump.setWatch(on)   the "Record capture times" switch: from then on every POI icon change, every widget update and
--                       the battleground's chat lines are noted (the lines show whether the text is a secret value in a
--                       match), and every capture the Tracker ended is written down (GarrisonDB.dump.captures: what
--                       Zones.lua's lengths should be). For this session only, as before.
--   Dump.clear()        the "Clear the record" button: GarrisonDB.dump emptied (the report, the log, the measurements)
--
-- Both print a short summary to the chat and keep the full text in GarrisonDB.dump (lines, and the watch log in
-- watch). The game writes saved variables when it logs out or reloads, so after a match: /reload, then read
-- WTF/Account/<account>/SavedVariables/Garrison.lua.
--
-- Nothing here changes anything in the game, and it is the only code that shows the game's raw values: a secret one is
-- shown as <secret>, never compared or joined.

local _, Garrison = ...
local Dump = {}
Garrison.Dump = Dump

local MAX_LINES = 700
local MAX_WATCH = 500
local MAX_CAPTURES = 400

local lines
local watchLog, watchPois, watchWidgets
local firstChange -- the first icon change after the loading screen has been timed

local function isSecret(v) return Garrison.secret(v) end

-- A value as short text. Tables one level deep, keys in order.
local function fmt(v, depth)
    if isSecret(v) then return "<secret>" end
    local t = type(v)
    if t == "string" then return ("%q"):format(v:sub(1, 80)) end
    if t == "number" or t == "boolean" or t == "nil" then return tostring(v) end
    if t ~= "table" then return "<" .. t .. ">" end
    if (depth or 0) >= 2 then return "{...}" end
    local keys = {}
    for k in pairs(v) do
        if not isSecret(k) then keys[#keys + 1] = k end
    end
    table.sort(keys, function(a, b)
        if type(a) == type(b) then return a < b end
        return type(a) == "number"
    end)
    local parts = {}
    for _, k in ipairs(keys) do
        local key = type(k) == "number" and ("[" .. k .. "]") or tostring(k)
        parts[#parts + 1] = key .. "=" .. fmt(v[k], (depth or 0) + 1)
        if #parts >= 40 then parts[#parts + 1] = "..."; break end
    end
    return "{" .. table.concat(parts, ", ") .. "}"
end
Dump.fmt = fmt

local function add(text)
    if #lines < MAX_LINES then lines[#lines + 1] = text end
end

local function save(kind, list)
    local db = Garrison.db()
    db.dump = db.dump or {}
    db.dump.when = date and date("%Y-%m-%d %H:%M:%S") or "?"
    db.dump[kind] = list
end

function Dump.run()
    lines = {}
    local S = Garrison.Sources
    local function call(fn, ...)
        if type(fn) ~= "function" then return "<no such function>" end
        local ok, a, b, c, d, e, f, g, h = pcall(fn, ...)
        if not ok then return "<error>" end
        return a, b, c, d, e, f, g, h
    end

    local name, itype, _, _, _, _, _, instanceID = call(GetInstanceInfo)
    add(("instance: name=%s type=%s instanceID=%s"):format(fmt(name), fmt(itype), fmt(instanceID)))
    add("isBattleground: " .. fmt((call(C_PvP and C_PvP.IsBattleground))))
    add("zone key: " .. tostring(S.zone()) .. "   (Zones.BY_INSTANCE knows this instance: "
        .. tostring(type(instanceID) == "number" and not isSecret(instanceID) and Garrison.Zones.BY_INSTANCE[instanceID] ~= nil) .. ")")
    local chain = S.mapChain()
    add("map chain from the player (uiMapID, nearest first): " .. table.concat(chain, " > "))
    local def = Garrison.Zones.def(S.zone())
    if def and def.maps then add("Zones.lua's known maps for this zone: " .. table.concat(def.maps, ", ")) end

    add("match state: " .. fmt((call(C_PvP and C_PvP.GetActiveMatchState))) .. "   duration: " .. fmt((call(C_PvP and C_PvP.GetActiveMatchDuration))))
    local restricted = C_RestrictedActions and Enum and Enum.AddOnRestrictionType
    if restricted then
        add("PvP match restriction active: " .. fmt((call(C_RestrictedActions.IsAddOnRestrictionActive, Enum.AddOnRestrictionType.PvPMatch)))
            .. "   map restriction: " .. fmt((call(C_RestrictedActions.IsAddOnRestrictionActive, Enum.AddOnRestrictionType.Map))))
    end

    add("--- widgets (set, id, type, order, then every field the game gives)")
    local widgets = S.listWidgets()
    for _, w in ipairs(widgets) do
        local info = w.info
        add(("widget %s #%s  %s  (type %s)  order=%s hasTimer=%s shown=%s"):format(w.set, fmt(w.id), tostring(w.typeName),
            fmt(w.widgetType), fmt(info and info.orderIndex), fmt(info and info.hasTimer), fmt(info and info.shownState)))
        add("    " .. (w.secretInfo and "<secret>" or fmt(info)))
        local reads = w.typeName and Garrison.Widgets.reads(w.typeName)
        add("    read as: " .. (not reads and "NO: no reader for this type"
            or w.secretInfo and "NO: the game's answer is secret"
            or not info and "NO: the game's getter (" .. Garrison.Widgets.getterName(w.typeName) .. ") gave nothing" or "yes"))
    end
    if #widgets == 0 then add("(no widgets in the sets we read)") end

    add("--- POIs")
    local home, why = S.homeMapNow()
    local map = home or chain[1]
    add("reading map: " .. tostring(map) .. (home and ("   (" .. tostring(why) .. ")") or "   (not picked yet: the player's map)"))
    for _, p in ipairs(S.listPois(map)) do
        if p.secret then
            add(("poi #%s <secret>"):format(fmt(p.id)))
        else
            local info = p.info
            local scrubbed = S.scrub(info) or {}
            local side, state, kind = Garrison.Zones.classify(def, { textureIndex = scrubbed.textureIndex, atlas = scrubbed.atlasName })
            add(("poi #%s %s  icon=%s atlas=%s faction=%s timed=%s secondsLeft=%s   -> %s, %s%s"):format(fmt(p.id), fmt(info.name),
                fmt(info.textureIndex), fmt(info.atlasName), fmt(info.factionID), fmt(p.timed), fmt(p.secondsLeft),
                tostring(side), state, kind and (", " .. kind) or ""))
            add("    " .. fmt(info))
        end
    end

    add("--- bars drawn now")
    for _, bar in ipairs(Garrison.shown and Garrison.shown() or {}) do
        add(("bar %s  kind=%s label=%s text=%s%s side=%s"):format(bar.key, bar.kind, fmt(bar.label), fmt(bar.text),
            bar.bound and " (at most)" or "", tostring(bar.side)))
    end

    save("lines", lines)
    Garrison.reply(("dump: %d lines kept in GarrisonDB.dump (written at /reload or logout); %d widgets, %s"):format(#lines, #widgets,
        "icons and seconds left are in the POI lines"))
    -- the headline to the chat, so it is useful at once
    for i = 1, math.min(6, #lines) do Garrison.replyLine(lines[i]) end
end

--------------------------------------------------------------------------------
-- watch
--------------------------------------------------------------------------------

local function note(text)
    watchLog = watchLog or {}
    if #watchLog >= MAX_WATCH then table.remove(watchLog, 1) end
    watchLog[#watchLog + 1] = ("%.1f %s"):format(GetTime(), text)
    save("watch", watchLog)
end

-- The measurements: their own list, GarrisonDB.dump.captures, so the widget lines that flood the watch log over a long
-- match cannot push them out, and a loading screen does not clear them (they are written at the next /reload or
-- logout). Kept across sessions, the oldest let go after MAX_CAPTURES.
local function measure(text)
    local db = Garrison.db()
    db.dump = type(db.dump) == "table" and db.dump or {}
    local list = type(db.dump.captures) == "table" and db.dump.captures or {}
    if #list >= MAX_CAPTURES then table.remove(list, 1) end
    list[#list + 1] = (date and date("%Y-%m-%d %H:%M:%S ") or "") .. text
    save("captures", list)
    note(text)
end

-- What the game showed for each point (its icon, its atlas, its seconds left), and the first icon change after a
-- loading screen. Not a capture decision: the Tracker decides those, and writeCaptures copies them down.
local function watchPoisNow(S)
    local chain = S.mapChain()
    local map = S.homeMapNow() or chain[1]
    if not map then return end
    local now = GetTime()
    watchPois = watchPois or {}
    local named = {}
    for _, p in ipairs(S.listPois(map)) do
        local info = not p.secret and S.scrub(p.info) or {}
        local key = tostring(info.name or p.id)
        -- two points of one name in one reading: does the game list a point's old and new state side by side?
        if named[key] then note(("two points named %s in one reading: ids %s and %s"):format(key, fmt(named[key]), fmt(p.id))) end
        named[key] = p.id
        local texture = info.textureIndex or info.atlasName
        local text = p.secret and "<secret>" or (fmt(info.textureIndex) .. "/" .. fmt(info.atlasName) .. "/" .. fmt(p.secondsLeft))
        local rec = watchPois[key]
        if not rec or rec.text ~= text then
            note(("poi %s: %s  (was %s)"):format(key, text, rec and rec.text or "nil"))
            if texture == nil then
                -- unreadable: what we had stands
                if rec then rec.text = text else watchPois[key] = { text = text } end
            else
                local changed = rec and rec.texture ~= nil and rec.texture ~= texture
                if changed and not firstChange then
                    firstChange = true
                    measure(("first icon change %.1f s after the loading screen: %s"):format(now - (S.enteredAt() or now), key))
                end
                watchPois[key] = { text = text, texture = texture }
            end
        end
    end
end

-- The captures the Tracker ended since last time, in its words: "took" when it saw the start, "took at least" when it
-- did not (under way at first sight, inside the settle window, or back after a long gap).
local function writeCaptures()
    local tracker = Garrison.Sources.tracker()
    if not (tracker and tracker.takeEvents) then return end
    for _, ev in ipairs(tracker:takeEvents()) do
        if ev.type == "capture" then
            measure(("capture took %s%.1f s: %s (%s %s, icon %s -> %s)"):format(ev.sawStart and "" or "at least ",
                ev.seconds, ev.name, ev.zone, tostring(ev.captureKind), tostring(ev.fromIcon), tostring(ev.toIcon)))
        end
    end
end

local function matchDuration()
    local ok, value = pcall(C_PvP and C_PvP.GetActiveMatchDuration or error)
    return ok and value or nil
end

-- Called by Sources.lua for each event while watching.
function Dump.watchEvent(event, ...)
    local S = Garrison.Sources
    if event == "AREA_POIS_UPDATED" then
        watchPoisNow(S)
        writeCaptures()
    elseif event == "UPDATE_UI_WIDGET" or event == "UPDATE_ALL_UI_WIDGETS" then
        watchWidgets = watchWidgets or {}
        for _, w in ipairs(S.listWidgets()) do
            local text = tostring(w.typeName) .. " " .. (w.secretInfo and "<secret>" or fmt(w.info))
            if watchWidgets[w.id] ~= text then
                watchWidgets[w.id] = text
                note(("widget %s %s"):format(fmt(w.id), text))
            end
        end
    elseif event == "CHAT_MSG_BG_SYSTEM_ALLIANCE" or event == "CHAT_MSG_BG_SYSTEM_HORDE" or event == "CHAT_MSG_BG_SYSTEM_NEUTRAL" then
        local text = ...
        note(event .. " " .. (isSecret(text) and "<secret>" or type(text) == "string" and ("%q"):format(text:sub(1, 200)) or tostring(type(text))))
    elseif event == "START_TIMER" or event == "STOP_TIMER_OF_TYPE" then
        note(event .. " " .. fmt({ ... }))
    elseif event == "PVP_MATCH_STATE_CHANGED" or event == "PVP_MATCH_ACTIVE" or event == "PVP_MATCH_COMPLETE" then
        note(event .. " " .. fmt({ ... }) .. "  duration=" .. fmt(matchDuration()))
    end
    -- a capture the poll saw between icon events is written at the next one of these, not held until the next point
    if event ~= "AREA_POIS_UPDATED" then writeCaptures() end
end

-- A new battleground (Sources.lua's reset): the per-point tracking starts over, so nothing is measured across a loading
-- screen. The watch log and the measurements stay.
function Dump.onReset()
    watchPois, watchWidgets, firstChange = nil, nil, nil
end

-- The switch: on starts a new log (the measurements in GarrisonDB.dump.captures are kept); off keeps what was logged.
-- Setting it to what it already is does nothing (the game's Settings may set a switch to its value again).
function Dump.setWatch(on)
    on = on and true or false
    if on == Garrison.Sources.isWatching() then return end
    Garrison.Sources.setWatching(on)
    if on then
        watchLog, watchPois, watchWidgets, firstChange = {}, nil, nil, nil
        local tracker = Garrison.Sources.tracker()
        if tracker and tracker.takeEvents then tracker:takeEvents() end -- nothing from before the recording
        save("watch", watchLog)
        Garrison.reply("recording: every POI icon change, widget update and battleground chat line is logged in GarrisonDB.dump.watch, "
            .. "and every capture is timed in GarrisonDB.dump.captures (written at /reload or logout)")
    else
        Garrison.reply(("recording off: %d notes kept"):format(watchLog and #watchLog or 0))
    end
end

function Dump.isWatching() return Garrison.Sources.isWatching() end

-- Everything the report and the recording wrote, gone. A recording under way goes on, into a new log.
function Dump.clear()
    local db = Garrison.db()
    db.dump = nil
    lines = nil
    watchPois, watchWidgets, firstChange = nil, nil, nil
    if Garrison.Sources.clearUnread then Garrison.Sources.clearUnread() end
    if Garrison.Sources.isWatching() then
        watchLog = {}
        save("watch", watchLog)
    else
        watchLog = nil
    end
    Garrison.reply("the record is cleared: GarrisonDB.dump is empty")
end
