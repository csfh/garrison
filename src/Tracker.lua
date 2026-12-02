-- Tracker: a snapshot of the game goes in, a list of bars comes out. Holds what has to be remembered between snapshots
-- (which objectives are being assaulted and since when). Pure: no game calls (tools/test_tracker.lua).
--
--   local tracker = Tracker.new(enabled)   `enabled` is the saved switch per kind of bar (kept by reference)
--   local bars, info = tracker:update(snapshot)
--   tracker:reset()                        a new battleground: the next reading seeds again
--   Tracker.sample()                       a few made-up bars, for the page's "show sample bars"
--
-- snapshot = {
--   now        GetTime() (the clock the bars run on)
--   stamp      when the game was last read (so a cached reading can be drawn at a later `now`; default: now)
--   zone       a Zones key, or nil (not in a battleground: no bars)
--   mapID      the map the POIs were read from; nil means "could not tell yet": the POIs are not trusted or seeded
--   pois       { { id, name, textureIndex, atlas, secondsLeft } }   (secondsLeft: > 0 only when the game gave a time)
--   widgets    { Widgets.normalize(...) }  in the game's order
--   matchState "engaged" | ... | nil      matchDuration  seconds the match has run, or nil
--   gate       { endsAt, total } | nil    the "battle begins" countdown
--   flag       { endsAt, total } | nil    the next flag's countdown after a capture (zones with `flagRespawn`)
--   faction    "alliance" | "horde" | nil  the player's side
--   limited    true when something in the game could not be read (secret in a match)
-- }
--
-- bar = { key, kind = "capture" | "timer" | "score" | "owners" | "note", label, text, side, fraction,
--         indeterminate, leftFraction, rightFraction, items }
--   fraction: 0..1, how full the bar is (nil: no fill, just the words); `indeterminate`: full but dim, "start unknown";
--   leftFraction/rightFraction: a two-sided bar (the Alliance's side on the left); items (owners): { label, side, state }.
--
-- THE SEEDING RULE. The first POI reading after a reset (a loading screen or a /reload) only fills the cache and starts
-- nothing: a POI already being assaulted then gets a bar with no time ("?"), because the game does not say when the
-- assault began, and a full-length bar would be wrong. A countdown starts only on a change SEEN between two readings --
-- unless the game itself gives the seconds left, which is then believed at any time.

local _, Garrison = ...
local Tracker = {}
Garrison.Tracker = Tracker
Tracker.__index = Tracker

local Zones = Garrison.Zones

local MAX_BARS = 14
local MAX_ITEMS = 24

function Tracker.new(enabled)
    return setmetatable({ enabled = enabled or {}, objects = {}, order = {}, seeded = false, lastStamp = nil }, Tracker)
end

function Tracker:reset()
    self.objects, self.order, self.seeded, self.lastStamp = {}, {}, false, nil
end

local function mmss(seconds)
    seconds = math.max(0, math.floor(seconds + 0.5))
    return ("%d:%02d"):format(math.floor(seconds / 60), seconds % 60)
end
Tracker.mmss = mmss

local function opposite(side)
    if side == "alliance" then return "horde" elseif side == "horde" then return "alliance" end
    return nil
end

-- The objectives, from one reading of the POIs. Runs once per reading (stamp).
function Tracker:readPois(def, snap, stamp)
    local seen, order = {}, {}
    for _, poi in ipairs(snap.pois or {}) do
        local key = poi.name or ("poi:" .. tostring(poi.id))
        if not seen[key] then
            seen[key] = true
            order[#order + 1] = key
            local obj = self.objects[key]
            local texture = poi.textureIndex or poi.atlas
            local left = type(poi.secondsLeft) == "number" and poi.secondsLeft > 0 and poi.secondsLeft or nil
            if obj and texture == nil and not left then
                -- the icon could not be read this time (secret): what we knew stands, and nothing counts as a change
                obj.id = poi.id or obj.id
            else
                local side, state, kind = Zones.classify(def, poi)
                -- the game giving a time left says it is being counted down, whatever icon we do or do not know
                if left and state ~= "assault" then state, kind = "assault", kind or "timed" end
                if not obj then
                    -- first sight of it. Seeding or not, we did not see it change: an assault is already under way.
                    obj = { name = poi.name or key, unknown = state == "assault" }
                    self.objects[key] = obj
                elseif obj.texture == nil then
                    -- the first reading we could read at all (the seed's icon was secret): not a change we saw
                    obj.unknown = state == "assault"
                elseif obj.texture ~= texture then
                    -- a change seen between two readings
                    obj.startedAt, obj.endsAt, obj.leftMax, obj.unknown = nil, nil, nil, false
                    if state == "assault" then obj.startedAt = stamp end
                end
                obj.texture, obj.side, obj.state, obj.kind, obj.id = texture, side, state, kind, poi.id
                obj.duration = Zones.captureSeconds(def, kind)
                if state == "assault" then
                    if left then
                        -- the game's own time: believed at any time. With no length of ours the longest time seen stands in
                        obj.endsAt, obj.unknown = stamp + left, false
                        obj.leftMax = math.max(obj.leftMax or 0, left)
                        obj.duration = obj.duration or obj.leftMax
                    end
                else
                    obj.endsAt, obj.startedAt, obj.leftMax, obj.unknown = nil, nil, nil, false
                end
            end
        end
    end
    for key in pairs(self.objects) do
        if not seen[key] then self.objects[key] = nil end
    end
    self.order = order
    self.seeded = true
end

-- remaining seconds of an assault, or nil when unknown
local function remaining(obj, now)
    if obj.endsAt then return math.max(0, obj.endsAt - now) end
    if obj.startedAt and obj.duration then return math.max(0, obj.duration - (now - obj.startedAt)) end
    return nil
end

local function widgetBar(w)
    if w.kind == "double" then
        local lf = w.leftMax > 0 and math.min(1, w.left / w.leftMax) or 0
        local rf = w.rightMax > 0 and math.min(1, w.right / w.rightMax) or 0
        return { key = "widget:" .. tostring(w.id), kind = "score", label = "Score", side = "neutral",
            leftFraction = lf, rightFraction = rf, text = ("%d  %d"):format(w.left, w.right) }
    elseif w.kind == "tug" then
        local f = (w.value - w.min) / (w.max - w.min)
        f = math.max(0, math.min(1, f))
        if w.fromRight then f = 1 - f end -- (as Blizzard_UIWidgetTemplateCaptureBar: RightToLeft draws 1 - percent)
        return { key = "widget:" .. tostring(w.id), kind = "capture", label = "Capture", side = "neutral",
            leftFraction = f, rightFraction = 1 - f }
    elseif w.kind == "zones" then
        local bars = {}
        for i, z in ipairs(w.zones) do
            local f = math.max(0, math.min(1, (z.value - z.min) / (z.max - z.min)))
            bars[i] = { key = "widget:" .. tostring(w.id) .. ":" .. i, kind = "capture",
                label = z.tooltip and z.tooltip:match("^[^\n]+") or "Zone", side = "neutral",
                leftFraction = f, rightFraction = 1 - f }
        end
        return bars
    elseif w.kind == "bar" then
        local span = w.max - w.min
        local f = span > 0 and math.max(0, math.min(1, (w.value - w.min) / span)) or 0
        return { key = "widget:" .. tostring(w.id), kind = "score", label = w.text or "Bar", side = "neutral",
            fraction = f, text = ("%d/%d"):format(w.value, w.max) }
    elseif w.kind == "timer" then
        local span = w.max - w.min
        local f = span > 0 and math.max(0, math.min(1, (w.value - w.min) / span)) or 0
        return { key = "widget:" .. tostring(w.id), kind = "timer", label = w.text or "Timer", side = "neutral", fraction = f }
    elseif w.kind == "text" then
        return { key = "widget:" .. tostring(w.id), kind = "score", label = w.label and (w.label .. ": " .. w.text) or w.text,
            side = "neutral" }
    end
    return nil
end

local function iconItems(w, items)
    for _, entry in ipairs({ { w.left, "alliance" }, { w.right, "horde" } }) do
        for _, icon in ipairs(entry[1] or {}) do
            local state = icon.state == 1 and "assault" or icon.state == 2 and "held" or "unknown"
            local label = icon.tooltip and icon.tooltip:match("^[^\n]+") or "Objective"
            items[#items + 1] = { label = label, side = entry[2], state = state }
        end
    end
end

function Tracker:update(snap)
    local info = { zone = snap.zone, zoneName = nil, seeded = self.seeded, limited = snap.limited and true or false }
    local def = Zones.def(snap.zone)
    if not def then return {}, info end
    info.zoneName = def.name
    local now = snap.now
    local stamp = snap.stamp or now
    local want = self.enabled
    local function on(kind) return want[kind] ~= false end

    if snap.mapID and stamp ~= self.lastStamp then
        self:readPois(def, snap, stamp)
        self.lastStamp = stamp
        info.seeded = true
    end

    local bars = {}

    -- the gate countdown, and AV's NPC buff
    if snap.gate and on("timer") then
        local left = snap.gate.endsAt - now
        if left > 0 then
            bars[#bars + 1] = { key = "gate", kind = "timer", label = "Battle begins", side = "neutral",
                fraction = snap.gate.total and snap.gate.total > 0 and math.min(1, left / snap.gate.total) or nil,
                text = mmss(left) }
        end
    end
    if snap.flag and def.flagRespawn and on("timer") then
        local left = snap.flag.endsAt - now
        if left > 0 then
            bars[#bars + 1] = { key = "flag", kind = "timer", label = "Flag respawns", side = "neutral",
                fraction = snap.flag.total and snap.flag.total > 0 and math.min(1, left / snap.flag.total) or nil,
                text = mmss(left) }
        end
    end
    local buff = def.npcBuff
    if buff and on("timer") and snap.matchState == "engaged" and type(snap.matchDuration) == "number" then
        local left = buff.seconds - snap.matchDuration
        if left > 0 then
            local text = mmss(left)
            local enemy = opposite(snap.faction)
            if enemy then
                local fallen = 0
                for _, poi in ipairs(snap.pois or {}) do
                    if buff.destroyed[enemy][poi.id] then fallen = fallen + 1 end
                end
                text = text .. "  x" .. math.max(0, buff.stacks - fallen)
            end
            bars[#bars + 1] = { key = "npcbuff", kind = "timer", label = "NPC buff", side = "neutral",
                fraction = left / buff.seconds, text = text }
        end
    end

    -- assaults under way, soonest first
    if on("capture") then
        local list = {}
        for _, key in ipairs(self.order) do
            local obj = self.objects[key]
            if obj and obj.state == "assault" and (obj.duration or obj.endsAt) then
                list[#list + 1] = { key = key, obj = obj, left = remaining(obj, now) }
            end
        end
        table.sort(list, function(a, b)
            if (a.left == nil) ~= (b.left == nil) then return a.left ~= nil end
            if a.left ~= b.left then return a.left < b.left end
            return a.obj.name < b.obj.name
        end)
        for _, entry in ipairs(list) do
            local obj = entry.obj
            local bar = { key = "poi:" .. entry.key, kind = "capture", label = obj.name, side = obj.side or "neutral" }
            if entry.left then
                bar.fraction = obj.duration and obj.duration > 0 and (1 - entry.left / obj.duration) or 0
                bar.fraction = math.max(0, math.min(1, bar.fraction))
                bar.text = mmss(entry.left)
            else
                bar.indeterminate, bar.text = true, "?"
            end
            bars[#bars + 1] = bar
        end
    end

    -- the game's own widgets: score, status bars, timers
    local items = {}
    for _, w in ipairs(snap.widgets or {}) do
        if w.kind == "icons" then
            iconItems(w, items)
        else
            local made = widgetBar(w)
            if made and made.kind then made = { made } end -- (one bar, or a list of them)
            for _, bar in ipairs(made or {}) do
                if on(bar.kind) then bars[#bars + 1] = bar end
            end
        end
    end

    -- who holds what
    if on("owners") then
        for _, key in ipairs(self.order) do
            local obj = self.objects[key]
            if obj then items[#items + 1] = { label = obj.name, side = obj.side or "neutral", state = obj.state } end
        end
        if #items > 0 then
            while #items > MAX_ITEMS do items[#items] = nil end
            bars[#bars + 1] = { key = "owners", kind = "owners", label = def.name, side = "neutral", items = items }
        end
    end

    while #bars > MAX_BARS do bars[#bars] = nil end
    if snap.limited then
        bars[#bars + 1] = { key = "note", kind = "note", label = "Some data is hidden in this match", side = "neutral" }
    end
    return bars, info
end

-- Made-up bars, shown by the page's sample button and while the stack is unlocked outside a battleground.
function Tracker.sample()
    return {
        { key = "s:gate", kind = "timer", label = "Battle begins", side = "neutral", fraction = 0.6, text = "0:36" },
        { key = "s:gy", kind = "capture", label = "Stonehearth Graveyard", side = "alliance", fraction = 0.7, text = "1:30" },
        { key = "s:tw", kind = "capture", label = "Iceblood Tower", side = "horde", fraction = 0.25, text = "3:45" },
        { key = "s:unk", kind = "capture", label = "Frostwolf Graveyard", side = "horde", indeterminate = true, text = "?" },
        { key = "s:score", kind = "score", label = "Reinforcements", side = "neutral", leftFraction = 0.8, rightFraction = 0.55,
            text = "400  275" },
        { key = "s:owners", kind = "owners", label = "Sample", side = "neutral", items = {
            { label = "Stonehearth Graveyard", side = "alliance", state = "held" },
            { label = "Iceblood Tower", side = "horde", state = "assault" },
            { label = "Frostwolf Graveyard", side = "horde", state = "held" },
            { label = "Dun Baldar North Bunker", side = "alliance", state = "held" },
            { label = "Unknown", side = "neutral", state = "unknown" },
        } },
    }
end
