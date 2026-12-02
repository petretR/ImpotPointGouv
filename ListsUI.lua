-- ImpotPointGouv: "Lists" tab of the main window.
-- Left: the lists (with their number of deals). Right: the items of the selected list,
-- current / usual price, 7-day curve, estimated sales, stock, verdict and deal buying.
local _, ns = ...
local Tr = ns.L
local T, P, LS = ns.Theme, ns.Prices, ns.Lists
local C = T.C
-- Inline icons: unstable price (red-tinted warning triangle) and vendor supply (vendor bag).
local UNSTABLE_ICON = "|TInterface\\DialogFrame\\UI-Dialog-Icon-AlertNew:13:13:0:0:64:64:0:64:0:64:237:92:82|t"
local MERCHANT_ICON = "|TInterface\\GossipFrame\\VendorGossipIcon:11:11:0:0|t"
local LU = {}
ns.ListsUI = LU

local ROWS = 14
local ROW_H = 26
local SIDE_W = 214

local VERDICT = {
    buy  = { "BUY",  { 0.361, 0.820, 0.451, 1 } },
    sell = { "SELL", { 0.878, 0.659, 0.239, 1 } },
    farm = { "FARM", { 0.45, 0.68, 0.95, 1 } },
    craft = { "CRAFT", { 0.60, 0.85, 0.55, 1 } },
}

local DrawRouteRow
local function Money(v) return v and ns.FormatMoney(v, { iconSize = 11, short = true }) or "|cff615f5c—|r" end

-- ------------------------------------------------------------ sorting by column
-- Sorts arr by val(element); unknown values (nil) always last, ties broken by tie.
-- Short effect from a spell description, always "+N Stat": "Permanently enchant gloves to increase Agility by 15."
-- and "Permanently enchant a cloak to give 3 agility." both -> "+15 Agility", "+3 Agility". French wordings too.
-- No amount in it (Crusader, Fiery Weapon: a proc): the description as it is.
local EFFECT_PATTERNS = {
    -- { pattern, index of the amount, index of the stat }
    { "give an? additional %+?(%d+) (.-)%.?$", 1, 2 }, { "give %+?(%d+) (.-)%.?$", 1, 2 },
    { "grant %+?(%d+) (.-)%.?$", 1, 2 }, { "adds? %+?(%d+) (.-)%.?$", 1, 2 },
    { "increases? (.-) by (%d+)", 2, 1 }, { "improves? (.-) by (%d+)", 2, 1 },
    -- (UTF-8: "à" and "é" are two bytes, so no character classes around them.)
    { "conférer %+?(%d+) à (.-)%.?$", 1, 2 }, { "confère %+?(%d+) à (.-)%.?$", 1, 2 },
    { "conférer %+?(%d+) (.-)%.?$", 1, 2 }, { "confère %+?(%d+) (.-)%.?$", 1, 2 },
    { "augmenter? (.-) de (%d+)", 2, 1 }, { "augmente (.-) de (%d+)", 2, 1 },
    { "%+(%d+) (.-)%.?$", 1, 2 },
}
local function CleanStat(stat)
    stat = stat:gsub("%.$", ""):gsub(" to an? [%a%- ]+$", ""):gsub(" to the [%a%- ]+$", ""):gsub(" to your [%a%- ]+$", ""):gsub(" to it$", "")
    stat = stat:gsub("^the wearer's ", ""):gsub("^all of your ", "all "):gsub("^your ", "")
    stat = stat:gsub("^l'", ""):gsub("^la ", ""):gsub("^le ", ""):gsub("^les ", ""):gsub("^votre ", ""):gsub("^vos ", "")
    return (stat:gsub("^%l", string.upper))
end
function LU.ShortEffect(desc)
    if not desc or desc == "" then return nil end
    -- A proc ("often heal… and increase Strength by 100 for 15 sec"): a "+100 Strength" would be wrong.
    local lower = desc:lower()
    if lower:find("%d+ sec") or lower:find("often") or lower:find("chance") or lower:find("souvent") then return desc end
    for _, p in ipairs(EFFECT_PATTERNS) do
        local c = { desc:match(p[1]) }
        if c[1] then
            local stat = CleanStat(c[p[3]])
            if stat ~= "" and #stat <= 40 then return "+" .. c[p[2]] .. " " .. stat end
        end
    end
    return desc
end
-- The enchant's effect, read from the game. Not loaded yet: asks for it, the next hover shows it.
function LU.SpellEffect(spell)
    local f = (C_Spell and C_Spell.GetSpellDescription) or GetSpellDescription
    if f and spell then
        local ok, d = pcall(f, spell)
        if ok and d and d ~= "" then return LU.ShortEffect(d) end
    end
    if C_Spell and C_Spell.RequestLoadSpellData and spell then pcall(C_Spell.RequestLoadSpellData, spell) end
end

-- Recipe level in grey before its name (Enchanting list), or nothing.
function LU.LevelTag(rec)
    return (rec and rec.level and rec.level > 0) and ("|cff8a877f" .. rec.level .. "|r  ") or ""
end

function LU.SortBy(arr, val, desc, tie)
    local v, t = {}, {}
    for _, a in ipairs(arr) do v[a] = val(a); t[a] = tie(a) or "" end
    table.sort(arr, function(a, b)
        local va, vb = v[a], v[b]
        if va == nil or vb == nil then
            if va ~= vb then return va ~= nil end
        elseif va ~= vb then
            if desc then return va > vb end
            return va < vb
        end
        return t[a] < t[b]
    end)
end
-- Readable cooldown duration: "1 d", "3 d", "20 h".
function LU.FmtCooldown(secs)
    if not secs or secs <= 0 then return "|cff615f5c—|r" end
    if secs >= 86400 then
        local d = secs / 86400
        return (d == math.floor(d) and ("%d"):format(d) or ("%.1f"):format(d)) .. " " .. Tr("d")
    end
    return ("%d"):format(math.floor(secs / 3600 + 0.5)) .. " " .. Tr("h")
end

-- Value of a column for an item (list view): name, price, volatility, sales, listed, owned, verdict.
local VERDICT_RANK = { buy = 4, sell = 3, craft = 2, farm = 1 }
function LU.ListValue(key, id, st, verdict)
    if key == "name" then return P.Name(id):lower() end
    if key == "have" then return LS.Have(id) end
    if key == "tag" then return VERDICT_RANK[verdict] end
    if not st then return nil end
    if key == "now" then return st.cur elseif key == "usual" then return st.med
    elseif key == "vol" then return st.cv elseif key == "sales" then return st.sales
    elseif key == "listed" then return st.qty end
end

-- ------------------------------------------------------------ leveling route: dedicated rows
-- Rounded amount: to the silver from 1 s, to the gold from 100 g.
local function RMoney(v, opts)
    if not v then return "|cff615f5c—|r" end
    local a = math.abs(v)
    if a >= 100 then a = math.floor(a / 100 + 0.5) * 100 end
    opts = opts or {}
    return ns.FormatMoney(v < 0 and -a or a, { iconSize = opts.icon or 11, short = true, sign = opts.sign })
end
local SRC_STYLE = {
    known   = { "Known",   { 0.36, 0.82, 0.45 } },
    trainer = { "Trainer", { 0.80, 0.78, 0.72 } },
    ah      = { "AH",      { 0.88, 0.66, 0.24 } },
    vendor  = { "Vendor",  { 0.45, 0.68, 0.95 } },
}
local function RouteUI(r)
    if rawget(r, "rt") then return r.rt end
    local C = ns.Theme.C
    local rt = {}
    rt.range = T.Text(r, 11, { bold = true, color = C.gold }); rt.range:SetPoint("LEFT", 14, 2)
    rt.track = r:CreateTexture(nil, "ARTWORK"); rt.track:SetTexture(T.WHITE)
    rt.track:SetVertexColor(1, 1, 1, 0.07); rt.track:SetSize(54, 2); rt.track:SetPoint("BOTTOMLEFT", 14, 5)
    rt.fill = r:CreateTexture(nil, "OVERLAY"); rt.fill:SetTexture(T.WHITE)
    rt.fill:SetVertexColor(C.gold[1], C.gold[2], C.gold[3], 0.85); rt.fill:SetHeight(2)
    rt.name = T.Text(r, 12); rt.name:SetWordWrap(false)
    rt.crafts = T.Text(r, 12, { justify = "RIGHT", color = C.muted }); rt.crafts:SetPoint("RIGHT", -272, 0)
    rt.pill = CreateFrame("Frame", nil, r); rt.pill:SetHeight(18); rt.pill:SetPoint("LEFT", r, "RIGHT", -252, 0)
    rt.pillBg = T.Rounded(rt.pill, { 1, 1, 1, 0.06 }, 9)
    rt.pillTx = T.Text(rt.pill, 10, { bold = true, justify = "CENTER" }); rt.pillTx:SetPoint("CENTER", 0, 0)
    rt.learn = T.Text(r, 11, { color = C.muted }); rt.learn:SetPoint("LEFT", rt.pill, "RIGHT", 6, 0)
    rt.cost = T.Text(r, 13, { bold = true, justify = "RIGHT" }); rt.cost:SetPoint("RIGHT", -16, 0)
    function rt.SetShown(on)
        for _, w in ipairs({ rt.range, rt.track, rt.fill, rt.name, rt.crafts, rt.pill, rt.learn, rt.cost }) do w:SetShown(on) end
    end
    r.rt = rt
    return rt
end

