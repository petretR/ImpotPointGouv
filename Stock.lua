-- ImpotPointGouv: Stock tab. Everything you own (bags, banks, mail, listed,
-- in transit, warband), all characters, with its value: net AH (after the 5 % commission)
-- or vendor price, the better of the two. Bound items are worth the vendor price only.
local _, ns = ...
local Tr = ns.L
local T, P, I = ns.Theme, ns.Prices, ns.Inventory
local C = T.C
local S = {}
ns.Stock = S

-- Value of one unit: price, source ("ah" | "vendor"), or nil if no price is known.
-- basis (Watched list): the AH price chosen, "days" | "today" | "now" (P.PriceOn); none: the cautious
-- value, the lower of the usual and the current price (P.AHValue).
function S.Unit(id, basis)
    local vs = P.VendorSell(id) or 0
    if I.IsBound(id) then
        if vs > 0 then return vs, "vendor" end
        return nil
    end
    local ah = basis and P.PriceOn(id, basis) or P.AHValue(id)
    local net = ah and math.floor(ah * 0.95) or 0
    if net > 0 and net >= vs then return net, "ah" end
    if vs > 0 then return vs, "vendor" end
    return nil
end

-- Watched items (right-click in the Stock tab): their profit is followed in the Watched list.
function S.IsWatched(id) return ns.db.stockWatch and ns.db.stockWatch[id] and true or false end
function S.SetWatched(id, on)
    ns.db.stockWatch = ns.db.stockWatch or {}
    ns.db.stockWatch[id] = on and true or nil
end

-- What you bought and still hold, from the history (Origins: purchases followed until they are sold,
-- oldest first). Returns n (bought units held, at most what you own), average paid for them, or nil.
function S.BoughtHeld(id, owned)
    local name = P.Name(id)
    local it = name and ns.Origins and ns.Origins.Trading().items[name]
    if not it or it.heldN <= 0 then return nil end
    local nAh = it.heldAhN > 0 and math.min(it.heldAhN, owned or it.heldAhN) or nil
    return math.min(it.heldN, owned or it.heldN), it.heldCost / it.heldN, nAh, nAh and it.heldAhCost / it.heldAhN
end

