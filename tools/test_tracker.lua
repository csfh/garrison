-- Tracker: snapshots in, bars out; the seeding rule above all. Pure. Run: lua5.1 tools/test_tracker.lua
local here = (arg and arg[0] or ""):match("^(.*)/[^/]*$") or "."
local src = here .. "/../src/"
local pass, fail = 0, 0
local function check(ok, what) if ok then pass = pass + 1 else fail = fail + 1; print("FAIL: " .. what) end end
local function is(got, want, what) check(got == want, what .. " (got " .. tostring(got) .. ", want " .. tostring(want) .. ")") end
local function near(got, want, what) check(type(got) == "number" and math.abs(got - want) < 1e-6, what .. " (got " .. tostring(got) .. ", want " .. tostring(want) .. ")") end

local G = {}
for _, f in ipairs({ "Zones.lua", "Widgets.lua", "Tracker.lua" }) do assert(loadfile(src .. f))("Garrison", G) end
local Tracker = G.Tracker

local function find(bars, key) for _, b in ipairs(bars) do if b.key == key then return b end end end
local function ofKind(bars, kind) local n = 0; for _, b in ipairs(bars) do if b.kind == kind then n = n + 1 end end return n end

local function snap(t)
    local s = { now = 100, zone = "av", mapID = 1459, pois = {}, widgets = {} }
    for k, v in pairs(t or {}) do s[k] = v end
    return s
end
local function poi(name, texture, extra)
    local p = { id = 1, name = name, textureIndex = texture }
    for k, v in pairs(extra or {}) do p[k] = v end
    return p
end

