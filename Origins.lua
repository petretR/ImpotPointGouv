-- ImpotPointGouv: where the items you sell come from (farmed, bought, crafted), to split your income.
-- Rebuilt from the logs the addon already keeps, nothing new is saved:
--   ns.db.loot : looted ("l"), crafted ("c"), quest reward ("q"), bought from a vendor ("v"),
--                taken from the mailbox ("p": a transfer between your characters or an AH return)
--   ns.db.tx   : AH purchases (ah_buy, price paid) and AH sales (ah_sale, net received)
-- Each item keeps a queue of units, oldest first, shared by your characters (mail keeps the origin).
-- A sale takes the oldest units. Units sold that the logs never saw arrive (owned before tracking,
-- quest items from before, ...) count as farmed.
local _, ns = ...
local Tr = ns.L
local O = {}
ns.Origins = O

O.KINDS = { farmed = true, bought = true, crafted = true }

local SRC = { l = "farmed", q = "farmed", c = "crafted", v = "bought" }

-- Events of the logs in time order: { t, name, kind, qty, unit (bought), net (sale) }.
-- withVendor: vendor sales count as sales too (following purchases; the AH income split leaves them out).
local function Events(withVendor)
    local ev = {}
    for _, e in ipairs(ns.db.loot or {}) do
        local kind = SRC[e.s]
        if kind and e.i then
            ev[#ev + 1] = { t = e.t, name = e.i, id = e.id, kind = kind, qty = e.n or 1,
                unit = kind == "bought" and e.id and ns.db.vendor and ns.db.vendor[e.id] and ns.Prices.VendorBuy(e.id) or nil }
        end
    end
    for _, tx in ipairs(ns.db.tx or {}) do
        if tx.k == "ah_buy" and tx.i then
            local q = (tx.q and tx.q > 0) and tx.q or 1
            ev[#ev + 1] = { t = tx.t, name = tx.i, kind = "bought", ah = true, qty = q, unit = math.floor(-(tx.a or 0) / q) }
        elseif (tx.k == "ah_sale" or (withVendor and tx.k == "vendor_sell")) and tx.i then
            ev[#ev + 1] = { t = tx.t, name = tx.i, sale = true, qty = (tx.q and tx.q > 0) and tx.q or 1, net = tx.a or 0 }
        end
    end
    -- Acquisitions before sales at the same second (a sale cannot use what arrives after it).
    table.sort(ev, function(a, b)
        if a.t ~= b.t then return a.t < b.t end
        return (a.sale and 1 or 0) < (b.sale and 1 or 0)
    end)
    return ev
end

-- A craft uses up its reagents (oldest units first): what it consumed is no longer for sale.
local function Consume(lots, name, n)
    local q = lots[name]
    while q and n > 0 and q[1] do
        local take = math.min(n, q[1].n)
        q[1].n = q[1].n - take
        if q[1].n <= 0 then table.remove(q, 1) end
        n = n - take
    end
end
local function UseReagents(lots, e)
    if e.kind ~= "crafted" or not e.id or not (ns.Lists and ns.Lists.ReagentsOf) then return end
    local ok, rg = pcall(ns.Lists.ReagentsOf, e.id, true)
    if not ok or not rg then return end
    local crafts = e.qty / math.max(1, (ns.Lists.YieldOf and ns.Lists.YieldOf(e.id)) or 1)
    for _, r in ipairs(rg) do
        local name = ns.Prices.Name(r[1])
        if name then Consume(lots, name, math.ceil((r[2] or 1) * crafts - 1e-9)) end
    end
end
O._UseReagents = UseReagents

-- Splits the AH sales made since t0. Returns
--   { farmed = net, bought = net, boughtCost = paid, crafted = net, n = sales, items = { [name] = { ... } } }
-- trading profit = bought - boughtCost.
-- Cache key of the logs: their lengths and their newest entries. Once a log is full each new entry drops
-- the oldest one and its length stays the same; the newest entry (a new table) still changes.
local function LogKey()
    local loot, tx = ns.db.loot or {}, ns.db.tx or {}
    return #loot .. ":" .. #tx .. ":" .. tostring(loot[#loot]) .. ":" .. tostring(tx[#tx])
end
O._LogKey = LogKey -- for tests
local splitCache = {}
function O.Split(t0)
    t0 = t0 or 0
    local key = t0 .. ":" .. LogKey()
    if splitCache.key == key then return splitCache.v end
    local res = O.SplitRaw(t0)
    splitCache.key, splitCache.v = key, res
    return res
end
function O.SplitRaw(t0)
    local lots = {}
    local out = { farmed = 0, bought = 0, boughtCost = 0, crafted = 0, n = 0 }
    for _, e in ipairs(Events()) do
        local q = lots[e.name]
        if not q then q = {}; lots[e.name] = q end
        if not e.sale then
            UseReagents(lots, e)
            q[#q + 1] = { kind = e.kind, n = e.qty, unit = e.unit }
        else
            local left, perUnit = e.qty, e.net / e.qty
            while left > 0 do
                local lot = q[1]
                local take, kind, unit
                if lot then
                    take = math.min(left, lot.n)
                    kind, unit = lot.kind, lot.unit
                    lot.n = lot.n - take
                    if lot.n <= 0 then table.remove(q, 1) end
                else
                    take, kind = left, "farmed" -- owned before tracking
                end
                if e.t >= t0 then
                    out[kind] = out[kind] + perUnit * take
                    if kind == "bought" then out.boughtCost = out.boughtCost + (unit or 0) * take end
                end
                left = left - take
            end
            if e.t >= t0 then out.n = out.n + 1 end
        end
    end
    out.trading = out.bought - out.boughtCost
    return out
end

-- Units still held by origin, per item name (what is left in the queues): { [name] = { farmed = n, ... } }.
function O.Held()
    local lots = {}
    for _, e in ipairs(Events()) do
        local q = lots[e.name]
        if not q then q = {}; lots[e.name] = q end
        if not e.sale then
            UseReagents(lots, e)
            q[#q + 1] = { kind = e.kind, n = e.qty, unit = e.unit }
        else
            local left = e.qty
            while left > 0 and q[1] do
                local take = math.min(left, q[1].n)
                q[1].n = q[1].n - take
                if q[1].n <= 0 then table.remove(q, 1) end
                left = left - take
            end
        end
    end
    local out = {}
    for name, q in pairs(lots) do
        for _, lot in ipairs(q) do
            out[name] = out[name] or {}
            out[name][lot.kind] = (out[name][lot.kind] or 0) + lot.n
            if lot.kind == "bought" then out[name].paid = (out[name].paid or 0) + (lot.unit or 0) * lot.n end
        end
    end
    return out
end

-- What you bought and still hold, followed until it is sold at the AH or to a vendor (oldest units
-- first, like O.Split), for the Stock tab's Watched list. Returns
--   items = { [name] = { boughtN, paid,      every unit bought and what it cost
--                        ahN, ahPaid,         of those, bought at the AH
--                        heldN, heldCost,     bought units not sold yet, and what they cost
--                        heldAhN, heldAhCost } of those, bought at the AH (the % gain is on them)
--   lost  = { [name] = copper }              AH deposits lost on expired or cancelled listings
-- A listing's deposit is lost when it expires or is cancelled (a sale returns it): each expired or
-- cancelled listing costs the deposit per unit of the item's last listing before it, times its quantity.
-- Cached until a log gets a new entry.
local tradeCache = {}
function O.Trading()
    local key = LogKey()
    if tradeCache.key == key then return tradeCache.v end
    local lots, items = {}, {}
    for _, e in ipairs(Events(true)) do
        local q = lots[e.name]
        if not q then q = {}; lots[e.name] = q end
        if not e.sale then
            UseReagents(lots, e)
            q[#q + 1] = { kind = e.kind, n = e.qty, unit = e.unit, ah = e.ah }
            if e.kind == "bought" then
                local it = items[e.name]
                if not it then it = { boughtN = 0, paid = 0, heldN = 0, heldCost = 0, heldAhN = 0, heldAhCost = 0, ahN = 0, ahPaid = 0 }; items[e.name] = it end
                it.boughtN, it.paid = it.boughtN + e.qty, it.paid + (e.unit or 0) * e.qty
                if e.ah then it.ahN, it.ahPaid = it.ahN + e.qty, it.ahPaid + (e.unit or 0) * e.qty end
            end
        else
            local left = e.qty
            while left > 0 and q[1] do
                local take = math.min(left, q[1].n)
                q[1].n = q[1].n - take
                if q[1].n <= 0 then table.remove(q, 1) end
                left = left - take
            end
        end
    end
    for name, it in pairs(items) do
        for _, lot in ipairs(lots[name] or {}) do
            if lot.kind == "bought" then
                it.heldN, it.heldCost = it.heldN + lot.n, it.heldCost + (lot.unit or 0) * lot.n
                if lot.ah then it.heldAhN, it.heldAhCost = it.heldAhN + lot.n, it.heldAhCost + (lot.unit or 0) * lot.n end
            end
        end
    end
    local perUnit, lost = {}, {}
    for _, tx in ipairs(ns.db.tx or {}) do
        if tx.i then
            if tx.k == "ah_deposit" and (tx.a or 0) < 0 then
                perUnit[tx.i] = -tx.a / ((tx.q and tx.q > 0) and tx.q or 1)
            elseif (tx.k == "ah_expired" or tx.k == "ah_cancelled") and perUnit[tx.i] then
                lost[tx.i] = (lost[tx.i] or 0) + perUnit[tx.i] * ((tx.q and tx.q > 0) and tx.q or 1)
            end
        end
    end
    for name, v in pairs(lost) do lost[name] = math.floor(v + 0.5) end
    tradeCache.key, tradeCache.v = key, { items = items, lost = lost }
    return tradeCache.v
end

-- ------------------------------------------------------------ item tooltips: what you paid at the AH
-- For an item you bought at the AH: your average price per unit, how many you still hold, the lowest
-- price to sell them at a profit (after the AH's 5 % cut) and the AH price now.
function O.TooltipLines(id, name)
    if not name then return nil end
    local it = O.Trading().items[name]
    if not it or (it.ahN or 0) <= 0 then return nil end
    local fm = function(c) return ns.FormatMoney(math.floor(c + 0.5), { iconSize = 11 }) end
    local avg = it.ahPaid / it.ahN
    local lines = { (Tr("|cffe0a83dIPG|r  bought at the AH: %s per unit on average (%d bought)")):format(fm(avg), it.ahN) }
    local held = it.heldAhN or 0
    local now = id and ns.Prices.AHValue(id)
    local nowText
    if now and now > 0 then
        local pct = math.floor((now / avg - 1) * 100 + 0.5)
        nowText = (Tr("AH now %s (%s%d %%)")):format(fm(now), pct >= 0 and "+" or "", pct)
    end
    if held > 0 then
        local heldAvg = it.heldAhCost / held
        lines[2] = (Tr("%d still held: sell above %s to make a profit")):format(held, fm(heldAvg / 0.95))
            .. (nowText and ("  ·  " .. nowText) or "")
    elseif nowText then
        lines[2] = nowText
    end
    return lines
end

local function BuyPriceTooltip(tt, data)
    if tt ~= GameTooltip or not data or not data.id or not ns.db or ns.db.settings.buyPriceTooltip == false then return end
    local link = tt.GetItem and select(2, tt:GetItem())
    local name = (link and link:match("%[(.-)%]")) or ns.GetItemInfo(data.id)
    local ok, lines = pcall(O.TooltipLines, data.id, name)
    if not ok or not lines then return end
    for _, l in ipairs(lines) do tt:AddLine(l, 0.85, 0.85, 0.85) end
    tt:Show()
end
O._BuyPriceTooltip = BuyPriceTooltip

local tipFrame = CreateFrame("Frame")
tipFrame:RegisterEvent("PLAYER_LOGIN")
tipFrame:SetScript("OnEvent", function()
    if TooltipDataProcessor and Enum and Enum.TooltipDataType then
        TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, BuyPriceTooltip)
    end
end)