DrawRouteRow = function(r, row, absIndex, page)
    local C = ns.Theme.C
    local rt = RouteUI(r)
    rt.SetShown(true)
    local main = row.route ~= nil
    local x = row.route or row.alt
    local rc = x.r
    rc.name = rc.name or "?"
    -- Skill range + small progress gauge towards 300.
    if main then
        rt.range:SetText(("%d – %d"):format(x.from, x.to))
        local w = 54
        rt.fill:ClearAllPoints()
        rt.fill:SetPoint("BOTTOMLEFT", rt.track, "BOTTOMLEFT", math.floor(w * x.from / 300), 0)
        rt.fill:SetWidth(math.max(2, math.floor(w * (x.to - x.from) / 300)))
    end
    rt.range:SetShown(main); rt.track:SetShown(main); rt.fill:SetShown(main)
    -- Icon + name.
    local left = main and 86 or 104
    local tex = rc.out and ns.GetItemIcon(rc.out) or (C_Spell and C_Spell.GetSpellTexture and C_Spell.GetSpellTexture(rc.spell)) or "Interface\\Icons\\INV_Misc_QuestionMark"
    r.icon:ClearAllPoints(); r.icon:SetPoint("LEFT", left, 0); r.icon:SetTexture(tex)
    r.icon:SetSize(main and 18 or 15, main and 18 or 15)
    rt.name:ClearAllPoints(); rt.name:SetPoint("LEFT", left + (main and 26 or 22), 0)
    rt.name:SetWidth(math.max(120, (r:GetWidth() or 800) - left - 26 - 300))
    local label = rc.name .. (rc.est and "|cff6b675f ~|r" or "")
    if main then
        local n = #(x.alts or {})
        if n > 0 then
            local open = page.routeOpen and page.routeOpen[x.from]
            label = label .. "   |cff6b675f" .. (open and "▼" or ((Tr("+%d options")):format(n))) .. "|r"
        end
        rt.name:SetTextColor(0.93, 0.90, 0.84)
    else
        rt.name:SetTextColor(unpack(C.muted))
    end
    rt.name:SetText(label)
    -- Crafts.
    rt.crafts:SetText(("×%d"):format(math.floor((x.crafts or 0) + 0.5)))
    -- Source: colored pill, then the learning cost.
    local st = SRC_STYLE[rc.label] or { rc.label or "?", C.muted }
    local col = st[2]
    local txt = Tr(st[1])
    if rc.label == "ah" and rc.qtyListed then txt = txt .. " · " .. rc.qtyListed end
    rt.pillTx:SetText(txt); rt.pillTx:SetTextColor(col[1], col[2], col[3], 1)
    rt.pillBg:SetColor({ col[1], col[2], col[3], 0.14 })
    rt.pill:SetWidth((rt.pillTx:GetStringWidth() or 40) + 16)
    if rc.F and rc.F > 0 and not x.reuse then
        rt.learn:SetText(RMoney(rc.F, { icon = 10 }) .. (rc.estF and " ~" or ""))
    else
        rt.learn:SetText("")
    end
    -- Total cost of the step; for an alternative, the difference with the chosen step.
    if main then
        -- Sign from your wallet's point of view: − it costs, + it earns.
        local v = -(x.cost or 0)
        rt.cost:SetText(RMoney(v, { sign = true }))
        T.SetFont(rt.cost, 13, true)
        if v > 0 then rt.cost:SetTextColor(0.36, 0.82, 0.45) else rt.cost:SetTextColor(0.93, 0.90, 0.84) end
    else
        -- Alternative: its own cost, same sign as the steps (the difference with the chosen step is in the tooltip).
        rt.cost:SetText(RMoney(-(x.cost or 0), { icon = 10, sign = true }))
        T.SetFont(rt.cost, 11, false); rt.cost:SetTextColor(unpack(C.muted))
    end
    for k = 1, 7 do r.bars[k]:Hide() end
    r.buy:Hide(); r.tag:Hide()
    r.band:SetShown(main)
    r.sep:SetShown(main and absIndex > 1)
    r:SetAlpha(1)
    r:Show()
end

local function AHOpen() return AuctionHouseFrame and AuctionHouseFrame:IsShown() end

