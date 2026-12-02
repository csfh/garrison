-- Bars: draws Tracker.lua's bars in one frame of ours that can be dragged. No game reading and no events: Sources.lua
-- hands over a list of bars; the page changes the layout.
--
--   Bars.create()              makes the frame (once, at login)
--   Bars.show(bars, info)      draws the list; Bars.hide() takes everything down
--   Bars.applyLayout()         position, scale, width, grow direction and lock from the saved settings (the page, a reset)
--   Bars.setScale(scale)       a new size, the stack staying where it is on the screen
--
-- The frame is a small handle with the rows hanging from it (below it, or above it when the stack grows upwards). The
-- handle only shows while the stack is unlocked, and only then can it be dragged; locked, nothing of ours takes the
-- mouse. Nothing of the game's is hooked or moved: this is a frame of ours on UIParent, and it only ever reads the game
-- (Sources.lua).
--
-- A capture row, left to right: a thin mark in the colour of the side that held the point (when that was seen), the
-- point's own map icon (the game's icon sheet, as its map draws it), the name, the time. Behind them the fill, in the
-- capturing side's colour: solid for a time we know, at full strength when the enemy is taking it and softer when our
-- side is; striped over a dim fill when the time is only an upper limit ("≤"); dim and full for "?". A timer or a score
-- row is the same without the icon; a two-sided score has the Alliance's fill from the left edge and the Horde's from
-- the right, each to the middle. A group's header and the NPC buff's line are words only, with no frame.
-- The look follows Tally's: Swatch's fill, trough, bevel, gloss and glint when it is installed, plain Blizzard
-- textures until then (the client only learns of Swatch's files, and of our stripes, at a restart).

local _, Garrison = ...
local Bars = {}
Garrison.Bars = Bars

local FALLBACK_FILL = "Interface\\TargetingFrame\\UI-StatusBar"
local FALLBACK_SPARK = "Interface\\CastingBar\\UI-CastingBar-Spark"
local FALLBACK_BORDER = "Interface\\Tooltips\\UI-Tooltip-Border"
local BACKING = "Interface\\Tooltips\\UI-Tooltip-Background"
local POI_ICONS = "Interface/Minimap/POIIcons" -- the game's map icon sheet (Blizzard's SharedMapPoiTemplates)

local ROW_HEIGHT, SMALL_HEIGHT, HEADER_HEIGHT, GAP, HANDLE_HEIGHT = 18, 14, 12, 3, 14
local ICON_SIZE = 14
local BORDER = { 0.17, 0.19, 0.25 } -- one quiet frame for every row: the colour is in the fill

