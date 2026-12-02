-- Dump: what the game says about the battleground you are in, so the tables in Zones.lua can be checked and corrected
-- from what really is there instead of from other addons' numbers.
--
--   /garrison dump     one report: the instance and map, the match, every widget in the sets we read, every POI
--                      (with its icon index, atlas and seconds left, and how Zones.lua classifies it), and the bars we draw
--   /garrison watch    switches a log on: from then on every POI icon change, every widget update and the battleground's
--                      chat lines are noted (the lines show whether the text is a secret value in a match)
--
-- Both print a short summary to the chat and keep the full text in GarrisonDB.dump (lines, and the watch log in
-- watch). The game writes saved variables when it logs out or reloads, so after a match: /reload, then read
-- WTF/Account/<account>/SavedVariables/Garrison.lua.
--
-- Nothing here changes anything, and it is the only code that shows the game's raw values: a secret one is shown as
-- <secret>, never compared or joined.

local _, Garrison = ...
local Dump = {}
Garrison.Dump = Dump

local MAX_LINES = 700
local MAX_WATCH = 500

local lines
local watchLog, watchPois, watchWidgets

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
    if def and def.mapHint then add("Zones.lua's mapHint for this zone: " .. def.mapHint) end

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
        add("    " .. fmt(info))
        local reads = w.typeName and Garrison.Widgets.reads(w.typeName)
        add("    read as: " .. (not reads and "NO: no reader for this type" or not info and "NO: the game's getter (" .. Garrison.Widgets.getterName(w.typeName) .. ") gave nothing" or "yes"))
    end
    if #widgets == 0 then add("(no widgets in the sets we read)") end

    add("--- POIs")
    local map = S.homeMapNow and S.homeMapNow() or chain[1]
    add("reading map: " .. tostring(map))
    for _, p in ipairs(S.listPois(map)) do
        local info = p.info
        local scrubbed = S.scrub(info) or {}
        local side, state, kind = Garrison.Zones.classify(def, { textureIndex = scrubbed.textureIndex, atlas = scrubbed.atlasName })
        add(("poi #%s %s  icon=%s atlas=%s faction=%s timed=%s secondsLeft=%s   -> %s, %s%s"):format(fmt(p.id), fmt(info.name),
            fmt(info.textureIndex), fmt(info.atlasName), fmt(info.factionID), fmt(p.timed), fmt(p.secondsLeft),
            tostring(side), state, kind and (", " .. kind) or ""))
        add("    " .. fmt(info))
    end

    add("--- bars drawn now")
    for _, bar in ipairs(Garrison.Bars and Garrison.Bars.shown() or {}) do
        add(("bar %s  kind=%s label=%s text=%s side=%s"):format(bar.key, bar.kind, fmt(bar.label), fmt(bar.text), tostring(bar.side)))
    end

    save("lines", lines)
    Garrison.reply(("dump: %d lines kept in GarrisonDB.dump (written at /reload or logout); %d widgets, %s"):format(#lines, #widgets,
        "icons and seconds left are in the POI lines"))
    -- the headline to the chat, so it is useful at once
    for i = 1, math.min(6, #lines) do print("  " .. lines[i]) end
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

-- Called by Sources.lua for each event while watching.
function Dump.watchEvent(event, ...)
    local S = Garrison.Sources
    if event == "AREA_POIS_UPDATED" then
        local chain = S.mapChain()
        local map = S.homeMapNow and S.homeMapNow() or chain[1]
        if not map then return end
        watchPois = watchPois or {}
        for _, p in ipairs(S.listPois(map)) do
            local info = S.scrub(p.info) or {}
            local key = tostring(info.name or p.id)
            local now = fmt(info.textureIndex) .. "/" .. fmt(info.atlasName) .. "/" .. fmt(p.secondsLeft)
            if watchPois[key] ~= now then
                note(("poi %s: %s  (was %s)"):format(key, now, tostring(watchPois[key])))
                watchPois[key] = now
            end
        end
    elseif event == "UPDATE_UI_WIDGET" or event == "UPDATE_ALL_UI_WIDGETS" then
        watchWidgets = watchWidgets or {}
        for _, w in ipairs(S.listWidgets()) do
            local text = tostring(w.typeName) .. " " .. fmt(w.info)
            if watchWidgets[w.id] ~= text then
                watchWidgets[w.id] = text
                note(("widget %s %s"):format(fmt(w.id), text))
            end
        end
    elseif event == "CHAT_MSG_BG_SYSTEM_ALLIANCE" or event == "CHAT_MSG_BG_SYSTEM_HORDE" or event == "CHAT_MSG_BG_SYSTEM_NEUTRAL" then
        local text = ...
        note(event .. " " .. (isSecret(text) and "<secret>" or type(text) == "string" and ("%q"):format(text:sub(1, 200)) or tostring(type(text))))
    elseif event == "START_TIMER" or event == "STOP_TIMER_OF_TYPE" or event == "PVP_MATCH_STATE_CHANGED"
        or event == "PVP_MATCH_ACTIVE" or event == "PVP_MATCH_COMPLETE" then
        note(event .. " " .. fmt({ ... }))
    end
end

function Dump.toggleWatch()
    local on = not Garrison.Sources.isWatching()
    Garrison.Sources.setWatching(on)
    if on then
        watchLog, watchPois, watchWidgets = {}, nil, nil
        save("watch", watchLog)
        Garrison.reply("watching: every POI icon change, widget update and battleground chat line is logged in GarrisonDB.dump.watch (written at /reload)")
    else
        Garrison.reply(("watch off: %d notes kept"):format(watchLog and #watchLog or 0))
    end
end