-- no zone, no bars
local t = Tracker.new({})
local bars, info = t:update(snap({ zone = false }))
is(#bars, 0, "not in a battleground: no bars"); check(not info.zone, "info.zone empty")
bars = t:update(snap({ zone = "nope" }))
is(#bars, 0, "unknown zone key: no bars")

-- THE SEEDING RULE: contested at the first reading -> unknown start, no countdown
t = Tracker.new({})
bars = t:update(snap({ now = 100, pois = { poi("Stonehearth Graveyard", 4) } }))
local b = find(bars, "poi:Stonehearth Graveyard")
check(b ~= nil, "a POI already contested at the first reading still gets a bar")
check(b and b.indeterminate == true, "... an unknown-start bar")
is(b and b.text, "?", "... showing ?")
is(b and b.fraction, nil, "... with no fraction")
is(b and b.side, "alliance", "... on the assaulting side")
bars = t:update(snap({ now = 160, stamp = 160, pois = { poi("Stonehearth Graveyard", 4) } }))
b = find(bars, "poi:Stonehearth Graveyard")
check(b and b.indeterminate == true, "a minute later, still unknown: nothing ever starts it")

-- a change seen between two readings starts the countdown
t = Tracker.new({})
bars = t:update(snap({ now = 100, pois = { poi("Iceblood Tower", 8) } })) -- 8: not a contested icon
check(find(bars, "poi:Iceblood Tower") == nil, "a settled POI has no capture bar")
bars = t:update(snap({ now = 110, stamp = 110, pois = { poi("Iceblood Tower", 12) } }))
b = find(bars, "poi:Iceblood Tower")
check(b ~= nil and not b.indeterminate, "a POI that turns contested starts a countdown")
near(b.fraction, 0, "it starts empty"); is(b.text, "5:01", "AV tower: 301 s"); is(b.side, "horde", "assaulted by the Horde")
bars = t:update(snap({ now = 210, pois = { poi("Iceblood Tower", 12) } })) -- same reading, drawn 100 s later
b = find(bars, "poi:Iceblood Tower")
near(b.fraction, 100 / 301, "a cached reading drawn later keeps counting"); is(b.text, "3:21", "3:21 left")
bars = t:update(snap({ now = 500, pois = { poi("Iceblood Tower", 12) } }))
b = find(bars, "poi:Iceblood Tower")
near(b.fraction, 1, "past the end it sits full"); is(b.text, "0:00", "at 0:00")
bars = t:update(snap({ now = 520, stamp = 520, pois = { poi("Iceblood Tower", 8) } }))
check(find(bars, "poi:Iceblood Tower") == nil, "the bar goes when the POI settles")

-- the other side takes over: a new countdown
t = Tracker.new({})
t:update(snap({ now = 100, pois = { poi("Frostwolf Graveyard", 8) } }))
t:update(snap({ now = 110, stamp = 110, pois = { poi("Frostwolf Graveyard", 14) } }))
bars = t:update(snap({ now = 200, stamp = 200, pois = { poi("Frostwolf Graveyard", 14) } }))
near(find(bars, "poi:Frostwolf Graveyard").fraction, 90 / 301, "same icon again: the countdown goes on")
bars = t:update(snap({ now = 210, stamp = 210, pois = { poi("Frostwolf Graveyard", 4) } }))
b = find(bars, "poi:Frostwolf Graveyard")
near(b.fraction, 0, "a new assault restarts it"); is(b.side, "alliance", "for the new side")

-- an unknown-start bar becomes timed when the icon changes to another assault
t = Tracker.new({})
t:update(snap({ now = 100, pois = { poi("X Graveyard", 4) } }))
bars = t:update(snap({ now = 150, stamp = 150, pois = { poi("X Graveyard", 14) } }))
check(not find(bars, "poi:X Graveyard").indeterminate, "a seen change out of an unknown start is timed")

-- the game's own seconds are believed, even at the first reading
t = Tracker.new({})
bars = t:update(snap({ now = 100, pois = { poi("Stonehearth Graveyard", 4, { secondsLeft = 90 }) } }))
b = find(bars, "poi:Stonehearth Graveyard")
check(b and not b.indeterminate, "secondsLeft makes an unknown start known"); is(b.text, "1:30", "90 s left")
near(b.fraction, 1 - 90 / 301, "against the zone's length")
bars = t:update(snap({ now = 130, stamp = 100, pois = { poi("Stonehearth Graveyard", 4, { secondsLeft = 90 }) } }))
is(find(bars, "poi:Stonehearth Graveyard").text, "1:00", "counts down from when it was read")
bars = t:update(snap({ now = 140, stamp = 140, pois = { poi("Stonehearth Graveyard", 4, { secondsLeft = 0 }) } }))
check(find(bars, "poi:Stonehearth Graveyard") ~= nil, "a later 0 does not drop the bar")

-- a map that could not be told: POIs are not read, and nothing is seeded
t = Tracker.new({})
bars, info = t:update(snap({ mapID = false, pois = { poi("Stonehearth Graveyard", 4) } }))
check(find(bars, "poi:Stonehearth Graveyard") == nil, "no map: the POIs are not trusted")
is(info.seeded, false, "not seeded")
t:update(snap({ now = 101, stamp = 101, mapID = 1459, pois = { poi("Stonehearth Graveyard", 8) } })) -- the real first reading
bars = t:update(snap({ now = 110, stamp = 110, pois = { poi("Stonehearth Graveyard", 4) } }))
check(find(bars, "poi:Stonehearth Graveyard") and not find(bars, "poi:Stonehearth Graveyard").indeterminate,
    "the first reading WITH a map is the seed, so a change after it is timed")

-- reset seeds again
t = Tracker.new({})
t:update(snap({ now = 100, pois = { poi("A Tower", 8) } }))
t:update(snap({ now = 110, stamp = 110, pois = { poi("A Tower", 9) } }))
t:reset()
bars = t:update(snap({ now = 120, stamp = 120, pois = { poi("A Tower", 9) } }))
check(find(bars, "poi:A Tower").indeterminate == true, "after reset an assault under way is unknown again")

-- a POI that first appears mid-match already contested is unknown, not timed
t = Tracker.new({})
t:update(snap({ now = 100, pois = { poi("A Tower", 8) } }))
bars = t:update(snap({ now = 110, stamp = 110, pois = { poi("A Tower", 8), poi("B Tower", 9) } }))
check(find(bars, "poi:B Tower").indeterminate == true, "a new POI that is already contested: unknown")

-- a mine has no countdown but is in the owners row
t = Tracker.new({})
t:update(snap({ now = 100, pois = { poi("Irondeep Mine", 2) } }))
bars = t:update(snap({ now = 110, stamp = 110, pois = { poi("Irondeep Mine", 17) } }))
check(find(bars, "poi:Irondeep Mine") == nil, "a mine assault has no bar here")
local owners = find(bars, "owners")
check(owners ~= nil and owners.items[1].label == "Irondeep Mine" and owners.items[1].state == "assault", "but it is in the owners row")
is(owners.items[1].side, "alliance", "with the assaulting side")

-- the owners row: unknown objects stay visible and neutral
t = Tracker.new({})
bars = t:update(snap({ pois = { poi("Mystery Camp", 999), poi("Horde Flag", 998, { atlas = "poi-horde" }) } }))
owners = find(bars, "owners")
is(#owners.items, 2, "both listed"); is(owners.items[1].side, "neutral", "an unknown icon is neutral")
is(owners.items[1].state, "unknown", "and unknown"); is(owners.items[2].side, "horde", "an atlas naming a side is used")

-- duplicates by name count once; a missing name falls back to the id
t = Tracker.new({})
bars = t:update(snap({ pois = { { id = 5, textureIndex = 8 }, { id = 5, textureIndex = 8 }, poi("Same", 8), poi("Same", 8) } }))
is(#find(bars, "owners").items, 2, "one per name or id")
is(find(bars, "owners").items[1].label, "poi:5", "no name: the key stands in")

-- switches
t = Tracker.new({ capture = false })
t:update(snap({ now = 100, pois = { poi("T", 8) } }))
bars = t:update(snap({ now = 110, stamp = 110, pois = { poi("T", 9) } }))
is(ofKind(bars, "capture"), 0, "capture off: no capture bars")
check(find(bars, "owners") ~= nil, "owners still on")
t = Tracker.new({ owners = false })
bars = t:update(snap({ pois = { poi("T", 8) } }))
check(find(bars, "owners") == nil, "owners off")

-- the gate countdown
t = Tracker.new({})
bars = t:update(snap({ now = 100, gate = { endsAt = 130, total = 120 } }))
b = find(bars, "gate")
is(b.text, "0:30", "gate: 30 s left"); near(b.fraction, 0.25, "against the total"); is(b.label, "Battle begins", "label")
bars = t:update(snap({ now = 131, gate = { endsAt = 130, total = 120 } }))
check(find(bars, "gate") == nil, "no gate bar once it has passed")
t = Tracker.new({ timer = false })
bars = t:update(snap({ now = 100, gate = { endsAt = 130, total = 120 } }))
check(find(bars, "gate") == nil, "timer off")

-- AV's NPC buff
t = Tracker.new({})
bars = t:update(snap({ matchState = "engaged", matchDuration = 300 }))
b = find(bars, "npcbuff")
is(b.text, "15:00", "1200 - 300 = 15:00 (no faction: no stacks)"); near(b.fraction, 900 / 1200, "fraction")
bars = t:update(snap({ matchState = "engaged", matchDuration = 300, faction = "alliance",
    pois = { poi("a", 8, { id = 1362 }), poi("b", 8, { id = 1377 }), poi("c", 8, { id = 1352 }) } }))
is(find(bars, "npcbuff").text, "15:00  x2", "two Horde towers down: 4 - 2 (the Alliance bunker does not count for an Alliance player)")
bars = t:update(snap({ matchState = "engaged", matchDuration = 300, faction = "horde",
    pois = { poi("a", 8, { id = 1362 }), poi("c", 8, { id = 1352 }) } }))
is(find(bars, "npcbuff").text, "15:00  x3", "a Horde player counts the Alliance bunkers")
check(find(t:update(snap({ matchState = "waiting", matchDuration = 300 })), "npcbuff") == nil, "only while the match is engaged")
check(find(Tracker.new({}):update(snap({ matchState = "engaged", matchDuration = 1300 })), "npcbuff") == nil, "gone after 20 minutes")
check(find(Tracker.new({}):update(snap({ zone = "ab", matchState = "engaged", matchDuration = 100 })), "npcbuff") == nil, "AV only")
check(find(Tracker.new({}):update(snap({ matchState = "engaged" })), "npcbuff") == nil, "no duration ever, no bar")

-- the buff hangs on the match's start: it runs between readings and through one with no duration, and never counts up
t = Tracker.new({})
t:update(snap({ now = 100, stamp = 100, matchState = "engaged", matchDuration = 300 }))         -- start: 100 - 300 = -200 (or up to 1 s later)
bars = t:update(snap({ now = 110, stamp = 110, matchState = "engaged" }))                       -- a reading with no duration
is(find(bars, "npcbuff") and find(bars, "npcbuff").text, "14:50", "it runs on through a reading with no duration")
t:update(snap({ now = 110.6, stamp = 110.6, matchState = "engaged", matchDuration = 311 })) -- start -200.4: earlier
near(t.matchStart, -200.4, "a reading that puts the start earlier moves it")
bars = t:update(snap({ now = 112, stamp = 112, matchState = "engaged", matchDuration = 311 }))   -- start -199: later, but within the slack
near(t.matchStart, -200.4, "one that puts it a little later does not (the duration rounds down)")
local before = find(bars, "npcbuff").fraction
bars = t:update(snap({ now = 113, stamp = 113, matchState = "engaged", matchDuration = 312 }))
check(find(bars, "npcbuff").fraction <= before, "the fill never goes back up")
t:update(snap({ now = 120, stamp = 120, matchState = "engaged", matchDuration = 5 }))           -- the clock started over
near(t.matchStart, 115, "a clock that started over is taken as it is")
bars = t:update(snap({ now = 121, stamp = 121, matchState = "waiting", matchDuration = 6 }))
check(find(bars, "npcbuff") == nil, "not engaged: no buff, whatever was anchored")

-- widgets
t = Tracker.new({})
bars = t:update(snap({ widgets = {
    { kind = "double", id = 10, left = 400, leftMax = 500, right = 250, rightMax = 500 },
    { kind = "bar", id = 11, min = 0, max = 200, value = 50, text = "Resources" },
    { kind = "tug", id = 12, min = 0, max = 100, value = 25 },
    { kind = "timer", id = 13, min = 0, max = 600, value = 150, text = "Time left" },
    { kind = "text", id = 14, text = "Reinforcements 600", label = nil },
    { kind = "icons", id = 15, left = { { state = 2, tooltip = "Mine\nHeld" } }, right = { { state = 1, tooltip = "Farm" } } },
} }))
b = find(bars, "widget:10")
is(b.kind, "score", "double -> score"); near(b.leftFraction, 0.8, "left 400/500"); near(b.rightFraction, 0.5, "right 250/500"); is(b.text, "400  250", "text")
b = find(bars, "widget:11"); near(b.fraction, 0.25, "status bar 50/200"); is(b.label, "Resources", "its label"); is(b.text, "50/200", "its text")
b = find(bars, "widget:12"); is(b.kind, "capture", "tug -> capture kind")
near(b.leftFraction, 0.75, "tug: the marker a quarter from the left, the Alliance's share is the rest"); near(b.rightFraction, 0.25, "tug: the Horde's")
b = find(bars, "widget:13"); is(b.kind, "timer", "timer widget"); near(b.fraction, 0.25, "its fraction")
is(b.text, "2:30", "a header timer shows value - min as the time left")
b = find(bars, "widget:14"); is(b.label, "Reinforcements 600", "text row"); is(b.fraction, nil, "no fill")
owners = find(bars, "owners")
is(#owners.items, 2, "icon rows feed the owners row"); is(owners.items[1].side, "alliance", "left row = Alliance")
is(owners.items[1].state, "held", "iconState 2 = held"); is(owners.items[1].label, "Mine", "first line of the tooltip")
is(owners.items[2].side, "horde", "right row = Horde"); is(owners.items[2].state, "assault", "iconState 1 = assault")
t = Tracker.new({ score = false })
bars = t:update(snap({ widgets = { { kind = "double", id = 10, left = 1, leftMax = 2, right = 1, rightMax = 2 } } }))
check(find(bars, "widget:10") == nil, "score off hides score widgets")
t = Tracker.new({ capture = false })
bars = t:update(snap({ widgets = { { kind = "tug", id = 12, min = 0, max = 100, value = 25 } } }))
check(find(bars, "widget:12") == nil, "capture off hides the tug bar")

-- fill direction: a bar the game fills from the right is mirrored
t = Tracker.new({})
bars = t:update(snap({ widgets = { { kind = "tug", id = 12, min = 0, max = 100, value = 25, fromRight = true } } }))
near(find(bars, "widget:12").leftFraction, 0.25, "a right-to-left tug is mirrored")
bars = t:update(snap({ widgets = { { kind = "tug", id = 12, min = 0, max = 100, value = 0, label = "Mage Tower" } } }))
near(find(bars, "widget:12").leftFraction, 1, "the marker at the left end: all the Alliance's")
is(find(bars, "widget:12").label, "Mage Tower", "a tug's own label")
bars = t:update(snap({ widgets = { { kind = "timer", id = 13, min = 0, max = 600, value = 700 } } }))
is(find(bars, "widget:13").text, "10:00", "a header timer past its range is clamped"); near(find(bars, "widget:13").fraction, 1, "full")
bars = t:update(snap({ widgets = { { kind = "timer", id = 13, min = 60, max = 600, value = 90 } } }))
is(find(bars, "widget:13").text, "0:30", "counted from its min")

-- a zone-control widget gives one capture bar per zone
bars = t:update(snap({ widgets = { { kind = "zones", id = 13, zones = {
    { value = 20, min = 0, max = 100, tooltip = "North\nmore" }, { value = 90, min = 0, max = 100 } } } } }))
b = find(bars, "widget:13:1"); check(b and b.kind == "capture", "zone 1 is a capture bar")
is(b.label, "North", "zone label is the tooltip's first line"); near(b.leftFraction, 0.2, "zone 1 fill")
near(find(bars, "widget:13:2").leftFraction, 0.9, "zone 2 fill")

-- zero maxima do not divide by zero
t = Tracker.new({})
bars = t:update(snap({ widgets = { { kind = "bar", id = 1, min = 5, max = 5, value = 5 }, { kind = "double", id = 2, left = 0, leftMax = 0, right = 0, rightMax = 0 } } }))
near(find(bars, "widget:1").fraction, 0, "empty range: 0"); near(find(bars, "widget:2").leftFraction, 0, "0/0: 0")

-- limited
t = Tracker.new({})
bars, info = t:update(snap({ limited = true }))
check(find(bars, "note") ~= nil and info.limited, "limited adds a note")
bars = t:update(snap({ limited = false }))
check(find(bars, "note") == nil, "no note otherwise")

-- order: gate, buff, captures by time left (unknown last), widgets, owners
t = Tracker.new({})
t:update(snap({ now = 100, pois = { poi("Zed", 8), poi("Amy", 8), poi("Bob", 8), poi("Old", 9) } }))
t:update(snap({ now = 110, stamp = 110, matchState = "engaged", matchDuration = 10, gate = { endsAt = 150, total = 60 },
    pois = { poi("Zed", 9), poi("Amy", 9), poi("Bob", 8), poi("Old", 9) } }))
t:update(snap({ now = 130, stamp = 130, pois = { poi("Zed", 9), poi("Amy", 9), poi("Bob", 9), poi("Old", 9) } })) -- Bob starts later
bars = t:update(snap({ now = 130, matchState = "engaged", matchDuration = 30, gate = { endsAt = 150, total = 60 },
    widgets = { { kind = "double", id = 10, left = 1, leftMax = 2, right = 1, rightMax = 2 } } }))
local keys = {}
for _, x in ipairs(bars) do keys[#keys + 1] = x.key end
is(table.concat(keys, ","), "gate,npcbuff,poi:Amy,poi:Zed,poi:Bob,poi:Old,widget:10,owners", "gate, buff, captures soonest first (unknown last), widgets, owners")

-- the cap
t = Tracker.new({})
local many = {}
for i = 1, 30 do many[i] = { kind = "text", id = i, text = "row " .. i } end
bars = t:update(snap({ widgets = many }))
is(#bars, 14, "at most 14 bars")
t = Tracker.new({})
many = {}
for i = 1, 40 do many[i] = poi("P" .. i, 8, { id = i }) end
owners = find(t:update(snap({ pois = many })), "owners")
is(#owners.items, 24, "at most 24 owner dots")

-- readings are told apart by their serial: two in one frame share a stamp and both count; a cached one is read once
t = Tracker.new({})
t:update(snap({ now = 90, stamp = 90, serial = 1, pois = { poi("Tower", 8) } }))
t:update(snap({ now = 100, stamp = 100, serial = 2, pois = { poi("Tower", 8) } }))
bars = t:update(snap({ now = 100, stamp = 100, serial = 3, pois = { poi("Tower", 9) } }))
b = find(bars, "poi:Tower")
check(b and not b.indeterminate, "a second reading in the same frame (same stamp, new serial) is read")
bars = t:update(snap({ now = 101, stamp = 100, serial = 3, pois = { poi("Tower", 8) } }))
check(find(bars, "poi:Tower") ~= nil, "the same serial again is not read again, even with other POIs")
bars = t:update(snap({ now = 102, stamp = 102, serial = 4, pois = { poi("Tower", 8) } }))
check(find(bars, "poi:Tower") == nil, "a new serial is read")

-- settling: a change within 2 s of the seed is first sight (?); later it is timed; the game's own time still wins
t = Tracker.new({})
t:update(snap({ now = 100, stamp = 100, pois = { poi("Tower", 8) } }))
bars = t:update(snap({ now = 101, stamp = 101, pois = { poi("Tower", 9) } }))
check(find(bars, "poi:Tower") and find(bars, "poi:Tower").indeterminate, "a change 1 s after the seed: ?")
bars = t:update(snap({ now = 104, stamp = 104, pois = { poi("Tower", 12) } }))
check(find(bars, "poi:Tower") and not find(bars, "poi:Tower").indeterminate, "a ? that changes side later is timed")
t = Tracker.new({})
t:update(snap({ now = 100, stamp = 100, pois = { poi("Tower", 8) } }))
bars = t:update(snap({ now = 103, stamp = 103, pois = { poi("Tower", 9) } }))
check(find(bars, "poi:Tower") and not find(bars, "poi:Tower").indeterminate, "a change 3 s after the seed: timed")
t = Tracker.new({})
t:update(snap({ now = 100, stamp = 100, pois = { poi("Tower", 8) } }))
bars = t:update(snap({ now = 101, stamp = 101, pois = { poi("Tower", 9, { secondsLeft = 120 }) } }))
is(find(bars, "poi:Tower") and find(bars, "poi:Tower").text, "2:00", "inside the window the game's own time still wins")

-- the match is over: no capture, flag or NPC-buff countdowns; the widgets and the owners row stay; nil is not over
for _, state in ipairs({ "postround", "complete" }) do
    t = Tracker.new({})
    t:update(snap({ now = 100, stamp = 100, pois = { poi("Tower", 8) } }))
    bars = t:update(snap({ now = 110, stamp = 110, matchState = state, matchDuration = 500, pois = { poi("Tower", 9) },
        flag = { endsAt = 120, total = 12 }, widgets = { { kind = "text", id = 5, text = "Victory" } } }))
    check(find(bars, "poi:Tower") == nil, state .. ": no capture countdown")
    check(find(bars, "npcbuff") == nil, state .. ": no NPC buff")
    check(find(bars, "owners") ~= nil and find(bars, "widget:5") ~= nil, state .. ": the owners row and the widgets stay")
    bars = t:update(snap({ zone = "wsg", now = 111, stamp = 111, matchState = state, flag = { endsAt = 120, total = 12 } }))
    check(find(bars, "flag") == nil, state .. ": no flag countdown")
end
t = Tracker.new({})
bars = t:update(snap({ zone = "wsg", now = 111, stamp = 111, flag = { endsAt = 120, total = 12 } }))
check(find(bars, "flag") ~= nil, "no match state known: the flag countdown shows")

-- missing points: kept as they were for 3 s, in their place; a change after a gap began when it went missing
local function seeded()
    local tr = Tracker.new({})
    tr:update(snap({ now = 100, stamp = 100, pois = { poi("Aid", 8), poi("Tower", 8), poi("Zed", 8) } }))
    tr:update(snap({ now = 110, stamp = 110, pois = { poi("Aid", 8), poi("Tower", 9), poi("Zed", 8) } })) -- timed from 110
    return tr
end
t = seeded()
bars = t:update(snap({ now = 111, stamp = 111, pois = { poi("Aid", 8), poi("Zed", 8) } }))
is(find(bars, "poi:Tower") and find(bars, "poi:Tower").text, "5:00", "missing for 1 s: kept, still counting")
bars = t:update(snap({ now = 112, stamp = 112, pois = { poi("Aid", 8), poi("Zed", 8) } }))
is(find(bars, "poi:Tower") and find(bars, "poi:Tower").text, "4:59", "missing for 2 s: kept")
is(find(bars, "owners").items[2].label, "Tower", "its dot keeps its place")
bars = t:update(snap({ now = 113, stamp = 113, pois = { poi("Aid", 8), poi("Tower", 9), poi("Zed", 8) } }))
check(find(bars, "poi:Tower") and not find(bars, "poi:Tower").indeterminate, "back, unchanged: still timed")
is(find(bars, "poi:Tower").text, "4:58", "from its first start")
t = seeded()
t:update(snap({ now = 111, stamp = 111, pois = { poi("Aid", 8), poi("Zed", 8) } }))
bars = t:update(snap({ now = 114.5, stamp = 114.5, pois = { poi("Aid", 8), poi("Zed", 8) } }))
check(find(bars, "poi:Tower") == nil, "missing 3.5 s: hidden")
is(#find(bars, "owners").items, 2, "its dot too")
bars = t:update(snap({ now = 115, stamp = 115, pois = { poi("Aid", 8), poi("Tower", 9), poi("Zed", 8) } }))
is(find(bars, "poi:Tower") and find(bars, "poi:Tower").text, "4:56", "back after 3.5 s with the same icon: it goes on (we know its start)")
t = seeded()
t:update(snap({ now = 111, stamp = 111, pois = { poi("Aid", 8), poi("Zed", 8) } }))
t:update(snap({ now = 114.5, stamp = 114.5, pois = { poi("Aid", 8), poi("Zed", 8) } }))
bars = t:update(snap({ now = 115, stamp = 115, pois = { poi("Aid", 8), poi("Tower", 12), poi("Zed", 8) } }))
check(find(bars, "poi:Tower") and find(bars, "poi:Tower").indeterminate, "back after 3.5 s with another icon: when it changed is not known (?)")
t = Tracker.new({})
t:update(snap({ now = 100, stamp = 100, pois = { poi("Aid", 8), poi("Tower", 8) } }))
t:update(snap({ now = 110, stamp = 110, pois = { poi("Aid", 8) } }))                     -- gone at 110
bars = t:update(snap({ now = 111, stamp = 111, pois = { poi("Aid", 8), poi("Tower", 12) } })) -- back, assaulted
is(find(bars, "poi:Tower") and find(bars, "poi:Tower").text, "5:00", "a change after a gap began when the point went missing")
t = seeded()
bars = t:update(snap({ now = 111, stamp = 111, pois = {} }))
is(find(bars, "poi:Tower") and find(bars, "poi:Tower").text, "5:00", "a reading with no points at all is passed over")
is(#find(bars, "owners").items, 3, "nothing let go")
-- every point out of sight for a minute (readings with none): a change seen after it is "?", not a full countdown
t = Tracker.new({})
t:update(snap({ now = 100, stamp = 100, pois = { poi("Aid", 8), poi("Tower", 8) } }))
for i = 1, 60 do t:update(snap({ now = 110 + i, stamp = 110 + i, pois = {} })) end
bars = t:update(snap({ now = 171, stamp = 171, pois = { poi("Aid", 8), poi("Tower", 12) } }))
check(find(bars, "poi:Tower") and find(bars, "poi:Tower").indeterminate, "a change after a minute of empty readings: ?")
-- settling is per point: an empty first reading, or a point that appears later, gets its own window
t = Tracker.new({})
t:update(snap({ now = 100, stamp = 100, pois = {} }))
t:update(snap({ now = 105, stamp = 105, pois = { poi("Tower", 8) } }))
bars = t:update(snap({ now = 105.5, stamp = 105.5, pois = { poi("Tower", 9) } }))
check(find(bars, "poi:Tower") and find(bars, "poi:Tower").indeterminate, "points first seen after an empty seed: a change 0.5 s later is ?")
t = Tracker.new({})
t:update(snap({ now = 100, stamp = 100, pois = { poi("Aid", 8) } }))
t:update(snap({ now = 103, stamp = 103, pois = { poi("Aid", 8), poi("Tower", 8) } }))
bars = t:update(snap({ now = 103.3, stamp = 103.3, pois = { poi("Aid", 8), poi("Tower", 9) } }))
check(find(bars, "poi:Tower") and find(bars, "poi:Tower").indeterminate, "a point that appears late: its icon filled in 0.3 s later is ?")
-- a time the game gave, once over, gives way to our own timing
t = Tracker.new({})
t:update(snap({ now = 100, stamp = 100, pois = { poi("Tower", 8) } }))
t:update(snap({ now = 110, stamp = 110, pois = { poi("Tower", 9) } }))                       -- seen: 301 s from 110
t:update(snap({ now = 111, stamp = 111, pois = { poi("Tower", 9, { secondsLeft = 10 }) } })) -- the game says 10
bars = t:update(snap({ now = 115, stamp = 115, pois = { poi("Tower", 9) } }))
is(find(bars, "poi:Tower").text, "0:06", "the game's time stands while it lasts")
bars = t:update(snap({ now = 125, stamp = 125, pois = { poi("Tower", 9) } }))
is(find(bars, "poi:Tower").text, "4:46", "once over (and a little), our own timing again, not 0:00 for minutes")
-- an index that cannot be read is not replaced by the atlas (that would look like a change)
t = Tracker.new({})
t:update(snap({ now = 100, stamp = 100, pois = { poi("Tower", 8, { atlas = "poi-tower" }) } }))
t:update(snap({ now = 110, stamp = 110, pois = { poi("Tower", 9, { atlas = "poi-tower" }) } }))
t:update(snap({ now = 120, stamp = 120, pois = { poi("Tower", nil, { atlas = "poi-tower" }) } }))
bars = t:update(snap({ now = 121, stamp = 121, pois = { poi("Tower", 9, { atlas = "poi-tower" }) } }))
is(find(bars, "poi:Tower").text, "4:50", "an unreadable index for one reading: the countdown goes on")
t = Tracker.new({})
t:update(snap({ now = 100, stamp = 100, pois = { poi("Aid", 8), poi("Tower", 8) } }))
t:update(snap({ now = 101, stamp = 101, pois = { poi("Aid", 8) } }))                     -- gone inside the settle window
bars = t:update(snap({ now = 104, stamp = 104, pois = { poi("Aid", 8), poi("Tower", 12) } }))
check(find(bars, "poi:Tower") and find(bars, "poi:Tower").indeterminate, "a gap that began inside the settle window: ?")

-- countdown text rounds up: 0:00 only when the time is up
is(Tracker.mmss(0.4), "0:01", "0.4 s left shows 0:01"); is(Tracker.mmss(12 + 1e-9), "0:12", "float noise does not add a second")
is(Tracker.mmss(59.2), "1:00", "59.2 s shows 1:00"); is(Tracker.mmss(0), "0:00", "0 shows 0:00")

-- a countdown the game timed stands through readings that give no time, while the icon is the same
t = Tracker.new({})
t:update(snap({ now = 100, stamp = 100, pois = { poi("Gold Mine", 77) } }))                         -- 77: an icon not in any table
t:update(snap({ now = 100, stamp = 100.5, serial = "a", pois = { poi("Gold Mine", 77, { secondsLeft = 40 }) } }))
bars = t:update(snap({ now = 105.5, stamp = 105.5, serial = "b", pois = { poi("Gold Mine", 77) } })) -- no time now
b = find(bars, "poi:Gold Mine")
check(b and not b.indeterminate, "the game's countdown stands when a reading gives no time")
is(b and b.text, "0:35", "and keeps counting from the game's time"); near(b and b.fraction, 5 / 40, "against the longest time the game gave")
bars = t:update(snap({ now = 140, stamp = 140, serial = "c", pois = { poi("Gold Mine", 77) } }))
check(find(bars, "poi:Gold Mine") ~= nil, "still there at its end")
bars = t:update(snap({ now = 143, stamp = 143, serial = "d", pois = { poi("Gold Mine", 77) } }))
check(find(bars, "poi:Gold Mine") == nil, "gone a little past its end, when the game says nothing more")
t = Tracker.new({})
t:update(snap({ now = 100, stamp = 100, pois = { poi("Gold Mine", 77) } }))
t:update(snap({ now = 101, stamp = 101, pois = { poi("Gold Mine", 77, { secondsLeft = 40 }) } }))
bars = t:update(snap({ now = 102, stamp = 102, pois = { poi("Gold Mine", 78) } }))                  -- the icon changed: over
check(find(bars, "poi:Gold Mine") == nil, "an icon change ends a game-timed countdown at once")

-- samples
local sample = Tracker.sample()
check(#sample >= 5, "sample bars")
local kinds = {}
for _, x in ipairs(sample) do kinds[x.kind] = true; check(x.key and x.label, "sample has key and label") end
check(kinds.capture and kinds.timer and kinds.score and kinds.owners, "sample covers every kind")
is(Tracker.mmss(65), "1:05", "mmss"); is(Tracker.mmss(-3), "0:00", "mmss clamps")

print(pass .. " passed, " .. fail .. " failed")
os.exit(fail == 0 and 0 or 1)
