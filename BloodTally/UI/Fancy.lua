local ADDON, KB = ...

-- The "fancy" look shared by the welcome and What's new windows: near black, blood
-- red and gold, whatever the main window theme is. Only drawing helpers live here;
-- each window builds its own content with them.

local Fancy = {}
KB.Fancy = Fancy

local FLAT = "Interface\\Buttons\\WHITE8X8"
local FONT = STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF"
Fancy.FONT = FONT
Fancy.TITLE_FONT = "Fonts\\MORPHEUS.TTF"

local C = {
    bg      = { 0.055, 0.04, 0.045 },
    blood   = { 0.50, 0.05, 0.08 },
    bloodHi = { 0.78, 0.10, 0.13 },
    gold    = { 1.00, 0.82, 0.00 },
    goldDim = { 0.70, 0.54, 0.20 },
    text    = { 0.93, 0.90, 0.86 },
    muted   = { 0.62, 0.58, 0.54 },
}
Fancy.C = C

local function paint(tex, c, a)
    tex:SetColorTexture(c[1], c[2], c[3], a or 1)
end
Fancy.paint = paint

-- Gradient from `c1` to `c2`: top to bottom ("VERTICAL") or left to right
-- ("HORIZONTAL"). The API changed between clients (colour objects vs. numbers),
-- so the new form is tried first.
local function gradient(tex, dir, c1, a1, c2, a2)
    tex:SetTexture(FLAT)
    -- Both API forms take the "min" colour first: bottom for VERTICAL, left for HORIZONTAL.
    local minC, minA, maxC, maxA = c1, a1, c2, a2
    if dir == "VERTICAL" then minC, minA, maxC, maxA = c2, a2, c1, a1 end
    if CreateColor and pcall(tex.SetGradient, tex, dir,
            CreateColor(minC[1], minC[2], minC[3], minA),
            CreateColor(maxC[1], maxC[2], maxC[3], maxA)) then
        return
    end
    if tex.SetGradientAlpha then
        tex:SetGradientAlpha(dir, minC[1], minC[2], minC[3], minA, maxC[1], maxC[2], maxC[3], maxA)
    else
        tex:SetColorTexture(c1[1], c1[2], c1[3], (a1 + a2) / 2)
    end
end
Fancy.gradient = gradient

-- A 1px rectangle `inset` pixels inside `f`.
function Fancy.outline(f, c, a, inset, layer)
    inset = inset or 0
    local function edge(p1, x1, y1, p2, x2, y2, w, h)
        local t = f:CreateTexture(nil, layer or "BORDER")
        paint(t, c, a)
        t:SetPoint(p1, x1, y1)
        t:SetPoint(p2, x2, y2)
        if w then t:SetWidth(w) end
        if h then t:SetHeight(h) end
    end
    edge("TOPLEFT", inset, -inset, "TOPRIGHT", -inset, -inset, nil, 1)
    edge("BOTTOMLEFT", inset, inset, "BOTTOMRIGHT", -inset, inset, nil, 1)
    edge("TOPLEFT", inset, -inset, "BOTTOMLEFT", inset, inset, 1, nil)
    edge("TOPRIGHT", -inset, -inset, "BOTTOMRIGHT", -inset, inset, 1, nil)
end

-- Small gold diamond (a rotated square) centred on (x, y) from `f`'s TOPLEFT.
function Fancy.diamond(f, x, y, size, color)
    local d = f:CreateTexture(nil, "ARTWORK")
    paint(d, color or C.gold, 1)
    d:SetSize(size, size)
    d:SetPoint("CENTER", f, "TOPLEFT", x, y)
    if d.SetRotation then d:SetRotation(math.rad(45)) end
    return d
end

function Fancy.fs(parent, size, color, justify, font, flags)
    local fs = parent:CreateFontString(nil, "OVERLAY")
    fs:SetFont(font or FONT, size, flags or "")
    fs:SetJustifyH(justify or "LEFT")
    fs:SetTextColor(color[1], color[2], color[3])
    return fs
end

