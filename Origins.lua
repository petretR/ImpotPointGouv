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
                unit = kind == "bought" and e.id and ns.db.vendor and ns.db.vendor[e.id] or nil }
        end
    end
    for _, tx in ipairs(ns.db.tx or {}) do
        if tx.k == "ah_buy" and tx.i then
            local q = (tx.q and tx.q > 0) and tx.q or 1
            ev[#ev + 1] = { t = tx.t, name = tx.i, kind = "bought", qty = q, unit = math.floor(-(tx.a or 0) / q) }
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
local splitCache = {}
function O.Split(t0)
    t0 = t0 or 0
    local key = t0 .. ":" .. #(ns.db.loot or {}) .. ":" .. #(ns.db.tx or {})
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

-- What you bought, followed until it is sold at the AH or to a vendor (oldest units first, like O.Split): per item name
--   { boughtN, paid,            every unit bought and what it cost
--     soldN, soldCost, received, bought units sold, what they cost, what they brought (net of the AH cut, or the vendor price)
--     heldN, heldCost,           bought units not sold yet, and what they cost
--     deposits,                  AH deposits for the item, the bought units' share
--     realized }                 received - soldCost - deposits
-- A sale returns its deposit with the money, so taking every deposit paid off leaves the deposits lost
-- on expired or cancelled listings. The deposits of an item you also looted or crafted are shared out
-- by the bought units' part of what you got. Cached until a log grows.
local tradeCache = {}
function O.Trading()
    local key = #(ns.db.loot or {}) .. ":" .. #(ns.db.tx or {})
    if tradeCache.key == key then return tradeCache.v end
    local lots, items, got = {}, {}, {}
    local function Item(name)
        local it = items[name]
        if not it then
            it = { boughtN = 0, paid = 0, soldN = 0, soldCost = 0, received = 0, heldN = 0, heldCost = 0, deposits = 0, realized = 0 }
            items[name] = it
        end
        return it
    end
    for _, e in ipairs(Events(true)) do
        local q = lots[e.name]
        if not q then q = {}; lots[e.name] = q end
        if not e.sale then
            UseReagents(lots, e)
            q[#q + 1] = { kind = e.kind, n = e.qty, unit = e.unit }
            local g = got[e.name]
            if not g then g = { all = 0, bought = 0 }; got[e.name] = g end
            g.all = g.all + e.qty
            if e.kind == "bought" then
                local it = Item(e.name)
                it.boughtN, it.paid = it.boughtN + e.qty, it.paid + (e.unit or 0) * e.qty
                g.bought = g.bought + e.qty
            end
        else
            local left, perUnit = e.qty, e.net / e.qty
            while left > 0 and q[1] do
                local lot = q[1]
                local take = math.min(left, lot.n)
                if lot.kind == "bought" then
                    local it = Item(e.name)
                    it.soldN = it.soldN + take
                    it.soldCost = it.soldCost + (lot.unit or 0) * take
                    it.received = it.received + perUnit * take
                end
                lot.n = lot.n - take
                if lot.n <= 0 then table.remove(q, 1) end
                left = left - take
            end
        end
    end
    -- Deposits, by item name.
    local dep = {}
    for _, tx in ipairs(ns.db.tx or {}) do
        if tx.k == "ah_deposit" and tx.i and (tx.a or 0) < 0 then dep[tx.i] = (dep[tx.i] or 0) - tx.a end
    end
    local total = { realized = 0, heldN = 0, heldCost = 0, deposits = 0 }
    for name, it in pairs(items) do
        for _, lot in ipairs(lots[name] or {}) do
            if lot.kind == "bought" then it.heldN, it.heldCost = it.heldN + lot.n, it.heldCost + (lot.unit or 0) * lot.n end
        end
        local g = got[name]
        local share = (g and g.all > 0) and g.bought / g.all or 1
        it.deposits = math.floor((dep[name] or 0) * share + 0.5)
        it.received = math.floor(it.received + 0.5)
        it.realized = it.received - it.soldCost - it.deposits
        total.realized = total.realized + it.realized
        total.heldN, total.heldCost = total.heldN + it.heldN, total.heldCost + it.heldCost
        total.deposits = total.deposits + it.deposits
    end
    tradeCache.key, tradeCache.v = key, { items = items, total = total }
    return tradeCache.v
end