-- side -> colour. "unknown" and "neutral" are for what we cannot tell.
local COLORS = {
    alliance = { 0.25, 0.50, 1.00 },
    horde = { 0.90, 0.25, 0.20 },
    neutral = { 0.85, 0.70, 0.30 },
    unknown = { 0.50, 0.50, 0.56 },
}
Bars.COLORS = COLORS
local GOLD_TEXT = { 0.89, 0.81, 0.56 }
local MUTED_TEXT = { 0.56, 0.58, 0.65 }
local LIMIT_TEXT = { 0.77, 0.78, 0.83 } -- an upper limit's time: a shade off white
local WHITE = { 1, 1, 1 }
local AT_MOST = "\226\137\164" -- "≤" in UTF-8: only our font (Swatch's Fira Sans) is sure to have it

local container, handle
local rows = {}    -- the framed rows (captures, timers, scores, the note), pooled
local texts = {}   -- the rows of words only (a group's header, the NPC buff's line), pooled apart: no frame to restyle
local drawn = {}   -- the row of each bar last drawn, in order
local shown = {}   -- the list last drawn
local textures = {} -- the media found (kind -> path), looked up once the frame is made

local function color(side) return COLORS[side] or COLORS.neutral end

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
Bars.iconCoords = iconCoords

--------------------------------------------------------------------------------
-- One row
--------------------------------------------------------------------------------

local function buildRow(parent)
    parent = parent or container
    local frame = CreateFrame("Frame", nil, parent, "BackdropTemplate")
    frame:SetFrameLevel(parent:GetFrameLevel() + 1)
    frame:SetBackdrop({ bgFile = BACKING, insets = { left = 0, right = 0, top = 0, bottom = 0 } })
    frame:SetBackdropColor(0.04, 0.04, 0.06, 0.92)
    local row = { frame = frame }

    local function inset(region, left, right)
        region:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", left or 1, 2)
        region:SetPoint("TOPRIGHT", frame, "TOPRIGHT", right or -2, -1)
    end

    row.face = frame:CreateTexture(nil, "BACKGROUND", nil, 1)
    inset(row.face)
    if textures.face then row.face:SetTexture(textures.face) else row.face:SetColorTexture(0.05, 0.06, 0.12, 1) end

    local function newBar(level)
        local bar = CreateFrame("StatusBar", nil, frame)
        bar:SetFrameLevel(level)
        bar:SetMinMaxValues(0, 1)
        bar:SetValue(0)
        bar:SetStatusBarTexture(textures.fill or FALLBACK_FILL)
        bar:Hide()
        return bar
    end
    local level = frame:GetFrameLevel()
    row.fill = newBar(level + 1)       -- the one fill, or the left half of a two-sided bar
    inset(row.fill)
    row.right = newBar(level + 1)      -- the right half of a two-sided bar, growing leftwards
    row.right:SetReverseFill(true)

    local overlay = CreateFrame("Frame", nil, frame, "BackdropTemplate")
    overlay:SetAllPoints(frame)
    overlay:SetFrameLevel(level + 3)
    overlay:SetBackdrop({ edgeFile = textures.border or FALLBACK_BORDER, edgeSize = textures.border and 8 or 10 })
    row.overlay = overlay

    -- an upper limit's stripes: over the fill, under the gloss and the words (a texture of ours, tinted per side)
    row.hatch = overlay:CreateTexture(nil, "BACKGROUND", nil, 0)
    row.hatch:SetPoint("TOPLEFT", frame, "TOPLEFT", 1, -1)
    row.hatch:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 1, 2)
    row.hatchLoaded = row.hatch:SetTexture(Garrison.STRIPES, "REPEAT", "REPEAT") ~= false -- (no stripes: the dim fill alone)
    row.hatch:SetHorizTile(true)
    row.hatch:SetVertTile(true)
    row.hatch:Hide()

    row.gloss = overlay:CreateTexture(nil, "BACKGROUND", nil, 1)
    if textures.gloss then
        row.gloss:SetTexture(textures.gloss)
        inset(row.gloss)
    else
        row.gloss:SetColorTexture(1, 1, 1, 0.10)
        row.gloss:SetPoint("TOPLEFT", frame, "TOPLEFT", 2, -2)
        row.gloss:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -3, -2)
        row.gloss:SetHeight(1)
    end

    row.spark = overlay:CreateTexture(nil, "ARTWORK", nil, 2)
    row.spark:SetTexture(textures.spark or FALLBACK_SPARK)
    if textures.spark then row.spark:SetSize(5, 18) else row.spark:SetSize(12, 22) end
    row.spark:SetBlendMode("ADD")
    row.spark:Hide()

    -- the side that held it: a thin mark at the left edge
    row.holder = overlay:CreateTexture(nil, "ARTWORK", nil, 1)
    row.holder:SetPoint("TOPLEFT", frame, "TOPLEFT", 1, -1)
    row.holder:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 1, 1)
    row.holder:SetWidth(2)
    row.holder:Hide()

    -- the point's map icon
    row.icon = overlay:CreateTexture(nil, "ARTWORK", nil, 3)
    row.icon:SetSize(ICON_SIZE, ICON_SIZE)
    row.icon:SetPoint("LEFT", frame, "LEFT", 5, 0)
    row.icon:SetTexture(POI_ICONS)
    row.icon:Hide()

    row.label = overlay:CreateFontString(nil, "OVERLAY")
    row.text = overlay:CreateFontString(nil, "OVERLAY")
    row.text:SetJustifyH("RIGHT")
    row.label:SetJustifyH("LEFT")
    local font = textures.font or STANDARD_TEXT_FONT
    for _, fs in ipairs({ row.label, row.text }) do
        if fs:SetFont(font, 10, "THICKOUTLINE") == false then fs:SetFont(STANDARD_TEXT_FONT, 10, "THICKOUTLINE") end -- (a font the client cannot load)
        fs:SetWordWrap(false)
        fs:SetShadowColor(0, 0, 0, 1)
        fs:SetShadowOffset(1, -1)
    end
    if Garrison.offer then Garrison.offer(row) end -- (Atelier.lua: the parts, to restyle; not the icon or the stripes)
    return row
