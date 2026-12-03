-- ImpotPointGouv: inventory of each character (bags, bank), warband bank,
-- and items you have listed at the AH. Used by the craft shopping list.
local _, ns = ...
local I = {}
ns.Inventory = I

local function Key() return UnitGUID("player") end

local function DBChar()
    local k = Key()
    if not k then return nil end
    ns.db.inv = ns.db.inv or {}
    ns.db.inv[k] = ns.db.inv[k] or { bags = {}, bank = {}, owned = {} }
    ns.db.inv[k].mail = ns.db.inv[k].mail or {}
    return ns.db.inv[k]
end

local function ContainerItem(bag, slot)
    if C_Container and C_Container.GetContainerItemInfo then
        local info = C_Container.GetContainerItemInfo(bag, slot)
        if info then return info.itemID, info.stackCount or 1, info.isBound end
        return nil
    end
    if GetContainerItemInfo then
        local _, count, _, _, _, _, link, _, _, id = GetContainerItemInfo(bag, slot)
        return id or ns.Prices.ItemID(link), count or 1
    end
end

local function NumSlots(bag)
    local fn = (C_Container and C_Container.GetContainerNumSlots) or GetContainerNumSlots
    if not fn then return 0 end
    local ok, n = pcall(fn, bag)
    return ok and n or 0
end

-- Bound items (cannot be sold at the AH): valued at vendor price only.
local function Bound() ns.db.bound = ns.db.bound or {}; return ns.db.bound end

local function ScanBags(list, into)
    wipe(into)
    local bound = Bound()
    for _, bag in ipairs(list) do
        for slot = 1, NumSlots(bag) do
            local id, count, isBound = ContainerItem(bag, slot)
            if id then
                into[id] = (into[id] or 0) + count
                if isBound then bound[id] = true elseif isBound == false then bound[id] = nil end
            end
        end
    end
end

