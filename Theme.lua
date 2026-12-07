-- ImpotPointGouv: visual theme (dark rounded panels, gold accent, Inter font).
local _, ns = ...
local Tr = ns.L
local T = {}
ns.Theme = T

T.C = {
    window   = { 0.051, 0.055, 0.063, 0.97 },
    header   = { 0.071, 0.075, 0.086, 1 },
    surface  = { 0.090, 0.094, 0.106, 1 },
    surface2 = { 0.125, 0.130, 0.145, 1 },
    hover    = { 0.165, 0.170, 0.188, 1 },
    border   = { 1, 1, 1, 0.07 },
    gold     = { 0.878, 0.659, 0.239, 1 },
    goldSoft = { 0.878, 0.659, 0.239, 0.16 },
    text     = { 0.925, 0.902, 0.839, 1 },
    muted    = { 0.580, 0.570, 0.545, 1 },
    faint    = { 0.380, 0.375, 0.360, 1 },
    pos      = { 0.361, 0.820, 0.451, 1 },
    neg      = { 0.929, 0.361, 0.322, 1 },
}

local WHITE = "Interface\\Buttons\\WHITE8X8"
local CIRCLE = ns.MEDIA .. "circle.tga"
local FONT_REG = ns.MEDIA .. "fonts\\Inter-Regular.ttf"
local FONT_SEMI = ns.MEDIA .. "fonts\\Inter-SemiBold.ttf"
T.WHITE, T.CIRCLE = WHITE, CIRCLE

-- ------------------------------------------------------------ text
-- Every text drawn with our font, to draw it again once the font files are loaded (weak keys: no leak).
local fonted = setmetatable({}, { __mode = "k" })
-- One font object per size and weight: setting its font again redraws every text that uses it, and
-- Options › "Use the game's font" switches them all to the game font (in case a label stays blank).
local fontObjs = {}
local function GameFont() return ns.db and ns.db.settings and ns.db.settings.gameFont end
local function ApplyFont(o, size, bold)
    -- Font objects' SetFont returns nothing: only an explicit false means the file failed.
    local ok = not GameFont() and o:SetFont(bold and FONT_SEMI or FONT_REG, size, "")
    if GameFont() or ok == false then o:SetFont(STANDARD_TEXT_FONT, size, "") end
    o:SetShadowOffset(0, 0)
end
local function FontObj(size, bold)
    if not CreateFont then return nil end
    local key = (bold and "B" or "R") .. size
    local o = fontObjs[key]
    if not o then
        o = CreateFont("ImpotPointGouvFont" .. key)
        o.ipgSize, o.ipgBold = size, bold
        ApplyFont(o, size, bold)
        fontObjs[key] = o
    end
    return o
end
function T.SetFont(fs, size, bold)
    local o = FontObj(size, bold)
    if o and fs.SetFontObject then
        -- Keep the colour and alignment the text already had (a font object brings its own).
        local r, g, b, a
        if fs.GetTextColor then r, g, b, a = fs:GetTextColor() end
        local jh = fs.GetJustifyH and fs:GetJustifyH()
        fs:SetFontObject(o)
        if r then fs:SetTextColor(r, g, b, a) end
        if jh then fs:SetJustifyH(jh) end
    else
        local ok = not GameFont() and fs:SetFont(bold and FONT_SEMI or FONT_REG, size, "")
        if GameFont() or ok == false then fs:SetFont(STANDARD_TEXT_FONT, size, "") end
    end
    fs:SetShadowOffset(0, 0)
    fonted[fs] = { size, bold }
end

-- A text whose font file was not loaded yet when it was first set can stay blank (some pills had no label).
-- Load both font files right away, then set the font and the text of every label again once in the world,
-- and the first time each of our windows opens.
local preload = UIParent and UIParent.CreateFontString and UIParent:CreateFontString(nil, "BACKGROUND")
if preload then
    preload:SetFont(FONT_SEMI, 12, ""); preload:SetText("AaIi"); preload:SetFont(FONT_REG, 12, ""); preload:SetText("AaIi")
    preload:SetAlpha(0)