end

-- A row of words only: a group's header ("Losing  4") or the NPC buff's line. A plain frame with no backdrop, and not
-- offered to Atelier, so no look can put a frame around it.
local function buildText(parent)
    parent = parent or container
    local frame = CreateFrame("Frame", nil, parent)
    frame:SetFrameLevel(parent:GetFrameLevel() + 1)
    local row = { frame = frame, words = true }
    row.label = frame:CreateFontString(nil, "OVERLAY")
    row.text = frame:CreateFontString(nil, "OVERLAY")
    row.label:SetPoint("LEFT", frame, "LEFT", 2, 0)
    row.label:SetPoint("RIGHT", row.text, "LEFT", -6, 0)
    row.label:SetJustifyH("LEFT")
    row.text:SetPoint("RIGHT", frame, "RIGHT", -2, 0)
    row.text:SetJustifyH("RIGHT")
    local font = textures.font or STANDARD_TEXT_FONT
    for _, fs in ipairs({ row.label, row.text }) do
        if fs:SetFont(font, 10, "THICKOUTLINE") == false then fs:SetFont(STANDARD_TEXT_FONT, 10, "THICKOUTLINE") end
        fs:SetWordWrap(false)
        fs:SetShadowColor(0, 0, 0, 1)
        fs:SetShadowOffset(1, -1)
    end
    return row
end

local function drawText(row, bar)
    row.frame:SetHeight(bar.kind == "header" and HEADER_HEIGHT or SMALL_HEIGHT)
    row.label:SetText(bar.label or "")
    row.text:SetText(bar.text or "")
    if bar.kind == "header" then
        -- a group's title in its side's colour, lightened to read on the dark; its count muted
        local c = color(bar.side)
        row.label:SetTextColor(c[1] * 0.55 + 0.45, c[2] * 0.55 + 0.45, c[3] * 0.55 + 0.45)
        row.text:SetTextColor(MUTED_TEXT[1], MUTED_TEXT[2], MUTED_TEXT[3])
    else
        row.label:SetTextColor(GOLD_TEXT[1], GOLD_TEXT[2], GOLD_TEXT[3])
        row.text:SetTextColor(GOLD_TEXT[1], GOLD_TEXT[2], GOLD_TEXT[3])
    end
end

local function wordsOnly(bar) return bar.kind == "header" or bar.kind == "line" end

local function full(region, frame)
    region:ClearAllPoints()
    region:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 1, 2)
    region:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -2, -1)
end

