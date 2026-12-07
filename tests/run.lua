-- Smoke tests: load the addon outside the game and exercise its main features.
-- Run from the repository root:  lua5.1 tests/run.lua
-- Options: IPG_LOCALE=frFR to load the French strings, IPG_VERBOSE=1 to print chat output.

dofile("tests/mock.lua")

local passed, failed = 0, 0
local function Check(name, fn)
    local ok, err = pcall(fn)
    if ok then
        passed = passed + 1
        print("ok    " .. name)
    else
        failed = failed + 1
        print("FAIL  " .. name .. "\n      " .. tostring(err))
    end
end
local function Assert(cond, msg) if not cond then error(msg or "assertion failed", 2) end end

-- Load every file of the toc, in order, the way the game does.
local ns = {}
local toc = assert(io.open("ImpotPointGouv.toc")):read("*a")
for line in toc:gmatch("[^\r\n]+") do
    local f = line:match("^%s*([^#%s][^%s]*%.lua)%s*$")
    if f and not f:find("LibDBIcon") then
        f = f:gsub("\\", "/")
        local chunk = assert(loadfile(f))
        chunk("ImpotPointGouv", ns)
    end
end
Fire("ADDON_LOADED", "ImpotPointGouv")
Fire("PLAYER_ENTERING_WORLD")
RunTimers(5)

Check("addon loads and has a version", function()
    Assert(ns.db, "saved data not created")
    Assert(type(ns.version) == "string" and ns.version ~= "", "no version")
end)

Check("toc version matches ns.version", function()
    local v = toc:match("## Version:%s*([%w%.%-]+)")
    Assert(v == ns.version, ("toc says %s, Core.lua says %s"):format(tostring(v), tostring(ns.version)))
end)

Check("realm key survives an empty realm name", function()
    local r = ns.Realm()
    Assert(type(r) == "string" and r ~= "", "empty realm key")
end)

-- Give every recipe material and pattern a price, as a full AH scan would.
-- (High cooking recipes only come from patterns, so a route needs patterns listed.)
local P = ns.Prices
local priced = 0
for _, t in pairs((ns.Data or {}).allRecipes or {}) do
    if t[7] and t[7] ~= 0 and not P.Entry(t[7]) then P.Record(t[7], 5000, 3, true) end
    for i = 9, #t, 2 do
        local id = t[i]
        if id and id > 0 and not (P.Entry and P.Entry(id)) then
            P.Record(id, 150, 40, true)
            priced = priced + 1
        end
    end
end