end
function T.RefreshFonts()
    for _, o in pairs(fontObjs) do
        -- Through another font first, so the game really loads the file again.
        o:SetFont(STANDARD_TEXT_FONT, o.ipgSize, "")
        ApplyFont(o, o.ipgSize, o.ipgBold)
    end
    for fs, f in pairs(fonted) do
        if not fontObjs[(f[2] and "B" or "R") .. f[1]] then
            local ok = not GameFont() and fs:SetFont(f[2] and FONT_SEMI or FONT_REG, f[1], "")
            if GameFont() or ok == false then fs:SetFont(STANDARD_TEXT_FONT, f[1], "") end
        end
        local t = fs.GetText and fs:GetText()
        if t and t ~= "" then fs:SetText(""); fs:SetText(t) end
    end
end
local fontWatch = CreateFrame("Frame")
fontWatch:RegisterEvent("PLAYER_ENTERING_WORLD")
fontWatch:SetScript("OnEvent", function(self)
    self:UnregisterEvent("PLAYER_ENTERING_WORLD")
    C_Timer.After(1, T.RefreshFonts)
end)
-- First time a window is shown: its labels drawn again (frames built before the font was ready).
function T.RefreshOnFirstShow(f)
    if not f or not f.HookScript then return end
    local done
    f:HookScript("OnShow", function() if not done then done = true; C_Timer.After(0, T.RefreshFonts) end end)
end

function T.Text(parent, size, opts)
    opts = opts or {}
    local fs = parent:CreateFontString(nil, opts.layer or "OVERLAY")
    T.SetFont(fs, size or 12, opts.bold)
    local c = opts.color or T.C.text
    fs:SetTextColor(c[1], c[2], c[3], c[4] or 1)
    fs:SetJustifyH(opts.justify or "LEFT")
    if fs.SetWordWrap then fs:SetWordWrap(opts.wrap or false) end
    if opts.text then fs:SetText(opts.text) end
    return fs
end

-- ------------------------------------------------------------ rounded surfaces
-- A rounded rectangle = 4 quarter circles + 3 bands. No external texture.
local function RoundedLayer(frame, radius, layer, sub, inset)
    inset = inset or 0
    local parts = {}
    local function Tex()
        local t = frame:CreateTexture(nil, layer, nil, sub)
        parts[#parts + 1] = t
        return t
    end
    local r = radius
    local corners = {
        { "TOPLEFT", 0, 0.5, 0, 0.5, inset, -inset },
        { "TOPRIGHT", 0.5, 1, 0, 0.5, -inset, -inset },
        { "BOTTOMLEFT", 0, 0.5, 0.5, 1, inset, inset },
        { "BOTTOMRIGHT", 0.5, 1, 0.5, 1, -inset, inset },
    }
    for _, c in ipairs(corners) do
        local t = Tex()
        t:SetTexture(CIRCLE)
        t:SetTexCoord(c[2], c[3], c[4], c[5])
        t:SetSize(r, r)
        t:SetPoint(c[1], frame, c[1], c[6], c[7])
    end
    local top = Tex(); top:SetTexture(WHITE)
    top:SetPoint("TOPLEFT", frame, "TOPLEFT", inset + r, -inset)
    top:SetPoint("BOTTOMRIGHT", frame, "TOPRIGHT", -inset - r, -inset - r)
    local bottom = Tex(); bottom:SetTexture(WHITE)
    bottom:SetPoint("TOPLEFT", frame, "BOTTOMLEFT", inset + r, inset + r)
    bottom:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -inset - r, inset)
    local mid = Tex(); mid:SetTexture(WHITE)
    mid:SetPoint("TOPLEFT", frame, "TOPLEFT", inset, -inset - r)
    mid:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -inset, inset + r)
    local obj = { parts = parts }
    function obj:SetColor(c)
        for _, t in ipairs(parts) do t:SetVertexColor(c[1], c[2], c[3], c[4] or 1) end
    end
    function obj:SetShown(v) for _, t in ipairs(parts) do t:SetShown(v) end end
    return obj
end