-- Horizontal gold rule from x1 to x2 at y, with a diamond at each end and one in
-- the middle (pass gap > 0 to leave the middle open around it).
function Fancy.ornament(f, x1, x2, y, gap)
    local mid = (x1 + x2) / 2
    gap = gap or 0
    for _, seg in ipairs({ { x1, mid - gap }, { mid + gap, x2 } }) do
        local rule = f:CreateTexture(nil, "ARTWORK")
        paint(rule, C.goldDim, 0.8)
        rule:SetHeight(1)
        rule:SetPoint("TOPLEFT", f, "TOPLEFT", seg[1], y)
        rule:SetWidth(math.max(1, seg[2] - seg[1]))
    end
    Fancy.diamond(f, x1, y - 0.5, 6)
    Fancy.diamond(f, x2, y - 0.5, 6)
    Fancy.diamond(f, mid, y - 0.5, 8)
end

-- A movable dialog with the fancy frame and a close button. `name` is a global
-- name (Escape closes it). If `previous` is shown, the new one takes its place.
function Fancy.window(name, width, previous)
    local point, relPoint, px, py = "CENTER", "CENTER", 0, 60
    if previous then
        if previous:IsShown() then
            local p, _, rp, x, y = previous:GetPoint()
            if p then point, relPoint, px, py = p, rp, x, y end
        end
        previous:Hide()
    end

    local f = CreateFrame("Frame", nil, UIParent)
    f:SetWidth(width)
    f:SetPoint(point, UIParent, relPoint, px, py)
    f:SetFrameStrata("DIALOG")
    f:EnableMouse(true)
    f:SetMovable(true)
    f:SetClampedToScreen(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)

    -- Background: near black, a red glow under the banner, gold double frame.
    local bg = f:CreateTexture(nil, "BACKGROUND", nil, -8)
    bg:SetAllPoints()
    paint(bg, C.bg, 0.97)
    local glow = f:CreateTexture(nil, "BACKGROUND", nil, -7)
    glow:SetPoint("TOPLEFT", 1, -1)
    glow:SetPoint("TOPRIGHT", -1, -1)
    glow:SetHeight(150)
    gradient(glow, "VERTICAL", C.blood, 0.55, C.bg, 0)
    local shade = f:CreateTexture(nil, "BACKGROUND", nil, -7)
    shade:SetPoint("BOTTOMLEFT", 1, 1)
    shade:SetPoint("BOTTOMRIGHT", -1, 1)
    shade:SetHeight(120)
    gradient(shade, "VERTICAL", { 0, 0, 0 }, 0, { 0, 0, 0 }, 0.5)
    Fancy.outline(f, C.goldDim, 1, 0)
    Fancy.outline(f, C.goldDim, 0.35, 4)
    Fancy.diamond(f, 4, -4, 7)
    Fancy.diamond(f, width - 4, -4, 7)

    local close = CreateFrame("Button", nil, f)
    close:SetSize(24, 24)
    close:SetPoint("TOPRIGHT", -10, -10)
    close.text = Fancy.fs(close, 14, C.muted, "CENTER")
    close.text:SetPoint("CENTER")
    close.text:SetText("X")
    close:SetScript("OnEnter", function(self) self.text:SetTextColor(1, 0.25, 0.25) end)
    close:SetScript("OnLeave", function(self) self.text:SetTextColor(C.muted[1], C.muted[2], C.muted[3]) end)
    close:SetScript("OnClick", function() f:Hide() end)
    f.close = close

    -- UISpecialFrames needs a global name (Escape closes it); register it once.
    if not _G[name] then tinsert(UISpecialFrames, name) end
    _G[name] = f
    return f
end