Check("leveling route reaches 300 in every profession", function()
    Assert(priced > 100, "too few materials priced: " .. priced)
    for _, prof in ipairs({ "alch", "bs", "ench", "eng", "lw", "tail", "cook", "fa" }) do
        local r = ns.Route.Compute(prof, {})
        Assert(r and r.reached, prof .. " does not reach 300")
        Assert(#r.segs > 0, prof .. " has no steps")
    end
end)

Check("every main tab opens", function()
    ns.db.settings.marketFilter = "raw" -- the Market tab opens on its Farm view
    local saved = ns.db.settings.modules
    ns.db.settings.modules = { lists = true, market = true, stock = true }
    for _, tab in ipairs({ "bilan", "lists", "market", "stock", "tx", "chars", "settings" }) do
        ns.UI.Toggle(tab)
        Assert(ns.UI.Current() == tab, "tab " .. tab .. " did not open")
    end
    ns.db.settings.modules = saved
end)

Check("modules: tabs turned off in Settings are hidden, Characters opens from Settings", function()
    local UI = ns.UI
    local saved = ns.db.settings.modules
    ns.db.settings.modules = nil
    Assert(UI.ModuleOn("lists") and UI.ModuleOn("market") and not UI.ModuleOn("stock"), "defaults: Lists and Market on, Stock off")
    Assert(UI.ModuleOn("bilan") and UI.ModuleOn("settings"), "fixed tabs are always on")
    UI.Toggle("bilan")
    UI.LayoutTabs()
    local tabs = UI._tabs
    Assert(not tabs.stock:IsShown() and tabs.lists:IsShown(), "Stock tab hidden by default")
    Assert(tabs.chars == nil, "Characters is no longer a tab")
    UI.Toggle("stock")
    Assert(UI.Current() == "settings", "a turned-off tab opens Settings instead")
    UI.SetModule("stock", true)
    Assert(tabs.stock:IsShown(), "turning Stock on shows its tab right away")
    UI.Toggle("stock")
    Assert(UI.Current() == "stock", "Stock opens once on")
    UI.SetModule("lists", false)
    Assert(not tabs.lists:IsShown(), "Lists tab hidden")
    UI.Toggle("chars")
    Assert(UI.Current() == "chars" and tabs.settings.selected and not tabs.bilan.selected, "Characters opens, Settings stays the selected tab")
    ns.db.settings.modules = saved
    UI.LayoutTabs()
end)

Check("best route view draws", function()
    ns.UI.Toggle("lists")
    ns.ListsUI.select = "lv_lw"
    ns.UI.Refresh()
end)

Check("clicking an alternative pins that recipe to the step", function()
    local r = ns.Route.Compute("lw", { from = 1 })
    local sg
    for _, x in ipairs(r.segs) do if #(x.alts or {}) > 0 then sg = x; break end end
    Assert(sg, "no step with alternatives")
    local alt = sg.alts[1].r.spell
    ns.Route.Pin("lw", alt, sg.from, sg.to)
    Assert(ns.Route.HasBans("lw"), "pin not remembered")
    local used = false
    for _, x in ipairs(ns.Route.Compute("lw", { from = 1 }).segs) do
        if x.r.spell == alt and x.from <= sg.from and x.to >= sg.to then used = true end
    end
    Assert(used, "the picked alternative is not used on its range")
    ns.Route.ResetBans("lw")
    Assert(not ns.Route.HasBans("lw"), "reset left choices behind")
end)

Check("recipes from someone else's profession window are not yours", function()
    IsTradeSkillLinked = function() return true end
    Assert(ns.Craft.ForeignWindow("Leatherworking"), "linked window treated as your own")
    IsTradeSkillLinked = nil
    local me = UnitGUID("player")
    local c = ns.db.chars[me]
    local saved = c.profs
    c.profs = { { name = "Leatherworking", rank = 225 } }
    Assert(ns.Craft.ForeignWindow("Blacksmithing"), "a profession you don't have is treated as yours")
    Assert(not ns.Craft.ForeignWindow("First Aid"), "First Aid is never foreign")
    ns.db.recipes.Blacksmithing = { ["Rough Sharpening Stone"] = { p = 2862, m = 1, r = {} } }
    ns.db.profChars = ns.db.profChars or {}
    ns.db.profChars.Blacksmithing = { [me] = true }
    ns.Craft.PruneForeign()
    Assert(ns.db.recipes.Blacksmithing == nil, "foreign profession kept after login cleanup")
    c.profs = saved
end)

Check("cooking filter reads the food's buff from its tooltip", function()
    local LS = ns.Lists
    LS.FoodTags(4242) -- creates the hidden tooltip
    local tip = _G.ImpotPointGouvScanTip
    Assert(tip, "scan tooltip not created")
    local lines = { "Spiced Chili Crab", "Use: Restores 874 health. Well fed: gain 12 Stamina and Spirit for 15 min." }
    tip.NumLines = function() return #lines end
    for i in ipairs(lines) do _G["ImpotPointGouvScanTipTextLeft" .. i] = { GetText = function() return lines[i] end } end
    Assert(LS.FoodMatch(4243, "sta") and LS.FoodMatch(4243, "spi"), "Stamina and Spirit not found")
    Assert(not LS.FoodMatch(4243, "agi") and not LS.FoodMatch(4243, "misc"), "wrong stats found")
    lines[2] = "Requires Level 5" -- "Use:" line not loaded yet: wait instead of filing it under Misc
    Assert(LS.FoodTags(4245) == nil, "food filed before its tooltip finished loading")
    lines[2] = "Use: Restores 61 health over 18 sec."
    Assert(LS.FoodMatch(4244, "misc"), "food without a buff is not Misc")
    ns.UI.Toggle("lists")
    ns.ListsUI.select = "all_cook"
    ns.db.settings.cookStat = "sta"
    ns.UI.Refresh()
    ns.db.settings.cookStat = nil
end)

Check("price window opens from the slash command", function()
    SlashCmdList.IMPOTPOINTGOUV("price 2589")
    SlashCmdList.IMPOTPOINTGOUV("item 2589")
end)

Check("mail collection takes 35 mails quickly, identical sales included", function()
    for i = 1, 30 do inbox[#inbox + 1] = { sender = "Auction House", subject = "Auction successful: Linen Cloth", money = 5000 } end
    for i = 1, 5 do inbox[#inbox + 1] = { sender = "Bob", subject = "hey", money = 100, items = 1, text = true } end
    ns.db.settings.mailOverlay = false
    Fire("MAIL_SHOW")
    RunTimers(1)
    local t0, gold0 = GetTime(), money
    ns.Mail.Collect("all")
    for _ = 1, 120 do
        RunTimers(1)
        if #inbox == 5 and mailTakes == 35 then break end
    end
    Assert(money - gold0 == 30 * 5000 + 5 * 100, "gold collected: " .. (money - gold0))
    Assert(#inbox == 5, "mails left: " .. #inbox .. " (only the 5 letters with text should stay)")
    Assert(mailTakes == 35, "takes: " .. mailTakes)
    Assert(GetTime() - t0 < 30, ("took %.1f s"):format(GetTime() - t0))
    Fire("MAIL_CLOSED")
end)

Check("Collect expired takes expired and cancelled auctions only", function()
    for i = #inbox, 1, -1 do inbox[i] = nil end
    for i = 1, 3 do inbox[#inbox + 1] = { sender = "Auction House", subject = "Auction expired: Linen Cloth", money = 0, items = 1 } end
    inbox[#inbox + 1] = { sender = "Auction House", subject = "Auction cancelled: Wool Cloth", money = 0, items = 1 }
    inbox[#inbox + 1] = { sender = "Auction House", subject = "Auction successful: Wool Cloth", money = 5000, items = 0 }
    inbox[#inbox + 1] = { sender = "Bob", subject = "hey", money = 100, items = 1 }
    ns.db.settings.mailOverlay = false
    Fire("MAIL_SHOW")
    RunTimers(1)
    ns.Mail.Collect("auctionExpired") -- what the Collect expired button starts
    for _ = 1, 60 do RunTimers(1); if #inbox == 2 then break end end
    Assert(#inbox == 2, "mails left: " .. #inbox .. " (the sale and Bob's mail should stay)")
    for _, m in ipairs(inbox) do
        Assert(not m.subject:find("expired") and not m.subject:find("cancelled"), "an expired or cancelled auction is still there")
    end
    -- Bags full: nothing is taken, the run stops instead of retrying.
    inbox[#inbox + 1] = { sender = "Auction House", subject = "Auction expired: Linen Cloth", money = 0, items = 1 }
    local free = C_Container.GetContainerNumFreeSlots
    C_Container.GetContainerNumFreeSlots = function() return 0, 0 end
    local takes = mailTakes
    ns.Mail.Collect("auctionExpired")
    RunTimers(3)
    C_Container.GetContainerNumFreeSlots = free
    Assert(mailTakes == takes, "took a mail with full bags")
    Fire("MAIL_CLOSED")
    for i = #inbox, 1, -1 do inbox[i] = nil end
end)

Check("overview stock value follows inventory changes and late item info", function()
    ns.UI.Toggle("bilan")
    RunTimers(3)
    local refreshes, orig = 0, ns.UI.Refresh
    ns.UI.Refresh = function(...) refreshes = refreshes + 1; return orig(...) end
    ns.Fire("INVENTORY_CHANGED")
    ns.Fire("INVENTORY_CHANGED")
    RunTimers(3)
    Assert(refreshes == 1, "refreshes after two inventory changes: " .. refreshes)
    -- An item with no price yet and no item info gets requested, and its info redraws the Overview.
    local key = ns.Ledger.CharKey()
    ns.db.inv = ns.db.inv or {}
    ns.db.inv[key] = ns.db.inv[key] or { bags = {}, bank = {}, owned = {}, mail = {} }
    ns.db.inv[key].bags[987654] = 3
    local getInfo = C_Item.GetItemInfo
    C_Item.GetItemInfo = function(id) if id == 987654 then return nil end return getInfo(id) end
    ns.Stock.Value()
    Assert(ns.ItemWanted(987654), "uncached stock item was not requested")
    C_Item.GetItemInfo = getInfo
    refreshes = 0
    Fire("GET_ITEM_INFO_RECEIVED", 987654, true)
    RunTimers(3)
    Assert(refreshes >= 1, "Overview not redrawn when the item info arrived")
    ns.db.inv[key].bags[987654] = nil
    ns.UI.Refresh = orig
end)

Check("mail sends part of a stack by splitting it into a free slot", function()
    bags[0] = { { itemID = 500, stackCount = 20 }, { itemID = 500, stackCount = 20 }, { itemID = 500, stackCount = 20 } }
    sentMails = {}
    Fire("MAIL_SHOW")
    RunTimers(1)
    local stacks, splits = ns.Routine.PlanStacks({ [500] = 50 })
    Assert(#stacks == 2 and #splits == 1 and splits[1].count == 10, "plan: 2 stacks + a split of 10")
    Assert(ns.Routine.SendTo("Alt", { [500] = 50 }), "send refused")
    RunTimers(5)
    local sent = 0
    for _, m in ipairs(sentMails) do for _, it in pairs(m.items) do if it.itemID == 500 then sent = sent + it.stackCount end end end
    Assert(sent == 50, "sent " .. sent .. " instead of 50")
    local left = 0
    for slot = 1, 16 do local it = bags[0][slot]; if it then left = left + it.stackCount end end
    Assert(left == 10, "left in bags: " .. left)
    -- No free slot: refused, nothing moves.
    bags[0] = {}
    for slot = 1, 16 do bags[0][slot] = { itemID = 500, stackCount = 20 } end
    sentMails = {}
    Assert(not ns.Routine.SendTo("Alt", { [500] = 5 }), "should refuse without a free slot")
    RunTimers(2)
    Assert(#sentMails == 0, "something was sent")
    Fire("MAIL_CLOSED")
    bags[0] = {}
end)

Check("mail Send tab: quantity by stacks, by one with Shift, or typed", function()
    bags[0] = { { itemID = 500, stackCount = 20 }, { itemID = 500, stackCount = 20 } }
    ns.db.settings.mailOverlay = true
    Fire("MAIL_SHOW")
    RunTimers(1)
    ns.Mail.ShowOverlay()
    ns.Mail.SetTab("send")
    ns.Mail.DrawSend()
    RunTimers(1)
    local p = rawget(_G.ImpotPointGouvMailFrame, "send")
    local r = p.rows[1]
    local function Click(b) b:GetScript("OnClick")(b); RunTimers(1) end
    Click(r)
    Assert(p.attachments == 2, "checked: 2 stacks, got " .. tostring(p.attachments))
    Click(r.minus)
    Assert(p.attachments == 1, "one stack less: got " .. tostring(p.attachments))
    local shift = IsShiftKeyDown
    IsShiftKeyDown = function() return true end
    Click(r.plus)
    IsShiftKeyDown = shift
    Assert(p.attachments == 2, "21 items = 1 stack + 1 split, got " .. tostring(p.attachments))
    ns.Mail.EditQuantity(r)
    p.qtyEdit.GetText = function() return "7" end
    p.qtyEdit:GetScript("OnEnterPressed")(p.qtyEdit)
    RunTimers(1)
    Assert(p.attachments == 1, "7 typed = 1 split, got " .. tostring(p.attachments))
    Fire("MAIL_CLOSED")
    ns.db.settings.mailOverlay = false
    bags[0] = {}
end)

Check("mail splits two partial items one after the other", function()
    bags[0] = { { itemID = 500, stackCount = 20 }, { itemID = 600, stackCount = 20 } }
    sentMails = {}
    -- Like the game: a second split is refused while the first split slot is still locked.
    local split, locked = C_Container.SplitContainerItem, false
    C_Container.SplitContainerItem = function(...)
        if locked then return end
        locked = true
        C_Timer.After(0.1, function() locked = false end)
        return split(...)
    end
    Fire("MAIL_SHOW")
    RunTimers(1)
    Assert(ns.Routine.SendTo("Alt", { [500] = 5, [600] = 7 }), "send refused")
    RunTimers(5)
    C_Container.SplitContainerItem = split
    local got = {}
    for _, m in ipairs(sentMails) do for _, it in pairs(m.items) do got[it.itemID] = (got[it.itemID] or 0) + it.stackCount end end
    Assert(got[500] == 5 and got[600] == 7, ("sent %s of 500 and %s of 600"):format(tostring(got[500]), tostring(got[600])))
    Fire("MAIL_CLOSED")
    bags[0] = {}
end)

Check("queue profitable: first batch sized on the market, then adapted to real sales", function()
    local Q, rules = ns.Queue, ns.Craft.Rules()
    Assert(rules.minProfit == 200, "default min profit should be 2s, got " .. tostring(rules.minProfit))
    local rate = ns.Market.Rate
    local rec = { pid = 777001, name = "Item 777001" } -- the mock names every item "Item <id>"
    ns.Market.Rate = function() return 450 end
    Assert(Q.FirstBatch(rec, {}, rules) == 20, "450/day: capped at one stack (20)")
    ns.Market.Rate = function() return 40 end
    Assert(Q.FirstBatch(rec, {}, rules) == math.max(rules.minQty, 2), "40/day: 5 % = 2")
    Assert(Q.FirstBatch(rec, { sold7 = 9 }, rules) == 9, "own sales of the last 7 days come first")
    ns.Market.Rate = rate
    -- Real sales: a batch of 20 posted and sold within an hour doubles the next one.
    ns.db.items[rec.pid] = rec.name
    ns.db.settings.adapt = ns.db.settings.adapt or {}
    ns.db.settings.adapt[rec.pid] = { t = 20, at = time() - 10 }
    local t0 = time()
    table.insert(ns.db.tx, { t = t0, k = "ah_deposit", i = rec.name, q = 20, a = -100 })
    Advance(1800)
    table.insert(ns.db.tx, { t = time(), k = "ah_sale", i = rec.name, q = 20, a = 1000 })
    Assert(Q.Target(rec, { channel = "ah" }, rules, true) == 40, "sold out in 30 min: 20 -> 40")
    -- Next batch: most of it comes back unsold, so it is halved.
    Advance(10)
    table.insert(ns.db.tx, { t = time(), k = "ah_deposit", i = rec.name, q = 40, a = -100 })
    Advance(10)
    table.insert(ns.db.tx, { t = time(), k = "ah_sale", i = rec.name, q = 10, a = 1000 })
    table.insert(ns.db.tx, { t = time(), k = "ah_expired", i = rec.name, q = 30, a = 0 })
    Assert(Q.Target(rec, { channel = "ah" }, rules, true) == 20, "10/40 sold: 40 -> 20")
    ns.db.settings.adapt[rec.pid] = nil
end)

-- ------------------------------------------------------------ price history (PriceStore.lua)
local Store = ns.Store
local DAY = 86400
-- Moves the clock to hh:mm of the next day (UTC days, as the store counts them).
local function NextDay(hour)
    local today = math.floor(time() / DAY)
    Advance((today + 1) * DAY + (hour or 8) * 3600 - time())
end

Check("price history: migration from the v1.0 prices / hist tables", function()
    local now = time()
    local today = math.floor(now / DAY)
    local db = { prices = { R = {
        [901] = { cur = 120, qty = 30, t = now - 100, d = { { today - 3, 100, 40 }, { today - 2, 110, 35 }, { today - 1, 105, 33 }, { today, 120, 30 } } },
        [902] = { cur = 50, qty = 9, t = now - 100,
            d = { { today - 1, 40, 10 } },
            h = { { now - DAY - 7200, 40, 12 }, { now - DAY - 3600, 45, 10 }, { now - 100, 50, 9 } } },
    } }, hist = { R = {
        [902] = { s = { (now - DAY - 7200) .. ",40,42,12,,", (now - DAY - 3600) .. ",45,46,10,2,0", (now - 100) .. ",50,52,9,1,0" },
            d = { (today - 1) .. ",40,88,2,10,2,0,2" }, lad = "50:9", lhi = -1, lt = now - 100 },
    } } }
    Assert(Store.Migrate(db, now) == 2, "two items converted")
    Assert(db.hist == nil and db.priceFormat == 2, "hist dropped, format marked")
    Assert(Store.Migrate(db, now) == 0, "runs only once")
    local a, b = db.prices.R[901], db.prices.R[902]
    Assert(type(a.d) == "string" and a.cur == 120 and a.qty == 30, "untracked: daily records and current price kept")
    local days = Store.Days(a)
    Assert(#days == 4 and days[1][1] == today - 3 and days[4].open, "3 closed days + today open, got " .. #days)
    Assert(days[2][Store.D.low] == 110, "daily low kept")
    Assert(a.s == nil, "untracked: no per-scan points")
    Assert(b.s and #Store.Points(b) == 3, "tracked: per-scan points kept")
    Assert(Store.Points(b)[2][3] == 46, "market price of a point kept")
    local bd = Store.Days(b)
    local y = bd[1]
    Assert(y[1] == today - 1 and y[Store.D.mkt] == 44, "yesterday's market price kept (88 / 2)")
    Assert(y[Store.D.sold] == 2 and y[Store.D.scans] == 2, "yesterday's sold recomputed from its scans")
    Assert(b.o and b.o[1] == today and #Store.Samples(b.o) == 1, "today's scan is the open day's sample")
    Assert(b.lq == 10, "last quantity before today kept for sales across midnight")
    Assert(b.lad == "50:9" and b.lat == now - 100, "ladder kept")
end)

Check("price history: a day closes into one daily record", function()
    local id = 903
    NextDay(1)
    local ladder = function(low, n) return { [low] = n, [math.floor(low * 1.05)] = 10, [low * 2] = 50 } end
    P.Record(id, 100, 70, true, ladder(100, 10))
    Advance(4 * 3600); P.Record(id, 90, 60, true, ladder(90, 0)) -- 10 gone
    Advance(30); P.Record(id, 90, 60, true, ladder(90, 0))       -- same scan, merged
    Advance(4 * 3600); P.Record(id, 95, 75, true, ladder(95, 15))  -- relisted
    Advance(4 * 3600); P.Record(id, 1, 5, false)                  -- seen by a search: low only
    Advance(3600); P.Record(id, 120, 50, true, ladder(120, 0))    -- 25 gone
    local e = P.Entry(id)
    Assert(#Store.Samples(e.o) == 4, "4 scans today, got " .. #Store.Samples(e.o))
    NextDay(2)
    P.Record(id, 110, 45, true, ladder(110, 0))                   -- 5 gone overnight
    local d = Store.Days(e)
    Assert(#d == 2, "yesterday closed + today open")
    local y = d[1]
    local D = Store.D
    Assert(y[D.low] == 1 and y[D.high] == 120, "low (search included) and high")
    Assert(y[D.usual] == 97.5 or y[D.usual] == 98, "usual = median of 100, 90, 95, 120: " .. tostring(y[D.usual]))
    Assert(y[D.qty] == 65 or y[D.qty] == 64, "median quantity: " .. tostring(y[D.qty]))
    Assert(y[D.sold] == 35 and y[D.scans] == 4, "sold 10 + 25, 4 scans: " .. tostring(y[D.sold]))
    Assert(y[D.depth] and y[D.depth] >= 10, "depth: units within 10 % of the lowest")
    Assert(Store.DayRecord(e)[D.sold] == nil, "today: one scan, sold unknown (not 0)")
    Assert(e.lq == 50, "yesterday's last quantity carried")
end)

Check("price history: Sold/day for an item in no list, from daily records", function()
    local id = 904
    Assert(not P.IsTracked(id), "not tracked")
    for day = 1, 3 do
        NextDay(6)
        P.Record(id, 200, 40, true)
        Advance(6 * 3600); P.Record(id, 210, 30, true)
        Advance(6 * 3600); P.Record(id, 205, 25, true)
        Advance(6 * 3600); P.Record(id, 200, 40, true)
    end
    NextDay(6); P.Record(id, 200, 40, true)
    local st = P.Stats(id)
    Assert(st.sales and st.sales >= 15 and st.sales <= 15.5, "about 15 sold per day, got " .. tostring(st.sales))
    Assert(st.med == 200 or st.med == 202.5 or st.med == 205, "usual price from daily records: " .. tostring(st.med))
    Assert(P.Market(id) and P.Market(id) >= 200 and P.Market(id) <= 205, "market value")
    local pts = ns.History.Series(id, 7 * DAY)
    Assert(#pts >= 4, "history window has daily points")
    ns.History.Show(id)
end)

Check("price history: sizes stay bounded (scans, days, weeks)", function()
    local id = 905
    ns.Lists.IsWatched = (function(f) return function(x) return x == id or f(x) end end)(ns.Lists.IsWatched)
    Assert(P.IsTracked(id), "tracked through its list")
    local untracked = 906
    for _ = 1, 420 do
        NextDay(0)
        for k = 1, 3 do
            Advance(3 * 3600)
            P.Record(id, 100 + k, 50 - k, true, { [100 + k] = 50 - k })
            P.Record(untracked, 100 + k, 50 - k, true)
        end
    end
    local e, u = P.Entry(id), P.Entry(untracked)
    local pts = Store.Points(e)
    Assert(#pts <= 7 * 3 + 1 and #pts >= 20, "per-scan points: 7 days, got " .. #pts)
    Assert(#Store.Records(e.d, nil, Store.DAYS) <= Store.KEEP_DAYS_TRACKED + 7, "tracked: about 6 months of days, got " .. #Store.Records(e.d, nil, Store.DAYS))
    Assert(#Store.Records(u.d, nil, Store.DAYS) <= Store.KEEP_DAYS + 7, "untracked: about 30 days, got " .. #Store.Records(u.d, nil, Store.DAYS))
    Assert(not u.s, "untracked: no per-scan points")
    local old = Store.Records(e.d, nil, Store.DAYS)[1]
    Assert(old[Store.D.usual] and old[Store.D.qty] and old[Store.D.sold], "an old tracked day keeps usual, qty and sold")
    Assert(not old[Store.D.high] and not old[Store.D.scans] and not old[Store.D.mkt], "and drops the rest")
    local wk = Store.Records(u.w, nil, Store.WEEKS)
    -- one year back from today: about 48 weeks before the 30 daily days
    Assert(#wk >= 46 and #wk <= Store.KEEP_WEEKS, "weekly records: up to one year, got " .. #wk)
    local w = wk[#wk]
    Assert(w[Store.W.sold] and w[Store.W.soldDays] == 7, "a week sums the sold of its 7 days")
    Assert(w[Store.W.usual] == 102, "weekly usual = median of daily usual")
    print(("      sizes: tracked d %d B, s %d B; untracked d %d B, w %d B"):format(#e.d, #(e.s or ""), #u.d, #(u.w or "")))
    Assert(#e.d < 190 * 30 and #u.d < 40 * 30 and #(u.w or "") < 53 * 40, "packed text stays small")
    local pts1y = ns.History.Series(untracked, 365 * DAY)
    Assert(#pts1y >= 70, "one year view: weekly then daily points, got " .. #pts1y)
    for i = 2, #pts1y do Assert(pts1y[i].t > pts1y[i - 1].t, "points in time order") end
end)

Check("price history: a full scan that misses an item records it as sold out", function()
    local acc = {}
    for i = 1, 300 do acc[950000 + i] = { low = 10, qty = 5 } end
    for id, a in pairs(acc) do P.Record(id, a.low, a.qty, true) end
    local gone = 950001
    acc[gone] = nil
    Advance(1800)
    P._RecordUnseen(acc)
    local e = P.Entry(gone)
    Assert(e.cur == nil and e.qty == 0, "no listing any more")
    local list = Store.Samples(e.o)
    Assert(list[#list][3] == 0, "a qty 0 sample")
    local tiny = { [950002] = acc[950002] }
    Advance(1800)
    Assert(P._RecordUnseen(tiny) == 0, "an incomplete scan marks nothing")
end)

Check("price history: every profession item is tracked, other items are not", function()
    local any
    for _, t in pairs(ns.Data.allRecipes) do
        if t[7] and t[7] > 0 and #t >= 9 then any = t; break end
    end
    Assert(any, "a recipe with a recipe item and materials")
    Assert(P.IsTracked(any[1]) and P.TrackReason(any[1]) == "profession", "crafted product")
    Assert(P.IsTracked(any[7]), "recipe item")
    Assert(P.IsTracked(any[9]), "material")
    Assert(not P.IsTracked(990001) and P.TrackReason(990001) == nil, "an unrelated item")
    local mat = any[9]
    P.Record(mat, 300, 12, true, { [300] = 12 })
    Advance(1800); P.Record(mat, 310, 8, true, { [310] = 8 })
    Assert(#Store.Points(P.Entry(mat), time() - 3600) == 2, "per-scan points for a material")
    local n = 0
    for _ in pairs(ns.Data.allRecipes) do n = n + 1 end
    Assert(n > 1000, "recipe data loaded")
end)

Check("price history: data saved under an empty realm merges", function()
    local now = time()
    local today = math.floor(now / DAY)
    local a = { cur = 10, qty = 1, t = now - 50, d = Store.Pack({ { today - 2, 10 }, { today - 1, 11, nil, nil, nil, nil, 3 } }, Store.DAYS) }
    local b = { cur = 12, qty = 2, t = now, d = Store.Pack({ { today - 3, 9 }, { today - 1, 13, nil, nil, nil, nil, 5 } }, Store.DAYS),
        o = { today, Store.PackOne({ 60, 12, 2 }, nil, Store.SAMPLES) } }
    Store.MergeEntry(a, b, false, today)
    local d = Store.Days(a)
    Assert(#d == 4 and d[1][1] == today - 3, "days from both, in order")
    Assert(d[3][Store.D.low] == 13, "same day: the record with more scans wins")
    Assert(a.cur == 12 and a.o, "newest current price and open day")
end)

Check("Scan always asks for a full scan, and takes a late answer", function()
    local P = ns.Prices
    local saved = C_AuctionHouse
    local calls = { replicate = 0, browse = 0 }
    C_AuctionHouse = {
        SendBrowseQuery = function() calls.browse = calls.browse + 1 end,
        ReplicateItems = function() calls.replicate = calls.replicate + 1 end,
        GetNumReplicateItems = function() return 1 end,
        GetReplicateItemInfo = function()
            return "Item 778001", nil, 5, nil, nil, nil, nil, nil, nil, 5000, nil, nil, nil, nil, nil, nil, 778001
        end,
    }
    local st = ns.db.scan[ns.Realm()] or {}
    ns.db.scan[ns.Realm()] = st
    st.lastFull = nil
    P.Scan()
    Assert(calls.replicate == 1 and calls.browse == 0, "Scan sent a full scan request, nothing else")
    RunTimers(301) -- the server never answers: the addon stops waiting after 5 min
    Assert(not P.Scanning(), "stopped waiting after 5 min")
    Assert(calls.browse == 0, "no profession scan as a fallback")
    Fire("REPLICATE_ITEM_LIST_UPDATE") -- the answer comes late
    RunTimers(3)
    local e = P.Entry(778001)
    Assert(e and e.cur == 1000, "late answer recorded (1000 per unit)")
    Assert(st.lastFull, "late answer counts as a full scan")
    C_AuctionHouse = saved
end)

Check("full scan waits for item data, logs its size and flags a partial answer", function()
    local P = ns.Prices
    local saved, savedItem = C_AuctionHouse, C_Item.DoesItemExistByID
    local st = ns.db.scan[ns.Realm()] or {}
    ns.db.scan[ns.Realm()] = st
    -- 3 listings: one ready, one whose item the client loads 1 s later, one ghost (item gone).
    local loaded = false
    local rows = {
        [0] = { "Item 779001", 20, 400, 779001, true },
        [1] = { "Item 779002", 5, 1000, 779002, false },
        [2] = { nil, 1, 100, 779999, true },
    }
    C_Item.DoesItemExistByID = function(id) return id ~= 779999 end
    C_AuctionHouse = {
        SendBrowseQuery = function() end,
        ReplicateItems = function() end,
        GetNumReplicateItems = function() return 3 end,
        GetReplicateItemInfo = function(k)
            local r = rows[k]
            local ready = r[5] or loaded
            return r[1], nil, ready and r[2] or nil, nil, nil, nil, nil, nil, nil, ready and r[3] or nil,
                nil, nil, nil, nil, nil, nil, r[4], ready
        end,
    }
    st.lastFull, st.log = nil, nil
    P.Scan()
    Fire("REPLICATE_ITEM_LIST_UPDATE")
    C_Timer.After(3, function() loaded = true end)
    RunTimers(10)
    Assert(not P.Scanning(), "scan finished")
    local e = P.Entry(779002)
    Assert(e and e.cur == 200 and e.qty == 5, "listing read once its item loaded (5 at 200)")
    local log = st.log[#st.log]
    Assert(log.auctions == 3 and log.read == 2 and log.ghosts == 1 and log.missing == 0, "scan size logged")
    Assert(not log.partial, "first scans are not judged")
    -- Usual size ~100 auctions: an answer of 3 is flagged partial and does not mark the rest as sold out.
    st.log = { { auctions = 100, read = 100 }, { auctions = 110, read = 110 }, { auctions = 90, read = 90 } }
    local onFull, marketCalls = ns.Market.OnFullScan, 0
    ns.Market.OnFullScan = function() marketCalls = marketCalls + 1 end
    Advance(16 * 60)
    P.Scan()
    Fire("REPLICATE_ITEM_LIST_UPDATE")
    RunTimers(10)
    ns.Market.OnFullScan = onFull
    Assert(st.log[#st.log].partial, "partial answer flagged")
    Assert(marketCalls == 0, "a partial scan does not feed the Market tab's sales")
    C_AuctionHouse, C_Item.DoesItemExistByID = saved, savedItem
end)

Check("no Blizzard table is touched (it taints the Esc menu, popups and bank purchases)", function()
    for line in toc:gmatch("[^\r\n]+") do
        local f = line:match("^%s*([^#%s][^%s]*%.lua)%s*$")
        if f and not f:find("^libs") then
            local src = assert(io.open((f:gsub("\\", "/")))):read("*a"):gsub("%-%-[^\n]*", "")
            for _, pat in ipairs({ "UISpecialFrames", "StaticPopupDialogs", "StaticPopup_Show", "\nGameTooltip%s*=" }) do
                Assert(not src:find(pat), f .. " uses " .. pat)
            end
        end
    end
    -- Esc closes the addon's windows by itself, and the dialog runs its callback.
    local T = ns.Theme
    local f = CreateFrame("Frame")
    T.CloseOnEscape(f)
    f:Show()
    f._scripts.OnKeyDown(f, "ESCAPE")
    Assert(not f:IsShown(), "Esc closes the window")
    local got
    local d = T.Dialog({ text = "Name?", input = true, onAccept = function(text) got = text end })
    d.eb.GetText = function() return "My list" end
    d.ok._scripts.OnClick(d.ok)
    Assert(got == "My list", "dialog returns the text typed")
end)

Check("farm view: what my professions collect, trends, gold per hour", function()
    local F, P, S = ns.Farm, ns.Prices, ns.Store
    local inst, stats, ahv, days = C_Item.GetItemInfoInstant, P.Stats, P.AHValue, S.Days
    local chars, loot, zt, prices = ns.db.chars, ns.db.loot, ns.db.zt, ns.db.prices
    local realm = ns.Realm()
    -- 784001 leather (skinning), 784002 herb (herbalism), 784003 cloth (anyone).
    -- 784004 a crafted metal part (Golden Rod), 784005 an enchanting mat: never "farm".
    local types = { [784001] = { 7, 6 }, [784002] = { 7, 9 }, [784003] = { 7, 5 }, [784004] = { 7, 7 }, [784005] = { 7, 12 } }
    local recipes = ns.db.recipes
    ns.db.recipes = { Blacksmithing = { ["Golden Rod"] = { p = 784004, r = {} } } }
    F.ResetCrafted()
    C_Item.GetItemInfoInstant = function(id) local t = types[id] or { 15, 0 }; return id, "", "", "", "icon", t[1], t[2] end
    ns.db.chars = { ["Player-1"] = { name = "Skinner", profs = { { name = "Skinning", line = 393 } } } }
    ns.db.prices = { [realm] = { [784001] = { cur = 2000, qty = 300 }, [784002] = { cur = 1500, qty = 900 }, [784003] = { cur = 50, qty = 5000 },
        [784004] = { cur = 1500, qty = 50 }, [784005] = { cur = 4000, qty = 50 } } }
    P.Stats = function(id) return ({ [784001] = { sales = 40, med = 2200 }, [784002] = { sales = 30, med = 1500 }, [784003] = { sales = 200, med = 50 },
        [784004] = { sales = 50, med = 1500 }, [784005] = { sales = 50, med = 4000 } })[id] end
    P.AHValue = function(id) return ns.db.prices[realm][id].cur end
    local today = math.floor(time() / 86400)
    S.Days = function(e)
        local out = {}
        for d = today - 20, today do
            out[#out + 1] = { d, nil, nil, 1900, (d == today - 7) and (e.qty + 100) or e.qty }
        end
        return out
    end
    ns.db.loot = { { t = time(), id = 784001, n = 30, z = 1450, s = "l" } }
    ns.db.zt = { ["Player-1"] = { [1450] = 3600 } }
    Assert(F.Abilities().skinning and not F.Abilities().herbalism, "skinning yes, herbalism no")
    local list = F.List(true)
    local ids = {}
    for _, r in ipairs(list) do ids[r.id] = r end
    Assert(ids[784001] and ids[784003] and not ids[784002], "leather and cloth, no herb without Herbalism")
    Assert(ids[784001].hot, "leather: price up, sells, stock down -> farm now")
    Assert(list[1].id == 784001, "farm now first")
    Assert(math.abs(ids[784001].gph - 30 * 2000 * 0.95) < 1, "30 skins in 1 h at 20s")
    Assert(#F.List(false) == 3, "everything when not limited to my professions, but no crafted part and no enchanting mat")
    Assert(F.WowheadURL(8170):find("forever/item=8170", 1, true), "Wowhead link")
    C_Item.GetItemInfoInstant, P.Stats, P.AHValue, S.Days = inst, stats, ahv, days
    ns.db.chars, ns.db.loot, ns.db.zt, ns.db.prices, ns.db.recipes = chars, loot, zt, prices, recipes
    F.ResetCrafted()
end)

Check("queue profitable: demand decides, not the margin alone", function()
    local Q, P = ns.Queue, ns.Prices
    local rules = ns.Craft.Rules()
    local stats = P.Stats
    local function With(sales, n) P.Stats = function() return { sales = sales, n = n or 7 } end end
    local rec = { pid = 780001, name = "Item 780001", made = 1 }
    -- Big margin, nobody buys it: skipped.
    With(0, 7)
    Assert(Q.DemandVerdict(rec, { channel = "ah", profit = 50000, listed = 10 }, rules) == "nodemand", "0 sold/day: no")
    -- No data at all and never posted: one test craft.
    P.Stats = function() return nil end
    Assert(Q.DemandVerdict(rec, { channel = "ah", profit = 50000, listed = 10 }, rules) == "test", "unknown demand: test")
    -- 2 sold/day but 100 days of stock listed: flooded.
    With(2)
    Assert(Q.DemandVerdict(rec, { channel = "ah", profit = 5000, listed = 200 }, rules) == "flooded", "100 days of stock")
    -- Small margin that sells a lot beats a big margin that sells little.
    With(200)
    local _, a = Q.DemandVerdict(rec, { channel = "ah", profit = 2000, listed = 300 }, rules)
    With(1.5)
    local _, b = Q.DemandVerdict(rec, { channel = "ah", profit = 10000, listed = 3 }, rules)
    Assert(a > b, ("20s x 200/day (%d) ranks above 1g x 1.5/day (%d)"):format(a, b))
    -- Your own sales come first.
    P.Stats = function() return nil end
    Assert(Q.DemandVerdict(rec, { channel = "ah", profit = 2000, listed = 5, sold7 = 14 }, rules) == "queue", "own sales: queue")
    -- Gear: the market's "sold" counts expired auctions too; without your own sales, only a test craft.
    local gi = ns.GetItemInfo
    ns.GetItemInfo = function(id) if id == 780002 then return "Gloves", nil, 2, 50, 40, "Armor", "Leather", 1, "INVTYPE_HAND" end return gi(id) end
    With(40)
    Assert(Q.DemandVerdict({ pid = 780002, name = "Gloves", made = 1 }, { channel = "ah", profit = 3000, listed = 100 }, rules) == "test",
        "gear with market sales only: a test craft")
    ns.GetItemInfo = gi
    -- Vendor crafts are not gated by AH demand.
    Assert(Q.DemandVerdict(rec, { channel = "vendor", profit = 300 }, rules) == "queue", "vendor craft")
    P.Stats = stats
end)

Check("repost advice: one line in the tooltip, and in Auctionator's post confirmation", function()
    local TR = ns.Track
    local line = TR.AdviceText({ streak = 1, lost = 300, vendor = 2500, edge = 200 })
    Assert(type(line) == "string" and not line:find("\n"), "one line: " .. tostring(line))
    Assert(TR.AdviceText({ streak = 1, lost = 0 }) == nil, "a single expiry says nothing")
    Assert(TR.StuckInBags == nil, "no more chat line when the AH opens")
    -- Auctionator's sale frame: its confirmation now carries the advice for an item that must wait.
    local orig = TR.PostAdvice
    TR.PostAdvice = function() return { streak = 2, lost = 0, pauseUntil = time() + 2 * 86400 } end
    local sale = { itemInfo = { itemLink = "|cffffffff|Hitem:2318::|h[Light Leather]|h|r", itemID = 2318 } }
    sale.GetConfirmationMessage = function() return nil end
    _G.AuctionHouseFrame = { AuctionatorSellingFrame = { SaleItemFrame = sale } }
    TR._HookAuctionator()
    local msg = sale:GetConfirmationMessage()
    Assert(msg and msg:find("2", 1, true), "confirmation explains the wait: " .. tostring(msg))
    Assert(select(2, msg:gsub("\n", "")) <= 1, "two lines at most (Auctionator's dialog does not grow)")
    TR.PostAdvice = function() return nil end
    Assert(sale:GetConfirmationMessage() == nil, "no advice: no confirmation")
    TR.PostAdvice = orig
    _G.AuctionHouseFrame = nil
end)

Check("Today: profitable crafts that sell, by profession, with how many you can make", function()
    local TD, Q, CR, P = ns.Today, ns.Queue, ns.Craft, ns.Prices
    Assert(TD and ns.Routine == TD, "Today replaces Routine (old name kept for the mailbox)")
    local me = UnitGUID("player")
    local recipes, profChars, inv = ns.db.recipes, ns.db.profChars, ns.db.inv
    local rOf, eval, verdict, vend = Q.RecipesOf, CR.GetEval, Q.DemandVerdict, P.IsVendorItem
    -- "Stew" is known by me only; the alt has Cooking but not this recipe.
    ns.db.recipes = { Cooking = { Stew = { k = { [me] = true } }, Pie = {}, Soup = {} } }
    ns.db.profChars = { Cooking = { [me] = true, ["Player-alt"] = true } }
    local chars = ns.db.chars
    ns.db.chars = setmetatable({ ["Player-alt"] = { name = "Alt" } }, { __index = chars })
    ns.db.inv = { [me] = { bags = { [791100] = 7 }, bank = {} } }
    -- a: profitable and sells; b: profitable, nobody buys it; c: loses money.
    local recs = {
        { name = "Stew", pid = 791001, reagents = { { id = 791100, n = 2 }, { id = 791101, n = 1 } } },
        { name = "Pie", pid = 791002, reagents = {} },
        { name = "Soup", pid = 791003, reagents = {} },
    }
    local evs = { [791001] = { profit = 500, margin = 0.5, channel = "ah" }, [791002] = { profit = 900, margin = 0.6, channel = "ah" },
        [791003] = { profit = -100, margin = -0.1, channel = "ah" } }
    Q.RecipesOf = function() return recs end
    CR.GetEval = function(rec) return evs[rec.pid] end
    Q.DemandVerdict = function(rec) if rec.pid == 791002 then return "nodemand", 0 end return "queue", 1500, 12 end
    P.IsVendorItem = function(id) return id == 791101 end
    local groups = TD.Profitable()
    Q.RecipesOf, CR.GetEval, Q.DemandVerdict, P.IsVendorItem = rOf, eval, verdict, vend
    ns.db.recipes, ns.db.profChars, ns.db.inv = recipes, profChars, inv
    ns.db.chars = chars
    Assert(#groups == 1 and groups[1].prof == "Cooking", "one profession")
    Assert(#groups[1].who == 1 and groups[1].who[1] == me, "only the character who knows the recipe, not every cook")
    local rows = groups[1].rows
    Assert(#rows == 1 and rows[1].rec.pid == 791001, "only the profitable craft that sells")
    Assert(rows[1].can == 3, "7 of the 2-per-craft material, the vendor one doesn't limit: 3 crafts, got " .. tostring(rows[1].can))
    -- A setting changes: the list is evaluated again (not kept until the next scan).
    local calls = 0
    CR.GetEval = function(rec) calls = calls + 1; return evs[rec.pid] end
    Q.RecipesOf = function() return recs end
    Q.DemandVerdict = function(rec) if rec.pid == 791002 then return "nodemand", 0 end return "queue", 1500, 12 end
    ns.db.recipes, ns.db.profChars = { Cooking = { a = {} } }, { Cooking = { [me] = true } }
    TD.ResetProfitable()
    TD.Profitable()
    TD.Profitable() -- cached: no new evaluation
    ns.Fire("SETTINGS_CHANGED")
    TD.Profitable()
    Q.RecipesOf, CR.GetEval, Q.DemandVerdict = rOf, eval, verdict
    ns.db.recipes, ns.db.profChars = recipes, profChars
    Assert(calls == 6, "evaluated again after a settings change (3 + 3), got " .. calls)
    TD.Show()
    Assert(rawget(_G, "ImpotPointGouvToday"):IsShown(), "window opens")
    rawget(_G, "ImpotPointGouvToday"):Hide()
end)

Check("no file replaces a Blizzard global table (it would taint the game's own UI)", function()
    for line in toc:gmatch("[^\r\n]+") do
        local f = line:match("^%s*([^#%s][^%s]*%.lua)%s*$")
        if f and not f:find("^libs") then
            local src = assert(io.open((f:gsub("\\", "/")))):read("*a")
            for _, g in ipairs({ "StaticPopupDialogs", "UISpecialFrames", "SlashCmdList", "GameTooltip" }) do
                Assert(not src:find("\n" .. g .. "%s*=[^=]"), f .. " assigns " .. g)
            end
        end
    end
end)

Check("Master Chef rank adds cooking results on average", function()
    local cook
    for _, t in pairs(ns.Data.allRecipes) do if t[2] == 6 and t[1] and t[1] ~= 0 then cook = t[1]; break end end
    Assert(cook, "a cooking product in the data")
    local base = ns.Lists.YieldOf(cook)
    ns.db.settings.masterChef = 5
    Assert(math.abs(ns.Lists.YieldOf(cook) - base * 1.5) < 1e-6, "rank 5: x1.5")
    Assert(ns.YieldBonus(2840) == 1, "not a cooking product: unchanged")
    ns.db.settings.masterChef = nil
    Assert(ns.Lists.YieldOf(cook) == base, "rank 0: unchanged")
end)

Check("mail: items attached to the game's send form move into the basket", function()
    local M = ns.Mail
    bags[0] = { [1] = { itemID = 781001, stackCount = 7 } }
    C_Container.PickupContainerItem(0, 1)
    ClickSendMailItemButton(1)
    Assert(attachments[1], "attached through the game's form")
    for k in pairs(M._basket) do M._basket[k] = nil end
    Assert(M.AdoptAttachments() == 1, "one attachment adopted")
    Assert(M._basket[781001] == 7, "in the basket with its count")
    Assert(next(attachments) == nil and bags[0][1] and bags[0][1].itemID == 781001, "form cleared, item back in the bag")
    M._basket[781001] = nil
    bags[0] = {}
end)

Check("mail rules: what goes where, keep, first match, never to yourself", function()
    local MR = ns.MailRules
    local inst = C_Item.GetItemInfoInstant
    -- 782001 leather, 782002 food, 782003 leather too.
    local types = { [782001] = { 7, 6 }, [782002] = { 0, 5 }, [782003] = { 7, 6 } }
    C_Item.GetItemInfoInstant = function(id) local t = types[id] or { 15, 0 }; return id, "", "", "", "icon", t[1], t[2] end
    ns.db.mailRules = {}
    MR.Add({ kind = "item", id = 782003 }, "Player-bank", 10)          -- this leather: keep 10
    MR.Add({ kind = "type", class = 7, sub = 6 }, "Player-bank", 0)    -- all leather to the bank
    MR.Add({ kind = "type", class = 0, sub = 5 }, "Player-cook", 0)    -- food to the cook
    local plan, why = MR.Plan({ [782001] = 40, [782002] = 12, [782003] = 25, [782009] = 5 }, "Player-alt")
    Assert(plan["Player-bank"][782001] == 40, "all leather to the bank")
    Assert(plan["Player-bank"][782003] == 15 and why[782003] == 1, "first rule wins: keeps 10")
    Assert(plan["Player-cook"][782002] == 12, "food to the cook")
    Assert(not (plan["Player-bank"][782009] or plan["Player-cook"][782009]), "unmatched item stays")
    local mine = MR.Plan({ [782001] = 40 }, "Player-bank")
    Assert(next(mine) == nil, "the bank never mails itself")
    ns.db.mailRules[2].off = true
    Assert(not (MR.Plan({ [782001] = 40 }, "Player-alt")["Player-bank"]), "a rule turned off does nothing")
    MR.Move(3, -1)
    Assert(ns.db.mailRules[2].what.kind == "type" and ns.db.mailRules[2].what.class == 0, "rules reorder")
    MR.Remove(1)
    Assert(#ns.db.mailRules == 2, "rule removed")
    -- The Send tab: "By rules" fills the basket for the bank, and the editor opens.
    bags[0] = { [1] = { itemID = 782001, stackCount = 20 } }
    ns.db.mailRules = {}
    MR.Add({ kind = "type", class = 7, sub = 6 }, "Player-bank", 0)
    ns.db.chars["Player-bank"] = ns.db.chars["Player-bank"] or { name = "Bankchar" }
    Fire("MAIL_SHOW"); ns.Mail.ShowOverlay(); ns.Mail.SetTab("send")
    ns.Mail.FillByRules()
    Assert(ns.Mail._basket[782001] == 20, "basket filled by the rules")
    ns.Mail.ShowRules()
    ns.Mail._DrawRules()
    for k in pairs(ns.Mail._basket) do ns.Mail._basket[k] = nil end
    ns.db.chars["Player-bank"] = nil
    bags[0] = {}
    Fire("MAIL_CLOSED")
    ns.db.mailRules = nil
    C_Item.GetItemInfoInstant = inst
end)

Check("item origins: sales split into farmed, trading and crafted", function()
    local O = ns.Origins
    local loot, tx = ns.db.loot, ns.db.tx
    local t = time() - 1000
    ns.db.loot = {
        { t = t, i = "Rugged Leather", id = 8170, n = 10, s = "l" },          -- farmed 10
        { t = t + 5, i = "Item 783002", id = 783002, n = 2, s = "c" },         -- crafted 2
        { t = t + 6, i = "Rugged Leather", id = 8170, n = 4, s = "p" },       -- mail pickup: ignored
    }
    ns.db.tx = {
        { t = t + 1, k = "ah_buy", i = "Rugged Leather", q = 5, a = -500 },   -- bought 5 at 100
        { t = t + 10, k = "ah_sale", i = "Rugged Leather", q = 12, a = 2400 }, -- 10 farmed + 2 bought, 200 each
        { t = t + 11, k = "ah_sale", i = "Item 783002", q = 1, a = 900 },
        { t = t + 12, k = "ah_sale", i = "Old Thing", q = 3, a = 300 },         -- owned before tracking
    }
    local s = O.SplitRaw(0)
    Assert(math.abs(s.farmed - (2000 + 300)) < 1e-6, "10 farmed units + old stock: " .. s.farmed)
    Assert(math.abs(s.bought - 400) < 1e-6 and s.boughtCost == 200, "2 bought units sold 400, paid 200")
    Assert(math.abs(s.trading - 200) < 1e-6, "trading profit 200")
    Assert(math.abs(s.crafted - 900) < 1e-6, "crafted 900")
    Assert(s.n == 3, "three sales")
    local held = O.Held()
    Assert(held["Rugged Leather"].bought == 3 and held["Rugged Leather"].paid == 300, "3 bought units still held")
    ns.db.loot, ns.db.tx = loot, tx
end)

Check("vendor flip: a few copper under the vendor price is not a flip", function()
    local P, M = ns.Prices, ns.Market
    local vs = P.VendorSell
    P.VendorSell = function(id) return ({ [781001] = 2609, [781002] = 10000 })[id] end
    M.ScanFlips({
        [781001] = { low = 2602, b = { [2602] = 234 } },          -- 7 c under a 26 s vendor price
        [781002] = { low = 7000, b = { [7000] = 30, [9900] = 5 } }, -- 30 % under: 30 units, 9 g in all
    })
    local got = {}
    for _, f in ipairs(M.Flips()) do got[f.id] = f end
    P.VendorSell = vs
    Assert(not got[781001], "7 c on 26 s is not a flip")
    Assert(got[781002] and got[781002].units == 30 and got[781002].gain == 90000, "30 units at 70 s for a 1 g vendor price")
    -- A list saved by an older scan (1 c rule) is filtered too.
    local db = ns.db.market and ns.db.market[ns.Realm()]
    if db and db.flips then
        db.flips.list[781003] = { u = 234, c = 234 * 2602, g = 234 * 7, v = 2609, l = 2602 }
        for _, f in ipairs(M.Flips()) do Assert(f.id ~= 781003, "old 7 c flip still shown") end
    end
end)
Check("several AH sale mails paid in one gold change are each recorded as a sale", function()
    local L = ns.Ledger
    L.OnMoney()
    local n0 = #ns.db.tx
    L.Expect({ amount = 505542, k = "ah_sale", ttl = 20, info = { i = "Cured Rugged Hide", q = 2 } })
    L.Expect({ amount = 74266, k = "ah_sale", ttl = 20, info = { i = "Black Dragonscale", q = 5 } })
    money = money + 505542 + 74266
    L.OnMoney()
    local a, b = ns.db.tx[n0 + 1], ns.db.tx[n0 + 2]
    Assert(a and b and a.k == "ah_sale" and b.k == "ah_sale", "two sales, got " .. tostring(a and a.k) .. " / " .. tostring(b and b.k))
    Assert(a.i == "Cured Rugged Hide" and a.a == 505542 and b.i == "Black Dragonscale", "each with its item and amount")
end)

Check("vendor list: an item unchecked once is never proposed again", function()
    local TD = ns.Today
    bags[0] = { { itemID = 782001, stackCount = 19 }, { itemID = 782002, stackCount = 1 } }
    ns.db.flipBought = { [782001] = 19, [782002] = 1 }
    local use = C_Container.UseContainerItem
    C_Container.UseContainerItem = function(bag, slot) bags[bag][slot] = nil end -- sold
    Fire("MERCHANT_SHOW"); RunTimers(1)
    TD.SellToVendor()
    local win = rawget(_G, "ImpotPointGouvPreview")
    Assert(win and win:IsShown() and #win.data == 2, "vendor list shows both items")
    for _, r in ipairs(win.data) do if r.id == 782001 then r.checked = false end end
    win.ok._scripts.OnClick(win.ok)
    RunTimers(3)
    Assert(TD.VendorKept()[782001] and not TD.VendorKept()[782002], "the unchecked item is kept")
    bags[0] = { { itemID = 782001, stackCount = 19 } }
    TD.SellToVendor()
    Assert(not win:IsShown(), "nothing left to propose")
    Fire("MERCHANT_CLOSED")
    ns.db.flipBought, ns.db.settings.vendorKeep = nil, nil
    C_Container.UseContainerItem = use
    bags[0] = {}
end)
Check("item search: accents ignored, best match first, only priced items, UI opens", function()
    local SR, realm = ns.Search, ns.Realm()
    local items, prices = ns.db.items, ns.db.prices
    ns.db.items = { [790001] = "Thick Leather Ammo Pouch", [790002] = "Thick Leather", [790003] = "Heavy Thick Leather",
        [790004] = "Écaille de tortue", [790005] = "Thick Leather Gloves" }
    ns.db.prices = { [realm] = { [790001] = { cur = 1 }, [790002] = { cur = 1 }, [790003] = { cur = 1 }, [790004] = { cur = 1 } } }
    local hits = SR.Find("thick leather")
    Assert(#hits == 3, "3 priced matches, got " .. #hits)
    Assert(hits[1].id == 790002 and hits[2].id == 790001 and hits[3].id == 790003, "exact, then prefix, then word")
    Assert(SR.Find("ECAILLE")[1].id == 790004 and SR.Find("écaille")[1].id == 790004, "accents and case ignored")
    Assert(#SR.Find("  ") == 0 and #SR.Find("gloves") == 0, "blank text, unpriced item: nothing")
    SR.Open(nil, "thick")
    Assert(_G.ImpotPointGouvSearch and _G.ImpotPointGouvSearch:IsShown(), "search window open")
    _G.ImpotPointGouvSearch:Hide()
    ns.db.items, ns.db.prices = items, prices
end)

Check("lists: favorite recipes only, search box replaces the list", function()
    local LS, LU = ns.Lists, ns.ListsUI
    ns.UI.Toggle("lists")
    LU.select = "all_cook"
    local cook = LS.Get("all_cook")
    Assert(cook and cook.favorable and #cook.recipes > 1, "cooking list with recipes")
    Assert(LS.FavoriteView(cook) == nil, "no favorite: whole list")
    local a, b = cook.recipes[1], cook.recipes[2]
    LS.SetFavorite(a.id, true)
    local v = LS.FavoriteView(cook)
    Assert(v and #v.recipes == 1 and v.recipes[1] == a, "only the favorite recipe")
    for _, e in ipairs(v.entries) do Assert(e.kind ~= "product" or e.id == a.id, "another product shown") end
    ns.UI.Refresh()
    local page = LU._page
    Assert(page.list.favorites == 1, "Cooking shows the favorites view")
    page.favOnly = false; ns.UI.Refresh()
    Assert(page.list == cook, "every recipe when the pill is off")
    page.favOnly = true
    LS.SetFavorite(a.id, false)
    Assert(not LS.IsFavorite(a.id), "removed")
    -- Search: matches in the lists, then priced items.
    local name = ns.Prices.HasName(b.id)
    if name then
        page.query = name; ns.UI.Refresh()
        Assert(page.list.search and #page.list.entries >= 1, "search finds the recipe's product")
        page.query = nil; ns.UI.Refresh()
    end
end)
Check("looted coins after a mailbox whose close event never came are loot, not mail", function()
    local L = ns.Ledger
    L.OnMoney()
    local n0 = #ns.db.tx
    Fire("MAIL_SHOW")                                  -- no MAIL_CLOSED afterwards
    Fire("PLAYER_INTERACTION_MANAGER_FRAME_HIDE", 17)
    RunTimers(3)
    Fire("LOOT_OPENED")
    money = money + 412; L.OnMoney()
    Fire("LOOT_CLOSED"); RunTimers(3)
    local a = ns.db.tx[n0 + 1]
    Assert(a and a.k == "loot" and a.a == 412, "coins filed as " .. tostring(a and a.k))
    -- Still stuck in a mail context: the coin message fixes it.
    Fire("MAIL_SHOW")
    money = money + 300; L.OnMoney()
    Fire("CHAT_MSG_MONEY", "You loot 3 Silver")
    local b = ns.db.tx[n0 + 2]
    Assert(b and b.k == "loot", "coin message did not retag the guessed mail: " .. tostring(b and b.k))
    Fire("MAIL_CLOSED"); RunTimers(3)
end)
Check("mail Send tab: gold on each character, richest first, click sets the recipient", function()
    local chars = ns.db.chars
    local me = ns.Ledger.CharKey()
    ns.db.chars = { [me] = chars[me] or { name = "Me" }, ["Player-9"] = { name = "Rich", money = 5000000, lastSeen = time() - 7200 },
        ["Player-8"] = { name = "Poor", money = 300 } }
    ns.db.settings.mailOverlay = true
    Fire("MAIL_SHOW"); RunTimers(1)
    ns.Mail.ShowOverlay(); ns.Mail.SetTab("send"); ns.Mail.DrawSend(); RunTimers(1)
    local p = rawget(_G.ImpotPointGouvMailFrame, "send")
    local rows = ns.Mail.GoldRows()
    Assert(#rows == 3 and rows[1].name == "Rich" and rows[#rows].money <= rows[#rows - 1].money, "sorted by gold")
    Assert(p.goldRows[1]:IsShown() and p.goldRows[1].name_ == "Rich", "richest on the first row")
    local sent
    rawset(p.to, "SetText", function(_, t) sent = t end)
    p.goldRows[1]:GetScript("OnClick")(p.goldRows[1])
    rawset(p.to, "SetText", nil)
    Assert(sent == "Rich", "click sets the recipient")
    Fire("MAIL_CLOSED")
    ns.db.chars = chars
end)

Check("AH sale mails added up out of order are still each a sale", function()
    local L = ns.Ledger
    L.OnMoney()
    local n0 = #ns.db.tx
    L.Expect({ amount = 30000, k = "ah_sale", ttl = 20, info = { i = "Rugged Leather", q = 20 } })
    L.Expect({ amount = 32000, k = "ah_sale", ttl = 20, info = { i = "Rugged Leather", q = 20 } })
    L.Expect({ amount = 7300, k = "ah_sale", ttl = 20, info = { i = "Thick Leather", q = 14 } })
    money = money + 32000 + 7300; L.OnMoney()   -- 2nd and 3rd mails, the 1st not yet
    local a, b = ns.db.tx[n0 + 1], ns.db.tx[n0 + 2]
    Assert(a and b and a.k == "ah_sale" and b.k == "ah_sale" and a.a + b.a == 39300, "two sales, got "
        .. tostring(a and a.k) .. " / " .. tostring(b and b.k))
    money = money + 30000; L.OnMoney()
    local c = ns.db.tx[n0 + 3]
    Assert(c and c.k == "ah_sale" and c.a == 30000, "the first mail afterwards")
end)


Check("stock: Watched list, profit with looted units at 0 and lost deposits; All has no profit columns", function()
    local S = ns.Stock
    local key = ns.Ledger.CharKey()
    ns.db.inv = ns.db.inv or {}
    ns.db.inv[key] = ns.db.inv[key] or { bags = {}, bank = {}, owned = {}, mail = {} }
    local b = ns.db.inv[key].bags
    b[987660], b[987661], b[987662] = 20, 5, 7
    local tx0, loot0 = #ns.db.tx, #(ns.db.loot or {})
    ns.db.loot = ns.db.loot or {}
    ns.db.stockWatch = {}
    -- Bought at the AH twice (10 for 10s, then 10 for 30s: 20s each on average), at a vendor, looted.
    table.insert(ns.db.tx, { t = time(), k = "ah_buy", i = "Item 987660", q = 10, a = -1000 })
    table.insert(ns.db.tx, { t = time(), k = "ah_buy", i = "Item 987660", q = 10, a = -3000 })
    ns.db.vendor[987661] = 50
    table.insert(ns.db.loot, { t = time(), id = 987661, i = "Item 987661", n = 5, s = "v" })
    table.insert(ns.db.loot, { t = time(), id = 987662, i = "Item 987662", n = 7, s = "l" })
    local function Rows() local by = {} for _, r in ipairs(S.Rows()) do by[r.id] = r end return by end
    local by = Rows()
    Assert(by[987660].profit == nil and by[987660].buy == nil, "not watched: no buy price, no profit")
    for _, id in ipairs({ 987660, 987661, 987662 }) do S.SetWatched(id, true) end
    by = Rows()
    local a, v, l = by[987660], by[987661], by[987662]
    Assert(a.buy == 200 and a.profit == a.total - 4000, "AH average 20s, profit = total - what it cost: " .. tostring(a.buy))
    Assert(v.buy == 50 and v.profit == v.total - 250, "vendor purchase: " .. tostring(v.buy))
    Assert(l.buy == nil and l.farmedN == 7 and l.cost == 0 and l.profit == l.total and l.gain == nil, "looted: cost 0, profit = value")
    -- Looted 10, bought 10 at 1s, listed 15 (3s deposit: 20c a unit), 5 of them expired (1s lost),
    -- sold 15 (the 10 looted go first, then 5 bought): 5 bought units held, cost 5s + 1s.
    local t = time()
    b[987663] = 5
    S.SetWatched(987663, true)
    table.insert(ns.db.loot, { t = t - 400, id = 987663, i = "Item 987663", n = 10, s = "l" })
    table.insert(ns.db.tx, { t = t - 300, k = "ah_buy", i = "Item 987663", q = 10, a = -1000 })
    table.insert(ns.db.tx, { t = t - 250, k = "ah_deposit", i = "Item 987663", q = 15, a = -300 })
    table.insert(ns.db.tx, { t = t - 200, k = "ah_expired", i = "Item 987663", q = 5, a = 0 })
    table.insert(ns.db.tx, { t = t - 100, k = "ah_sale", i = "Item 987663", q = 15, a = 3000 })
    local tr = ns.Origins.Trading()
    Assert(tr.items["Item 987663"].heldN == 5 and tr.items["Item 987663"].heldCost == 500, "5 bought units held")
    Assert(tr.lost["Item 987663"] == 100, "deposits lost: " .. tostring(tr.lost["Item 987663"]))
    local row = Rows()[987663]
    Assert(row.nBought == 5 and row.buy == 100 and row.farmedN == 0 and row.cost == 600 and row.profit == row.unit * 5 - 600,
        "profit after deposits: " .. tostring(row.profit))
    -- Gain on the 5 units bought at the AH: cost 5s + their share of the deposits (all 5 held units: 1s).
    Assert(math.abs(row.gain - (row.unit * 5 - 600) / 600) < 1e-9, "gain on the AH units")
    -- Bought 2 at the AH for 1s each, looted 6: the gain is on the 2 bought units only.
    b[987665] = 8
    S.SetWatched(987665, true)
    table.insert(ns.db.tx, { t = t - 500, k = "ah_buy", i = "Item 987665", q = 2, a = -200 })
    table.insert(ns.db.loot, { t = t - 450, id = 987665, i = "Item 987665", n = 6, s = "l" })
    local m = Rows()[987665]
    Assert(m.profit == m.total - 200 and m.ahCost == 200 and m.ahProfit == m.unit * 2 - 200, "AH units: value - cost")
    Assert(math.abs(m.gain - (m.unit * 2 - 200) / 200) < 1e-9, "gain on the 2 bought units, not the 6 looted")
    b[987665] = nil; S.SetWatched(987665, false)
    -- Bought at a vendor only: no AH %.
    Assert(Rows()[987661].gain == nil, "vendor purchase: no AH gain")
    local held, gain = S.InStockProfit(S.Rows())
    Assert(held ~= nil and gain ~= nil, "total and its gain")
    Assert(S.FmtGain(0.35) == "+35 %" and S.FmtGain(-0.124) == "−12 %" and S.FmtGain(0.005) == "+0.5 %"
        and S.FmtGain(0.0001) == "0 %" and S.FmtGain(1.5) == "+150 %", "gain format: " .. S.FmtGain(0.005))
    -- Looted, relisted and expired: the deposit lost comes off the profit, but no % (nothing was paid for it).
    b[987664] = 3
    S.SetWatched(987664, true)
    table.insert(ns.db.loot, { t = t - 400, id = 987664, i = "Item 987664", n = 3, s = "l" })
    table.insert(ns.db.tx, { t = t - 300, k = "ah_deposit", i = "Item 987664", q = 3, a = -90 })
    table.insert(ns.db.tx, { t = t - 200, k = "ah_expired", i = "Item 987664", q = 3, a = 0 })
    local f = Rows()[987664]
    Assert(f.cost == 90 and f.profit == f.total - 90 and f.gain == nil, "looted + deposits: profit after deposits, no %")
    b[987664] = nil; S.SetWatched(987664, false)
    -- Price basis: 5 days (steady), today, now (latest scan). A day at 1s, then today 1s then a spike to 4s.
    local P = ns.Prices
    local pid = 987666
    P.Record(pid, 100, 50, true)
    Advance(86400); P.Record(pid, 100, 50, true)
    Advance(3600); P.Record(pid, 100, 50, true)
    Advance(3600); P.Record(pid, 400, 10, true)
    Assert(P.PriceOn(pid, "now") == 400, "now: the last scan: " .. tostring(P.PriceOn(pid, "now")))
    local today, days = P.PriceOn(pid, "today"), P.PriceOn(pid, "days")
    Assert(today and today < 400 and days and days < 400, ("today %s, 5 days %s: the spike does not count"):format(tostring(today), tostring(days)))
    b[pid] = 2
    S.SetWatched(pid, true)
    Assert(S.Rows("now")[1] and (function() for _, r in ipairs(S.Rows("now")) do if r.id == pid then return r.unit == math.floor(400 * 0.95) end end end)(),
        "Watched at the latest price")
    b[pid] = nil; S.SetWatched(pid, false)
    -- Sold to a vendor: a sale too (2 of the 5 bought units held).
    table.insert(ns.db.tx, { t = t - 50, k = "vendor_sell", i = "Item 987663", q = 2, a = 200 })
    Assert(ns.Origins.Trading().items["Item 987663"].heldN == 3, "vendor sale")
    -- The tab: All without the buy price, profit and gain; Watched with them, only watched items.
    ns.db.settings.modules = ns.db.settings.modules or {}
    ns.db.settings.modules.stock = true
    ns.UI.Toggle("stock")
    local sp = ns.UI._pages.stock
    Assert(sp.fb.all and sp.fb.watch and not sp.fb.ah, "All and Watched")
    sp.filter = "all"; ns.UI.Refresh()
    Assert(not sp.headBy.buy:IsShown() and not sp.headBy.profit:IsShown() and not sp.headBy.gain:IsShown(), "All: no profit columns")
    Assert(not sp.rows[1].profit:IsShown() and not sp.trade.tip:IsShown(), "All: no profit")
    Assert(not sp.bb.days:IsShown(), "All: no price pills")
    -- Right-click in All: Watch / Stop watching.
    local r1 = sp.rows[1]
    local id1, was = r1.row.id, r1.row.watched
    local popup = ns.ListsUI.Popup
    ns.ListsUI.Popup = function(_, entries) entries[1][2]() end
    r1:GetScript("OnMouseUp")(r1, "RightButton")
    ns.ListsUI.Popup = popup
    Assert(S.IsWatched(id1) ~= was, "right-click toggles watching")
    S.SetWatched(id1, was)
    sp.filter = "watch"; ns.UI.Refresh()
    Assert(sp.headBy.profit:IsShown() and sp.headBy.gain:IsShown(), "Watched: profit columns")
    Assert(sp.bb.days:IsShown() and sp.bb.now:IsShown() and sp.bb[sp.basis].selected, "Watched: price pills")
    local w = {}
    for _, k in ipairs({ "days", "now" }) do sp.basis = k; ns.UI.Refresh(); w[k] = sp.worth end
    Assert(w.days == select(2, S.Rows("days")) and w.now == select(2, S.Rows("now")), "worth follows the price chosen")
    sp.basis = "days"
    for _, r in ipairs(sp.data) do Assert(r.watched, "Watched shows an item not watched: " .. r.id) end
    Assert(#sp.data == 4 and sp.trade.tip:IsShown(), "the 4 watched items and their profit")
    ns.db.stockWatch = {}
    ns.UI.Refresh()
    Assert(#sp.data == 0 and sp.empty:IsShown(), "empty at first")
    sp.filter = "all"
    ns.UI.Refresh()
    ns.db.settings.modules.stock = nil
    b[987660], b[987661], b[987662], b[987663] = nil, nil, nil, nil
    while #ns.db.tx > tx0 do table.remove(ns.db.tx) end
    while #ns.db.loot > loot0 do table.remove(ns.db.loot) end
    ns.db.vendor[987661] = nil
end)

Check("overview: net worth chart, Gold and Stock toggles, stacked when both are on", function()
    local S, L, UI = ns.Stock, ns.Ledger, ns.UI
    ns.db.stockValue = {}
    -- Stock alone: nothing before the first recording.
    Assert(#L.WorthSeries(time() - 3600, time(), 10, false, true) == 0, "no stock value recorded: nothing")
    -- Both, nothing recorded: the gold alone, the stock layer unknown.
    local both = L.WorthSeries(time() - 3600, time(), 10, true, true)
    Assert(#both == 10 and both[1].upper == false and both[1][2] == both[1][3], "gold alone before the first stock value")
    S.RecordValue(500)
    S.RecordValue(700) -- same hour: replaces
    Assert(#ns.db.stockValue == 1 and ns.db.stockValue[1][2] == 700, "one point an hour")
    Advance(3600)
    S.RecordValue(900)
    Assert(#ns.db.stockValue == 2, "next hour: a new point")
    Assert(S.ValueAt(ns.db.stockValue[1][1] - 1) == nil and S.ValueAt(ns.db.stockValue[1][1] + 10) == 700
        and S.ValueAt(time()) == 900, "value at a time")
    local pts = L.WorthSeries(time() - 7200, time(), 20, false, true)
    Assert(#pts > 0 and pts[1][1] >= ns.db.stockValue[1][1] and pts[#pts][2] == S.Value(), "stock only: from the first recording, ends now")
    both = L.WorthSeries(time() - 7200, time(), 20, true, true)
    local last = both[#both]
    Assert(last[2] == L.TotalMoney() + S.Value() and last[3] == L.TotalMoney(), "both: total on top, gold below")
    local gold = L.WorthSeries(time() - 7200, time(), 20, true, false)
    Assert(gold[#gold][2] == L.TotalMoney() and gold[#gold][3] == nil, "gold only")
    -- The chart: two bands, the tooltip with the total and each layer.
    local c = ns.Chart.Create(UIParent)
    local t = time()
    c:SetData({ { t - 300, 1000, 1000, upper = false }, { t - 200, 1500, 1000 }, { t - 100, 1800, 1100 }, { t, 2000, 1200 } },
        { color = { 0.45, 0.68, 0.95 }, lowerColor = ns.Theme.C.gold, stackLabels = { total = "Net worth", lower = "Gold", upper = "Stock", upperMissing = "-" } })
    Assert(c.coords[1].uv == nil and c.coords[2].uv == 500 and c.coords[4].lv == 1200, "layers: " .. tostring(c.coords[2].uv))
    Assert(c.bars2[1] and c.bars2[1]:IsShown() and c.lines2[1]:IsShown(), "lower band and line drawn")
    local lines = {}
    rawset(GameTooltip, "AddDoubleLine", function(_, a) lines[#lines + 1] = a end)
    rawset(GameTooltip, "IsOwned", function() return false end)
    c.hovering = true
    c.plot:GetScript("OnUpdate")(c.plot)
    rawset(GameTooltip, "AddDoubleLine", nil); rawset(GameTooltip, "IsOwned", nil)
    Assert(lines[1] == "Net worth" and lines[#lines] == "Gold", "tooltip: total, then each layer: " .. table.concat(lines, ","))
    c:SetData({ { t - 100, 100 }, { t, 200 } }, {})
    Assert(not c.bars2[1]:IsShown(), "single curve: no lower band")
    -- The toggles: one stays on; AH profit is a view of its own.
    UI.Toggle("bilan")
    local page = UI._pages.bilan
    local st = ns.db.settings
    st.chartMode, st.chartGold, st.chartStock = "worth", true, true
    UI.Refresh()
    Assert(page.modeButtons.gold.selected and page.modeButtons.stock.selected, "both on")
    page.modeButtons.gold:GetScript("OnClick")(page.modeButtons.gold)
    Assert(st.chartGold == false and st.chartStock == true, "gold off")
    page.modeButtons.stock:GetScript("OnClick")(page.modeButtons.stock)
    Assert(st.chartStock == true, "the last one stays on")
    page.modeButtons.ahprofit:GetScript("OnClick")(page.modeButtons.ahprofit)
    Assert(st.chartMode == "ahprofit" and page.modeButtons.ahprofit.selected and not page.modeButtons.stock.selected, "AH profit view")
    page.modeButtons.gold:GetScript("OnClick")(page.modeButtons.gold)
    Assert(st.chartMode == "worth", "back to net worth")
    st.chartMode, st.chartGold, st.chartStock = "worth", nil, nil
    ns.db.stockValue = {}
    UI.Refresh()
end)
Check("enchanting: part and stat rows instead of the roles", function()
    local LS, LU = ns.Lists, ns.ListsUI
    Assert(select(1, LS.EnchantKind("Enchant Boots - Greater Agility")) == "boots", "part")
    Assert(select(2, LS.EnchantKind("Enchant Gloves - Healing Power")) == "hp", "Healing Power is healing, not spell power")
    Assert(select(2, LS.EnchantKind("Enchant Gloves - Fire Power")) == "sp", "Fire Power is spell power")
    Assert(select(2, LS.EnchantKind("Enchant Chest - Greater Stats")) == "stats", "all stats")
    Assert(LS.EnchantKind("Dense Weightstone") == nil, "not an enchant")
    Assert(LS.ENCH_SLOTS[1][1] == "chest" and LS.ENCH_SLOTS[#LS.ENCH_SLOTS][1] == "other", "parts: Chest first, Other last")
    -- The game's names follow the client's language.
    local fs, ft = LS.EnchantKind("Enchantement de bottes - Agilité inférieure")
    Assert(fs == "boots" and ft == "agi", "French name: " .. tostring(fs) .. "/" .. tostring(ft))
    Assert(LS.EnchantKind("Enchant 2H Weapon - Impact") == "2h", "2H weapon is not Weapon")
    -- Stats in the Cooking filter's order (Cooking's AP has no enchant).
    local last = 0
    for _, f in ipairs(LS.FOOD_STATS) do
        if f[1] ~= "ap" then
            local j; for k, e in ipairs(LS.ENCH_STATS) do if e[1] == f[1] then j = k end end
            Assert(j and j > last, "stat missing or out of the Cooking order: " .. f[1])
            last = j
        end
    end
    ns.UI.Toggle("lists")
    LU.select = "enchant"
    ns.db.settings.listView = "recipe"
    local page = LU._page
    page.view, page.enchSlot, page.enchStat = "recipe", "boots", "agi"
    ns.UI.Refresh()
    Assert(page.list.key == "enchant", "Enchanting list open")
    Assert(not page.roleBtns.tank:IsShown(), "role buttons hidden")
    Assert(page.slotBtns.boots:IsShown() and page.statBtns.agi:IsShown(), "part and stat rows shown")
    Assert(page.slotBtns.boots.selected and page.statBtns.agi.selected, "filters selected")
    local heads = 0
    for _, row in ipairs(page.data) do
        if row.head then
            heads = heads + 1
            Assert(row.rec.slot == "boots" and row.rec.stat == "agi", "other enchant shown: " .. tostring(row.rec.name))
        end
    end
    Assert(heads > 0, "no boots agility enchant")
    -- Tooltip: the enchant's effect, short when the wording allows it.
    Assert(LU.ShortEffect("Permanently enchant gloves to increase Agility by 15.") == "+15 Agility", "increase X by N")
    Assert(LU.ShortEffect("Permanently enchant boots to give +7 Agility.") == "+7 Agility", "give +N X")
    Assert(LU.ShortEffect("Permanently enchant chest armor so it increases all of your stats by 4.") == "+4 All stats", "all stats")
    Assert(LU.ShortEffect("Permanently enchant a cloak to give 3 agility.") == "+3 Agility", "give N x: " .. tostring(LU.ShortEffect("Permanently enchant a cloak to give 3 agility.")))
    Assert(LU.ShortEffect("Permanently enchant a cloak to give 70 additional armor.") == "+70 Additional armor", "armor")
    Assert(LU.ShortEffect("Permanently enchant a weapon to add +5 Spirit to it.") == "+5 Spirit", "add +N x to it: " .. tostring(LU.ShortEffect("Permanently enchant a weapon to add +5 Spirit to it.")))
    Assert(LU.ShortEffect("Enchante une cape de façon permanente pour conférer +3 à l'Agilité.") == "+3 Agilité", "French")
    local proc = "Permanently enchant a melee weapon to often heal for 75 to 125 and increase Strength by 100 for 15 sec when attacking in melee."
    Assert(LU.ShortEffect("Permanently enchant boots to increase Agility by 7.") == "+7 Agility", "increase X by N")
    Assert(LU.ShortEffect(proc) == proc, "a proc is kept as is, not +100 Strength")
    local getDesc = C_Spell.GetSpellDescription
    C_Spell.GetSpellDescription = function() return "Permanently enchant boots to increase Agility by 7." end
    local lines = {}
    rawset(GameTooltip, "AddLine", function(_, text) lines[#lines + 1] = text end)
    local hovered
    for _, r in ipairs(page.rows) do
        if r.row and r.row.head and not r.row.id then r:GetScript("OnEnter")(r); hovered = true; break end
    end
    rawset(GameTooltip, "AddLine", nil)
    C_Spell.GetSpellDescription = getDesc
    Assert(hovered, "no enchant row to hover")
    local found
    for _, t in ipairs(lines) do if t == "+7 Agility" then found = true end end
    Assert(found, "effect not in the tooltip")
    -- Every recipe of the profession, highest level first; items made (oils, wands, rods) under Other.
    local n, other = 0, 0
    for _, t in pairs(ns.Data.allRecipes) do if t[2] == 10 then n = n + 1 end end
    Assert(#page.list.recipes > 150 and #page.list.recipes <= n + 10, "every enchanting recipe: " .. #page.list.recipes)
    for _, rec in ipairs(page.list.recipes) do if rec.id then other = other + 1; Assert(rec.slot == "other", "item made not under Other") end end
    Assert(other > 0, "no item made")
    page.enchSlot, page.enchStat = "all", "all"; ns.UI.Refresh()
    local prev = math.huge
    for _, row in ipairs(page.data) do
        if row.head then
            Assert((row.rec.level or 0) <= prev, "not highest level first: " .. tostring(row.rec.name))
            prev = row.rec.level or 0
        end
    end
    Assert(prev < 300, "levels not read")
    page.enchSlot, page.enchStat = "boots", "agi"; ns.UI.Refresh()
    Assert(not page.statBtns.int:IsShown() and page.statBtns.agi:IsShown() and page.statBtns.all:IsShown(), "no Intellect on boots: hidden")
    -- The rows fit the list's width: tighter pills, then a smaller font.
    rawset(page.main, "_w", 600); ns.UI.Refresh()
    Assert(page.slotRow.width <= 600 and page.statRow.width <= 600, "rows wider than the list: " .. page.slotRow.width)
    rawset(page.main, "_w", nil)
    -- A part without that stat: back to every stat.
    page.enchSlot = "chest"; ns.UI.Refresh()
    Assert(page.enchStat == "all", "stat reset when the part has none")
    -- Flat list: only the materials of the shown enchants.
    page.enchSlot, page.enchStat = "boots", "agi"; page.view = "flat"; ns.UI.Refresh()
    local mats = {}
    for _, rec in ipairs(page.list.recipes) do
        if rec.slot == "boots" and rec.stat == "agi" then for _, m in ipairs(rec.mats) do mats[m[1]] = true end end
    end
    for _, row in ipairs(page.data) do Assert(mats[row.id], "material of another enchant: " .. tostring(row.id)) end
    page.view, page.enchSlot, page.enchStat = "recipe", "all", "all"
    ns.db.settings.enchSlot, ns.db.settings.enchStat = nil, nil
    -- Other lists keep the role buttons.
    LU.select = "consum"; ns.UI.Refresh()
    Assert(page.roleBtns.tank:IsShown() and not page.slotBtns.boots:IsShown(), "roles back on other lists")
end)
Check("stock counts the mail: read while the mailbox is open, kept once it closes", function()
    local key = ns.Ledger.CharKey()
    local saved = inbox
    inbox = { { sender = "Alt", subject = "mats", money = 0, items = 1 } } -- GetInboxItem: item 123, x1
    Fire("MAIL_SHOW")
    Fire("MAIL_INBOX_UPDATE")
    RunTimers(2)
    Assert((ns.db.inv[key].mail or {})[123] == 1, "mail item not counted")
    Assert(ns.Inventory.AllStock()[123] and ns.Inventory.AllStock()[123].mail == 1, "not in the stock")
    -- Closing: the game clears its inbox, the count stays.
    inbox = {}
    Fire("MAIL_CLOSED")
    Fire("MAIL_INBOX_UPDATE")
    RunTimers(2)
    Assert((ns.db.inv[key].mail or {})[123] == 1, "mail count wiped when the mailbox closed")
    -- No item ID from the game: read from the attachment's link.
    local getItem = GetInboxItem
    GetInboxItem = function(i, a) if a == 1 and inbox[i] then return "Thing", nil, "icon", 3, 2 end end
    GetInboxItemLink = function(i, a) if a == 1 then return "|cffffffff|Hitem:456::::::::60:::::|h[Thing]|h|r" end end
    inbox = { { sender = "Alt", subject = "mats", money = 0, items = 1 } }
    Fire("MAIL_SHOW"); Fire("MAIL_INBOX_UPDATE"); RunTimers(2)
    Assert((ns.db.inv[key].mail or {})[456] == 3, "item from the link not counted")
    Fire("MAIL_CLOSED")
    GetInboxItem, GetInboxItemLink = getItem, nil
    inbox = saved
    ns.db.inv[key].mail = {}
end)

Check("items mailed to an alt count right away, the alt matched by its full name", function()
    local I = ns.Inventory
    local saved = {}
    for k, v in pairs(ns.db.chars) do saved[k] = v end
    ns.db.chars["Player-1-ALT"] = { name = "Jean", full = "Jean Banque" }
    ns.db.chars["Player-1-ALT2"] = { name = "Jean", full = "Jean Petit" }
    ns.db.transit = {}
    Assert(I._OwnCharKey("Jean Banque") == "Player-1-ALT" and I._OwnCharKey("jean petit-Realm") == "Player-1-ALT2", "full names")
    Assert(I._OwnCharKey("Jean") == nil, "a first name two characters share: unknown")
    Assert(I._OwnCharKey("Someone Else") == nil, "not one of yours")
    -- The Send tab sends 20 of item 500 to Jean Banque: in transit right away.
    bags[0] = { { itemID = 500, stackCount = 20 } }
    ClearCursor(); ClearSendMail()
    Fire("MAIL_SHOW")
    RunTimers(1)
    Assert(ns.Routine.SendTo("Jean Banque", { [500] = 20 }), "send refused")
    RunTimers(5)
    Assert(ns.db.transit["Player-1-ALT"] and ns.db.transit["Player-1-ALT"][500] == 20, "not in transit")
    Assert(I.AllStock()[500] and I.AllStock()[500].transit == 20, "not in the stock")
    -- A letter without attachments afterwards: nothing more.
    ClearSendMail()
    Fire("MAIL_SEND_INFO_UPDATE")
    SendMail("Jean Banque", "hi", "")
    RunTimers(1)
    Assert(ns.db.transit["Player-1-ALT"][500] == 20, "counted again")
    -- The alt opens its mailbox: no longer in transit (it is in the alt's mail).
    local guid = UnitGUID
    UnitGUID = function() return "Player-1-ALT" end
    Fire("MAIL_SHOW"); Fire("MAIL_INBOX_UPDATE"); RunTimers(2)
    UnitGUID = guid
    Assert(not ns.db.transit["Player-1-ALT"], "still in transit once the alt opened its mailbox")
    Fire("MAIL_CLOSED")
    ns.db.transit = {}
    for k in pairs(ns.db.chars) do ns.db.chars[k] = saved[k] end
    bags[0] = {}
end)
Check("recipe materials: the recipe data comes before the hand-written fallbacks, and they agree", function()
    local D, P = ns.Data, ns.Prices
    -- Enchanted Leather: Rugged Leather + Lesser Eternal Essence (not Greater, 16203).
    local r = ns.Lists.ReagentsOf(12810)
    local got = {}
    for _, rg in ipairs(r or {}) do got[rg[1]] = rg[2] end
    Assert(got[8170] == 1 and got[16202] == 1 and not got[16203], "Enchanted Leather materials are wrong")
    -- Every hand-written recipe matches the recipe data, vendor supplies (vials, thread) aside.
    local byProduct = {}
    for spell, t in pairs(D.allRecipes) do
        if t[1] ~= 0 and (not byProduct[t[1]] or spell < byProduct[t[1]]) then byProduct[t[1]] = spell end
    end
    for id, mine in pairs(D.reagents) do
        local spell = byProduct[id]
        if spell then
            local t, want = D.allRecipes[spell], {}
            for i = 9, #t, 2 do if not P.IsVendorItem(t[i]) then want[t[i]] = t[i + 1] end end
            local have = {}
            for _, rg in ipairs(mine) do have[rg[1]] = rg[2] end
            for k, n in pairs(want) do
                Assert(have[k] == n, ("item %d: %s x%s in the data, x%s in Data.lua"):format(id, k, n, tostring(have[k])))
            end
            for k in pairs(have) do Assert(want[k], ("item %d: %s in Data.lua, not in the data"):format(id, k)) end
        end
    end
end)
Check("a morning scan is not partial: fewer listings, but every item still there", function()
    local P = ns.Prices
    local log = { { auctions = 375637, items = 7145 }, { auctions = 264979, items = 7074 }, { auctions = 379798, items = 7162 },
        { auctions = 274302, items = 7099 }, { auctions = 404467, items = 7207 } }
    Assert(not P.IsPartialScan({ auctions = 206142, items = 7050, missing = 0 }, log), "9 am scan (206k listings, 7050 items) flagged")
    Assert(P.IsPartialScan({ auctions = 206142, items = 4100, missing = 0 }, log), "half the items missing: partial")
    Assert(P.IsPartialScan({ auctions = 90000, items = 7000, missing = 0 }, log), "far below even a morning scan: partial")
    Assert(P.IsPartialScan({ auctions = 300000, items = 7100, missing = 9000 }, log), "listings the game never sent: partial")
end)


Check("mailbox closed by the interaction event only: a later inbox update keeps the count", function()
    for i = #inbox, 1, -1 do inbox[i] = nil end
    local I = ns.Inventory
    local base = I.Mail(123)
    inbox[1] = { sender = "Bob", subject = "a", money = 0, items = 1 }
    inbox[2] = { sender = "Bob", subject = "b", money = 0, items = 1 }
    Fire("MAIL_SHOW")
    Fire("MAIL_INBOX_UPDATE")
    Assert(I.Mail(123) == base + 2, "read while open: " .. I.Mail(123))
    -- Another window closing (type 1) does not end the mailbox.
    Fire("PLAYER_INTERACTION_MANAGER_FRAME_HIDE", 1)
    inbox[2] = nil
    Fire("MAIL_INBOX_UPDATE")
    Assert(I.Mail(123) == base + 1, "still open: " .. I.Mail(123))
    -- No MAIL_CLOSED, only the interaction event: the emptied inbox is not read any more.
    Fire("PLAYER_INTERACTION_MANAGER_FRAME_HIDE", 17)
    inbox[1] = nil
    Fire("MAIL_INBOX_UPDATE")
    RunTimers(2)
    Assert(I.Mail(123) == base + 1, "count wiped after the mailbox closed: " .. I.Mail(123))
end)

Check("last item taken just before closing the mailbox: no longer counted in the mail", function()
    for i = #inbox, 1, -1 do inbox[i] = nil end
    local I = ns.Inventory
    inbox[1] = { sender = "Bob", subject = "a", money = 0, items = 1 }
    Fire("MAIL_SHOW")
    Fire("MAIL_INBOX_UPDATE")
    local n = I.Mail(123)
    -- The last mail is taken, the mailbox closes before any timer runs.
    inbox[1] = nil
    Fire("MAIL_INBOX_UPDATE")
    Fire("MAIL_CLOSED")
    RunTimers(2)
    Assert(I.Mail(123) == n - 1, ("still in the mail: %d, expected %d"):format(I.Mail(123), n - 1))
end)

Check("origins caches refresh once a log is full and drops its oldest entry", function()
    local O = ns.Origins
    local saved = ns.db.tx
    ns.db.tx = {
        { t = time() - 30, k = "ah_buy", i = "Item 987690", q = 2, a = -200 },
        { t = time() - 20, k = "ah_buy", i = "Item 987690", q = 2, a = -200 },
    }
    local k1 = O._LogKey()
    Assert(O.Trading().items["Item 987690"].boughtN == 4, "bought 4")
    -- Full log: the oldest entry goes as a new one comes, the length stays the same.
    table.remove(ns.db.tx, 1)
    table.insert(ns.db.tx, { t = time() - 10, k = "ah_buy", i = "Item 987690", q = 5, a = -500 })
    Assert(O._LogKey() ~= k1, "same cache key after a new entry")
    Assert(O.Trading().items["Item 987690"].boughtN == 7, "stale: " .. O.Trading().items["Item 987690"].boughtN)
    ns.db.tx = saved
end)
Check("a secret AFK flag (12.x, in an instance) does not break the play-time tick", function()
    local afk, sv = UnitIsAFK, issecretvalue
    local secret = {}
    issecretvalue = function(v) return v == secret end
    UnitIsAFK = function() return secret end
    Assert(ns.Plain(secret, false) == false and ns.Plain(true, false) == true, "Plain")
    local ok, err = pcall(RunTimers, 130)
    UnitIsAFK, issecretvalue = afk, sv
    Assert(ok, "tick failed: " .. tostring(err))
end)

Check("Bartering: vendor prices stored at full price, read with the discount", function()
    local P = ns.Prices
    local saved = ns.db.settings.bartering
    ns.db.settings.bartering = 2
    local gn, gl, ginfo = GetMerchantNumItems, GetMerchantItemLink, GetMerchantItemInfo
    local cmf = C_MerchantFrame; C_MerchantFrame = nil
    GetMerchantNumItems = function() return 1 end
    GetMerchantItemLink = function() return "|cffffffff|Hitem:783001::::::::60:::::|h[Spice]|h|r" end
    GetMerchantItemInfo = function() return "Spice", nil, 90, 1, -1, true, true, false end -- 100 shown at 90 with 10 % off
    Fire("MERCHANT_SHOW"); RunTimers(1)
    Assert(ns.db.vendor[783001] == 100, "stored full price, got " .. tostring(ns.db.vendor[783001]))
    Assert(P.VendorBuy(783001) == 90, "read with 10 % off, got " .. tostring(P.VendorBuy(783001)))
    ns.db.settings.bartering = 0
    Assert(P.VendorBuy(783001) == 100, "no discount at rank 0")
    Fire("MERCHANT_CLOSED")
    GetMerchantNumItems, GetMerchantItemLink, GetMerchantItemInfo, C_MerchantFrame = gn, gl, ginfo, cmf
    ns.db.vendor[783001], ns.db.settings.bartering = nil, saved
end)
Check("queue: set a typed count, 0 removes the recipe", function()
    local Q = ns.Queue
    Q.Set("Cooking", "Test Stew", 28)
    Assert(Q.Count("Cooking", "Test Stew") == 28, "set 28")
    Q.Add("Cooking", "Test Stew", 2)
    Assert(Q.Count("Cooking", "Test Stew") == 30, "add 2 -> 30")
    Q.Set("Cooking", "Test Stew", "12")
    Assert(Q.Count("Cooking", "Test Stew") == 12, "typed text 12")
    Q.Set("Cooking", "Test Stew", 0)
    Assert(Q.Count("Cooking", "Test Stew") == 0, "0 removes")
end)
Check("profession window: Queue button adds the selected recipe times the quantity box", function()
    local Q, CR = ns.Queue, ns.Craft
    local gi = GetTradeSkillSelectionIndex
    local tf, box, info = TradeSkillFrame, TradeSkillInputBox, GetTradeSkillInfo
    TradeSkillFrame = { IsShown = function() return true end }
    TradeSkillInputBox = { GetNumber = function() return 7 end }
    GetTradeSkillSelectionIndex = function() return 3 end
    GetTradeSkillInfo = function() return "Window Stew", "optimal", 5 end
    local line = GetTradeSkillLine
    GetTradeSkillLine = function() return "Cooking", 300, 300 end
    CR.QueueSelected()
    local n = 0
    for _, e in pairs(ns.db.queue or {}) do if e.name == "Window Stew" then n = e.n end end
    Assert(n == 7, "queued 7, got " .. n)
    for k, e in pairs(ns.db.queue or {}) do if e.name == "Window Stew" then ns.db.queue[k] = nil end end
    TradeSkillFrame, TradeSkillInputBox, GetTradeSkillSelectionIndex, GetTradeSkillInfo = tf, box, gi, info
    GetTradeSkillLine = line
end)

Check("fonts: one font object per size, the game-font option switches them", function()
    local made = {}
    local cf = CreateFont
    CreateFont = function(name)
        local o = { name = name }
        function o:SetFont(path) self.path = path end -- like the game: returns nothing
        function o:SetShadowOffset() end
        made[#made + 1] = o
        return o
    end
    local holder = CreateFrame("Frame")
    local fs = holder:CreateFontString()
    local used
    fs.SetFontObject = function(_, o) used = o end
    ns.Theme.SetFont(fs, 31, true)
    ns.Theme.RefreshFonts()
    Assert(used and used.name == "ImpotPointGouvFontB31", "font object used")
    Assert(used.path:find("Inter") ~= nil, "Inter font, got " .. tostring(used.path))
    ns.db.settings.gameFont = true
    ns.Theme.RefreshFonts()
    Assert(used.path == STANDARD_TEXT_FONT, "game font after the option, got " .. tostring(used.path))
    ns.db.settings.gameFont = nil
    ns.Theme.RefreshFonts()
    Assert(used.path:find("Inter") ~= nil, "back to Inter")
    CreateFont = cf
end)
Check("profession window: Queue with its own box queues that many", function()
    local tf, gi, info, line = TradeSkillFrame, GetTradeSkillSelectionIndex, GetTradeSkillInfo, GetTradeSkillLine
    TradeSkillFrame = { IsShown = function() return true end }
    GetTradeSkillSelectionIndex = function() return 2 end
    GetTradeSkillInfo = function() return "Box Stew", "optimal", 0 end -- nothing in the bags: the game's box says 0
    GetTradeSkillLine = function() return "Cooking", 300, 300 end
    ns.Craft.QueueSelected(30)
    Assert(ns.Queue.Count("Cooking", "Box Stew") == 30, "30 queued, got " .. ns.Queue.Count("Cooking", "Box Stew"))
    ns.Queue.Set("Cooking", "Box Stew", 0)
    TradeSkillFrame, GetTradeSkillSelectionIndex, GetTradeSkillInfo, GetTradeSkillLine = tf, gi, info, line
end)

Check("opening a classic profession window adds the Queue button without error", function()
    local tf, ca, n, info, line = TradeSkillFrame, TradeSkillCreateAllButton, GetNumTradeSkills, GetTradeSkillInfo, GetTradeSkillLine
    TradeSkillFrame = CreateFrame("Frame"); TradeSkillFrame:Show()
    TradeSkillCreateAllButton = CreateFrame("Button", nil, TradeSkillFrame)
    GetNumTradeSkills = function() return 1 end
    GetTradeSkillInfo = function() return "Attach Stew", "optimal", 0 end
    GetTradeSkillLine = function() return "Cooking", 300, 300 end
    local ok, err = pcall(function() Fire("TRADE_SKILL_SHOW"); RunTimers(1) end)
    Assert(ok, "error: " .. tostring(err))
    Assert(ns.Craft._queueButtons[TradeSkillFrame] ~= nil, "Queue button on the window")
    TradeSkillFrame:Hide(); pcall(function() Fire("TRADE_SKILL_CLOSE"); RunTimers(1) end)
    TradeSkillFrame, TradeSkillCreateAllButton, GetNumTradeSkills, GetTradeSkillInfo, GetTradeSkillLine = tf, ca, n, info, line
end)

Check("tooltip: average AH buy price, what is still held and the price to sell it at", function()
    local O = ns.Origins
    local saved = ns.db.tx
    ns.db.tx = {
        { t = time() - 300, k = "ah_buy", i = "Tip Meat", q = 20, a = -2000 },  -- 100 each
        { t = time() - 200, k = "ah_buy", i = "Tip Meat", q = 20, a = -4000 },  -- 200 each
        { t = time() - 100, k = "ah_sale", i = "Tip Meat", q = 20, a = 5000 },  -- the oldest 20 are gone
    }
    local lines = O.TooltipLines(nil, "Tip Meat")
    Assert(lines and #lines == 2, "two lines")
    Assert(lines[1]:find("40") ~= nil, "40 bought: " .. lines[1])
    Assert(lines[2]:find("^20 ") ~= nil, "20 still held: " .. lines[2])
    Assert(O.Trading().items["Tip Meat"].ahPaid == 6000, "paid 6000")
    Assert(O.TooltipLines(nil, "Never Bought") == nil, "nothing for an item never bought")
    ns.db.tx = saved
end)


print(("\n%d passed, %d failed"):format(passed, failed))
if failed > 0 then os.exit(1) end