-- Rounded background with a 1 px border. Returns the "fill" object (to change the color on hover).
function T.Surface(frame, color, radius, borderColor)
    radius = radius or 8
    local border = RoundedLayer(frame, radius, "BACKGROUND", -8, 0)
    border:SetColor(borderColor or T.C.border)
    local fill = RoundedLayer(frame, radius - 1, "BACKGROUND", -7, 1)
    fill:SetColor(color or T.C.surface)
    frame.ipgBorder, frame.ipgFill = border, fill
    return fill, border
end

function T.Rounded(frame, color, radius, layer, sub)
    local o = RoundedLayer(frame, radius or 6, layer or "ARTWORK", sub or 0, 0)
    o:SetColor(color)
    return o
end

-- ------------------------------------------------------------ buttons
-- style: "ghost" (subtle background) | "pill" (selection segment) | "primary" (gold)
function T.Button(parent, label, width, height, onClick, style)
    style = style or "ghost"
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(width or 90, height or 24)
    local base = style == "primary" and T.C.gold or T.C.surface2
    local fill = T.Surface(b, base, math.floor((height or 24) / 2) < 8 and math.floor((height or 24) / 2) or 7)
    b.text = T.Text(b, 12, { bold = style ~= "ghost", justify = "CENTER",
        color = style == "primary" and { 0.08, 0.07, 0.05, 1 } or T.C.text })
    b.text:SetPoint("CENTER", 0, 0)
    -- The translated text may be longer: the button widens if needed (never shrinks).
    local setText = b.text.SetText
    b.text.SetText = function(self, t)
        setText(self, t)
        local w = (self:GetStringWidth() or 0) + 18
        if w > b:GetWidth() then b:SetWidth(w) end
    end
    b.text:SetText(label)
    b.selected = false
    function b:Refresh()
        if self.disabled then
            fill:SetColor(T.C.surface); self.text:SetTextColor(unpack(T.C.faint)); return
        end
        if style == "primary" then
            fill:SetColor(self.hover and { 0.95, 0.74, 0.32, 1 } or T.C.gold)
        elseif self.selected then
            -- Opaque background (otherwise the gold border, drawn below, shows through and hides the gold text).
            fill:SetColor({ 0.235, 0.200, 0.125, 1 }); self.ipgBorder:SetColor({ T.C.gold[1], T.C.gold[2], T.C.gold[3], 0.55 })
            self.text:SetTextColor(unpack(T.C.gold)); return
        else
            fill:SetColor(self.hover and T.C.hover or T.C.surface2)
        end
        self.ipgBorder:SetColor(T.C.border)
        if style ~= "primary" then self.text:SetTextColor(unpack(T.C.text)) end
    end
    function b:SetSelected(v) self.selected = v; self:Refresh() end
    function b:SetDisabled(v) self.disabled = v; self:Refresh() end
    b:SetScript("OnEnter", function(self)
        self.hover = true; self:Refresh()
        if self.tooltip then
            -- Tooltip on the free side: below the button if it is at the top of the screen, above otherwise (never over the bar).
            local _, y = self:GetCenter()
            local top = y and UIParent:GetHeight() and y > UIParent:GetHeight() * 0.5
            GameTooltip:SetOwner(self, top and "ANCHOR_BOTTOM" or "ANCHOR_TOP")
            GameTooltip:AddLine(self.tooltip, 1, 1, 1, true)
            GameTooltip:Show()
        end
    end)
    b:SetScript("OnLeave", function(self) self.hover = false; self:Refresh(); GameTooltip:Hide() end)
    b:SetScript("OnClick", function(self, ...)
        if self.disabled then return end
        if PlaySound and SOUNDKIT then PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON) end
        if onClick then onClick(self, ...) end
    end)
    b:Refresh()
    return b
end