-- Banner at the top of a fancy window: icon, big title, ornament and a subtitle.
-- Returns the y (from the top) just below it.
function Fancy.banner(f, width, title, subtitle, icon)
    local y = -20
    local t = Fancy.fs(f, 36, C.gold, "CENTER", Fancy.TITLE_FONT, "OUTLINE")
    t:SetShadowOffset(2, -2)
    t:SetShadowColor(0, 0, 0, 1)
    t:SetPoint("TOP", 14, y)
    t:SetText(title)

    local crest = f:CreateTexture(nil, "ARTWORK")
    crest:SetSize(38, 38)
    crest:SetPoint("RIGHT", t, "LEFT", -10, 0)
    crest:SetTexture(icon or "Interface\\Icons\\Ability_Gouge")
    crest:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    local crestFrame = f:CreateTexture(nil, "BORDER")
    paint(crestFrame, C.goldDim, 1)
    crestFrame:SetPoint("TOPLEFT", crest, -2, 2)
    crestFrame:SetPoint("BOTTOMRIGHT", crest, 2, -2)

    y = y - 54
    Fancy.ornament(f, 34, width - 34, y, 70)

    y = y - 10
    local sub = Fancy.fs(f, 11, C.muted, "CENTER")
    sub:SetPoint("TOP", 0, y)
    sub:SetText(subtitle)
    return y - 16
end

-- Section title in the title font, with a gold rule under it, `inset` pixels in from
-- both sides of `f` (default 24). Returns the y below.
function Fancy.section(f, text, y, inset)
    inset = inset or 24
    local fs = Fancy.fs(f, 20, C.gold, "LEFT", Fancy.TITLE_FONT)
    fs:SetShadowOffset(1, -1)
    fs:SetPoint("TOPLEFT", inset + 4, y)
    fs:SetText(text)
    local rule = f:CreateTexture(nil, "ARTWORK")
    paint(rule, C.goldDim, 0.9)
    rule:SetPoint("TOPLEFT", inset, y - 28)
    rule:SetPoint("TOPRIGHT", -inset, y - 28)
    rule:SetHeight(1)
    return y - 32, fs
end

-- Small gold text link (e.g. "All settings >").
function Fancy.textLink(parent, text, onClick)
    local b = CreateFrame("Button", nil, parent)
    b.text = Fancy.fs(b, 11, C.goldDim, "RIGHT")
    b.text:SetPoint("RIGHT")
    b.text:SetText(text)
    b:SetSize(b.text:GetStringWidth() + 4, 18)
    b:SetScript("OnEnter", function(self) self.text:SetTextColor(C.gold[1], C.gold[2], C.gold[3]) end)
    b:SetScript("OnLeave", function(self) self.text:SetTextColor(C.goldDim[1], C.goldDim[2], C.goldDim[3]) end)
    b:SetScript("OnClick", onClick)
    return b
end

-- Big blood-red button with a gold frame.
function Fancy.redButton(parent, text, w, h)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(w, h)
    local bg = b:CreateTexture(nil, "BACKGROUND")
    bg:SetPoint("TOPLEFT", 1, -1)
    bg:SetPoint("BOTTOMRIGHT", -1, 1)
    local shine = b:CreateTexture(nil, "ARTWORK")
    shine:SetPoint("TOPLEFT", 2, -2)
    shine:SetPoint("TOPRIGHT", -2, -2)
    shine:SetHeight(math.floor(h * 0.4))
    gradient(shine, "VERTICAL", { 1, 1, 1 }, 0.14, { 1, 1, 1 }, 0)
    Fancy.outline(b, C.goldDim, 1, 0, "BORDER")
    b.text = Fancy.fs(b, 14, { 1, 1, 1 }, "CENTER")
    b.text:SetShadowOffset(1, -1)
    b.text:SetPoint("CENTER", 0, 0)
    b.text:SetText(text)
    local function paintBg(hover)
        if hover then gradient(bg, "VERTICAL", C.bloodHi, 1, C.blood, 1)
        else gradient(bg, "VERTICAL", { 0.62, 0.08, 0.10 }, 1, { 0.30, 0.02, 0.04 }, 1) end
    end
    paintBg(false)
    b:SetScript("OnEnter", function() paintBg(true) end)
    b:SetScript("OnLeave", function() paintBg(false) end)
    b:SetScript("OnMouseDown", function() b.text:SetPoint("CENTER", 1, -1) end)
    b:SetScript("OnMouseUp", function() b.text:SetPoint("CENTER", 0, 0) end)
    return b
end
