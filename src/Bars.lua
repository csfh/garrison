-- Bars: Garrison's stack of small status bars. Display.lua hands it a list of bars (data: Tracker.lua says what each
-- field means); it draws them, a row each, hanging from (or standing on) a small drag handle, and keeps the stack's place
-- and size in a layout table that is saved (GarrisonDB.layout).
--
-- Every piece is the game's own, by name:
--   a row's ground      the cooldown bar's ground, atlas UI-HUD-CoolDownManager-Bar-BG
--   its fill            a StatusBar with the cooldown bar's fill, atlas UI-HUD-CoolDownManager-Bar, tinted plain red or blue
--   the spark           the cooldown bar's pip, atlas UI-HUD-CoolDownManager-Bar-Pip, added, at the fill's edge
--                       (all three: Blizzard_CooldownViewer/CooldownViewer.xml:258-271, CooldownViewerBuffBarItemTemplate)
--   the map icon        the game's POI icon sheet, Interface/Minimap/POIIcons, cropped by C_Minimap.GetPOITextureCoords
--                       (as the map's own pins: Blizzard_SharedMapDataProviders/SharedMapPoiTemplates.lua:47)
--   the drag handle     the cooldown bar's ground again, with the loot roll window's grip, atlas lootroll-resizehandle
--                       (Blizzard_FrameXML/Mainline/LootHistory.xml:266-272)
--   the words           Swatch's Fira Sans Bold (Style.lua)
-- No stripes, no holder mark, no row of dots: a capture is a plain fill in the capturing side's colour, and a time that
-- is only an upper limit (its start was not seen) reads "≤ 3:31" with the same plain fill.
--
--   local stack = Garrison.Bars.new{ name = "GarrisonFrame", layout = function() return GarrisonDB.layout end }
--   stack:Create()            at login: the frame (named `name`), placed where the layout says
--   stack:Show(bars)          a row per bar, in order          stack:Hide()   no rows
--   stack:Layout()            placed again after the layout table was changed or replaced (a reset)
--   stack:SetScale(s)  SetWidth(w)  SetUp(up)  SetLocked(locked)  ResetPosition()
--   stack:IsLocked()  IsUp()  Scale()  Width()
--   stack:Rows()              what is drawn, as data (the tests): { key, kind, label, text (as drawn), framed, height,
--                             bound, labelColor, textColor, icon (its crop), fillValue, fillTone, fillAlpha, rightValue,
--                             rightTone, spark }; colours by name (FactionHorde ...)
--   stack:State()             the frame, as data: { created, locked, up, scale, width, point, rel, x, y, mouse,
--                             handleShown, clamp = { left, right, top, bottom } }
--
-- A bar is a table of data, nothing of how it looks:
--   key, kind ("capture", "timer", "score", "note": framed rows; "header", "line": rows of words), label, text, side
--   ("alliance", "horde", "neutral", "unknown"), fraction (0..1; nil: no fill), leftFraction and rightFraction (a
--   two-sided bar: each side fills its own half, as two scores; with share = true the two are shares of one bar that
--   add up to 1, both across the whole row, meeting where the game's marker is), indeterminate (a full, dim fill), bound (the time is an upper limit), icon (a POI textureIndex),
--   strong (a capture the enemy is making: full strength).
--
-- The layout table { point, rel, x, y, scale, width, up, locked }: what is missing or of the wrong type is put back to
-- the defaults below, in place (a saved layout from Garrison 0.4.0 on keeps its keys and their meaning).

local _, Garrison = ...
local Bars = {}
Garrison.Bars = Bars

--------------------------------------------------------------------------------
-- The look, in numbers (Garrison's own values since 0.3.0, as they were drawn)
--------------------------------------------------------------------------------

local ATLAS_GROUND = "UI-HUD-CoolDownManager-Bar-BG"
local ATLAS_FILL = "UI-HUD-CoolDownManager-Bar"
local ATLAS_SPARK = "UI-HUD-CoolDownManager-Bar-Pip"
local ATLAS_GRIP = "lootroll-resizehandle"
local POI_SHEET = "Interface\\Minimap\\POIIcons"

local COLORS = {
    FactionAlliance = { 0.25, 0.50, 1 },
    FactionHorde = { 0.90, 0.25, 0.20 },
    FactionNeutral = { 0.85, 0.70, 0.30 },
    FactionUnknown = { 0.50, 0.50, 0.56 },
    BarLabel = { 0.94, 0.94, 0.97 },        -- a bar's name
    BarValue = { 1, 1, 1 },                 -- its time or count
    BarValueBound = { 0.77, 0.78, 0.83 },   -- a time that is only an upper limit: a shade off white
    BarWords = { 0.89, 0.81, 0.56 },        -- a line of words and a note: pale gold
    BarHeaderCount = { 0.56, 0.58, 0.65 },  -- the count beside a group's header
    White = { 1, 1, 1 },
}
local TONES = { alliance = "FactionAlliance", horde = "FactionHorde", neutral = "FactionNeutral", unknown = "FactionUnknown" }
local HEADER_TINT = 0.45      -- how far a header's side colour is mixed toward white, to read on the dark

local FILL_FULL = 1           -- a fill's alpha: a timer, a score
local FILL_STRONG = 0.75      -- a capture the enemy is making
local FILL_SOFT = 0.45        -- a capture our side is making
local FILL_UNKNOWN = 0.15     -- a full, dim fill for a time not known
local SPARK_MIN, SPARK_MAX = 0.002, 0.998

local HEIGHTS = { header = 12, line = 14, note = 14 } -- every other kind: 18
local HEIGHT = 18
local GAP = 3                 -- between rows
local INSET_LEFT, INSET_RIGHT, INSET_TOP, INSET_BOTTOM = 1, 2, 1, 2 -- the fill and ground inside a row's edge
local ICON_SIZE, ICON_INSET = 14, 5
local TEXT_INSET, TEXT_INSET_ICON, WORDS_INSET = 6, 23, 2
local LEVEL_ROW, LEVEL_FILL, LEVEL_OVERLAY = 1, 1, 3
local HANDLE_HEIGHT = 14
local GRIP_WIDTH, GRIP_HEIGHT, GRIP_INSET = 32, 12, 4

local AT_MOST, AT_MOST_PLAIN = "\226\137\164", "<" -- "≤" (Swatch's font has it); "<" in the game's own

-- the layout's defaults and ranges (the page's sliders use the ranges too)
Bars.DEFAULTS = { point = "TOP", x = 0, y = -190, scale = 1, width = 240, up = false, locked = true }
Bars.SCALE = { min = 0.5, max = 2, step = 0.05 }
Bars.WIDTH = { min = 160, max = 400, step = 10 }

local POINTS = { TOPLEFT = true, TOP = true, TOPRIGHT = true, LEFT = true, CENTER = true, RIGHT = true,
    BOTTOMLEFT = true, BOTTOM = true, BOTTOMRIGHT = true } -- (where a frame can be anchored: a saved point must be one)
local WORDS = { header = true, line = true }

local function height(kind) return HEIGHTS[kind] or HEIGHT end
local function toneName(side) return TONES[side] or TONES.neutral end
local function rgb(name) local c = COLORS[name]; return c[1], c[2], c[3] end
local function mix(a, b, t)
    a, b = COLORS[a], COLORS[b]
    return a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t, a[3] + (b[3] - a[3]) * t
end

-- The place of a map icon on the game's icon sheet, or nil (no such call, a secret, an index it does not know).
local function iconCoords(index)
    if type(index) ~= "number" or not (C_Minimap and C_Minimap.GetPOITextureCoords) then return nil end
    local ok, x1, x2, y1, y2 = pcall(C_Minimap.GetPOITextureCoords, index)
    if not ok then return nil end
    for _, v in ipairs({ x1, x2, y1, y2 }) do
        if type(v) ~= "number" or Garrison.secret(v) then return nil end
    end
    if x1 == x2 or y1 == y2 then return nil end
    return x1, x2, y1, y2
end

--------------------------------------------------------------------------------
-- One row
--------------------------------------------------------------------------------

-- the fill and the ground, inside the row's edge
local function inset(region, frame)
    region:ClearAllPoints()
    region:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", INSET_LEFT, INSET_BOTTOM)
    region:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -INSET_RIGHT, -INSET_TOP)
end

local function words(frame, justify)
    local text = frame:CreateFontString(nil, "OVERLAY")
    if Garrison.FONTS and Garrison.FONTS.bar then text:SetFontObject(Garrison.FONTS.bar) end
    text:SetJustifyH(justify)
    text:SetWordWrap(false)
    return text
end

local function buildRow(parent)
    local frame = CreateFrame("Frame", nil, parent)
    frame:SetFrameLevel(parent:GetFrameLevel() + LEVEL_ROW)
    frame:EnableMouse(false)
    local row = { frame = frame, data = {} }

    row.ground = frame:CreateTexture(nil, "BACKGROUND", nil, 1)
    inset(row.ground, frame)
    row.ground:SetAtlas(ATLAS_GROUND)

    local level = frame:GetFrameLevel()
    local function newBar()
        local bar = CreateFrame("StatusBar", nil, frame)
        bar:SetFrameLevel(level + LEVEL_FILL)
        bar:SetMinMaxValues(0, 1)
        bar:SetValue(0)
        bar:SetStatusBarTexture(ATLAS_FILL)
        bar:EnableMouse(false)
        bar:Hide()
        return bar
    end
    row.fill = newBar()   -- the one fill, or the left half of a two-sided bar
    inset(row.fill, frame)
    row.right = newBar()  -- the right half of a two-sided bar, growing leftwards
    row.right:SetReverseFill(true)

    -- the spark, the icon and the words, above the fills
    local overlay = CreateFrame("Frame", nil, frame)
    overlay:SetAllPoints(frame)
    overlay:SetFrameLevel(level + LEVEL_OVERLAY)
    overlay:EnableMouse(false)

    row.spark = overlay:CreateTexture(nil, "ARTWORK", nil, 2)
    row.spark:SetAtlas(ATLAS_SPARK, true) -- (at the atlas's own size, as CooldownViewer.xml:271)
    row.spark:SetBlendMode("ADD")
    row.spark:Hide()

    row.icon = overlay:CreateTexture(nil, "ARTWORK", nil, 3)
    row.icon:SetSize(ICON_SIZE, ICON_SIZE)
    row.icon:SetPoint("LEFT", frame, "LEFT", ICON_INSET, 0)
    row.icon:SetTexture(POI_SHEET)
    row.icon:Hide()

    row.label = words(overlay, "LEFT")
    row.text = words(overlay, "RIGHT")
    return row
end

-- A row of words only: a group's header ("Losing  4") or a line. No ground, no frame.
local function buildText(parent)
    local frame = CreateFrame("Frame", nil, parent)
    frame:SetFrameLevel(parent:GetFrameLevel() + LEVEL_ROW)
    frame:EnableMouse(false)
    local row = { frame = frame, words = true, data = {} }
    row.label = words(frame, "LEFT")
    row.text = words(frame, "RIGHT")
    row.label:SetPoint("LEFT", frame, "LEFT", WORDS_INSET, 0)
    row.label:SetPoint("RIGHT", row.text, "LEFT", -TEXT_INSET, 0)
    row.text:SetPoint("RIGHT", frame, "RIGHT", -WORDS_INSET, 0)
    return row
end

-- What a row shows, as data (Rows()): the words as drawn, and the colours by name.
local function note(row, bar, label, text, labelColor, textColor)
    local d = row.data
    d.key, d.kind, d.label, d.text, d.framed = bar.key, bar.kind, label, text, not row.words
    d.height, d.bound, d.labelColor, d.textColor = height(bar.kind), bar.bound == true, labelColor, textColor
    d.icon, d.fillValue, d.fillTone, d.fillAlpha, d.rightValue, d.rightTone, d.spark = nil, nil, nil, nil, nil, nil, false
    return d
end

local function drawText(row, bar)
    row.frame:SetHeight(height(bar.kind))
    local label, text = bar.label or "", bar.text or ""
    row.label:SetText(label)
    row.text:SetText(text)
    if bar.kind == "header" then
        -- a group's title in its side's colour, lightened to read on the dark; its count muted
        row.label:SetTextColor(mix(toneName(bar.side), "White", HEADER_TINT))
        row.text:SetTextColor(rgb("BarHeaderCount"))
        note(row, bar, label, text, toneName(bar.side), "BarHeaderCount")
    else
        row.label:SetTextColor(rgb("BarWords"))
        row.text:SetTextColor(rgb("BarWords"))
        note(row, bar, label, text, "BarWords", "BarWords")
    end
end

local function drawRow(row, bar)
    local kind = bar.kind
    local tone = toneName(bar.side)
    local r, g, b = rgb(tone)
    row.frame:SetHeight(height(kind))

    -- the map icon
    local x1, x2, y1, y2
    if kind == "capture" then x1, x2, y1, y2 = iconCoords(bar.icon) end
    if x1 then row.icon:SetTexCoord(x1, x2, y1, y2); row.icon:Show() else row.icon:Hide() end

    -- the words
    row.text:ClearAllPoints()
    row.text:SetPoint("RIGHT", row.frame, "RIGHT", -TEXT_INSET, 0)
    row.label:ClearAllPoints()
    row.label:SetPoint("LEFT", row.frame, "LEFT", x1 and TEXT_INSET_ICON or TEXT_INSET, 0)
    row.label:SetPoint("RIGHT", row.text, "LEFT", -TEXT_INSET, 0)
    local label, text = bar.label or "", bar.text or ""
    if bar.bound then text = (Garrison.swatchFont(Garrison.FONTS and Garrison.FONTS.bar) and AT_MOST or AT_MOST_PLAIN) .. " " .. text end
    row.label:SetText(label)
    row.text:SetText(text)
    local d
    if kind == "note" then
        row.label:SetTextColor(rgb("BarWords"))
        row.text:SetTextColor(rgb("BarWords"))
        d = note(row, bar, label, text, "BarWords", "BarWords")
    else
        local value = bar.bound and "BarValueBound" or "BarValue"
        row.label:SetTextColor(rgb("BarLabel"))
        row.text:SetTextColor(rgb(value))
        d = note(row, bar, label, text, "BarLabel", value)
    end
    if x1 then d.icon = { x1, x2, y1, y2 } end

    -- the fills
    row.spark:Hide()
    row.fill:Hide()
    row.right:Hide()
    if kind == "note" then return end
    -- the enemy taking ours at full strength, our side's softer; timers and scores whole
    local strength = kind ~= "capture" and FILL_FULL or bar.strong and FILL_STRONG or FILL_SOFT
    if bar.leftFraction then
        if bar.share then -- (one bar, two shares: both across the whole row, the right one filling leftwards)
            inset(row.fill, row.frame)
            inset(row.right, row.frame)
        else              -- (two scores: each in its own half)
            row.fill:ClearAllPoints()
            row.fill:SetPoint("BOTTOMLEFT", row.frame, "BOTTOMLEFT", INSET_LEFT, INSET_BOTTOM)
            row.fill:SetPoint("TOPRIGHT", row.frame, "TOP", 0, -INSET_TOP)
            row.right:ClearAllPoints()
            row.right:SetPoint("BOTTOMRIGHT", row.frame, "BOTTOMRIGHT", -INSET_RIGHT, INSET_BOTTOM)
            row.right:SetPoint("TOPLEFT", row.frame, "TOP", 0, -INSET_TOP)
        end
        d.share = bar.share == true
        local ar, ag, ab = rgb("FactionAlliance")
        row.fill:SetStatusBarColor(ar, ag, ab, FILL_FULL)
        row.fill:SetValue(bar.leftFraction)
        row.fill:Show()
        local hr, hg, hb = rgb("FactionHorde")
        row.right:SetStatusBarColor(hr, hg, hb, FILL_FULL)
        row.right:SetValue(bar.rightFraction or 0)
        row.right:Show()
        d.fillValue, d.fillTone, d.fillAlpha = bar.leftFraction, "FactionAlliance", FILL_FULL
        d.rightValue, d.rightTone = bar.rightFraction or 0, "FactionHorde"
    elseif bar.indeterminate then
        inset(row.fill, row.frame)
        row.fill:SetStatusBarColor(r, g, b, FILL_UNKNOWN)
        row.fill:SetValue(1)
        row.fill:Show()
        d.fillValue, d.fillTone, d.fillAlpha = 1, tone, FILL_UNKNOWN
    elseif bar.fraction then -- (a known time, or the least an upper limit can have done: the same plain fill)
        inset(row.fill, row.frame)
        row.fill:SetStatusBarColor(r, g, b, strength)
        row.fill:SetValue(bar.fraction)
        row.fill:Show()
        d.fillValue, d.fillTone, d.fillAlpha = bar.fraction, tone, strength
        local edge = row.fill:GetStatusBarTexture()
        if edge and bar.fraction > SPARK_MIN and bar.fraction < SPARK_MAX then
            row.spark:ClearAllPoints()
            row.spark:SetPoint("CENTER", edge, "RIGHT", 0, 0)
            row.spark:SetVertexColor(r, g, b)
            row.spark:Show()
            d.spark = true
        end
    end
end

local function draw(row, bar)
    row.frame:Show()
    if row.words then drawText(row, bar) else drawRow(row, bar) end
end

--------------------------------------------------------------------------------
-- The stack
--------------------------------------------------------------------------------

local Stack = {}
Stack.__index = Stack

local function finite(v) return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge end
local function within(v, range, default)
    if not finite(v) then return default end
    return math.max(range.min, math.min(range.max, v))
end

-- The layout table, with whatever is missing or of the wrong type put back to the defaults, in place.
function Stack:current()
    local L = self.layout()
    if type(L) ~= "table" then error("Garrison.Bars: layout() gave no table") end
    local D = Bars.DEFAULTS
    if not POINTS[L.point] then L.point = D.point end
    if not POINTS[L.rel] then L.rel = L.point end
    if not finite(L.x) then L.x = D.x end
    if not finite(L.y) then L.y = D.y end
    L.scale = within(L.scale, Bars.SCALE, D.scale)
    L.width = within(L.width, Bars.WIDTH, D.width)
    if type(L.up) ~= "boolean" then L.up = D.up end
    if type(L.locked) ~= "boolean" then L.locked = D.locked end
    return L
end

-- Where the frame sits. Only when something changed it (Create, a setting, a reset), never while the stack is redrawn: a
-- frame being dragged must not be put back every time it is drawn.
function Stack:place()
    local container = self.container
    if not container then return end
    local L = self:current()
    container:SetScale(L.scale)
    container:SetWidth(L.width)
    container:ClearAllPoints()
    container:SetPoint(L.point, UIParent, L.rel, L.x, L.y)
    local unlocked = not L.locked
    container:EnableMouse(unlocked)
    self.handle:SetShown(unlocked)
    self.mouse = unlocked
end

-- The rows, one under the other (or over, when it grows upwards).
function Stack:stack()
    local container = self.container
    if not container then return end
    local L = self:current()
    local y = 0
    for _, row in ipairs(self.drawn) do
        row.frame:ClearAllPoints()
        row.frame:SetWidth(L.width)
        if L.up then
            row.frame:SetPoint("BOTTOMLEFT", container, "TOPLEFT", 0, GAP + y)
        else
            row.frame:SetPoint("TOPLEFT", container, "BOTTOMLEFT", 0, -(GAP + y))
        end
        y = y + row.frame:GetHeight() + GAP
    end
    -- the rows hang outside the frame, so the clamp to the screen takes them in too. An inset moves the clamp edge the way
    -- an anchor offset moves it: the bottom edge widens with a negative value, the top edge with a positive one (the
    -- client's own frames: SharedTooltipTemplates' title above, Blizzard_PTRFeedback's survey below)
    local clamp = { left = 0, right = 0, top = 0, bottom = 0 }
    if L.up then clamp.top = y else clamp.bottom = -y end
    self.clamp = clamp
    if container.SetClampRectInsets then container:SetClampRectInsets(clamp.left, clamp.right, clamp.top, clamp.bottom) end
end

function Stack:Layout()
    self:place()
    self:stack()
end

function Stack:Create()
    if self.container then return end
    local container = CreateFrame("Frame", self.name, UIParent)
    container:SetSize(Bars.DEFAULTS.width, HANDLE_HEIGHT)
    container:SetFrameStrata("MEDIUM")
    container:SetClampedToScreen(true)
    container:SetMovable(true)
    container:RegisterForDrag("LeftButton")
    container:SetScript("OnDragStart", function(frame) frame:StartMoving() end)
    container:SetScript("OnDragStop", function(frame)
        frame:StopMovingOrSizing()
        local point, _, rel, x, y = frame:GetPoint()
        local L = self:current()
        L.point, L.rel, L.x, L.y = point or Bars.DEFAULTS.point, rel or point or Bars.DEFAULTS.point, x or 0, y or 0
    end)
    self.container = container

    -- the handle, shown while unlocked: the cooldown bar's ground, the loot roll's grip, and what to do
    local handle = CreateFrame("Frame", nil, container)
    handle:SetAllPoints(container)
    local ground = handle:CreateTexture(nil, "BACKGROUND")
    ground:SetAllPoints(handle)
    ground:SetAtlas(ATLAS_GROUND)
    local grip = handle:CreateTexture(nil, "ARTWORK")
    grip:SetSize(GRIP_WIDTH, GRIP_HEIGHT)
    grip:SetPoint("LEFT", handle, "LEFT", GRIP_INSET, 0)
    grip:SetAtlas(ATLAS_GRIP)
    local title = handle:CreateFontString(nil, "OVERLAY")
    if Garrison.FONTS and Garrison.FONTS.caption then title:SetFontObject(Garrison.FONTS.caption) end
    title:SetPoint("CENTER")
    title:SetText(self.title)
    handle:Hide()
    self.handle = handle
    self:Layout()
end

function Stack:Hide()
    for _, row in ipairs(self.rows) do row.frame:Hide() end
    for _, row in ipairs(self.texts) do row.frame:Hide() end
    self.drawn = {}
    self:stack()
end

-- The rows for `bars`, a row each, reusing what is there.
function Stack:Show(bars)
    if type(bars) ~= "table" then error("Garrison.Bars: Show takes a list of bars", 2) end
    if not self.container then return end
    self.drawn = {}
    local framed, wordRows = 0, 0
    local width = self:current().width
    for i, bar in ipairs(bars) do
        local row
        if WORDS[bar.kind] then
            wordRows = wordRows + 1
            self.texts[wordRows] = self.texts[wordRows] or buildText(self.container)
            row = self.texts[wordRows]
        else
            framed = framed + 1
            self.rows[framed] = self.rows[framed] or buildRow(self.container)
            row = self.rows[framed]
        end
        row.frame:SetWidth(width)
        draw(row, bar)
        self.drawn[i] = row
    end
    for i = framed + 1, #self.rows do self.rows[i].frame:Hide() end
    for i = wordRows + 1, #self.texts do self.texts[i].frame:Hide() end
    self:stack()
end

-- A new size, the stack staying where it is on the screen (its offsets are in its own, scaled, units).
function Stack:SetScale(scale)
    local L = self:current()
    local old = L.scale
    scale = within(scale, Bars.SCALE, old)
    L.x, L.y = L.x * old / scale, L.y * old / scale
    L.scale = scale
    self:Layout()
end

function Stack:SetWidth(width)
    local L = self:current()
    L.width = within(width, Bars.WIDTH, L.width)
    self:Layout()
end

function Stack:SetUp(up)
    self:current().up = up and true or false
    self:Layout()
end

function Stack:SetLocked(locked)
    self:current().locked = locked and true or false
    self:Layout()
end

-- Back to the default place (the size, the width, the direction and the lock stay).
function Stack:ResetPosition()
    local L = self:current()
    L.point, L.rel, L.x, L.y = Bars.DEFAULTS.point, Bars.DEFAULTS.point, Bars.DEFAULTS.x, Bars.DEFAULTS.y / L.scale
    self:Layout()
end

function Stack:IsLocked() return self:current().locked end
function Stack:IsUp() return self:current().up end
function Stack:Scale() return self:current().scale end
function Stack:Width() return self:current().width end

function Stack:Rows()
    local out = {}
    for i, row in ipairs(self.drawn) do
        local copy = {}
        for k, v in pairs(row.data) do copy[k] = v end
        if row.data.icon then copy.icon = { unpack(row.data.icon) } end
        out[i] = copy
    end
    return out
end

function Stack:State()
    local L = self:current()
    local clamp = self.clamp or { left = 0, right = 0, top = 0, bottom = 0 }
    return { created = self.container ~= nil, locked = L.locked, up = L.up, scale = L.scale, width = L.width,
        point = L.point, rel = L.rel, x = L.x, y = L.y, mouse = self.mouse == true,
        handleShown = self.handle ~= nil and self.handle:IsShown() == true,
        clamp = { left = clamp.left, right = clamp.right, top = clamp.top, bottom = clamp.bottom } }
end

-- opts: name (the frame's global name), layout (returns the saved layout table, asked each time: a reset makes a new
-- one), title (the words on the drag handle)
function Bars.new(opts)
    return setmetatable({ name = opts.name, layout = opts.layout, title = opts.title or "",
        rows = {}, texts = {}, drawn = {} }, Stack)
end