-- Stock rows: { id, q (detail), unit, src, total, watched }. Watched items also get
--   buy (average paid for the bought units held), nBought, farmedN (looted or crafted units: cost 0),
--   deposits (AH deposits lost relisting it), cost (paid + deposits), profit (total - cost), and
--   gain: the % on the units bought at the AH only (their value minus what they cost and their share of
--   the deposits, over that cost); nil if none were bought at the AH.
function S.Rows(basis)
    local rows, total, n, unpriced = {}, 0, 0, 0
    local lost = ns.Origins and ns.Origins.Trading().lost or {}
    for id, q in pairs(I.AllStock()) do
        local unit, src = S.Unit(id, basis)
        local v = unit and unit * q.total or 0
        local row = { id = id, q = q, unit = unit, src = src, total = v, watched = S.IsWatched(id) }
        if row.watched then
            local nb, buy, nAh, ahAvg = S.BoughtHeld(id, q.total)
            row.nBought, row.buy = nb, buy and math.floor(buy + 0.5)
            row.farmedN = q.total - (nb or 0)
            row.deposits = lost[P.Name(id) or ""] or 0
            row.cost = math.floor((buy and buy * nb or 0) + row.deposits + 0.5)
            if unit then
                row.profit = v - row.cost
                -- The % only on the units bought at the AH: looted units (cost 0) or deposits alone would
                -- give a meaningless +2000 %.
                if nAh then
                    local dep = q.total > 0 and row.deposits * nAh / q.total or 0
                    row.ahCost = ahAvg * nAh + dep
                    row.ahProfit = unit * nAh - row.ahCost
                    row.gain = row.ahCost > 0 and row.ahProfit / row.ahCost or nil
                end
            end
        end
        rows[#rows + 1] = row
        total = total + v
        n = n + q.total
        if not unit then unpriced = unpriced + 1 end
    end
    return rows, math.floor(total), n, unpriced
end

-- Profit of the rows given (the Profit column, summed), and its % gain on what they cost; nil if none.
function S.InStockProfit(rows)
    local total, cost, ahProfit, any = 0, 0, 0, false
    for _, row in ipairs(rows or S.Rows()) do
        if row.profit then
            total, any = total + row.profit, true
            if row.ahCost then cost, ahProfit = cost + row.ahCost, ahProfit + row.ahProfit end
        end
    end
    if not any then return nil end
    -- The % on the units bought at the AH (their profit over their cost).
    return total, cost > 0 and ahProfit / cost or nil
end
-- "+35 %", "−12 %", "+0.5 %" (one decimal under 10 %).
function S.FmtGain(g)
    if not g then return "" end
    local pct = g * 100
    local a = math.abs(pct)
    local txt = a < 9.95 and ("%.1f"):format(a):gsub("%.0$", "") or tostring(math.floor(a + 0.5))
    if txt == "0" then return "0 %" end
    return (pct < 0 and "−" or "+") .. txt .. " %"
end
local function GainColored(g)
    local t = S.FmtGain(g)
    if not g or t == "0 %" then return t end
    return (g < 0 and "|cffed5c52" or "|cff5cd173") .. t .. "|r"
end
S.GainColored = GainColored

-- Stock value over time, for the Overview's Net worth chart (gold + stock): one point an hour (the
-- hour's last value), a year at most. Recorded when the Overview or the Stock tab draws, and every
-- 30 minutes. The past before the first point is unknown (prices and holdings then were not kept).
local HOUR, KEEP = 3600, 366 * 86400
function S.RecordValue(v)
    if v == nil then v = S.Value() end
    if not v then return end
    ns.db.stockValue = ns.db.stockValue or {}
    local h, now = ns.db.stockValue, time()
    local last = h[#h]
    if last and math.floor(last[1] / HOUR) == math.floor(now / HOUR) then
        last[1], last[2] = now, v
    else
        h[#h + 1] = { now, v }
    end
    while h[1] and h[1][1] < now - KEEP do table.remove(h, 1) end
end
-- Stock value at time t (the last point at or before it), or nil before the first point.
function S.ValueAt(t)
    local h = ns.db.stockValue or {}
    if not h[1] or t < h[1][1] then return nil end
    local lo, hi = 1, #h
    while lo < hi do
        local mid = math.floor((lo + hi + 1) / 2)
        if h[mid][1] <= t then lo = mid else hi = mid - 1 end
    end
    return h[lo][2]
end

-- For the Overview card. Items with no price yet whose info the game has not loaded are requested,
-- so their vendor price arrives and the card catches up (see the redraw below).
function S.Value()
    local rows, total, n = S.Rows()
    for _, row in ipairs(rows) do
        if not row.unit and not ns.GetItemInfo(row.id) then ns.RequestItem(row.id) end
    end
    return total, n
end

-- ------------------------------------------------------------ page
local ROWS = 14
-- All, or Watched: the items you chose to follow (right-click > Watch), with their profit.
local FILTERS = { { "all", "All" }, { "watch", "Watched" } }
-- AH price used in the Watched list (pills left of the filters).
local BASES = {
    { "days", "5 days", "Median of the usual price over the last 5 days: steady, a spike does not move it." },
    { "today", "Today", "Today's usual price: the median of today's lowest listings." },
    { "now", "Now", "The lowest listing at your last scan: follows the market right away, spikes included." },
}
-- Column positions (from the right): All has no buy price, profit or gain.
local LAYOUT = {
    all = { name = 420, qty = -330, unit = -210, total = -20 },
    watch = { name = 290, qty = -560, unit = -440, buy = -318, profit = -198, gain = -128, total = -20 },
}
local SORTS = {
    name  = function(a, b) return P.Name(a.id) < P.Name(b.id) end,
    qty   = function(a, b) if a.q.total ~= b.q.total then return a.q.total > b.q.total end return a.total > b.total end,
    unit  = function(a, b) if (a.unit or -1) ~= (b.unit or -1) then return (a.unit or -1) > (b.unit or -1) end return a.total > b.total end,
    buy   = function(a, b) if (a.buy or -1) ~= (b.buy or -1) then return (a.buy or -1) > (b.buy or -1) end return a.total > b.total end,
    profit = function(a, b)
        if (a.profit ~= nil) ~= (b.profit ~= nil) then return a.profit ~= nil end
        if a.profit and a.profit ~= b.profit then return a.profit > b.profit end
        return a.total > b.total
    end,
    gain = function(a, b)
        if (a.gain ~= nil) ~= (b.gain ~= nil) then return a.gain ~= nil end
        if a.gain and a.gain ~= b.gain then return a.gain > b.gain end
        return a.total > b.total
    end,
    total = function(a, b) if a.total ~= b.total then return a.total > b.total end return P.Name(a.id) < P.Name(b.id) end,
}

function S.BuildPage(page)
    local title = T.Text(page, 20, { bold = true, text = Tr("Stock") })
    title:SetPoint("TOPLEFT", 0, -2)
    page.sub = T.Text(page, 11, { color = C.muted })
    page.sub:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -2)
    page.filter = (ns.db.settings.stockFilter == "watch" or ns.db.settings.stockFilter == "ah") and "watch" or "all"
    page.basis = ns.db.settings.stockBasis or "days"
    page.sort = ns.db.settings.stockSort or "total"
    page.offset = 0
    page.fb = {}
    local prev
    for i = #FILTERS, 1, -1 do
        local d = FILTERS[i]
        local b = T.Button(page, Tr(d[2]), 92, 26, function()
            page.filter = d[1]; ns.db.settings.stockFilter = d[1]; page.offset = 0; page:Refresh()
        end, "pill")
        if prev then b:SetPoint("RIGHT", prev, "LEFT", -6, 0) else b:SetPoint("TOPRIGHT", 0, 0) end
        prev = b
        page.fb[d[1]] = b
    end
    -- Watched list: which AH price values the items (left of All / Watched).
    page.bb = {}
    local bprev
    for i = #BASES, 1, -1 do
        local d = BASES[i]
        local b = T.Button(page, Tr(d[2]), 64, 26, function()
            page.basis = d[1]; ns.db.settings.stockBasis = d[1]; page:Refresh()
        end, "pill")
        if bprev then b:SetPoint("RIGHT", bprev, "LEFT", -6, 0) else b:SetPoint("RIGHT", prev, "LEFT", -18, 0) end
        b.tooltip = Tr(d[3])
        bprev = b
        page.bb[d[1]] = b
    end
    -- Profit of the watched items (Watched list only).
    page.trade = T.Text(page, 11, { justify = "RIGHT" })
    page.trade:SetPoint("TOPRIGHT", 0, -32)
    page.trade.tip = CreateFrame("Frame", nil, page)
    page.trade.tip:SetAllPoints(page.trade)
    page.trade.tip:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:AddLine(Tr("Profit on what you watch"), 1, 1, 1)
        GameTooltip:AddLine(Tr("What the watched items you hold are worth now, minus what they cost: the price paid for the units you bought, 0 for those you looted or crafted, and the AH deposits lost relisting them."), 0.8, 0.8, 0.8, true)
        GameTooltip:AddLine(Tr("Gain: on the units bought at the AH only, their value now minus what they cost, as a % of that cost."), 0.8, 0.8, 0.8, true)
        GameTooltip:AddLine(Tr("Units sold go oldest first."), 0.6, 0.6, 0.6, true)
        GameTooltip:Show()
    end)
    page.trade.tip:SetScript("OnLeave", function() GameTooltip:Hide() end)
    page.fb.watch.tooltip = Tr("The items you follow, with their profit. Right-click an item in All, then Watch.")

    local list = CreateFrame("Frame", nil, page)
    T.Surface(list, C.surface, 10)
    list:SetPoint("TOPLEFT", 0, -46); list:SetPoint("BOTTOMRIGHT", 0, 0)
    -- Clickable headers to sort.
    local heads = {
        { "Item", "LEFT", 44, "name" }, { "Qty", "RIGHT", -560, "qty" }, { "Unit value", "RIGHT", -440, "unit" },
        { "Bought at", "RIGHT", -318, "buy" }, { "Profit", "RIGHT", -198, "profit" }, { "Gain", "RIGHT", -128, "gain" },
        { "Total", "RIGHT", -20, "total" },
    }
    page.heads = {}
    page.headBy = {}
    for _, h in ipairs(heads) do
        local b = CreateFrame("Button", nil, list)
        b:SetSize(110, 18)
        b:SetPoint("TOP" .. h[2], h[3], -7)
        page.headBy[h[4]] = b
        b.text = T.Text(b, 10, { bold = true, color = C.faint, text = Tr(h[1]), justify = h[2] })
        b.text:SetPoint(h[2], 0, 0)
        b.key = h[4]
        b.label = Tr(h[1])
        if h[4] then
            b:SetScript("OnClick", function()
                page.sort = h[4]; ns.db.settings.stockSort = h[4]; page.offset = 0; page:Refresh()
            end)
            b:SetScript("OnEnter", function(self) self.text:SetTextColor(unpack(C.text)) end)
            b:SetScript("OnLeave", function(self) page:Heads() end)
        end
        page.heads[#page.heads + 1] = b
    end
    -- Columns of the list shown: All, or Watched (buy price, profit and gain).
    function page:Layout()
        local L = LAYOUT[self.filter] or LAYOUT.all
        for key, b in pairs(self.headBy) do
            if key ~= "name" then
                b:SetShown(L[key] ~= nil)
                if L[key] then b:ClearAllPoints(); b:SetPoint("TOPRIGHT", L[key], -7) end
            end
        end
        for _, r in ipairs(self.rows) do
            r.name:SetWidth(L.name)
            for _, key in ipairs({ "qty", "unit", "buy", "profit", "gain" }) do
                local fs = r[key]
                fs:SetShown(L[key] ~= nil)
                if L[key] then fs:ClearAllPoints(); fs:SetPoint("RIGHT", L[key] + 8, 0) end
            end
            r.src:ClearAllPoints(); r.src:SetPoint("LEFT", r, "RIGHT", L.unit + 18, 0)
        end
    end
    function page:Heads()
        for _, b in ipairs(self.heads) do
            local on = b.key and b.key == self.sort
            b.text:SetText(b.label .. (on and " ▼" or ""))
            b.text:SetTextColor(unpack(on and C.gold or C.faint))
        end
    end

    page.rows = {}
    for i = 1, ROWS do
        local r = CreateFrame("Frame", nil, list)
        r:SetHeight(28)
        r:SetPoint("TOPLEFT", 8, -28 - (i - 1) * 28); r:SetPoint("TOPRIGHT", -8, -28 - (i - 1) * 28)
        r:EnableMouse(true)
        r.hl = T.Rounded(r, { 1, 1, 1, 0 }, 6, "BACKGROUND")
        r.icon = r:CreateTexture(nil, "ARTWORK"); r.icon:SetSize(20, 20); r.icon:SetPoint("LEFT", 8, 0)
        r.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
        r.name = T.Text(r, 12); r.name:SetPoint("LEFT", 36, 0); r.name:SetWidth(290); r.name:SetWordWrap(false)
        r.qty = T.Text(r, 12, { justify = "RIGHT" }); r.qty:SetPoint("RIGHT", -552, 0)
        r.unit = T.Text(r, 12, { justify = "RIGHT", color = C.muted }); r.unit:SetPoint("RIGHT", -432, 0)
        r.src = T.Text(r, 10, { bold = true }); r.src:SetPoint("LEFT", r, "RIGHT", -422, 0)
        r.buy = T.Text(r, 12, { justify = "RIGHT", color = C.muted }); r.buy:SetPoint("RIGHT", -310, 0)
        r.profit = T.Text(r, 12, { justify = "RIGHT" }); r.profit:SetPoint("RIGHT", -190, 0)
        r.gain = T.Text(r, 12, { justify = "RIGHT" }); r.gain:SetPoint("RIGHT", -120, 0)
        r.total = T.Text(r, 13, { bold = true, justify = "RIGHT" }); r.total:SetPoint("RIGHT", -12, 0)
        r:SetScript("OnEnter", function(self)
            self.hl:SetColor({ 1, 1, 1, 0.04 })
            local row = self.row
            if not row then return end
            T.ItemTooltip(self, row.id)
            GameTooltip:AddLine(" ")
            local chars, listed, transit, warband = I.Breakdown(row.id)
            for _, c in ipairs(chars) do
                local parts = {}
                if c[2] > 0 then parts[#parts + 1] = Tr("bags") .. " " .. c[2] end
                if c[3] > 0 then parts[#parts + 1] = Tr("bank") .. " " .. c[3] end
                if c[4] > 0 then parts[#parts + 1] = Tr("mail") .. " " .. c[4] end
                GameTooltip:AddDoubleLine(c[1], table.concat(parts, ", "), 0.8, 0.8, 0.8, 1, 1, 1)
            end
            if warband > 0 then GameTooltip:AddDoubleLine(Tr("Warband bank"), tostring(warband), 0.8, 0.8, 0.8, 1, 1, 1) end
            if listed > 0 then GameTooltip:AddDoubleLine(Tr("Listed at the AH"), tostring(listed), 0.8, 0.8, 0.8, 1, 1, 1) end
            if transit > 0 then GameTooltip:AddDoubleLine(Tr("In the mail to your characters"), tostring(transit), 0.8, 0.8, 0.8, 1, 1, 1) end
            GameTooltip:AddLine(" ")
            local ah, vs = P.AHValue(row.id), P.VendorSell(row.id)
            if ah then GameTooltip:AddDoubleLine(Tr("AH (after the 5 % cut)"), ns.FormatMoney(math.floor(ah * 0.95), { iconSize = 11 }), 0.7, 0.7, 0.7, 1, 1, 1) end
            if vs then GameTooltip:AddDoubleLine(Tr("Vendor"), ns.FormatMoney(vs, { iconSize = 11 }), 0.7, 0.7, 0.7, 1, 1, 1) end
            if I.IsBound(row.id) then GameTooltip:AddLine(Tr("Soulbound: vendor value only"), 0.6, 0.6, 0.6) end
            if row.watched then
                local function M(v) return ns.FormatMoney(v, { iconSize = 11 }) end
                GameTooltip:AddLine(" ")
                if row.nBought then
                    GameTooltip:AddDoubleLine((Tr("Bought, still held: %d, average")):format(row.nBought), M(row.buy), 0.88, 0.66, 0.24, 1, 1, 1)
                end
                if row.farmedN > 0 then
                    GameTooltip:AddDoubleLine((Tr("Looted or crafted: %d, cost")):format(row.farmedN), M(0), 0.7, 0.7, 0.7, 1, 1, 1)
                end
                if row.deposits > 0 then GameTooltip:AddDoubleLine(Tr("AH deposits lost"), M(row.deposits), 0.7, 0.7, 0.7, 1, 1, 1) end
                if row.profit then
                    GameTooltip:AddDoubleLine(Tr("If sold now"), ns.FormatMoney(row.profit, { iconSize = 11, sign = true, color = true }), 0.7, 0.7, 0.7, 1, 1, 1)
                    if row.ahProfit then
                        GameTooltip:AddDoubleLine(Tr("Of which, units bought at the AH"), ns.FormatMoney(row.ahProfit, { iconSize = 11, sign = true, color = true })
                            .. (row.gain and ("  (" .. GainColored(row.gain) .. ")") or ""), 0.7, 0.7, 0.7, 1, 1, 1)
                    end
                end
            end
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine(Tr("Click: price history"), 0.88, 0.66, 0.24)
            GameTooltip:AddLine(row.watched and Tr("Right-click: stop watching") or Tr("Right-click: watch (follow its profit)"), 0.88, 0.66, 0.24)
            GameTooltip:Show()
        end)
        r:SetScript("OnLeave", function(self) self.hl:SetColor({ 1, 1, 1, 0 }); GameTooltip:Hide() end)
        -- Click: price history; Shift-click: link in chat.
        r:SetScript("OnMouseUp", function(self, button)
            local row = self.row
            if not row then return end
            if button == "RightButton" then
                local id, on = row.id, row.watched
                local entries = { { on and Tr("Stop watching") or Tr("Watch"), function()
                    S.SetWatched(id, not on); page:Refresh() end, color = on and C.neg or C.gold } }
                if ns.ListsUI and ns.ListsUI.Popup then ns.ListsUI.Popup(self, entries) else entries[1][2]() end
                return
            end
            if button ~= "LeftButton" then return end
            if IsModifiedClick and IsModifiedClick("CHATLINK") then
                local _, link = ns.GetItemInfo(row.id)
                if link and ChatEdit_InsertLink then ChatEdit_InsertLink(link) end
            elseif ns.History then
                ns.History.Show(row.id)
            end
        end)
        page.rows[i] = r
    end
    page.empty = T.Text(list, 12, { color = C.muted, justify = "CENTER", wrap = true })
    page.empty:SetPoint("CENTER"); page.empty:SetWidth(520)
    list:EnableMouseWheel(true)
    list:SetScript("OnMouseWheel", function(_, d)
        page.offset = math.max(0, math.min(math.max(0, #(page.data or {}) - ROWS), page.offset - d * 3))
        page:Draw()
    end)
    T.ScrollBar(list, { top = 34, total = function() return #(page.data or {}) end, visible = function() return ROWS end,
        get = function() return page.offset end, set = function(v) page.offset = v; page:Draw() end })

    local function Money(v, size) return ns.FormatMoney(v, { iconSize = size or 11, short = true }) end
    function page:Draw()
        local data = self.data or {}
        for i, r in ipairs(self.rows) do
            local row = data[self.offset + i]
            r.row = row
            if row then
                if not ns.GetItemInfo(row.id) then ns.RequestItem(row.id) end
                r.icon:SetTexture(ns.GetItemIcon(row.id) or "Interface\\Icons\\INV_Misc_QuestionMark")
                local _, _, quality = ns.GetItemInfo(row.id)
                local qc = ITEM_QUALITY_COLORS and quality and ITEM_QUALITY_COLORS[quality]
                r.name:SetText(P.Name(row.id))
                if qc then r.name:SetTextColor(qc.r, qc.g, qc.b) else r.name:SetTextColor(unpack(C.text)) end
                r.qty:SetText(tostring(row.q.total))
                r.unit:SetText(row.unit and Money(row.unit) or "|cff615f5c—|r")
                if row.src == "ah" then r.src:SetText(Tr("AH")); r.src:SetTextColor(unpack(C.gold))
                elseif row.src == "vendor" then r.src:SetText(Tr("Vendor")); r.src:SetTextColor(0.45, 0.68, 0.95)
                else r.src:SetText("") end
                -- Watched list: buy price (units you bought), profit and gain.
                r.buy:SetText(row.buy and Money(row.buy) or "")
                r.profit:SetText(row.profit and ns.FormatMoney(row.profit, { iconSize = 11, short = true, sign = true, color = true }) or "")
                r.gain:SetText(GainColored(row.gain))
                r.total:SetText(row.unit and Money(row.total, 12) or "|cff615f5c—|r")
                r:Show()
            else
                r:Hide()
            end
        end
    end

    function page:Refresh()
        for k, b in pairs(self.fb) do b:SetSelected(k == self.filter) end
        local watch = self.filter == "watch"
        -- Buy price, profit and gain are Watched columns: sorting by them in All sorts by total.
        if not watch and (self.sort == "buy" or self.sort == "profit" or self.sort == "gain") then self.sort = "total" end
        self:Layout()
        self:Heads()
        for k, b in pairs(self.bb) do b:SetShown(watch); b:SetSelected(k == self.basis) end
        local rows, total, n, unpriced = S.Rows()
        -- Watched: valued at the AH price chosen, the "worth" line too (the Net worth chart keeps the
        -- cautious value).
        local shown, wTotal, wUnpriced = rows, total, unpriced
        if watch then
            local _
            shown, wTotal, _, wUnpriced = S.Rows(self.basis)
        end
        local data = {}
        for _, row in ipairs(shown) do
            local f = self.filter
            if f == "all" or (f == "watch" and row.watched) then data[#data + 1] = row end
        end
        table.sort(data, SORTS[self.sort] or SORTS.total)
        self.data = data
        self.offset = math.min(self.offset, math.max(0, #data - ROWS))
        self.worth = wTotal
        local sub = (Tr("%d items  ·  %d kinds  ·  worth %s")):format(n, #rows, Money(wTotal))
        if wUnpriced > 0 then sub = sub .. (Tr("  ·  %d without a price")):format(wUnpriced) end
        self.sub:SetText(sub)
        S.RecordValue(total)
        local held, gain = nil, nil
        if watch then held, gain = S.InStockProfit(data) end
        self.trade:SetText(held and ((Tr("Profit on what you watch: %s")):format(ns.FormatMoney(held, { iconSize = 11, short = true, sign = true, color = true }))
            .. (gain and ("  (" .. GainColored(gain) .. ")") or "")) or "")
        self.trade.tip:SetShown(held ~= nil)
        self.empty:SetText(#rows == 0 and Tr("Nothing recorded yet: open your bags and your bank on each character.")
            or watch and Tr("Nothing watched yet: right-click an item in All, then Watch.")
            or Tr("Nothing here."))
        self.empty:SetShown(#data == 0)
        self:Draw()
    end
end

-- Names and vendor prices that arrive later, and inventory changes: redraw the Stock tab and the
-- Overview (its Stock value card), at most every 2 s.
local function ShowsStock()
    local f = _G.ImpotPointGouvFrame
    local cur = ns.UI.Current and ns.UI.Current()
    return f and f:IsShown() and (cur == "stock" or cur == "bilan")
end
local pend
local ev = CreateFrame("Frame")
if ns.Profile then ns.Profile.Frame(ev, "Stock") end
pcall(ev.RegisterEvent, ev, "GET_ITEM_INFO_RECEIVED")
local lastDraw = 0
ev:SetScript("OnEvent", function(_, _, id, success)
    -- Item doesn't exist, or the addon didn't ask for it: nothing to redraw.
    if success == false or pend or not ns.ItemWanted(id) then return end
    pend = true
    C_Timer.After(math.max(0.6, 2 - (GetTime() - lastDraw)), function()
        pend = false
        lastDraw = GetTime()
        if ShowsStock() then ns.UI.Refresh() end
    end)
end)
-- Every 30 minutes: a point for the Overview's Net worth chart.
C_Timer.NewTicker(1800, function() if ns.db then S.RecordValue() end end)

local invPend
ns.On("INVENTORY_CHANGED", function()
    if invPend or not ShowsStock() then return end
    invPend = true
    C_Timer.After(math.max(0.3, 2 - (GetTime() - lastDraw)), function()
        invPend = false
        lastDraw = GetTime()
        if ShowsStock() then ns.UI.Refresh() end
    end)
end)