-- Tab in a "title + gold underline" style.
function T.Tab(parent, label, onClick)
    local b = CreateFrame("Button", nil, parent)
    b.text = T.Text(b, 13, { bold = true, color = T.C.muted })
    b.text:SetPoint("CENTER", 0, 1)
    b.text:SetText(label)
    b:SetSize(b.text:GetStringWidth() + 28, 44)
    b.line = b:CreateTexture(nil, "OVERLAY")
    b.line:SetTexture(WHITE)
    b.line:SetVertexColor(unpack(T.C.gold))
    b.line:SetHeight(2)
    b.line:SetPoint("BOTTOMLEFT", 12, 0)
    b.line:SetPoint("BOTTOMRIGHT", -12, 0)
    b.line:Hide()
    function b:SetSelected(v)
        self.selected = v
        self.line:SetShown(v)
        local c = v and T.C.text or (self.disabled and T.C.faint or T.C.muted)
        self.text:SetTextColor(c[1], c[2], c[3])
    end
    b:SetScript("OnEnter", function(self)
        if not self.selected and not self.disabled then self.text:SetTextColor(unpack(T.C.text)) end
        if self.tooltip then
            GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
            GameTooltip:AddLine(self.tooltip, 1, 1, 1, true)
            GameTooltip:Show()
        end
    end)
    b:SetScript("OnLeave", function(self) self:SetSelected(self.selected); GameTooltip:Hide() end)
    b:SetScript("OnClick", function(self) if not self.disabled and onClick then onClick(self) end end)
    b:SetSelected(false)
    return b
end

-- Scroll bar for the lists drawn by offset (rows reused, no ScrollFrame).
-- o = { total = fn() rows in the list, visible = fn() rows on screen, get = fn() offset, set = fn(offset),
--       top = px, bottom = px, right = px }. Hidden when everything fits. Drag the thumb, or click the track to jump there.
-- It follows the list by itself (checked a few times a second while visible): no call needed in the Draw functions.
function T.ScrollBar(frame, o)
    local bar = CreateFrame("Frame", nil, frame)
    bar:SetWidth(12)
    bar:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -(o.right or 1), -(o.top or 6))
    bar:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -(o.right or 1), o.bottom or 6)
    bar:SetFrameLevel((frame:GetFrameLevel() or 1) + 20)
    bar:EnableMouse(true)
    local track = CreateFrame("Frame", nil, bar)
    track:SetPoint("TOP"); track:SetPoint("BOTTOM"); track:SetWidth(4)
    T.Rounded(track, { 1, 1, 1, 0.06 }, 2)
    local thumb = CreateFrame("Frame", nil, bar)
    thumb:SetWidth(4)
    thumb:SetFrameLevel((bar:GetFrameLevel() or 1) + 1)
    local fill = T.Rounded(thumb, { 0.55, 0.53, 0.50, 0.75 }, 2)
    thumb:EnableMouse(true)

    local function Range() return math.max(0, (o.total() or 0) - (o.visible() or 0)) end
    local function Geometry()
        local h = bar:GetHeight() or 0
        local total, vis = o.total() or 0, o.visible() or 0
        local th = (total > 0) and math.max(20, math.min(h, h * vis / total)) or h
        return h, th
    end
    function bar:Update()
        local range = Range()
        if range <= 0 then self:SetAlpha(0); thumb:EnableMouse(false); self:EnableMouse(false); return end
        self:SetAlpha(1); thumb:EnableMouse(true); self:EnableMouse(true)
        local h, th = Geometry()
        local off = math.max(0, math.min(range, o.get() or 0))
        thumb:SetHeight(th)
        thumb:ClearAllPoints()
        thumb:SetPoint("TOP", bar, "TOP", 0, -((h - th) * off / range))
    end
    local function CursorY()
        local _, y = GetCursorPosition()
        return y / (bar:GetEffectiveScale() or 1)
    end
    -- Offset for a thumb whose top is at `y` pixels below the top of the bar.
    local function OffsetAt(y)
        local h, th = Geometry()
        local range = Range()
        if h - th <= 0 then return 0 end
        return math.floor(math.max(0, math.min(1, y / (h - th))) * range + 0.5)
    end
    local drag
    local function Hover(v)
        local w = (v or drag) and 6 or 4
        thumb:SetWidth(w); track:SetWidth(w)
        fill:SetColor((v or drag) and { 0.88, 0.66, 0.24, 0.9 } or { 0.55, 0.53, 0.50, 0.75 })
    end
    thumb:SetScript("OnMouseDown", function()
        drag = { y = CursorY(), top = (bar:GetTop() or 0) - (thumb:GetTop() or 0) }
        Hover(true)
    end)
    -- Click on the track: the thumb jumps under the cursor, and follows it while the button is held.
    bar:SetScript("OnMouseDown", function()
        local _, th = Geometry()
        local y = (bar:GetTop() or 0) - CursorY() - th / 2
        o.set(OffsetAt(y))
        bar:Update()
        drag = { y = CursorY(), top = (bar:GetTop() or 0) - (thumb:GetTop() or 0) }
        Hover(true)
    end)
    local function Stop() drag = nil; Hover(thumb:IsMouseOver()) end
    thumb:SetScript("OnMouseUp", Stop)
    bar:SetScript("OnMouseUp", Stop)
    thumb:SetScript("OnEnter", function() Hover(true) end)
    thumb:SetScript("OnLeave", function() Hover(false) end)
    bar:SetScript("OnHide", function() drag = nil; Hover(false) end)
    local wait = 0
    bar:SetScript("OnUpdate", function(self, el)
        if drag then
            if not IsMouseButtonDown or not IsMouseButtonDown("LeftButton") then Stop(); return end
            local off = OffsetAt(drag.top + (drag.y - CursorY()))
            if off ~= o.get() then o.set(off) end
            self:Update()
            return
        end
        wait = wait - (el or 0)
        if wait > 0 then return end
        wait = 0.1
        self:Update()
    end)
    bar:Update()
    return bar