-- ------------------------------------------------------------ small context menu
local pop
local function Popup(anchor, entries)
    if not pop then
        pop = CreateFrame("Frame", "ImpotPointGouvListMenu", UIParent)
        pop:SetFrameStrata("DIALOG"); pop:SetClampedToScreen(true); pop:EnableMouse(true)
        T.Surface(pop, C.window, 10, { 1, 1, 1, 0.12 })
        pop.btns = {}
        local away = 0
        pop:SetScript("OnUpdate", function(self, el)
            if self:IsMouseOver(8, -8, -8, 8) then away = 0 else away = away + el end
            if away > 1.2 then self:Hide() end
        end)
        ns.Theme.CloseOnEscape(_G["ImpotPointGouvListMenu"])
    end
    for _, b in ipairs(pop.btns) do b:Hide() end
    for i, e in ipairs(entries) do
        local b = pop.btns[i]
        if not b then
            b = CreateFrame("Button", nil, pop)
            b:SetHeight(24)
            b.hl = T.Rounded(b, { 1, 1, 1, 0 }, 6, "BACKGROUND")
            b.t = T.Text(b, 12); b.t:SetPoint("LEFT", 10, 0)
            b:SetScript("OnEnter", function(self) self.hl:SetColor({ C.gold[1], C.gold[2], C.gold[3], 0.18 }) end)
            b:SetScript("OnLeave", function(self) self.hl:SetColor({ 1, 1, 1, 0 }) end)
            pop.btns[i] = b
        end
        b:SetPoint("TOPLEFT", 8, -8 - (i - 1) * 26); b:SetPoint("TOPRIGHT", -8, -8 - (i - 1) * 26)
        b.t:SetText(e[1]); b.t:SetTextColor(unpack(e.color or C.text))
        b:SetScript("OnClick", function() pop:Hide(); if e[2] then e[2]() end end)
        b:Show()
    end
    pop:SetSize(240, 16 + #entries * 26)
    pop:ClearAllPoints()
    local x, y = GetCursorPosition()
    local s = UIParent:GetEffectiveScale()
    pop:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", x / s, y / s)
    pop:Show()
end

LU.Popup = Popup

-- New list: asks its name (the addon's own dialog, not a Blizzard popup), then adds the item if any.
local function NewListDialog(id)
    T.Dialog({ text = Tr("Name of the new list:"), input = true, onAccept = function(name)
        if not name or name:match("^%s*$") then name = nil end
        if name then name = name:sub(1, 40) end
        local i = LS.NewCustom(name)
        if id then LS.AddToCustom(i, id) end
        LU.select = "my_" .. i
        if ns.UI then ns.UI.Refresh() end
    end })
end
LU.NewListDialog = NewListDialog

local function AddToListMenu(id)
    local entries = {}
    for i, cl in ipairs(ns.db.lists or {}) do
        entries[#entries + 1] = { Tr("Add to ") .. cl.name, function() LS.AddToCustom(i, id); ns.UI.Refresh() end }
    end
    entries[#entries + 1] = { "Add to a new list…", function() NewListDialog(id) end, color = C.gold }
    return entries
end

-- Search results as a list: the items of your lists whose name matches, then any other item with a price.
function LU.SearchList(q)
    local fold = (ns.Search and ns.Search.Fold) or string.lower
    local fq = fold(q)
    local seen, entries = {}, {}
    for _, g in ipairs(LS.Groups()) do
        for _, l in ipairs(g.lists) do
            if not l.leveling then
                for _, e in ipairs(l.entries or {}) do
                    if not seen[e.id] then
                        local n = P.HasName(e.id)
                        if n and fold(n):find(fq, 1, true) then seen[e.id] = true; entries[#entries + 1] = e end
                    end
                end
            end
        end
    end
    if ns.Search then
        for _, h in ipairs(ns.Search.Find(q, 80)) do
            if not seen[h.id] then seen[h.id] = true; entries[#entries + 1] = { id = h.id, kind = "mat", roles = {}, uses = 0 } end
        end
    end
    return { key = "search", title = q, entries = entries, recipes = {}, byId = {}, noRoles = true, search = true,
        info = Tr("Items of your lists whose name matches, then any other item with a price on your realm.") }
end

-- ------------------------------------------------------------ page
function LU.BuildPage(page)
    LU._page = page
    page.offset, page.sideOffset = 0, 0
    page.role = ns.db.settings.listRole or "all"
    page.kind = ns.db.settings.listKind or "all"
    page.dealsOnly = false
    LU.select = LU.select or ns.db.settings.listSelect or "consum"

    -- Left column: the lists
    local side = CreateFrame("Frame", nil, page)
    side:SetPoint("TOPLEFT", 0, 0); side:SetPoint("BOTTOMLEFT", 0, 0); side:SetWidth(SIDE_W)
    T.Surface(side, C.surface, 10)
    page.sideBtns = {}
    -- Search: any item, in your lists or with a price on your realm; the results replace the list on the right.
    local sb = CreateFrame("EditBox", nil, side)
    sb:SetPoint("TOPLEFT", 8, -8); sb:SetPoint("TOPRIGHT", -8, -8); sb:SetHeight(26)
    sb:SetAutoFocus(false); sb:SetFontObject(ChatFontNormal); sb:SetTextInsets(26, 22, 0, 0)
    T.Surface(sb, C.surface2, 6)
    local mag = sb:CreateTexture(nil, "OVERLAY")
    mag:SetTexture("Interface\\Common\\UI-Searchbox-Icon"); mag:SetSize(13, 13); mag:SetPoint("LEFT", 8, -1)
    mag:SetVertexColor(0.7, 0.7, 0.7)
    sb.hint = T.Text(sb, 12, { color = C.faint, text = Tr("Search an item") }); sb.hint:SetPoint("LEFT", 26, 0)
    sb.clear = CreateFrame("Button", nil, sb); sb.clear:SetSize(18, 18); sb.clear:SetPoint("RIGHT", -4, 0)
    sb.clear.t = T.Text(sb.clear, 14, { color = C.muted, justify = "CENTER", text = "×" }); sb.clear.t:SetPoint("CENTER", 0, 1)
    sb.clear:SetScript("OnClick", function() sb:SetText(""); sb:ClearFocus() end)
    sb.clear:Hide()
    local pending
    sb:SetScript("OnTextChanged", function(self)
        local q = (self:GetText() or ""):gsub("^%s+", ""):gsub("%s+$", "")
        self.hint:SetShown((self:GetText() or "") == ""); self.clear:SetShown(q ~= "")
        page.query = q ~= "" and q or nil
        page.offset = 0
        -- Typing fast: one refresh when the keys stop.
        if pending then pending:Cancel() end
        pending = C_Timer.NewTimer(0.15, function() pending = nil; page:Refresh() end)
    end)
    sb:SetScript("OnEscapePressed", function(self) self:SetText(""); self:ClearFocus() end)
    sb:SetScript("OnEnterPressed", sb.ClearFocus)
    page.searchBox = sb
    page.collapsed = ns.db.settings.listCollapsed or { level = true, prebis = true, cd = true }
    ns.db.settings.listCollapsed = page.collapsed
    local SIDE_ROWS = 22
    local HEAD_H, ITEM_H = 30, 26
    page.sideH = 0
    for i = 1, SIDE_ROWS do
        local b = CreateFrame("Button", nil, side)
        b.hl = T.Rounded(b, { 1, 1, 1, 0 }, 6, "BACKGROUND")
        b.t = T.Text(b, 12); b.t:SetWidth(SIDE_W - 52); b.t:SetWordWrap(false)
        b.chev = T.Text(b, 12, { bold = true, color = C.gold, justify = "RIGHT" }); b.chev:SetPoint("RIGHT", -10, 0)
        b.badge = T.Text(b, 11, { bold = true, justify = "RIGHT", color = VERDICT.buy[2] })
        b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        b:SetScript("OnEnter", function(self)
            if self.item and not self.item.new then self.hl:SetColor({ 1, 1, 1, 0.05 }) end
            local it = self.item
            if not it or it.new then return end
            local info = it.list and it.list.info
            if not info and (it.deals or 0) == 0 then return end
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:AddLine(Tr(it.list and it.list.title or it.header), 1, 1, 1)
            if info then GameTooltip:AddLine(info, 0.75, 0.75, 0.75, true) end
            if (it.deals or 0) > 0 then
                GameTooltip:AddLine((Tr("● %d: under their usual price right now (BUY)")):format(it.deals), 0.36, 0.82, 0.45, true)
            end
            GameTooltip:Show()
        end)
        b:SetScript("OnLeave", function(self) GameTooltip:Hide(); page:DrawSide() end)
        b:SetScript("OnClick", function(self, button)
            local it = self.item
            if not it then return end
            if it.new then NewListDialog(); return end
            if it.header then
                page.collapsed[it.key] = not page.collapsed[it.key] or nil
                page:Refresh()
                return
            end
            if button == "RightButton" and it.list.custom then
                local idx = it.list.custom
                Popup(self, { { Tr("Delete this list"), function()
                    LS.DeleteCustom(idx); LU.select = "consum"; ns.UI.Refresh() end, color = C.neg } })
                return
            end
            LU.select = it.list.key; ns.db.settings.listSelect = it.list.key
            page.offset = 0
            if page.query then page.searchBox:SetText(""); page.searchBox:ClearFocus(); page.query = nil end
            page:Refresh()
        end)
        page.sideBtns[i] = b
    end
    side:EnableMouseWheel(true)
    side:SetScript("OnMouseWheel", function(_, d)
        page.sideOffset = math.max(0, math.min(math.max(0, #(page.sideItems or {}) - (page.sideShown or 1)), page.sideOffset - d))
        page:DrawSide()
    end)
    T.ScrollBar(side, { right = 0, total = function() return #(page.sideItems or {}) end,
        visible = function() return page.sideShown or #(page.sideItems or {}) end,
        get = function() return page.sideOffset end, set = function(v) page.sideOffset = v; page:DrawSide() end })
    page.side = side
    page.HEAD_H, page.ITEM_H = HEAD_H, ITEM_H

    -- Right header
    local main = CreateFrame("Frame", nil, page)
    page.main = main -- for tests
    main:SetPoint("TOPLEFT", SIDE_W + 12, 0); main:SetPoint("BOTTOMRIGHT", 0, 0)
    page.title = T.Text(main, 18, { bold = true }); page.title:SetPoint("TOPLEFT", 0, -2)
    page.sub = T.Text(main, 11, { color = C.muted }); page.sub:SetPoint("TOPLEFT", page.title, "BOTTOMLEFT", 0, -7)
    page.sub:SetPoint("RIGHT", main, "RIGHT", -230, 0); page.sub:SetWordWrap(false)

    page.scan = T.Button(main, Tr("Scan list"), 100, 26, function()
        local sc = P.Scanning and P.Scanning()
        if sc then P.ScanIds(nil) ; return end
        if not AHOpen() then LU.Msg(Tr("Open the auction house to scan this list.")); return end
        local l = page.list or LS.Get(LU.select)
        if l then P.ScanIds(LS.IdsOf(l), l.title) end
    end, "primary")
    page.scan:SetPoint("TOPRIGHT", 0, 0)
    page.scan.tooltip = Tr("Checks the live price and quantity of every item in this list (a few seconds per 20 items). Each scan builds the price history: usual price, volatility, sales.")
    page.export = T.Button(main, Tr("→ Auctionator"), 112, 26, function()
        local l = page.list or LS.Get(LU.select)
        if not l then return end
        local ok, n = LS.ExportAuctionator(l)
        LU.Msg(ok and ((Tr("Auctionator shopping list \"IPG - %s\" created (%d items). Buy from the Buy buttons here: they stop at your limit.")):format(l.title, n)) or n)
    end)
    page.export:SetPoint("RIGHT", page.scan, "LEFT", -6, 0)
    page.export.tooltip = Tr("Creates an Auctionator shopping list with these items, to look at prices there. Auctionator buys whatever you click: buy deals from here instead.")

    -- Filters
    local fy = -44
    page.roleBtns = {}
    local prev
    local roles = { { "all", "All roles" } }
    for _, r in ipairs(LS.ROLES) do roles[#roles + 1] = r end
    for _, r in ipairs(roles) do
        local b = T.Button(main, Tr(r[2]), r[1] == "all" and 72 or 62, 22, function()
            page.role = r[1]; ns.db.settings.listRole = r[1]; page.offset = 0; page:Refresh()
        end, "pill")
        if prev then b:SetPoint("LEFT", prev, "RIGHT", 4, 0) else b:SetPoint("TOPLEFT", 0, fy) end
        prev = b
        page.roleBtns[r[1]] = b
    end
    -- Cooking: filter by food buff (same place as the role buttons, unused on that list).
    page.food = ns.db.settings.cookStat or "all"
    page.foodBtns = {}
    local fprev
    local foods = { { "all", "All" } }
    for _, f in ipairs(LS.FOOD_STATS) do foods[#foods + 1] = f end
    local FW = { all = 40, sta = 66, agi = 60, str = 66, int = 66, spi = 52, ap = 36, sp = 36, hp = 44, misc = 48 }
    for _, f in ipairs(foods) do
        local b = T.Button(main, Tr(f[2]), FW[f[1]] or 56, 22, function()
            page.food = f[1]; ns.db.settings.cookStat = f[1]; page.offset = 0; page:Refresh()
        end, "pill")
        if fprev then b:SetPoint("LEFT", fprev, "RIGHT", 4, 0) else b:SetPoint("TOPLEFT", 0, fy) end
        if f[1] == "ap" then b.tooltip = Tr("Attack power") elseif f[1] == "sp" then b.tooltip = Tr("Spell damage")
        elseif f[1] == "hp" then b.tooltip = Tr("Healing power")
        elseif f[1] == "misc" then b.tooltip = Tr("Everything else: mana or health regeneration, crit, no buff, campfire kits…") end
        fprev = b
        page.foodBtns[f[1]] = b
    end
    -- Enchanting: the part enchanted (instead of the roles), then the stat on a second row.
    page.enchSlot = ns.db.settings.enchSlot or "all"
    page.enchStat = ns.db.settings.enchStat or "all"
    page.slotBtns, page.statBtns = {}, {}
    -- Each row fits the width of the list: the pills shown, sized to their text, then tighter, then a smaller font.
    local function FitRow(row)
        local shown = {}
        for _, b in ipairs(row) do if b:IsShown() then shown[#shown + 1] = b end end
        local avail = main:GetWidth() or 0
        for _, step in ipairs({ { 12, 18, 4 }, { 12, 12, 3 }, { 11, 10, 3 }, { 10, 8, 2 } }) do
            local size, pad, gap = step[1], step[2], step[3]
            local total = 0
            for i, b in ipairs(shown) do
                T.SetFont(b.text, size, true)
                b:SetWidth(math.max(24, math.floor((b.text:GetStringWidth() or 0) + pad + 0.5)))
                b:ClearAllPoints()
                if i == 1 then b:SetPoint("TOPLEFT", 0, row.y) else b:SetPoint("LEFT", shown[i - 1], "RIGHT", gap, 0) end
                total = total + b:GetWidth() + (i > 1 and gap or 0)
            end
            row.width = total
            if avail <= 0 or total <= avail then return end
        end
    end
    page.FitEnchRows = function()
        FitRow(page.slotRow); FitRow(page.statRow)
    end
    local function FilterRow(defs, btns, y, field, setting)
        local prevB, row = nil, { y = y }
        local all = { { "all", "All" } }
        for _, d in ipairs(defs) do all[#all + 1] = d end
        for _, d in ipairs(all) do
            local b = T.Button(main, Tr(d[2]), 24, 22, function()
                page[field] = d[1]; ns.db.settings[setting] = d[1]; page.offset = 0; page:Refresh()
            end, "pill")
            if prevB then b:SetPoint("LEFT", prevB, "RIGHT", 4, 0) else b:SetPoint("TOPLEFT", 0, y) end
            prevB = b
            btns[d[1]] = b
            row[#row + 1] = b
        end
        return row
    end
    page.slotRow = FilterRow(LS.ENCH_SLOTS, page.slotBtns, fy, "enchSlot", "enchSlot")
    page.statRow = FilterRow(LS.ENCH_STATS, page.statBtns, fy - 28, "enchStat", "enchStat")
    page.statBtns.stats.tooltip = Tr("Every stat at once (Enchant Chest - Stats).")
    page.statBtns.sp.tooltip = Tr("Spell damage")
    page.statBtns.hp.tooltip = Tr("Healing power")
    page.statBtns.def.tooltip = Tr("Defense, dodge and block.")
    page.statBtns.misc.tooltip = Tr("Everything else: speed, haste, Crusader, Fiery Weapon, threat…")
    -- Cooking and Alchemy: your favorite recipes only, or every recipe.
    page.favOnly = ns.db.settings.listFavOnly ~= false
    page.favBtn = T.Button(main, "", 120, 22, function()
        page.favOnly = not page.favOnly; ns.db.settings.listFavOnly = page.favOnly; page.offset = 0; page:Refresh()
    end, "pill")
    page.favBtn:SetPoint("TOPRIGHT", 0, fy)
    -- View: by recipe (product / enchant then its materials) or flat list.
    page.view = ns.db.settings.listView or "recipe"
    page.viewBtns = {}
    local kprev
    for i = 2, 1, -1 do
        local k = ({ { "recipe", "By recipe" }, { "flat", "Flat list" } })[i]
        local b = T.Button(main, Tr(k[2]), 84, 22, function()
            page.view = k[1]; ns.db.settings.listView = k[1]; page.offset = 0; page:Refresh()
        end, "pill")
        -- On the title row, left of Auctionator (the filter row ran out of space).
        if kprev then b:SetPoint("RIGHT", kprev, "LEFT", -4, 0) else b:SetPoint("RIGHT", page.export, "LEFT", -10, 0) end
        kprev = b
        page.viewBtns[k[1]] = b
    end
    -- Profession leveling lists: shopping list or best route.
    page.lvView = ns.db.settings.lvView or "route"
    page.lvBtns = {}
    local lprev
    for i = 2, 1, -1 do
        local k = ({ { "shop", "Shopping list" }, { "route", "Best route" } })[i]
        local b = T.Button(main, Tr(k[2]), 96, 22, function()
            page.lvView = k[1]; ns.db.settings.lvView = k[1]; page.offset = 0; page:Refresh()
        end, "pill")
        if lprev then b:SetPoint("RIGHT", lprev, "LEFT", -4, 0) else b:SetPoint("TOPRIGHT", 0, fy) end
        lprev = b
        page.lvBtns[k[1]] = b
    end
    page.noAH = T.Button(main, Tr("No AH patterns"), 112, 22, function()
        ns.db.settings.routeNoAH = not ns.db.settings.routeNoAH; page:Refresh()
    end, "pill")
    page.noAH:SetPoint("TOPLEFT", 0, fy)
    page.noAH.tooltip = Tr("Route with trainer recipes, vendor patterns and recipes you know only.")
    page.resetRoute = T.Button(main, Tr("Reset my choices"), 120, 22, function()
        if page.routeProf then ns.Route.ResetBans(page.routeProf) end; page:Refresh()
    end)
    page.resetRoute:SetPoint("RIGHT", page.export, "LEFT", -6, 0)
    -- Resale of what you craft while leveling: AH, vendor, disenchant (toggles); the best of those on.
    page.sellBtns = {}
    local SELL = {
        { "ah", "AH", "Value what you craft at its AH price minus the 5% cut (liquid markets only)." },
        { "vendor", "Merchant", "Value what you craft at its merchant price: guaranteed, no limit." },
        { "de", "Disenchant", "Value what you craft at what disenchanting it gives (green, blue and purple gear only)." },
    }
    local sprev = page.noAH
    for _, k in ipairs(SELL) do
        local b = T.Button(main, Tr(k[2]), k[1] == "ah" and 40 or 74, 22, function()
            -- Toggle; at least one outlet stays on.
            local set = {}
            for key, on in pairs(ns.Route.SellSet(ns.db.settings.routeSell)) do set[key] = on end
            set[k[1]] = not set[k[1]] or nil
            if next(set) then ns.db.settings.routeSell = set end
            page:Refresh()
        end, "pill")
        b:SetPoint("LEFT", sprev, "RIGHT", sprev == page.noAH and 12 or 4, 0)
        b.tooltip = Tr(k[3]) .. "\n" .. Tr("Toggle. With several on, each recipe uses the best of them.")
        sprev = b
        page.sellBtns[k[1]] = b
    end

    -- Table
    local list = CreateFrame("Frame", nil, main)
    T.Surface(list, C.surface, 10)
    list:SetPoint("TOPLEFT", 0, -74); list:SetPoint("BOTTOMRIGHT", 0, 0)
    page.listFrame = list
    local cols = {
        { "Item", "LEFT", 38 }, { "Now", "RIGHT", -402 }, { "Usual", "RIGHT", -330 }, { "7 days", "LEFT", -316, true },
        { "Sold/day", "RIGHT", -176 }, { "Listed", "RIGHT", -120 }, { "Have", "RIGHT", -82 }, { "", "RIGHT", -8 },
    }
    page.heads, page.headLabels = {}, {}
    for k, h in ipairs(cols) do
        local t = T.Text(list, 10, { bold = true, color = C.faint, text = h[1], justify = h[4] and "LEFT" or h[2] })
        if h[4] then t:SetPoint("TOPLEFT", list, "TOPRIGHT", h[3], -9) else t:SetPoint("TOP" .. h[2], h[3], -9) end
        page.heads[k] = t
        -- Clickable area on the header: sorts the column.
        local b = CreateFrame("Button", nil, list)
        b:SetPoint("TOPLEFT", t, "TOPLEFT", -4, 4); b:SetPoint("BOTTOMRIGHT", t, "BOTTOMRIGHT", 4, -4)
        b:SetScript("OnClick", function() page:SortBy(k) end)
        b:SetScript("OnEnter", function(self)
            if not page:SortKey(k) then return end
            t:SetTextColor(unpack(C.text))
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:AddLine(Tr("Click to sort, again to reverse, a third time for the default order"), 0.8, 0.8, 0.8, true)
            GameTooltip:Show()
        end)
        b:SetScript("OnLeave", function() GameTooltip:Hide(); page:Heads() end)
    end

    -- Sorting by column: one key per column, depending on the view (lists or leveling route).
    local SORT_COLS = {
        list = { "name", "now", "usual", "vol", "sales", "listed", "have", "tag" },
        route = { "skill", "recipe", nil, nil, "crafts", "source", "cost" },
        cd = { "name", "now", "usual", "vol", "cooldown", "perday", "have", "tag" },
    }
    local ASC_FIRST = { name = true, skill = true, recipe = true, source = true }
    local saved = ns.db.settings.listSort or {}
    page.sortState = { list = saved.list or {}, route = saved.route or {}, cd = saved.cd or {} }
    page.sortMode = "list"
    function page:SortKey(k) return SORT_COLS[self.sortMode][k] end
    function page:SortBy(k)
        local key = self:SortKey(k)
        if not key then return end
        local s = self.sortState[self.sortMode]
        if s.key ~= key then s.key, s.desc = key, not ASC_FIRST[key]
        elseif s.desc == not ASC_FIRST[key] then s.desc = not s.desc
        else s.key, s.desc = nil, nil end
        ns.db.settings.listSort = self.sortState
        self.offset = 0
        self:Refresh()
    end
    function page:Heads()
        local s = self.sortState[self.sortMode]
        for k, t in ipairs(self.heads) do
            local key = self:SortKey(k)
            local on = key and key == s.key
            t:SetText((self.headLabels[k] or "") .. (on and (s.desc and " ▼" or " ▲") or ""))
            t:SetTextColor(unpack(on and C.gold or C.faint))
        end
    end
    page.rows = {}
    for i = 1, ROWS do
        local r = CreateFrame("Button", nil, list)
        r:SetHeight(ROW_H)
        r:SetPoint("TOPLEFT", 6, -26 - (i - 1) * ROW_H); r:SetPoint("TOPRIGHT", -6, -26 - (i - 1) * ROW_H)
        r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        r.hl = T.Rounded(r, { 1, 1, 1, 0 }, 6, "BACKGROUND")
        -- Recipe row: background band + gold line above, to separate each recipe.
        r.band = T.Rounded(r, { C.gold[1], C.gold[2], C.gold[3], 0.07 }, 6, "BACKGROUND", -1)
        r.sep = r:CreateTexture(nil, "ARTWORK"); r.sep:SetTexture(T.WHITE); r.sep:SetHeight(1)
        r.sep:SetPoint("TOPLEFT", 4, 2); r.sep:SetPoint("TOPRIGHT", -4, 2); r.sep:SetVertexColor(C.gold[1], C.gold[2], C.gold[3], 0.35)
        r.icon = r:CreateTexture(nil, "ARTWORK"); r.icon:SetSize(18, 18); r.icon:SetPoint("LEFT", 8, 0)
        r.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
        r.name = T.Text(r, 12); r.name:SetPoint("LEFT", 32, 0); r.name:SetWidth(176); r.name:SetWordWrap(false)
        r.now = T.Text(r, 12, { justify = "RIGHT" }); r.now:SetPoint("RIGHT", -396, 0)
        r.usual = T.Text(r, 12, { justify = "RIGHT", color = C.muted }); r.usual:SetPoint("RIGHT", -324, 0)
        -- Curve: 7 bars (daily lowest price), the most recent in gold.
        r.bars = {}
        for k = 1, 7 do
            local t = r:CreateTexture(nil, "ARTWORK"); t:SetTexture(T.WHITE)
            t:SetWidth(9); t:SetPoint("BOTTOMLEFT", r, "BOTTOMRIGHT", -310 + (k - 1) * 12, 5)
            r.bars[k] = t
        end
        r.vol = T.Text(r, 9, { color = C.neg }); r.vol:SetPoint("LEFT", r, "RIGHT", -222, 0)
        r.sales = T.Text(r, 12, { justify = "RIGHT" }); r.sales:SetPoint("RIGHT", -170, 0)
        r.listed = T.Text(r, 12, { justify = "RIGHT", color = C.muted }); r.listed:SetPoint("RIGHT", -114, 0)
        r.have = T.Text(r, 12, { justify = "RIGHT" }); r.have:SetPoint("RIGHT", -76, 0)
        r.tag = T.Text(r, 11, { bold = true, justify = "RIGHT" }); r.tag:SetPoint("RIGHT", -10, 0)
        r.buy = T.Button(r, Tr("Buy"), 60, 20, function() if r.row then LS.Buy(r.row.id) end end, "primary")
        r.buy:SetPoint("RIGHT", -4, 0)
        r:SetScript("OnEnter", function(self)
            self.hl:SetColor({ 1, 1, 1, 0.04 })
            local row = self.row
            if not row then return end
            if row.route or row.alt then
                local rc = row.route and row.route.r or row.alt.r
                if rc.out then T.ItemTooltip(self, rc.out) else GameTooltip:SetOwner(self, "ANCHOR_RIGHT"); GameTooltip:AddLine(rc.name or "?", 1, 1, 1) end
                GameTooltip:AddLine(" ")
                GameTooltip:AddLine(("|cffff8040%d|r  |cffffff00%d|r  |cff40bf40%d|r  |cff808080%d|r%s"):format(rc.o, rc.y,
                    math.floor((rc.y + rc.g) / 2), rc.g, rc.est and ("  " .. Tr("(estimated)")) or ""))
                for _, m in ipairs(rc.mats) do
                    local st = P.Stats(m[1])
                    local p = (P.IsVendorItem(m[1]) and P.VendorBuy(m[1])) or (st and (st.med or st.cur))
                    GameTooltip:AddDoubleLine(m[2] .. "× " .. P.Name(m[1]), p and Money(p * m[2]) or "?", 0.8, 0.8, 0.8, 1, 1, 1)
                end
                -- Product market: 7-day average AH price and estimated sales per day.
                local ost = rc.out and P.Stats(rc.out)
                if ost and ost.avg then
                    GameTooltip:AddDoubleLine(Tr("AH average (7 days)"), Money(ost.avg), 0.7, 0.7, 0.7, 1, 1, 1)
                    GameTooltip:AddDoubleLine(Tr("Sold/day"), ost.sales and (ost.sales >= 10 and tostring(math.floor(ost.sales + 0.5)) or ("%.1f"):format(ost.sales)) or "—", 0.7, 0.7, 0.7, 1, 1, 1)
                end
                if (rc.F or 0) > 0 and (row.route or row.alt).reuse then GameTooltip:AddDoubleLine(Tr("Learn it (once)"), Tr("already paid earlier in the route"), 0.7, 0.7, 0.7, 0.6, 0.6, 0.6)
                elseif (rc.F or 0) > 0 then GameTooltip:AddDoubleLine(Tr("Learn it (once)"), Money(rc.F) .. (rc.estF and " ~" or ""), 0.7, 0.7, 0.7, 1, 1, 1) end
                GameTooltip:AddDoubleLine(Tr("Per craft (resale − materials)"), ns.FormatMoney(-(rc.c or 0), { iconSize = 11, short = true, sign = true, color = true }), 0.7, 0.7, 0.7, 1, 1, 1)
                GameTooltip:AddLine(" ")
                if row.alt then
                    local seg = row.seg
                    if seg and seg.cost and row.alt.cost then
                        GameTooltip:AddDoubleLine((Tr("Instead of %s")):format(seg.r.name or "?"),
                            ns.FormatMoney(seg.cost - row.alt.cost, { iconSize = 11, short = true, sign = true, color = true })
                            .. "  |cff8a877f" .. ("%+d"):format(math.floor((row.alt.crafts or 0) - (seg.crafts or 0) + 0.5)) .. " " .. Tr("crafts") .. "|r",
                            0.7, 0.7, 0.7, 1, 1, 1)
                    end
                    GameTooltip:AddLine(Tr("Click: use this recipe instead"), 0.88, 0.66, 0.24)
                else
                    if #(row.route.alts or {}) > 0 then GameTooltip:AddLine(Tr("Click: show the alternatives"), 0.88, 0.66, 0.24) end
                    GameTooltip:AddLine(Tr("Right-click: skip this recipe"), 0.88, 0.66, 0.24)
                end
                GameTooltip:Show()
                return
            end
            if row.head and not row.id then
                GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                GameTooltip:AddLine(Tr(row.rec.name), 1, 1, 1)
                local effect = LU.SpellEffect(row.rec.spell)
                if effect then GameTooltip:AddLine(effect, 0.12, 1, 0.12, true) end
                for _, m in ipairs(row.rec.mats) do
                    if m[3] == 1 then GameTooltip:AddDoubleLine(P.Name(m[1]), "×" .. LS.FmtQty(m[2]), 0.8, 0.8, 0.8, 0.6, 0.6, 0.6) end
                end
                GameTooltip:AddDoubleLine(Tr("Usual price (7 days)"), Money(row.cost), 0.7, 0.7, 0.7, 1, 1, 1)
                GameTooltip:Show()
                return
            end
            T.ItemTooltip(self, row.id)
            if row.head and row.rec then
                GameTooltip:AddLine(" ")
                GameTooltip:AddDoubleLine(Tr("Materials, best mix"), Money(row.cost), 0.88, 0.66, 0.24, 1, 1, 1)
                if row.rec._allBuy and row.rec._allBuy ~= row.cost then
                    GameTooltip:AddDoubleLine(Tr("Materials, all bought"), Money(row.rec._allBuy), 0.7, 0.7, 0.7, 1, 1, 1)
                end
                if row.value then GameTooltip:AddDoubleLine(Tr("Sells for (after AH cut)"), Money(row.value), 0.7, 0.7, 0.7, 1, 1, 1) end
            end
            if row.choice then
                GameTooltip:AddLine(" ")
                GameTooltip:AddDoubleLine(Tr("Buy it"), Money(row.choice.buy), 0.7, 0.7, 0.7, 1, 1, 1)
                GameTooltip:AddDoubleLine(Tr("Craft it (materials below)"), Money(row.choice.craft), 0.7, 0.7, 0.7, 1, 1, 1)
                GameTooltip:AddLine(row.choice.best == "craft" and Tr("Cheaper to craft") or Tr("Cheaper to buy"), 0.36, 0.82, 0.45)
            end
            local st = row.st
            GameTooltip:AddLine(" ")
            if row.merchant then
                GameTooltip:AddDoubleLine(Tr("Vendor price"), row.vendorPrice and ns.FormatMoney(row.vendorPrice, { iconSize = 11 }) or "?", 0.7, 0.7, 0.7, 1, 1, 1)
                if row.qty then
                    GameTooltip:AddDoubleLine(Tr("In this recipe"), row.vendorPrice and ns.FormatMoney(row.vendorPrice * row.qty, { iconSize = 11 }) or "?", 0.7, 0.7, 0.7, 1, 1, 1)
                end
                GameTooltip:AddLine(Tr("Sold by merchants: counted in the recipe cost, left out of the shopping lists."), 0.6, 0.6, 0.6, true)
            elseif st and st.med then
                GameTooltip:AddDoubleLine(Tr("Usual price (7 days)"), ns.FormatMoney(st.med, { iconSize = 11 }), 0.7, 0.7, 0.7, 1, 1, 1)
                GameTooltip:AddDoubleLine(Tr("Low / high"), ns.FormatMoney(st.low, { iconSize = 11 }) .. "  /  " .. ns.FormatMoney(st.high, { iconSize = 11 }), 0.7, 0.7, 0.7, 1, 1, 1)
                local mx = LS.BuyMax(st)
                if mx then GameTooltip:AddDoubleLine(Tr("Buy limit"), ns.FormatMoney(mx, { iconSize = 11 }), 0.7, 0.7, 0.7, 0.36, 0.82, 0.45) end
                local unstable = (st.n or 0) >= 4 and (st.cv or 0) > 0.35
                GameTooltip:AddDoubleLine(Tr("Volatility"), ("%d %%"):format(math.floor((st.cv or 0) * 100 + 0.5))
                    .. (unstable and ("  " .. Tr("(unstable)")) or ""), 0.7, 0.7, 0.7, unstable and 0.93 or 1, unstable and 0.36 or 1, unstable and 0.32 or 1)
                GameTooltip:AddDoubleLine(Tr("Price points"), tostring(st.n or 0), 0.7, 0.7, 0.7, 1, 1, 1)
            else
                GameTooltip:AddLine(Tr("No price history yet: scan this list at the AH."), 0.6, 0.6, 0.6, true)
            end
            local e = row.e
            if e.qty and e.qty > 0 then GameTooltip:AddDoubleLine(e.range and ("Needed (" .. e.range .. ")") or "Needed", LS.FmtQty(e.qty), 0.7, 0.7, 0.7, 1, 1, 1) end
            if e.note then GameTooltip:AddLine(e.note, 0.88, 0.66, 0.24) end
            if e.usedIn and not row.head then
                local names = {}
                for rec, q in pairs(e.usedIn) do
                    local n = rec.cd and Tr(rec.name) or (rec.id and P.Name(rec.id)) or Tr(rec.name)
                    names[#names + 1] = { n, q }
                end
                table.sort(names, function(a, b) return a[1] < b[1] end)
                GameTooltip:AddLine(Tr("Used in:"), 0.88, 0.66, 0.24)
                for k = 1, math.min(10, #names) do GameTooltip:AddDoubleLine("  " .. names[k][1], "×" .. LS.FmtQty(names[k][2]), 0.8, 0.8, 0.8, 0.6, 0.6, 0.6) end
                if #names > 10 then GameTooltip:AddLine(("  +%d"):format(#names - 10), 0.6, 0.6, 0.6) end
            end
            if row.why then GameTooltip:AddLine(row.why, 0.6, 0.6, 0.6, true)
            elseif not row.verdict and st and st.med then
                GameTooltip:AddLine(Tr("Normal price: not cheap enough to buy, not high enough to sell."), 0.6, 0.6, 0.6, true)
            end
            GameTooltip:AddLine(Tr("Click: price history"), 0.88, 0.66, 0.24)
            local rl = {}
            for _, r2 in ipairs(LS.ROLES) do if e.roles[r2[1]] then rl[#rl + 1] = Tr(r2[2]) end end
            if #rl > 0 and #rl < 5 then GameTooltip:AddLine(Tr("Used by: ") .. table.concat(rl, ", "), 0.6, 0.6, 0.6) end
            -- Where your copies are (bags, bank, mail, in transit, listed).
            local I = ns.Inventory
            if I and I.Breakdown then
                local rows, listed, transit, warband = I.Breakdown(row.id)
                if #rows > 0 or listed > 0 or transit > 0 or warband > 0 then
                    GameTooltip:AddLine(" ")
                    GameTooltip:AddDoubleLine(Tr("You have"), tostring(LS.Have(row.id)), 0.88, 0.66, 0.24, 1, 1, 1)
                    for _, c in ipairs(rows) do
                        local parts = {}
                        if c[2] > 0 then parts[#parts + 1] = Tr("bags") .. " " .. c[2] end
                        if c[3] > 0 then parts[#parts + 1] = Tr("bank") .. " " .. c[3] end
                        if c[4] > 0 then parts[#parts + 1] = Tr("mail") .. " " .. c[4] end
                        GameTooltip:AddDoubleLine("  " .. c[1], table.concat(parts, ", "), 0.8, 0.8, 0.8, 0.8, 0.8, 0.8)
                    end
                    if warband > 0 then GameTooltip:AddDoubleLine("  " .. Tr("Warband bank"), tostring(warband), 0.8, 0.8, 0.8, 0.8, 0.8, 0.8) end
                    if transit > 0 then GameTooltip:AddDoubleLine("  " .. Tr("Mailed, not collected yet"), tostring(transit), 0.8, 0.8, 0.8, 0.8, 0.8, 0.8) end
                    if listed > 0 then GameTooltip:AddDoubleLine("  " .. Tr("Listed at the AH"), tostring(listed), 0.8, 0.8, 0.8, 0.8, 0.8, 0.8) end
                end
            end
            GameTooltip:AddLine(Tr("Click: price history  ·  Right-click: add to one of your lists"), 0.88, 0.66, 0.24)
            GameTooltip:Show()
        end)
        r:SetScript("OnLeave", function(self) self.hl:SetColor({ 1, 1, 1, 0 }); GameTooltip:Hide() end)
        r:SetScript("OnClick", function(self, button)
            if not self.row then return end
            if self.row.alt then
                ns.Route.Pin(self.row.prof, self.row.alt.r.spell, self.row.seg.from, self.row.seg.to)
                page.routeOpen[self.row.seg.from] = nil
                page:Refresh(); return
            elseif self.row.route then
                if button == "RightButton" then
                    ns.Route.Ban(self.row.prof, self.row.route.r.spell)
                elseif #(self.row.route.alts or {}) > 0 then
                    local k = self.row.route.from
                    page.routeOpen[k] = not page.routeOpen[k] or nil
                end
                page:Refresh()
                return
            end
            if button == "RightButton" then
                local entries = AddToListMenu(self.row.id)
                local shown = page.list
                if shown and shown.favorable and not page.query and self.row.e and self.row.e.kind == "product" then
                    local id, on = self.row.id, LS.IsFavorite(self.row.id)
                    table.insert(entries, 1, { on and Tr("★ Remove from favorites") or Tr("★ Add to favorites"), function()
                        LS.SetFavorite(id, not on); page:Refresh() end, color = C.gold })
                end
                local l = LS.Get(LU.select)
                if l and l.custom then
                    local idx, id = l.custom, self.row.id
                    table.insert(entries, 1, { "Remove from this list", function() LS.RemoveFromCustom(idx, id); ns.UI.Refresh() end, color = C.neg })
                end
                Popup(self, entries)
            elseif IsModifiedClick and IsModifiedClick("CHATLINK") then
                local _, link = ns.GetItemInfo(self.row.id)
                if link and ChatEdit_InsertLink then ChatEdit_InsertLink(link) end
            elseif self.row.id and ns.History then
                ns.History.Show(self.row.id)
            end
        end)
        page.rows[i] = r
    end
    page.empty = T.Text(list, 12, { color = C.muted, justify = "CENTER", wrap = true })
    page.empty:SetPoint("CENTER"); page.empty:SetWidth(460)
    list:EnableMouseWheel(true)
    list:SetScript("OnMouseWheel", function(_, d)
        page.offset = math.max(0, math.min(math.max(0, #(page.data or {}) - ROWS), page.offset - d * 3))
        page:Draw()
    end)
    T.ScrollBar(list, { top = 34, total = function() return #(page.data or {}) end, visible = function() return ROWS end,
        get = function() return page.offset end, set = function(v) page.offset = v; page:Draw() end })

    -- ---------------------------------------------------------- drawing
    function page:DrawSide()
        local items = self.sideItems or {}
        local y = -42
        local sh = self.side:GetHeight()
        if not sh or sh < 100 then sh = 500 end
        local maxY = -sh + 8
        for i, b in ipairs(self.sideBtns) do
            local it = items[self.sideOffset + i]
            b.item = it
            local h = it and (it.header and self.HEAD_H or self.ITEM_H) or 0
            if it and it.header and i > 1 then y = y - 6 end -- a little space before each group
            if it and y - h >= maxY then
                b:ClearAllPoints()
                b:SetPoint("TOPLEFT", 6, y); b:SetPoint("TOPRIGHT", -6, y); b:SetHeight(h)
                y = y - h
                b.t:ClearAllPoints(); b.badge:ClearAllPoints()
                if it.header then
                    b.t:SetPoint("LEFT", 10, 0)
                    b.t:SetText(Tr(it.header)); T.SetFont(b.t, 11, true); b.t:SetTextColor(unpack(C.gold))
                    b.chev:SetText(it.open and "–" or "+"); b.chev:Show()
                    b.badge:SetPoint("RIGHT", b.chev, "LEFT", -8, 0)
                    b.badge:SetText((not it.open and it.deals > 0) and ("● " .. it.deals) or "")
                    b.hl:SetColor({ 1, 1, 1, 0.025 })
                elseif it.new then
                    b.t:SetPoint("LEFT", 22, 0)
                    b.t:SetText(Tr("+ New list")); T.SetFont(b.t, 12, false); b.t:SetTextColor(unpack(C.gold))
                    b.chev:Hide(); b.badge:SetText(""); b.hl:SetColor({ 1, 1, 1, 0 })
                else
                    local sel = it.list.key == LU.select and not self.query
                    b.t:SetPoint("LEFT", 22, 0)
                    b.t:SetText(Tr(it.list.title)); T.SetFont(b.t, 12, sel); b.t:SetTextColor(unpack(sel and C.text or C.muted))
                    b.chev:Hide()
                    b.badge:SetPoint("RIGHT", -10, 0)
                    b.badge:SetText(it.deals > 0 and ("● " .. it.deals) or "")
                    b.hl:SetColor(sel and { C.gold[1], C.gold[2], C.gold[3], 0.14 } or { 1, 1, 1, 0 })
                end
                b:Show()
            else
                b:Hide()
            end
        end
        local shown = 0
        for _, b in ipairs(self.sideBtns) do if b:IsShown() then shown = shown + 1 end end
        self.sideShown = shown
    end

    function page:Draw()
        local data = self.data or {}
        local b = LS.Buying()
        local ah = AHOpen()
        for i, r in ipairs(self.rows) do
            local row = data[self.offset + i]
            r.row = row
            local indent = row and row.depth and (row.depth * 16) or 0
            local isHead = row and row.head
            r.band:SetShown(isHead and true or false)
            r.sep:SetShown(isHead and (self.offset + i) > 1 or false)
            r.icon:ClearAllPoints(); r.icon:SetPoint("LEFT", 8 + indent, 0); r.icon:SetSize(18, 18)
            r.name:ClearAllPoints(); r.name:SetPoint("LEFT", 32 + indent, 0); r.name:SetWidth(176 - indent)
            local SRC = { known = { Tr("Known"), VERDICT.buy[2] }, trainer = { Tr("Trainer"), C.text },
                ah = { Tr("AH"), C.gold }, vendor = { Tr("Vendor"), { 0.45, 0.68, 0.95, 1 } } }
            local isRouteRow = row and (row.route or row.alt) and true or false
            for _, w in ipairs({ r.name, r.now, r.usual, r.vol, r.sales, r.listed, r.have }) do w:SetShown(not isRouteRow) end
            if rawget(r, "rt") then r.rt.SetShown(not not isRouteRow) end
            if isRouteRow then
                DrawRouteRow(r, row, self.offset + i, self)
            elseif row and row.head and not row.id then
                -- Enchant header (no item): materials cost.
                local rec = row.rec
                local tex = (C_Spell and C_Spell.GetSpellTexture and C_Spell.GetSpellTexture(rec.spell)) or "Interface\\Icons\\Trade_Engraving"
                r.icon:SetTexture(tex)
                r.name:SetText(LU.LevelTag(rec) .. "|cffece6d6" .. Tr(rec.name) .. "|r")
                r.now:SetText(Money(row.costNow)); r.usual:SetText(Money(row.cost))
                for k = 1, 7 do r.bars[k]:Hide() end
                r.vol:SetText(""); r.sales:SetText(""); r.listed:SetText(""); r.have:SetText("")
                r.buy:Hide(); r.tag:Show(); r.tag:SetText("")
                r:SetAlpha(1)
                r:Show()
            elseif row then
                local id, st, e = row.id, row.st, row.e
                if not ns.GetItemInfo(id) then ns.RequestItem(id) end
                local _, _, icon = LS.Instant(id)
                r.icon:SetTexture(ns.GetItemIcon(id) or icon or "Interface\\Icons\\INV_Misc_QuestionMark")
                local function Build(n)
                    if n ~= "" and (row.head or (not row.depth and e.kind == "product")) then n = "|cffe0a83d" .. n .. "|r" end
                    if row.depth and row.qty then n = "|cff8a877f" .. LS.FmtQty(row.qty) .. "×|r " .. n end
                    if row.head and row.rec then n = LU.LevelTag(row.rec) .. n end
                    if not row.depth and self.list and self.list.favorable and LS.IsFavorite(id) then n = "|cffe0a83d★|r " .. n end
                    return n
                end
                r.name:SetText(Build((row.head and row.rec and row.rec.cd) and Tr(row.rec.name) or ns.Prices.Name(id)))
                r.now:SetText(st and st.cur and Money(st.cur) or (st and st.med and "|cff6fa8f0none|r" or Money(nil)))
                r.usual:SetText(Money(st and st.med))
                -- curve bars
                local sp = st and st.spark or {}
                -- Heights proportional to the price (a 10 % drop looks like 10 %), days without a scan as a faint dash.
                local hi
                for k = 1, 7 do local v = sp[k]; if v then hi = hi and math.max(hi, v) or v end end
                for k = 1, 7 do
                    local t, v = r.bars[k], sp[k]
                    if v then
                        local h = math.max(3, 16 * v / hi)
                        t:SetHeight(h)
                        if k == 7 then t:SetVertexColor(C.gold[1], C.gold[2], C.gold[3], 0.95) else t:SetVertexColor(1, 1, 1, 0.22) end
                        t:Show()
                    else
                        t:SetHeight(2); t:SetVertexColor(1, 1, 1, 0.06); t:Show()
                    end
                end
                r.vol:SetText((st and (st.n or 0) >= 4 and (st.cv or 0) > 0.35) and UNSTABLE_ICON or "")
                r.sales:SetText(st and st.sales and (st.sales >= 10 and ("%d"):format(math.floor(st.sales + 0.5)) or ("%.1f"):format(st.sales)) or "|cff615f5c—|r")
                r.listed:SetText(st and st.qty and (st.qty >= 10000 and ("%dk"):format(math.floor(st.qty / 1000)) or tostring(st.qty)) or "|cff615f5c—|r")
                r.sales:ClearAllPoints(); r.sales:SetPoint("RIGHT", self.cdView and -200 or -170, 0)
                if self.cdView then
                    -- Cooldown and gain per day on the recipe row; nothing on its materials.
                    if row.head then
                        r.sales:SetText(LU.FmtCooldown(row.cdSecs))
                        r.listed:SetText(row.perDay and ns.FormatMoney(row.perDay, { iconSize = 10, short = true, sign = true, color = true }) or "|cff615f5c—|r")
                    else
                        r.sales:SetText(""); r.listed:SetText("")
                    end
                end
                for k = 1, 7 do r.bars[k]:Show() end
                local have = LS.Have(id)
                if e.qty and e.qty > 0 and self.list and self.list.leveling then
                    r.have:SetText((have >= e.qty and "|cff5cd173" or "") .. have .. "/" .. e.qty .. (have >= e.qty and "|r" or ""))
                else
                    r.have:SetText(have > 0 and tostring(have) or "|cff615f5c·|r")
                end
                local v = row.verdict
                local buying = b and b.id == id
                r.buy:SetShown(v == "buy" and ah and ns.IsCommodity(id) or buying)
                r.tag:SetShown(not r.buy:IsShown())
                if r.buy:IsShown() then
                    r.buy.text:SetText(buying and (b.stage == "confirm" and "Confirm" or "…") or "Buy")
                    r.buy:SetDisabled(b ~= nil and not buying)
                end
                if row.head then
                    -- Recipe: net gain per craft (AH value after commission − materials).
                    if row.value and row.missing == 0 then
                        r.tag:SetText(ns.FormatMoney(row.value - row.cost, { sign = true, color = true, iconSize = 10, short = true }))
                    else
                        r.tag:SetText("")
                    end
                elseif row.choice then
                    -- Intermediate: buy it or craft it, the cheaper of the two.
                    local craft = row.choice.best == "craft"
                    r.tag:SetText(craft and Tr("CRAFT") or Tr("BUY IT"))
                    r.tag:SetTextColor(unpack(craft and VERDICT.buy[2] or C.gold))
                elseif v and VERDICT[v] then r.tag:SetText(Tr(VERDICT[v][1])); r.tag:SetTextColor(unpack(VERDICT[v][2]))
                elseif st and st.med then r.tag:SetText(Tr("normal")); r.tag:SetTextColor(unpack(C.faint))
                else r.tag:SetText("|cff615f5c—|r") end
                if row.merchant then
                    -- Vendor supply: vendor price, no curve or AH verdict.
                    -- Sales / day and quantity listed stay shown when the item also sells at the AH.
                    r.now:SetText(Money(row.vendorPrice)); r.usual:SetText("")
                    r.vol:SetText("")
                    for k = 1, 7 do r.bars[k]:Hide() end
                    r.buy:Hide(); r.tag:Show(); r.tag:SetText(MERCHANT_ICON); r.tag:SetTextColor(1, 1, 1)
                end
                r:SetAlpha(row.dim and 0.45 or 1)
                r:Show()
            else
                r:Hide()
            end
        end
    end

    function page:Refresh()
        local groups = LS.Groups()
        -- left column
        local items = {}
        for _, g in ipairs(groups) do
            local open = not self.collapsed[g.key]
            local head = { header = g.title, key = g.key, open = open, deals = 0 }
            items[#items + 1] = head
            for _, l in ipairs(g.lists) do
                local d = LS.Deals(l)
                head.deals = head.deals + d
                if open then items[#items + 1] = { list = l, deals = d } end
            end
            if g.custom and open then items[#items + 1] = { new = true } end
        end
        self.sideItems = items
        self:DrawSide()

        local l = LS.Get(LU.select) or LS.Get("consum")
        if not l then return end
        LU.select = l.key
        local fav = LS.FavoriteView(l)
        if self.query then
            l = LU.SearchList(self.query)
        elseif fav and self.favOnly then
            l = fav
        end
        self.list = l
        local favorable = l.favorable and not self.query
        self.favBtn:SetShown(favorable and true or false)
        if favorable then
            local n = fav and fav.favorites or 0
            self.favBtn.text:SetText(n > 0 and (Tr("★ Favorites (%d)")):format(n) or Tr("★ Favorites"))
            self.favBtn:SetSelected(self.favOnly and n > 0)
            self.favBtn:SetDisabled(n == 0)
            self.favBtn.tooltip = n > 0 and Tr("Show only your favorite recipes and their materials. Click again to see every recipe.")
                or Tr("No favorite yet: right-click a recipe here, or star it in the game's profession window.")
        end
        self.title:SetText(self.query and (Tr("Search: %s")):format(self.query) or Tr(l.title))
        -- Roles: only for what depends on specs (consumables, enchants, pre-BiS).
        local isEnch = l.key == "enchant" and not self.query
        local showRoles = not (l.leveling or l.custom or l.cd or l.noRoles or isEnch)
        local showKinds = not (l.leveling or l.custom) and #l.recipes > 0
        local role = showRoles and self.role or "all"
        local kind = "all"
        local byRecipe = showKinds and self.view == "recipe"
        for k, btn in pairs(self.roleBtns) do btn:SetSelected(k == self.role); btn:SetShown(showRoles) end
        local isCook = l.key == "all_cook"
        local food = isCook and self.food or "all"
        for k, btn in pairs(self.foodBtns) do btn:SetSelected(k == self.food); btn:SetShown(isCook) end
        local slot = isEnch and self.enchSlot or "all"
        local stat = isEnch and self.enchStat or "all"
        for k, btn in pairs(self.slotBtns) do btn:SetSelected(k == slot); btn:SetShown(isEnch) end
        -- Only the stats the chosen part has (Boots: no Intellect); the others are hidden.
        local statHas = {}
        if isEnch then
            for _, rec in ipairs(l.recipes) do
                if LS.EnchantMatch(rec, slot, "all") and rec.stat then statHas[rec.stat] = true end
            end
            -- A part without the chosen stat (Agility, then Chest): back to every stat, not an empty list.
            if stat ~= "all" and not statHas[stat] then stat = "all"; self.enchStat = "all"; ns.db.settings.enchStat = "all" end
        end
        for k, btn in pairs(self.statBtns) do
            btn:SetSelected(k == stat); btn:SetShown(isEnch and (k == "all" or statHas[k]) or false)
        end
        if isEnch then self.FitEnchRows() end
        local function RecipeShown(rec)
            return LS.FoodMatch(rec.id, food) and (not isEnch or LS.EnchantMatch(rec, slot, stat))
        end
        -- Flat list: the matching foods or enchants and their materials.
        local foodMats
        local enchMade = {} -- Enchanting: items made by the enchants shown (oils, wands, rods)
        if food ~= "all" or slot ~= "all" or stat ~= "all" then
            foodMats = {}
            for _, rec in ipairs(l.recipes) do
                if RecipeShown(rec) then
                    for _, m in ipairs(rec.mats or {}) do foodMats[m[1]] = true end
                    if isEnch and rec.id then enchMade[rec.id] = true end
                end
            end
        end
        for k, btn in pairs(self.viewBtns) do btn:SetSelected(k == self.view); btn:SetShown(showKinds) end
        local isRoute = l.leveling and self.lvView == "route"
        for k, btn in pairs(self.lvBtns) do btn:SetSelected(k == self.lvView); btn:SetShown(l.leveling and true or false) end
        self.noAH:SetShown(isRoute and true or false); self.noAH:SetSelected(ns.db.settings.routeNoAH and true or false)
        for k, btn in pairs(self.sellBtns) do
            btn:SetSelected(ns.Route.SellSet(ns.db.settings.routeSell)[k] and true or false); btn:SetShown(isRoute and true or false)
        end
        self.routeProf = l.leveling and l.key:sub(4) or nil
        self.resetRoute:SetShown(isRoute and ns.Route.HasBans(self.routeProf) or false)
        -- Cooldowns, by recipe view: the cooldown and gain per day instead of sales / listed.
        local cdView = l.cd and byRecipe or false
        self.cdView = cdView
        local H = isRoute and { Tr("Skill"), Tr("Recipe"), "", "", Tr("Crafts"), Tr("Source"), Tr("Cost"), "" }
            or { Tr("Item"), Tr("Now"), Tr("Usual"), Tr("7 days"), cdView and Tr("Cooldown") or Tr("Sold/day"),
                cdView and Tr("Per day") or Tr("Listed"), Tr("Have"), byRecipe and Tr("Profit") or Tr("Verdict") }
        self.sortMode = isRoute and "route" or cdView and "cd" or "list"
        local sortS = self.sortState[self.sortMode]
        self.headLabels = H
        self:Heads()
        -- Columns: the route's or the lists'.
        local HP = isRoute and {
            { "LEFT", 14 }, { "LEFT", 112 }, { "RIGHT", -300 }, { "RIGHT", -300 },
            { "RIGHT", -278 }, { "TOPLEFT", -252 }, { "RIGHT", -22 } }
            or { { "LEFT", 38 }, { "RIGHT", -402 }, { "RIGHT", -330 }, { "TOPLEFT", -316 },
            { "RIGHT", cdView and -206 or -176 }, { "RIGHT", -120 }, { "RIGHT", -82 } }
        for k = 1, 7 do
            local h, pos = self.heads[k], HP[k]
            h:ClearAllPoints()
            if pos[1] == "TOPLEFT" then h:SetPoint("TOPLEFT", self.listFrame, "TOPRIGHT", pos[2], -9); h:SetJustifyH("LEFT")
            else h:SetPoint("TOP" .. pos[1], pos[2], -9); h:SetJustifyH(pos[1]) end
        end
        self.listFrame:ClearAllPoints()
        self.listFrame:SetPoint("TOPLEFT", 0, isEnch and -102 or (showRoles or isCook or l.leveling or favorable) and -74 or -44)
        self.listFrame:SetPoint("BOTTOMRIGHT", 0, 0)

        -- filtered and sorted rows: deals, then products, then demand
        local data = {}
        for _, e in ipairs(l.entries) do
            if (role == "all" or e.roles[role]) and (kind == "all" or e.kind == kind or (kind == "mat" and e.kind == "tool"))
                and (not foodMats or (e.kind == "product" and (isEnch and enchMade[e.id] or not isEnch and LS.FoodMatch(e.id, food))) or (e.kind ~= "product" and foodMats[e.id])) then
                local row = LS.Row(e)
                data[#data + 1] = row
            end
        end
        local order = { buy = 1, sell = 2, craft = 3, farm = 4 }
        table.sort(data, function(a, b)
            local oa, ob = order[a.verdict] or 4, order[b.verdict] or 4
            if oa ~= ob then return oa < ob end
            if a.e.uses ~= b.e.uses then return a.e.uses > b.e.uses end
            return P.Name(a.id) < P.Name(b.id)
        end)
        if sortS.key and not byRecipe then
            LU.SortBy(data, function(row) return LU.ListValue(sortS.key, row.id, row.st, row.verdict) end,
                sortS.desc, function(row) return P.Name(row.id) end)
        end
        if byRecipe then
            -- One row per recipe, then its materials indented.
            local recs = {}
            for _, rec in ipairs(l.recipes) do
                if (role == "all" or (rec.roles and rec.roles[role])) and RecipeShown(rec) then
                    local cost, missing, value = LS.RecipeCost(rec)
                    local costNow = LS.RecipeCost(rec, true)
                    local gain = (value and missing == 0) and (value - cost) or nil
                    local cdSecs = rec.cd and rec.cd.cd
                    recs[#recs + 1] = { rec = rec, cost = cost, costNow = costNow, missing = missing, value = value,
                        gain = gain, cdSecs = cdSecs, perDay = gain and cdSecs and cdSecs > 0 and gain * 86400 / cdSecs or nil }
                end
            end
            table.sort(recs, function(a, b)
                -- Enchanting: highest level first.
                if isEnch and (a.rec.level or 0) ~= (b.rec.level or 0) then return (a.rec.level or 0) > (b.rec.level or 0) end
                if (a.gain ~= nil) ~= (b.gain ~= nil) then return a.gain ~= nil end
                if a.gain and b.gain and a.gain ~= b.gain then return a.gain > b.gain end
                return Tr(a.rec.name) < Tr(b.rec.name)
            end)
            if sortS.key then
                LU.SortBy(recs, function(x)
                    if sortS.key == "tag" then return x.gain end
                    if sortS.key == "cooldown" then return x.cdSecs end
                    if sortS.key == "perday" then return x.perDay end
                    if sortS.key == "name" then return Tr(x.rec.name):lower() end
                    return x.rec.id and LU.ListValue(sortS.key, x.rec.id, P.Stats(x.rec.id)) or nil
                end, sortS.desc, function(x) return Tr(x.rec.name) end)
            end
            data = {}
            for _, x in ipairs(recs) do
                local head = { head = true, rec = x.rec, id = x.rec.id, cost = x.cost, costNow = x.costNow, missing = x.missing, value = x.value,
                    cdSecs = x.cdSecs, perDay = x.perDay }
                if x.rec.id then
                    head.e = l.byId[x.rec.id] or { id = x.rec.id, kind = "product", roles = {}, uses = 1 }
                    head.st = P.Stats(x.rec.id)
                end
                data[#data + 1] = head
                local detail = x.rec._detail or {}
                local dimBelow
                for k, m in ipairs(x.rec.mats) do
                    local e = l.byId[m[1]] or { id = m[1], kind = "mat", roles = {}, uses = 1 }
                    local row = LS.Row(e)
                    row.depth, row.qty = m[3], m[2]
                    if m[4] then row.merchant, row.vendorPrice, row.verdict = true, P.VendorBuy(m[1]), nil end
                    if dimBelow and m[3] <= dimBelow then dimBelow = nil end
                    row.dim = dimBelow ~= nil
                    local d = detail[k]
                    if d and d.craft then
                        row.choice = d
                        if d.best == "buy" then dimBelow = m[3] end
                    end
                    data[#data + 1] = row
                end
            end
        end
        local route
        if isRoute then
            route = ns.Route.Compute(self.routeProf, { noAH = ns.db.settings.routeNoAH, sell = ns.Route.SellSet(ns.db.settings.routeSell) })
            if self.routeOpenFor ~= self.routeProf then self.routeOpen, self.routeOpenFor = {}, self.routeProf end
            data = {}
            local segs = { unpack(route.segs) }
            if sortS.key then
                LU.SortBy(segs, function(sg)
                    local k = sortS.key
                    if k == "skill" then return sg.from elseif k == "recipe" then return (sg.r.name or ""):lower()
                    elseif k == "crafts" then return sg.crafts elseif k == "source" then return sg.r.label
                    elseif k == "cost" then return sg.cost end
                end, sortS.desc, function(sg) return ("%03d"):format(sg.from) end)
            end
            for _, sg in ipairs(segs) do
                data[#data + 1] = { route = sg, prof = self.routeProf }
                if self.routeOpen[sg.from] then
                    for _, a in ipairs(sg.alts) do data[#data + 1] = { alt = a, seg = sg, prof = self.routeProf } end
                end
            end
        end
        self.data = data
        self.offset = math.min(self.offset, math.max(0, #data - ROWS))

        -- subtitle
        local sub = byRecipe and (Tr("%d recipes")):format(#(function() local n = {} for _, d in ipairs(data) do if d.head then n[#n + 1] = d end end return n end)())
            or (Tr("%d items")):format(#data)
        if isRoute then
            sub = (Tr("From %d%s to 300: %s in %d steps")):format(route.start, route.who and (" (" .. route.who .. ")") or "",
                ns.FormatMoney(-route.total, { iconSize = 11, short = true, sign = true, color = route.total < 0 }), #route.segs)
            if not route.reached then sub = sub .. Tr("  ·  |cffed5c52Incomplete: scan the AH so more recipes get a price|r") end
            if (route.cdSkipped or 0) > 0 then sub = sub .. (Tr("  ·  %d cooldown recipes left out")):format(route.cdSkipped) end
        elseif l.leveling then
            local now, usual, missing = LS.LevelCost(l)
            sub = sub .. (Tr("  ·  Cost now %s, usual %s%s")):format(Money(now), Money(usual), missing > 0 and (Tr("  (%d not priced)")):format(missing) or "")
            if usual > 0 and now > usual * 1.1 then sub = sub .. Tr("  ·  |cffe0a83dPrices are high: wait|r")
            elseif usual > 0 and now < usual * 0.9 then sub = sub .. Tr("  ·  |cff5cd173Good time to buy|r") end
        elseif l.cd then
            local board = {}
            for _, c in ipairs(LS.CooldownBoard()) do if c.cd.p == l.prof then board[#board + 1] = c end end
            local parts = {}
            for k = 1, math.min(3, #board) do
                local c = board[k]
                local ready = c.readyAt <= time()
                parts[#parts + 1] = ("%s %s %s"):format(c.char, c.cd.n:gsub("^Transmute: ", "T: "),
                    ready and ("|cff5cd173" .. Tr("ready") .. "|r") or (Tr("in %s")):format((P.Ago(c.readyAt - time()):gsub(" ago", ""))))
            end
            sub = sub .. "  ·  " .. (#parts > 0 and table.concat(parts, "  ·  ") or Tr("Open your crafters' professions once to track their cooldowns"))
        end
        local sc = P.Scanning and P.Scanning()
        if sc and sc.mode == "list" then sub = (Tr("Scanning %s: %d / %d…")):format(sc.label, sc.i, #sc.ids) end
        if LU.msg and LU.msgT and GetTime() - LU.msgT < 15 then sub = LU.msg end
        if LS.msg and LS.msgT and GetTime() - LS.msgT < 15 then sub = LS.msg end
        self.sub:SetText(sub)
        self.scan.text:SetText(sc and "Stop" or "Scan list")

        local anyPrice = false
        for _, row in ipairs(data) do if row.st and row.st.med then anyPrice = true; break end end
        self.empty:SetText(#data == 0 and Tr("Nothing matches these filters.")
            or (not anyPrice and "No prices yet. Open the auction house and click Scan list.\nThe usual price and the verdicts get reliable after a few scans on different days." or ""))
        if isRoute then
            anyPrice = true
            if #data == 0 then
                self.empty:SetText(Tr("No route yet: scan the AH (full scan) so the materials get a price."))
            end
        end
        self.empty:SetShown(#data == 0 or not anyPrice)
        self:Draw()
    end
end

function LU.Msg(t)
    LU.msg, LU.msgT = t, GetTime()
    if ns.UI and ns.UI.Current and ns.UI.Current() == "lists" then ns.UI.Refresh() end
end

local function RefreshIfShown()
    local f = _G.ImpotPointGouvFrame
    if f and f:IsShown() and ns.UI.Current and ns.UI.Current() == "lists" then ns.UI.Refresh() end
end
-- At most one refresh every 2 s: item info arrives by the hundreds.
local pend, lastRefresh = false, 0
local function Soon()
    if pend then return end
    pend = true
    local wait = math.max(0.3, 2 - (GetTime() - lastRefresh))
    C_Timer.After(wait, function() pend = false; lastRefresh = GetTime(); RefreshIfShown() end)
end
LU.Soon = Soon
ns.On("LISTS_CHANGED", Soon)
ns.On("PRICES_CHANGED", Soon)
ns.On("LIST_SCAN", Soon)
local ev = CreateFrame("Frame")
if ns.Profile then ns.Profile.Frame(ev, "ListsUI") end
for _, e in ipairs({ "GET_ITEM_INFO_RECEIVED", "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED", "BAG_UPDATE_DELAYED" }) do pcall(ev.RegisterEvent, ev, e) end
ev:SetScript("OnEvent", function(_, event, id, success)
    -- Item doesn't exist, or the addon didn't ask for it: nothing to redraw.
    if event == "GET_ITEM_INFO_RECEIVED" and (success == false or not ns.ItemWanted(id)) then return end
    Soon()
end)