local function drawRow(row, bar)
    local kind = bar.kind
    local c = color(bar.side)
    row.frame:SetHeight(kind == "note" and SMALL_HEIGHT or ROW_HEIGHT)
    row.overlay:SetBackdropBorderColor(BORDER[1], BORDER[2], BORDER[3], 0.9)

    -- the map icon, and the side that held it
    local x1, x2, y1, y2
    if kind == "capture" then x1, x2, y1, y2 = iconCoords(bar.icon) end
    if x1 then row.icon:SetTexCoord(x1, x2, y1, y2); row.icon:Show() else row.icon:Hide() end
    local held = kind == "capture" and bar.holder and COLORS[bar.holder]
    if held then row.holder:SetColorTexture(held[1], held[2], held[3], 1); row.holder:Show() else row.holder:Hide() end

    -- the words
    row.text:ClearAllPoints()
    row.text:SetPoint("RIGHT", row.frame, "RIGHT", -6, 0)
    row.label:ClearAllPoints()
    row.label:SetPoint("LEFT", row.frame, "LEFT", x1 and (ICON_SIZE + 9) or 6, 0)
    row.label:SetPoint("RIGHT", row.text, "LEFT", -6, 0)
    row.label:SetText(bar.label or "")
    local text = bar.text or ""
    if not textures.font then text = text:gsub(AT_MOST, "<") end -- (the game's own font may lack the sign)
    row.text:SetText(text)
    if kind == "note" then
        row.label:SetTextColor(GOLD_TEXT[1], GOLD_TEXT[2], GOLD_TEXT[3])
        row.text:SetTextColor(GOLD_TEXT[1], GOLD_TEXT[2], GOLD_TEXT[3])
    else
        row.label:SetTextColor(0.94, 0.94, 0.97)
        local t = bar.bound and LIMIT_TEXT or WHITE
        row.text:SetTextColor(t[1], t[2], t[3])
    end

    -- the fills
    row.spark:Hide()
    row.fill:Hide(); row.right:Hide(); row.hatch:Hide()
    if kind == "note" then return end
    local width = row.frame:GetWidth()
    local strength = kind ~= "capture" and 1 or bar.strong and 0.75 or 0.45 -- the enemy taking ours, at full strength
    if bar.leftFraction then
        row.fill:ClearAllPoints()
        row.fill:SetPoint("BOTTOMLEFT", row.frame, "BOTTOMLEFT", 1, 2)
        row.fill:SetPoint("TOPRIGHT", row.frame, "TOP", 0, -1)
        row.right:ClearAllPoints()
        row.right:SetPoint("BOTTOMRIGHT", row.frame, "BOTTOMRIGHT", -2, 2)
        row.right:SetPoint("TOPLEFT", row.frame, "TOP", 0, -1)
        local a, h = COLORS.alliance, COLORS.horde
        row.fill:SetStatusBarColor(a[1], a[2], a[3]); row.fill:SetValue(bar.leftFraction); row.fill:Show()
        row.right:SetStatusBarColor(h[1], h[2], h[3]); row.right:SetValue(bar.rightFraction or 0); row.right:Show()
    elseif bar.indeterminate then
        full(row.fill, row.frame)
        row.fill:SetStatusBarColor(c[1], c[2], c[3], 0.15); row.fill:SetValue(1); row.fill:Show()
    elseif bar.bound and bar.fraction then
        -- the least it can have done: a dim fill (what shows if the stripes cannot load) with the stripes over it
        full(row.fill, row.frame)
        row.fill:SetStatusBarColor(c[1], c[2], c[3], 0.2); row.fill:SetValue(bar.fraction); row.fill:Show()
        local w = (width or 0) - 3
        if w > 0 and bar.fraction > 0 then
            row.hatch:SetWidth(math.max(1, w * bar.fraction))
            row.hatch:SetVertexColor(c[1], c[2], c[3], bar.strong and 0.6 or 0.4)
            row.hatch:SetShown(row.hatchLoaded)
        end
    elseif bar.fraction then
        full(row.fill, row.frame)
        row.fill:SetStatusBarColor(c[1], c[2], c[3], strength); row.fill:SetValue(bar.fraction); row.fill:Show()
        local edge = row.fill:GetStatusBarTexture()
        if edge and bar.fraction > 0.002 and bar.fraction < 0.998 and width and width > 0 then
            row.spark:ClearAllPoints()
            row.spark:SetPoint("CENTER", edge, "RIGHT", 0, 0)
            row.spark:SetVertexColor(c[1], c[2], c[3])
            row.spark:Show()
        end
    end
end

--------------------------------------------------------------------------------
-- The stack
--------------------------------------------------------------------------------

local function settings() return Garrison.db() end

-- Where the frame sits. Only when something changed it (login, the page, a reset), never while the stack is redrawn: a
-- frame being dragged must not be put back every quarter second.
function Bars.applyPosition()
    if not container then return end
    local db = settings()
    container:SetScale(db.scale)
    container:SetWidth(db.width)
    container:ClearAllPoints()
    container:SetPoint(db.pos.point, UIParent, db.pos.rel or db.pos.point, db.pos.x, db.pos.y)
    local unlocked = not db.locked
    container:EnableMouse(unlocked)
    handle:SetShown(unlocked)
end

-- The rows, one under the other (or over, when it grows upwards).
function Bars.stack()
    if not container then return end
    local db = settings()
    local y = 0
    for _, row in ipairs(drawn) do
        row.frame:ClearAllPoints()
        row.frame:SetWidth(db.width)
        if db.up then
            row.frame:SetPoint("BOTTOMLEFT", container, "TOPLEFT", 0, GAP + y)
        else
            row.frame:SetPoint("TOPLEFT", container, "BOTTOMLEFT", 0, -(GAP + y))
        end
        y = y + row.frame:GetHeight() + GAP
    end
    -- the rows hang outside the frame, so the clamp to the screen takes them in too. An inset moves the clamp edge the way
    -- an anchor offset moves it: the bottom edge widens with a negative value, the top edge with a positive one (the
    -- client's own frames: SharedTooltipTemplates' title above, Blizzard_PTRFeedback's survey below)
    if container.SetClampRectInsets then
        if db.up then container:SetClampRectInsets(0, 0, y, 0) else container:SetClampRectInsets(0, 0, 0, -y) end
    end
end

function Bars.applyLayout()
    Bars.applyPosition()
    Bars.stack()
end

-- The saved offsets are in the frame's own (scaled) units, so a new scale would carry the stack across the screen:
-- the offsets are rescaled to keep it where it was.
function Bars.setScale(scale)
    local db = settings()
    local old = db.scale
    if old and old > 0 and scale and scale > 0 then
        db.pos.x, db.pos.y = db.pos.x * old / scale, db.pos.y * old / scale
    end
    db.scale = scale
end

function Bars.create()
    if container then return end
    for kind in pairs(Garrison.MEDIA) do textures[kind] = Garrison.media(kind) end
    container = CreateFrame("Frame", "GarrisonFrame", UIParent, "BackdropTemplate")
    container:SetSize(Garrison.DEFAULTS.width, HANDLE_HEIGHT)
    container:SetFrameStrata("MEDIUM")
    container:SetClampedToScreen(true)
    container:SetMovable(true)
    container:RegisterForDrag("LeftButton")
    container:SetScript("OnDragStart", function(self) self:StartMoving() end)
    container:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local point, _, rel, x, y = self:GetPoint()
        local pos = settings().pos
        pos.point, pos.rel, pos.x, pos.y = point or "TOP", rel or point or "TOP", x or 0, y or 0
    end)

    handle = CreateFrame("Frame", nil, container, "BackdropTemplate")
    handle:SetAllPoints(container)
    handle:SetBackdrop({ bgFile = BACKING, edgeFile = FALLBACK_BORDER, edgeSize = 10 })
    handle:SetBackdropColor(0.2, 0.2, 0.3, 0.85)
    local title = handle:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    title:SetPoint("CENTER")
    title:SetText("Garrison - drag to move")
    handle:Hide()
    Bars.applyLayout()
end

function Bars.hide()
    for _, row in ipairs(rows) do row.frame:Hide() end
    for _, row in ipairs(texts) do row.frame:Hide() end
    shown, drawn = {}, {}
    if container then Bars.stack() end
end

-- The rows for `bars`, a row each, reusing what is there.
function Bars.show(bars)
    if not container then return end
    shown, drawn = bars or {}, {}
    local framed, words = 0, 0
    local width = settings().width
    for i, bar in ipairs(shown) do
        local row
        if wordsOnly(bar) then
            words = words + 1
            texts[words] = texts[words] or buildText()
            row = texts[words]
        else
            framed = framed + 1
            rows[framed] = rows[framed] or buildRow()
            row = rows[framed]
        end
        row.frame:Show()
        row.frame:SetWidth(width)
        if row.words then drawText(row, bar) else drawRow(row, bar) end
        drawn[i] = row
    end
    for i = framed + 1, #rows do rows[i].frame:Hide() end
    for i = words + 1, #texts do texts[i].frame:Hide() end
    Bars.stack()
end

-- A row of its own under `parent`, outside the stack (Atelier's studio makes its samples with these), and the drawing of
-- a bar into it. The row takes no mouse; the caller places it.
function Bars.build(parent, kind)
    if not next(textures) then for k in pairs(Garrison.MEDIA) do textures[k] = Garrison.media(k) end end
    if kind == "header" or kind == "line" then return buildText(parent) end
    return buildRow(parent)
end
function Bars.draw(row, bar)
    row.frame:Show()
    if row.words then drawText(row, bar) else drawRow(row, bar) end
end

function Bars.frame() return container end
function Bars.rows() return drawn end -- (the row of each bar shown, in order)
function Bars.shown() return shown end