end

function T.Divider(parent, alpha)
    local t = parent:CreateTexture(nil, "ARTWORK")
    t:SetTexture(WHITE)
    t:SetVertexColor(1, 1, 1, alpha or 0.06)
    t:SetHeight(1)
    return t
end

-- Close button (drawn cross).
function T.CloseButton(parent, onClick)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(28, 28)
    local bg = T.Rounded(b, { 1, 1, 1, 0 }, 6, "BACKGROUND")
    local function Bar(angle)
        local l = b:CreateLine(nil, "ARTWORK")
        l:SetThickness(1.6)
        l:SetColorTexture(1, 1, 1, 1)
        local d = 5
        l:SetStartPoint("CENTER", b, -d * angle, -d)
        l:SetEndPoint("CENTER", b, d * angle, d)
        l:SetVertexColor(unpack(T.C.muted))
        return l
    end
    local l1, l2 = Bar(1), Bar(-1)
    b:SetScript("OnEnter", function()
        bg:SetColor({ T.C.neg[1], T.C.neg[2], T.C.neg[3], 0.18 })
        l1:SetVertexColor(unpack(T.C.text)); l2:SetVertexColor(unpack(T.C.text))
    end)
    b:SetScript("OnLeave", function()
        bg:SetColor({ 1, 1, 1, 0 })
        l1:SetVertexColor(unpack(T.C.muted)); l2:SetVertexColor(unpack(T.C.muted))
    end)
    b:SetScript("OnClick", onClick)
    return b
end

-- Small color dot (category).
function T.Dot(parent, size, color)
    local t = parent:CreateTexture(nil, "ARTWORK")
    t:SetTexture(CIRCLE)
    t:SetSize(size, size)
    t:SetVertexColor(color[1], color[2], color[3], color[4] or 1)
    return t
end

-- Item tooltip (like in the bags) on hover.
function T.ItemTooltip(owner, id, anchor)
    if not id then return false end
    GameTooltip:SetOwner(owner, anchor or "ANCHOR_RIGHT")
    if GameTooltip.SetItemByID then
        GameTooltip:SetItemByID(id)
    else
        GameTooltip:SetHyperlink("item:" .. id)
    end
    return true
end

-- Same rule for hand-made tooltips.
function T.TooltipAnchor(owner)
    local _, y = owner:GetCenter()
    local top = y and UIParent:GetHeight() and y > UIParent:GetHeight() * 0.5
    return top and "ANCHOR_BOTTOM" or "ANCHOR_TOP"
end

