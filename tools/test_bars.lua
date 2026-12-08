-- The stack of bars (Bars.lua) on its own, with Style.lua's fonts, against stub frames: its place and size saved and put
-- back, the lock and the drag handle, growing up or down, the "at most" sign, and the game's art by name.
-- Run: lua5.1 tools/test_bars.lua
local here = (arg and arg[0] or ""):match("^(.*)/[^/]*$") or "."
local src = here .. "/../src/"
local W = dofile(here .. "/world.lua")
local pass, fail = 0, 0
local function check(ok, what) if ok then pass = pass + 1 else fail = fail + 1; print("FAIL: " .. what) end end
local function is(got, want, what) check(got == want, what .. " (got " .. tostring(got) .. ", want " .. tostring(want) .. ")") end
local function near(a, b) return type(a) == "number" and math.abs(a - b) < 1e-9 end

-- Garrison.lua, Style.lua and Bars.lua in a stub game; `layout` is the saved table the stack keeps.
local function load(opts)
    opts = opts or {}
    W.made = {}
    local frames = {}
    local env = setmetatable({
        UIParent = W.newObject("uiparent"), STANDARD_TEXT_FONT = "STANDARD",
        CreateFrame = function(kind, name, parent)
            local f = W.newObject(kind, parent)
            f.name = name
            frames[#frames + 1] = f
            return f
        end,
        CreateFont = function(name) local f = W.newObject("font"); f.name = name; return f end,
        Swatch = { Style = function(f, size) if not opts.noSwatchFile then f:SetFont(W.SWATCH_FONT, size, "OUTLINE") end end },
        C_Minimap = { GetPOITextureCoords = function(index)
            if index == 999 then return 0, 0, 0, 0 end -- (an index the sheet does not know)
            return index / 1000, (index + 1) / 1000, 0, 0.1
        end },
    }, { __index = _G })
    env._G = env
    local G = {}
    for _, file in ipairs({ "Garrison.lua", "Style.lua", "Bars.lua" }) do
        local chunk = assert(loadfile(src .. file))
        setfenv(chunk, env)
        chunk("Garrison", G)
    end
    local layout = opts.layout or {}
    local stack = G.Bars.new{ name = "GarrisonFrame", layout = function() return layout end, title = "Garrison - drag to move" }
    return { G = G, env = env, stack = stack, layout = layout, frames = frames,
        frame = function() for _, f in ipairs(frames) do if f.name == "GarrisonFrame" then return f end end end }
end

local function find(list, pred) for _, o in ipairs(list) do if pred(o) then return o end end end

--------------------------------------------------------------------------------
-- A fresh layout: the defaults, put in the saved table
--------------------------------------------------------------------------------
do
    local t = load()
    t.stack:Create()
    local L, frame = t.layout, t.frame()
    check(L.point == "TOP" and L.rel == "TOP" and L.x == 0 and L.y == -190, "a fresh install: at the top, 190 down")
    check(L.scale == 1 and L.width == 240 and L.up == false and L.locked == true, "at 100%, 240 wide, hanging down, locked")
    check(frame ~= nil, "the frame is GarrisonFrame")
    is(W.last(frame, "SetFrameStrata")[1], "MEDIUM", "at the bars' strata")
    check(W.last(frame, "SetClampedToScreen")[1] == true and W.last(frame, "SetMovable")[1] == true, "kept on the screen, movable")
    is(W.last(frame, "RegisterForDrag")[1], "LeftButton", "dragged with the left button")
    local p = W.last(frame, "SetPoint")
    check(p[1] == "TOP" and p[2] == t.env.UIParent and p[3] == "TOP" and p[4] == 0 and p[5] == -190, "placed where the layout says")
    check(frame.scale == 1 and frame.width == 240, "at its size and width")
    check(frame.mouse == false, "locked: no mouse")
    local s = t.stack:State()
    check(s.created and s.locked and not s.handleShown and not s.mouse, "State(): made, locked, no handle")
end

--------------------------------------------------------------------------------
-- A saved layout is put back as it was (the keys of 0.4.0 on, their meaning unchanged)
--------------------------------------------------------------------------------
do
    local saved = { point = "BOTTOMLEFT", rel = "BOTTOMLEFT", x = 120, y = 80, scale = 1.5, width = 300, up = true, locked = false }
    local t = load({ layout = saved })
    t.stack:Create()
    local frame = t.frame()
    local p = W.last(frame, "SetPoint")
    check(p[1] == "BOTTOMLEFT" and p[3] == "BOTTOMLEFT" and p[4] == 120 and p[5] == 80, "the saved place")
    check(frame.scale == 1.5 and frame.width == 300, "the saved size and width")
    check(frame.mouse == true and t.stack:State().handleShown, "unlocked: the mouse and the handle")
    check(t.stack:IsUp() and not t.stack:IsLocked(), "growing up, unlocked")
    check(saved.point == "BOTTOMLEFT" and saved.x == 120 and saved.scale == 1.5 and saved.width == 300, "and the table is left as it was")
end

-- nonsense in the saved table goes back to the defaults; out of range is clamped
do
    local t = load({ layout = { point = "MIDDLE", rel = 5, x = 0 / 0, y = math.huge, scale = 9, width = 20, up = "yes", locked = {} } })
    t.stack:Create()
    local L = t.layout
    check(L.point == "TOP" and L.rel == "TOP" and L.x == 0 and L.y == -190, "a place that is no place: the default")
    is(L.scale, 2, "a size past the largest: the largest"); is(L.width, 160, "a width under the narrowest: the narrowest")
    check(L.up == false and L.locked == true, "the switches back to theirs")
    local u = load({ layout = { point = "LEFT", x = 10, y = 20 } })
    u.stack:Create()
    is(u.layout.rel, "LEFT", "a point with no relative point: the same point")
end

--------------------------------------------------------------------------------
-- Dragging, the lock, the size and the reset
--------------------------------------------------------------------------------
do
    local t = load()
    t.stack:Create()
    local frame = t.frame()
    t.stack:SetLocked(false)
    check(frame.mouse and t.stack:State().handleShown and not t.layout.locked, "unlocked: the handle shows, the frame takes the mouse")
    frame.scripts.OnDragStart(frame)
    is(W.count(frame, "StartMoving"), 1, "a drag moves the frame")
    frame.savedPoint = { "TOPLEFT", t.env.UIParent, "TOPLEFT", 50, -60 }
    frame.scripts.OnDragStop(frame)
    is(W.count(frame, "StopMovingOrSizing"), 1, "and stops")
    check(t.layout.point == "TOPLEFT" and t.layout.rel == "TOPLEFT" and t.layout.x == 50 and t.layout.y == -60, "where it was dropped is saved")
    t.stack:SetLocked(true)
    check(not frame.mouse and not t.stack:State().handleShown and t.layout.locked, "locked: no handle, no mouse")
    -- a size change keeps the stack where it is on the screen
    t.stack:SetScale(2)
    check(t.layout.x == 25 and t.layout.y == -30 and t.layout.scale == 2, "twice the size: half the offsets")
    t.stack:SetScale(0.1)
    is(t.layout.scale, 0.5, "the size is kept in its range")
    t.stack:SetWidth(1000)
    is(t.layout.width, 400, "and the width in its")
    t.stack:SetWidth(250)
    is(frame.width, 250, "a width is applied")
    -- the reset: the default place, at the size there is
    t.stack:ResetPosition()
    local L = t.layout
    check(L.point == "TOP" and L.rel == "TOP" and L.x == 0 and L.y == -380, "back at the top, 190 down on the screen at 50%")
    check(L.scale == 0.5 and L.width == 250 and L.locked == true, "the size, the width and the lock stay")
    is(W.last(frame, "SetPoint")[1], "TOP", "and it goes there")
    -- the layout table replaced (a settings reset): asked again
    local u = load()
    local current = { point = "CENTER", x = 5, y = 6 }
    u.stack = u.G.Bars.new{ name = "GarrisonFrame", layout = function() return current end }
    u.stack:Create()
    current = { point = "BOTTOM", x = 1, y = 2 }
    u.stack:Layout()
    is(W.last(u.frame(), "SetPoint")[1], "BOTTOM", "Layout() asks for the table again")
end

-- the handle: the cooldown bar's ground, the loot roll's grip, and the words
do
    local t = load()
    t.stack:Create()
    local textures = {}
    for _, o in ipairs(W.made) do if o.kind == "texture" and o.atlas then textures[o.atlas] = o end end
    check(textures["UI-HUD-CoolDownManager-Bar-BG"] ~= nil, "the handle's ground: the cooldown bar's")
    local grip = textures["lootroll-resizehandle"]
    check(grip ~= nil and grip.width == 32 and grip.height == 12, "its grip: the loot roll's, at its stock size")
    local words = find(W.made, function(o) return o.kind == "fontstring" and o.text == "Garrison - drag to move" end)
    check(words ~= nil and words.fontObject == t.G.FONTS.caption, "the handle says what to do, in the caption font")
end

--------------------------------------------------------------------------------
-- The rows: hanging down, or standing up
--------------------------------------------------------------------------------
local SAMPLE = {
    { key = "gate", kind = "timer", label = "Battle begins", side = "neutral", fraction = 0.6, text = "0:36" },
    { key = "head", kind = "header", label = "Losing", text = "2", side = "horde" },
    { key = "sh", kind = "capture", label = "Stonehearth Graveyard", side = "horde", icon = 14, strong = true, fraction = 0.7, text = "1:30" },
    { key = "db", kind = "capture", label = "Dun Baldar South Bunker", side = "horde", icon = 12, strong = true, bound = true, fraction = 0.3, text = "3:31" },
    { key = "tp", kind = "capture", label = "Tower Point", side = "alliance", icon = 9, fraction = 0.25, text = "3:45" },
    { key = "fw", kind = "capture", label = "Frostwolf", side = "alliance", icon = 999, indeterminate = true, text = "?" },
    { key = "score", kind = "score", label = "Reinforcements", leftFraction = 0.8, rightFraction = 0.5, text = "400  250" },
    { key = "tug", kind = "capture", label = "Tug", side = "neutral", leftFraction = 0.75, rightFraction = 0.25, share = true },
    { key = "buff", kind = "line", label = "NPC buff in 18:20", text = "4 stacks" },
    { key = "note", kind = "note", label = "Some data is hidden", text = "" },
}

do
    local t = load()
    t.stack:Create()
    local frame = t.frame()
    t.stack:Show(SAMPLE)
    local rows = t.stack:Rows()
    is(#rows, #SAMPLE, "a row per bar")
    local total = 0
    for i, r in ipairs(rows) do
        is(r.key, SAMPLE[i].key, "in order: " .. SAMPLE[i].key)
        total = total + r.height + 3
    end
    -- heights: a header 12, a line and a note 14, the rest 18
    local by = {}
    for _, r in ipairs(rows) do by[r.key] = r end
    check(by.tug.share == true and not by.score.share, "a tug's two shares span the row; a double score keeps two halves")
    check(by.head.height == 12 and by.buff.height == 14 and by.note.height == 14 and by.sh.height == 18, "the heights by kind")
    -- hanging down: each row under the last, 3 apart; the clamp takes them in at the bottom
    local s = t.stack:State()
    check(s.clamp.top == 0 and s.clamp.bottom == -total, "hanging down: the bottom edge widens by the rows (" .. s.clamp.bottom .. ")")
    local c = W.last(frame, "SetClampRectInsets")
    check(c[3] == 0 and c[4] == -total, "and the frame is told")
    t.stack:SetUp(true)
    s = t.stack:State()
    check(s.clamp.top == total and s.clamp.bottom == 0, "standing up: the top edge widens")
    is(t.layout.up, true, "saved")
    t.stack:SetUp(false)
    -- rows anchored to the frame: down below its bottom, up above its top
    local framed = find(W.made, function(o) return o.kind == "Frame" and o.parent == frame and o.height == 18 end)
    local p = framed and framed.point
    check(p and p[1] == "TOPLEFT" and p[3] == "BOTTOMLEFT" and p[5] == -3, "the first row hangs 3 below the handle")
    t.stack:SetUp(true)
    p = framed and framed.point
    check(p and p[1] == "BOTTOMLEFT" and p[3] == "TOPLEFT" and p[5] == 3, "or stands 3 above it")
    -- Hide: no rows; Show again reuses them
    local made = #W.made
    t.stack:Hide()
    is(#t.stack:Rows(), 0, "hidden: no rows")
    check(t.stack:State().clamp.top == 0, "and nothing to clamp")
    t.stack:Show(SAMPLE)
    is(#W.made, made, "drawn again with the same rows (nothing new made)")
    -- nothing takes the mouse while locked
    for _, o in ipairs(W.made) do
        if o.kind == "Frame" or o.kind == "StatusBar" then check(o.mouse ~= true, "no row takes the mouse") end
    end
end

-- the look of each kind of row
do
    local t = load()
    t.stack:Create()
    t.stack:Show(SAMPLE)
    local by = {}
    for _, r in ipairs(t.stack:Rows()) do by[r.key] = r end
    -- a capture: the map icon, a plain fill in the capturing side's colour
    check(by.sh.framed and by.sh.icon and near(by.sh.icon[1], 0.014) and near(by.sh.icon[2], 0.015), "a capture: the map icon's crop")
    check(by.sh.fillTone == "FactionHorde" and by.sh.fillAlpha == 0.75 and by.sh.fillValue == 0.7, "the enemy taking ours: red, strong")
    check(by.tp.fillTone == "FactionAlliance" and by.tp.fillAlpha == 0.45, "our side taking: blue, softer")
    check(by.sh.spark and by.tp.spark, "a spark at the fill's edge")
    -- an upper limit: the sign, the same plain fill, the value a shade off white
    is(by.db.text, "\226\137\164 3:31", "an upper limit: \"at most\" before it")
    check(by.db.bound and by.db.fillTone == "FactionHorde" and by.db.fillAlpha == 0.75 and by.db.fillValue == 0.3,
        "the same plain fill as a known time")
    is(by.db.textColor, "BarValueBound", "its time a shade off white")
    is(by.sh.textColor, "BarValue", "a known time in white")
    -- unknown: full and dim; an icon the sheet does not know: none
    check(by.fw.fillValue == 1 and by.fw.fillAlpha == 0.15 and not by.fw.spark, "a time not known: a full, dim fill, no spark")
    is(by.fw.icon, nil, "an icon the sheet does not know is not drawn")
    -- two-sided: the Alliance from the left, the Horde from the right
    check(by.score.fillTone == "FactionAlliance" and by.score.fillValue == 0.8 and by.score.rightTone == "FactionHorde"
        and by.score.rightValue == 0.5, "a score: two fills")
    is(by.gate.fillAlpha, 1, "a timer: a whole fill")
    -- words only
    check(not by.head.framed and by.head.labelColor == "FactionHorde" and by.head.textColor == "BarHeaderCount",
        "a header: words in its side's colour, the count muted, no frame")
    check(not by.buff.framed and by.buff.labelColor == "BarWords", "a line: pale gold words, no frame")
    check(by.note.framed and by.note.fillValue == nil, "a note: framed, no fill")
    -- the game's art, by name
    local atlases, sheet, spark, fills = {}, 0, nil, 0
    for _, o in ipairs(W.made) do
        if o.atlas then atlases[o.atlas] = (atlases[o.atlas] or 0) + 1 end
        if o.kind == "texture" and W.last(o, "SetTexture") and W.last(o, "SetTexture")[1] == "Interface\\Minimap\\POIIcons" then sheet = sheet + 1 end
        if o.atlas == "UI-HUD-CoolDownManager-Bar-Pip" then spark = o end
        if o.kind == "StatusBar" and W.last(o, "SetStatusBarTexture")[1] == "UI-HUD-CoolDownManager-Bar" then fills = fills + 1 end
    end
    is(atlases["UI-HUD-CoolDownManager-Bar-BG"], 9, "the eight framed rows' ground is the cooldown bar's, and the handle's")
    is(fills, 16, "each framed row's two fills are the cooldown bar's")
    check(spark and W.last(spark, "SetBlendMode")[1] == "ADD", "the spark: the cooldown bar's pip, added")
    is(sheet, 8, "the icons: the game's map icon sheet (one per framed row, shown on captures)")
    -- the fonts: Swatch's, on every row's words
    local words = 0
    for _, o in ipairs(W.made) do
        if o.kind == "fontstring" and o.fontObject == t.G.FONTS.bar then words = words + 1 end
    end
    is(words, 2 * #SAMPLE, "a name and a value on each row, in the bar font")
    is(t.G.FONTS.bar.font[1], W.SWATCH_FONT, "the bar font: Swatch's Fira Sans Bold")
    is(t.G.FONTS.bar.font[2], 10, "at 10 px")
end

-- the game's own font may lack the sign: "<" there
do
    local t = load({ noSwatchFile = true })
    t.stack:Create()
    t.stack:Show({ SAMPLE[4] })
    is(t.stack:Rows()[1].text, "< 3:31", "without Swatch's font file: \"<\"")
    is(t.G.FONTS.bar.font[1], "STANDARD", "and the game's standard font stays, outlined")
    is(t.G.FONTS.bar.font[3], "OUTLINE", "(outlined)")
end

-- before the frame is made: Show does nothing and says nothing
do
    local t = load()
    t.stack:Show(SAMPLE)
    is(#t.stack:Rows(), 0, "no frame yet: nothing drawn")
    check(not pcall(t.stack.Show, t.stack, "bars"), "Show takes a list")
end

print(pass .. " passed, " .. fail .. " failed")
os.exit(fail == 0 and 0 or 1)
