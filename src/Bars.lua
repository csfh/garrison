-- Bars: draws Tracker.lua's bars in one frame of ours that can be dragged. No game reading and no events: Sources.lua
-- hands over a list of bars; the page changes the layout.
--
--   Bars.create()              makes the frame (once, at login)
--   Bars.show(bars, info)      draws the list; Bars.hide() takes everything down
--   Bars.applyLayout()         position, scale, width, grow direction and lock from the saved settings (the page, a reset)
--   Bars.setScale(scale)       a new size, the stack staying where it is on the screen
--
-- The frame is a small handle with the rows hanging from it (below it, or above it when the stack grows upwards). The
-- handle only shows while the stack is unlocked, and only then can it be dragged; locked, nothing of ours takes the mouse
-- except an ownership row's dots, which show a tooltip. Nothing of the game's is hooked or moved: this is a frame of
-- ours on UIParent, and it only ever reads the game (Sources.lua).
--
-- A row, left to right: the label, the time or count; behind them the fill (one side's colour), or two fills for a
-- two-sided score (the Alliance's grows from the left edge, the Horde's from the right edge, each to the middle), or the
-- little dots of an ownership row.
-- The look follows Tally's: Swatch's fill, trough, bevel, gloss and glint when it is installed, plain Blizzard
-- textures until then (the client only learns of Swatch's files at a restart).

local _, Garrison = ...
local Bars = {}
Garrison.Bars = Bars

local FALLBACK_FILL = "Interface\\TargetingFrame\\UI-StatusBar"
local FALLBACK_SPARK = "Interface\\CastingBar\\UI-CastingBar-Spark"
local FALLBACK_BORDER = "Interface\\Tooltips\\UI-Tooltip-Border"
local BACKING = "Interface\\Tooltips\\UI-Tooltip-Background"
local DOT = "Interface\\Buttons\\WHITE8X8"

local ROW_HEIGHT, SMALL_HEIGHT, GAP, HANDLE_HEIGHT = 16, 14, 3, 14
local DOT_SIZE, DOT_GAP = 8, 3

-- side -> colour. "unknown" and "neutral" are for what we cannot tell.
local COLORS = {
    alliance = { 0.25, 0.50, 1.00 },
    horde = { 0.90, 0.25, 0.20 },
    neutral = { 0.85, 0.70, 0.30 },
    unknown = { 0.50, 0.50, 0.56 },
}
Bars.COLORS = COLORS

local STATE_WORDS = { held = "held", assault = "being captured", unknown = "unknown" }
local SIDE_WORDS = { alliance = "Alliance", horde = "Horde", neutral = "no side known" }

local container, handle
local rows = {}
local shown = {}   -- the list last drawn
local textures = {} -- the media found (kind -> path), looked up once the frame is made

local function color(side) return COLORS[side] or COLORS.neutral end

--------------------------------------------------------------------------------
-- One row
--------------------------------------------------------------------------------

local function buildRow(parent)
    parent = parent or container
    local frame = CreateFrame("Frame", nil, parent, "BackdropTemplate")
    frame:SetFrameLevel(parent:GetFrameLevel() + 1)
    frame:SetBackdrop({ bgFile = BACKING, insets = { left = 0, right = 0, top = 0, bottom = 0 } })
    frame:SetBackdropColor(0.04, 0.04, 0.06, 0.92)
    local row = { frame = frame, dots = {} }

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

    row.label = overlay:CreateFontString(nil, "OVERLAY")
    row.text = overlay:CreateFontString(nil, "OVERLAY")
    row.text:SetPoint("RIGHT", frame, "RIGHT", -6, 0)
    row.text:SetJustifyH("RIGHT")
    row.label:SetPoint("LEFT", frame, "LEFT", 6, 0)
    row.label:SetPoint("RIGHT", row.text, "LEFT", -6, 0)
    row.label:SetJustifyH("LEFT")
    local font = textures.font or STANDARD_TEXT_FONT
    for _, fs in ipairs({ row.label, row.text }) do
        if fs:SetFont(font, 10, "THICKOUTLINE") == false then fs:SetFont(STANDARD_TEXT_FONT, 10, "THICKOUTLINE") end -- (a font the client cannot load)
        fs:SetWordWrap(false)
        fs:SetTextColor(1, 1, 1)
        fs:SetShadowColor(0, 0, 0, 1)
        fs:SetShadowOffset(1, -1)
    end
    row.label:SetTextColor(0.92, 0.92, 0.96)

    -- an ownership row's dots, and the tooltip over them
    row.hit = CreateFrame("Frame", nil, overlay)
    row.hit:SetAllPoints(frame)
    row.hit:SetScript("OnEnter", function(self)
        local bar = self.bar
        if not (bar and bar.items) then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(bar.label or "", 1, 1, 1)
        for _, item in ipairs(bar.items) do
            local c = color(item.side)
            GameTooltip:AddDoubleLine(item.label or "", (SIDE_WORDS[item.side] or "") .. ", " .. (STATE_WORDS[item.state] or ""),
                c[1], c[2], c[3], 0.8, 0.8, 0.85)
        end
        GameTooltip:Show()
    end)
    row.hit:SetScript("OnLeave", function() GameTooltip:Hide() end)
    row.hit:EnableMouse(false)
    if Garrison.offer then Garrison.offer(row) end -- (Atelier.lua: the parts, to restyle)
    return row
end

local function dot(row, i)
    local d = row.dots[i]
    if not d then
        d = row.overlay:CreateTexture(nil, "ARTWORK", nil, 1)
        d:SetTexture(DOT)
        d:SetSize(DOT_SIZE, DOT_SIZE)
        row.dots[i] = d
    end
    return d
end

local function drawRow(row, bar)
    local c = color(bar.side)
    row.hit.bar = bar
    local owners = bar.kind == "owners"
    local note = bar.kind == "note"

    row.frame:SetHeight((owners or note) and SMALL_HEIGHT or ROW_HEIGHT)
    row.overlay:SetBackdropBorderColor(c[1], c[2], c[3], 0.9)
    row.hit:EnableMouse(owners)
    row.label:SetText(owners and "" or bar.label or "")
    row.text:SetText(bar.text or "")
    row.label:SetTextColor(note and 0.75 or 0.92, note and 0.65 or 0.92, note and 0.45 or 0.96)

    -- dots
    local used = 0
    if owners then
        local fit = math.max(1, math.floor((row.frame:GetWidth() - 12 + DOT_GAP) / (DOT_SIZE + DOT_GAP))) -- (the tooltip lists all)
        for i, item in ipairs(bar.items or {}) do
            if i > fit then break end
            local d = dot(row, i)
            local dc = item.state == "unknown" and COLORS.unknown or color(item.side)
            d:ClearAllPoints()
            d:SetPoint("LEFT", row.frame, "LEFT", 6 + (i - 1) * (DOT_SIZE + DOT_GAP), 0)
            d:SetVertexColor(dc[1], dc[2], dc[3], item.state == "assault" and 0.5 or 1)
            d:Show()
            used = i
        end
    end
    for i = used + 1, #row.dots do row.dots[i]:Hide() end

    -- fills
    row.spark:Hide()
    row.fill:Hide(); row.right:Hide()
    if owners or note then return end
    local width = row.frame:GetWidth()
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
        row.fill:ClearAllPoints()
        row.fill:SetPoint("BOTTOMLEFT", row.frame, "BOTTOMLEFT", 1, 2)
        row.fill:SetPoint("TOPRIGHT", row.frame, "TOPRIGHT", -2, -1)
        row.fill:SetStatusBarColor(c[1], c[2], c[3], 0.3); row.fill:SetValue(1); row.fill:Show()
    elseif bar.fraction then
        row.fill:ClearAllPoints()
        row.fill:SetPoint("BOTTOMLEFT", row.frame, "BOTTOMLEFT", 1, 2)
        row.fill:SetPoint("TOPRIGHT", row.frame, "TOPRIGHT", -2, -1)
        row.fill:SetStatusBarColor(c[1], c[2], c[3], 1); row.fill:SetValue(bar.fraction); row.fill:Show()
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
    for _, row in ipairs(rows) do
        row.used = row.frame:IsShown()
        if row.used then
            row.frame:ClearAllPoints()
            row.frame:SetWidth(db.width)
            if db.up then
                row.frame:SetPoint("BOTTOMLEFT", container, "TOPLEFT", 0, GAP + y)
            else
                row.frame:SetPoint("TOPLEFT", container, "BOTTOMLEFT", 0, -(GAP + y))
            end
            y = y + row.frame:GetHeight() + GAP
        end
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
    shown = {}
    if container then Bars.stack() end
end

-- The rows for `bars`, a row each, reusing what is there.
function Bars.show(bars)
    if not container then return end
    shown = bars or {}
    for i, bar in ipairs(shown) do
        rows[i] = rows[i] or buildRow()
        rows[i].frame:Show()
        rows[i].frame:SetWidth(settings().width)
        drawRow(rows[i], bar)
    end
    for i = #shown + 1, #rows do rows[i].frame:Hide() end
    Bars.stack()
end

-- A row of its own under `parent`, outside the stack (Atelier's studio makes its samples with these), and the drawing of
-- a bar into it. The row takes no mouse; the caller places it.
function Bars.build(parent)
    if not next(textures) then for kind in pairs(Garrison.MEDIA) do textures[kind] = Garrison.media(kind) end end
    return buildRow(parent)
end
function Bars.draw(row, bar)
    row.frame:Show()
    drawRow(row, bar)
end

function Bars.frame() return container end
function Bars.rows() return rows end
function Bars.shown() return shown end