-- ------------------------------------------------------------ Esc and dialogs without Blizzard's tables
-- On this client, writing into Blizzard's own tables (UISpecialFrames, StaticPopupDialogs) or showing a
-- StaticPopup from an addon taints the game's code: the Esc menu, logout and confirmations such as
-- buying a bank tab then fail with "AddOn tried to call the protected function". So the addon closes its
-- windows on Esc by itself, and has its own small dialog.
local escPending = {}
local function EscapeNow(f)
    f:EnableKeyboard(true)
    f:SetPropagateKeyboardInput(true)
    f:SetScript("OnKeyDown", function(self, key)
        if InCombatLockdown() then return end -- in combat keys always go through (the game's rule)
        if key == "ESCAPE" then
            self:SetPropagateKeyboardInput(false)
            self:Hide()
            -- Give the keyboard back once this key press is over.
            C_Timer.After(0, function() if not InCombatLockdown() then self:SetPropagateKeyboardInput(true) end end)
        else
            self:SetPropagateKeyboardInput(true)
        end
    end)
end
local escWatch
function T.CloseOnEscape(f)
    if not InCombatLockdown() then EscapeNow(f); return end
    escPending[#escPending + 1] = f
    if not escWatch then
        escWatch = CreateFrame("Frame")
        escWatch:RegisterEvent("PLAYER_REGEN_ENABLED")
        escWatch:SetScript("OnEvent", function()
            for _, p in ipairs(escPending) do EscapeNow(p) end
            wipe(escPending)
        end)
    end
end

-- T.Dialog{ text = "...", input = true|nil, default = "", accept = "OK", cancel = "Cancel", noCancel = true|nil, onAccept = fn(text) }
local dialog
function T.Dialog(o)
    if not dialog then
        local d = CreateFrame("Frame", "ImpotPointGouvDialog", UIParent)
        d:SetSize(360, 150); d:SetPoint("CENTER", 0, 120)
        d:SetFrameStrata("DIALOG"); d:SetToplevel(true); d:EnableMouse(true); d:SetClampedToScreen(true)
        T.Surface(d, T.C.window, 12, { 1, 1, 1, 0.12 })
        d.text = T.Text(d, 13, { justify = "CENTER", wrap = true })
        d.text:SetPoint("TOPLEFT", 18, -18); d.text:SetPoint("TOPRIGHT", -18, -18)
        local eb = CreateFrame("EditBox", nil, d)
        eb:SetSize(300, 26); eb:SetPoint("TOP", d.text, "BOTTOM", 0, -12)
        eb:SetAutoFocus(false); eb:SetFontObject(ChatFontNormal); eb:SetTextInsets(8, 8, 0, 0)
        T.Surface(eb, T.C.surface2, 6)
        eb:SetScript("OnEnterPressed", function() d.ok:Click() end)
        eb:SetScript("OnEscapePressed", function() d:Hide() end)
        d.eb = eb
        d.ok = T.Button(d, "", 130, 30, function()
            local fn, text = d.onAccept, d.eb:IsShown() and d.eb:GetText() or nil
            d:Hide()
            if fn then fn(text) end
        end, "primary")
        d.ok:SetPoint("BOTTOMRIGHT", d, "BOTTOM", -4, 14)
        d.cancel = T.Button(d, "", 130, 30, function() d:Hide() end)
        d.cancel:SetPoint("BOTTOMLEFT", d, "BOTTOM", 4, 14)
        d:SetScript("OnHide", function() d.eb:ClearFocus() end)
        T.CloseOnEscape(d)
        d:Hide()
        dialog = d
    end
    local d = dialog
    d.text:SetText(o.text or "")
    d.ok.text:SetText(o.accept or OKAY or "OK")
    d.cancel.text:SetText(o.cancel or CANCEL or "Cancel")
    d.cancel:SetShown(not o.noCancel)
    d.onAccept = o.onAccept
    d.eb:SetShown(o.input and true or false)
    d.eb:SetText(o.default or "")
    d:SetHeight(o.input and 150 or 120)
    d:Show(); d:Raise()
    if o.input then d.eb:SetFocus(); d.eb:HighlightText() end
    return d
end