local function BagIDs()
    local last = NUM_TOTAL_EQUIPPED_BAG_SLOTS or ((NUM_BAG_SLOTS or 4) + 1)
    local t = {}
    for b = 0, last do t[#t + 1] = b end
    return t
end

local function BankIDs()
    local char, account = {}, {}
    local seen = {}
    local function Add(list, id) if id and not seen[id] then seen[id] = true; list[#list + 1] = id end end
    if Enum and Enum.BagIndex then
        for name, id in pairs(Enum.BagIndex) do
            if type(name) == "string" and name:find("AccountBank") then Add(account, id)
            elseif type(name) == "string" and (name:find("Bank") or name:find("Reagentbank")) then Add(char, id) end
        end
    end
    Add(char, BANK_CONTAINER or -1)
    Add(char, REAGENTBANK_CONTAINER or -3)
    local first = (NUM_TOTAL_EQUIPPED_BAG_SLOTS or ((NUM_BAG_SLOTS or 4) + 1)) + 1
    for b = first, first + (NUM_BANKBAGSLOTS or 7) - 1 do Add(char, b) end
    return char, account
end

function I.ScanBags()
    local c = DBChar()
    if not c then return end
    ScanBags(BagIDs(), c.bags)
    c.t = time()
end

local bankOpen = false
function I.ScanBank()
    local c = DBChar()
    if not c or not bankOpen then return end
    local char, account = BankIDs()
    ScanBags(char, c.bank)
    if #account > 0 then
        ns.db.warband = ns.db.warband or {}
        local tmp = {}
        ScanBags(account, tmp)
        if next(tmp) then ns.db.warband = tmp end
    end
    c.bankT = time()
end

-- ------------------------------------------------------------ mail
-- Items in the character's mailbox, read while it is open. Once closed, the game's inbox can read
-- empty: reading it then wiped what the mail held, so the Stock tab never counted it.
local mailOpen = false
function I.ScanMail()
    local c = DBChar()
    if not c or not GetInboxNumItems or not mailOpen then return end
    local into = {}
    local maxAtt = ATTACHMENTS_MAX_RECEIVE or 16
    for i = 1, GetInboxNumItems() do
        for j = 1, maxAtt do
            local name, id, _, count = GetInboxItem(i, j)
            -- No item ID from the game: read it from the attachment's link.
            if name and not id and GetInboxItemLink then
                local link = GetInboxItemLink(i, j)
                id = link and tonumber(link:match("item:(%d+)"))
            end
            if id then into[id] = (into[id] or 0) + (count or 1) end
        end
    end
    c.mail, c.mailT = into, time()
    -- What was "in transit" to this character is now in their mailbox (older versions keyed it by name).
    if ns.db.transit then
        ns.db.transit[Key()] = nil
        local ch = ns.db.chars and ns.db.chars[Key()]
        for _, n in ipairs({ UnitName("player") or "", ch and ch.full or "" }) do
            if n ~= "" then ns.db.transit[n:lower()] = nil end
        end
    end
end

-- Items sent to one of your characters, not yet read in their mailbox: ns.db.transit[charKey][itemID].
-- WoW Forever names have a first and a last name ("Jean Banque"), and UnitName only gives the first one:
-- the recipient is matched against each character's full name, then against a first name only one of
-- your characters has.
local function OwnCharKey(recipient)
    if not recipient then return nil end
    local n = (recipient:match("^([^%-]+)") or recipient):gsub("^%s+", ""):gsub("%s+$", ""):lower()
    if n == "" then return nil end
    local byFirst, nFirst = nil, 0
    for key, ch in pairs(ns.db.chars or {}) do
        if ch.full and ch.full:lower() == n then return key end
        if ch.name and ch.name:lower() == n then byFirst, nFirst = key, nFirst + 1 end
    end
    if nFirst == 1 then return byFirst end
end
I._OwnCharKey = OwnCharKey -- for tests
-- The send window's attachments, kept as they change: SendMail can clear them before its hook runs.
local sendItems = {}
local function ReadSendItems()
    local items = {}
    if not GetSendMailItem then return items end
    for j = 1, (ATTACHMENTS_MAX_SEND or 12) do
        local _, id, _, count = GetSendMailItem(j)
        if id then items[id] = (items[id] or 0) + (count or 1) end
    end
    return items
end
local function CaptureSend(recipient)
    local key = OwnCharKey(recipient)
    local items = ReadSendItems()
    if not next(items) then items = sendItems end
    sendItems = {}
    if not key or not next(items) then return end
    ns.db.transit = ns.db.transit or {}
    local t = ns.db.transit[key] or {}
    ns.db.transit[key] = t
    for id, n in pairs(items) do t[id] = (t[id] or 0) + n end
end
if type(SendMail) == "function" then
    hooksecurefunc("SendMail", function(recipient) pcall(CaptureSend, recipient) end)
end
-- The game's Send button: read the attachments just before it sends (PreClick runs before OnClick).
if _G.SendMailMailButton and _G.SendMailMailButton.HookScript then
    _G.SendMailMailButton:HookScript("PreClick", function() local items = ReadSendItems(); if next(items) then sendItems = items end end)
end

function I.Mail(id)
    local total = 0
    for _, c in pairs(ns.db.inv or {}) do total = total + ((c.mail or {})[id] or 0) end
    for _, t in pairs(ns.db.transit or {}) do total = total + (t[id] or 0) end
    return total
end

-- Detail per character: { {name, bags, bank, mail}, ... }, listed, in transit.
function I.Breakdown(id)
    local rows = {}
    for key, c in pairs(ns.db.inv or {}) do
        local b, k, m = (c.bags or {})[id] or 0, (c.bank or {})[id] or 0, (c.mail or {})[id] or 0
        if b + k + m > 0 then
            local ch = ns.db.chars[key]
            rows[#rows + 1] = { (ch and (ch.full or ch.name)) or "?", b, k, m }
        end
    end
    table.sort(rows, function(a, b) return (a[2] + a[3] + a[4]) > (b[2] + b[3] + b[4]) end)
    local transit = 0
    for _, t in pairs(ns.db.transit or {}) do transit = transit + (t[id] or 0) end
    return rows, I.Listed(id), transit, ((ns.db.warband or {})[id] or 0)
end

-- ------------------------------------------------------------ queries
-- What the logged-in character has at hand (bags + bank + warband).
function I.Mine(id)
    local c = DBChar()
    if not c or not id then return 0 end
    return (c.bags[id] or 0) + (c.bank[id] or 0) + ((ns.db.warband or {})[id] or 0)
end

-- What a given character owns (bags + bank), from their last visit.
function I.CharCount(key, id)
    local c = (ns.db.inv or {})[key]
    if not c or not id then return 0 end
    return (c.bags[id] or 0) + (c.bank[id] or 0)
end

-- What the other characters own: total + detail { {name, qty}, ... }.
function I.Alts(id)
    local me = Key()
    local total, detail = 0, {}
    for key, c in pairs(ns.db.inv or {}) do
        if key ~= me then
            local n = (c.bags[id] or 0) + (c.bank[id] or 0)
            if n > 0 then
                total = total + n
                local ch = ns.db.chars[key]
                detail[#detail + 1] = { (ch and ch.name) or "?", n }
            end
        end
    end
    table.sort(detail, function(a, b) return a[2] > b[2] end)
    return total, detail
end

-- Quantity you have listed (all characters).
function I.Listed(id)
    local total = 0
    for _, c in pairs(ns.db.inv or {}) do total = total + ((c.owned or {})[id] or 0) end
    return total
end

-- Everything you own, item by item: { [id] = { bags, bank, mail, listed, warband, transit, total } }.
function I.AllStock()
    local out = {}
    local function Add(id, field, n)
        if not id or not n or n <= 0 then return end
        local e = out[id]
        if not e then e = { bags = 0, bank = 0, mail = 0, listed = 0, warband = 0, transit = 0, total = 0 }; out[id] = e end
        e[field] = e[field] + n
        e.total = e.total + n
    end
    for _, c in pairs(ns.db.inv or {}) do
        for id, n in pairs(c.bags or {}) do Add(id, "bags", n) end
        for id, n in pairs(c.bank or {}) do Add(id, "bank", n) end
        for id, n in pairs(c.mail or {}) do Add(id, "mail", n) end
        for id, n in pairs(c.owned or {}) do Add(id, "listed", n) end
    end
    for id, n in pairs(ns.db.warband or {}) do Add(id, "warband", n) end
    for _, t in pairs(ns.db.transit or {}) do for id, n in pairs(t) do Add(id, "transit", n) end end
    return out
end
function I.IsBound(id) return (ns.db.bound or {})[id] and true or false end

-- Total stock owned (all characters, banks, mail, in transit, listed): for restocking.
function I.Stock(id)
    local alts = I.Alts(id)
    return I.Mine(id) + alts + I.Listed(id) + I.Mail(id)
end

-- ------------------------------------------------------------ events
local ev = CreateFrame("Frame")
if ns.Profile then ns.Profile.Frame(ev, "Inventory") end
for _, e in ipairs({ "PLAYER_ENTERING_WORLD", "BAG_UPDATE_DELAYED", "BANKFRAME_OPENED", "BANKFRAME_CLOSED",
    "PLAYERBANKSLOTS_CHANGED", "PLAYERREAGENTBANKSLOTS_CHANGED", "AUCTION_HOUSE_SHOW", "OWNED_AUCTIONS_UPDATED",
    "MAIL_SHOW", "MAIL_INBOX_UPDATE", "MAIL_CLOSED", "MAIL_SEND_INFO_UPDATE", "PLAYER_INTERACTION_MANAGER_FRAME_HIDE" }) do
    pcall(ev.RegisterEvent, ev, e)
end
local queued
local function Changed()
    if queued then return end
    queued = true
    C_Timer.After(0.3, function() queued = false; ns.Fire("INVENTORY_CHANGED") end)
end
-- The mailbox's interaction type (PLAYER_INTERACTION_MANAGER_FRAME_HIDE): Forever does not always send
-- MAIL_CLOSED, and a mailbox still "open" for the addon would later read the emptied inbox.
local MAIL_INTERACTION = Enum and Enum.PlayerInteractionType and Enum.PlayerInteractionType.MailInfo or 17
local function MailClosed()
    -- Read once more only if the game still has the inbox (mail taken just before closing);
    -- an empty read here is the cleared inbox, not an empty mailbox: the last read stays.
    if mailOpen and GetInboxNumItems and (GetInboxNumItems() or 0) > 0 then I.ScanMail(); Changed() end
    mailOpen = false
end
ev:SetScript("OnEvent", function(_, event, arg1)
    if not ns.db then return end
    if event == "PLAYER_ENTERING_WORLD" or event == "BAG_UPDATE_DELAYED" then
        I.ScanBags()
        if bankOpen then I.ScanBank() end
        Changed()
    elseif event == "BANKFRAME_OPENED" then
        bankOpen = true
        C_Timer.After(0.3, function() I.ScanBank(); Changed() end)
    elseif event == "BANKFRAME_CLOSED" then
        I.ScanBank()
        bankOpen = false
    elseif event == "PLAYERBANKSLOTS_CHANGED" or event == "PLAYERREAGENTBANKSLOTS_CHANGED" then
        I.ScanBank(); Changed()
    elseif event == "MAIL_SHOW" then
        mailOpen = true
    elseif event == "MAIL_SEND_INFO_UPDATE" then
        -- An attachment added or removed: keep the list (see CaptureSend).
        sendItems = ReadSendItems()
    elseif event == "MAIL_CLOSED" then
        MailClosed()
    elseif event == "PLAYER_INTERACTION_MANAGER_FRAME_HIDE" then
        if arg1 == MAIL_INTERACTION then MailClosed() end
    elseif event == "MAIL_INBOX_UPDATE" then
        -- Read right away, while the mailbox is open: a read put off could come after it closes and miss
        -- the last item taken. Reading is cheap; the redraw is batched (Changed).
        I.ScanMail(); Changed()
    elseif event == "AUCTION_HOUSE_SHOW" then
        if C_AuctionHouse and C_AuctionHouse.QueryOwnedAuctions then
            C_Timer.After(0.5, function() pcall(C_AuctionHouse.QueryOwnedAuctions, {}) end)
        end
    elseif event == "OWNED_AUCTIONS_UPDATED" then
        local c = DBChar()
        if not c or not C_AuctionHouse.GetNumOwnedAuctions then return end
        c.owned = {}
        for i = 1, C_AuctionHouse.GetNumOwnedAuctions() do
            local a = C_AuctionHouse.GetOwnedAuctionInfo(i)
            -- status 0 = listed, 1 = sold (waiting for the mail)
            if a and a.itemKey and a.itemKey.itemID and (a.status == nil or a.status == 0) then
                c.owned[a.itemKey.itemID] = (c.owned[a.itemKey.itemID] or 0) + (a.quantity or 1)
            end
        end
        Changed()
    end
end)

-- Profiling (/ipg perf): heavy functions called outside timed events.
if ns.Profile then
    I.ScanBags = ns.Profile.Wrap("Inventory:ScanBags", I.ScanBags)
end
