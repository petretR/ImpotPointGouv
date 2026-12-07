# Changelog

All notable changes to ImpotPointGouv. Newest first.
Every pull request adds its lines under **Unreleased**; a release pull request turns that section into the new version.

## [Unreleased]

### Added
- Item tooltips: for an item you bought at the AH, your average price per unit and how many you bought; if you still hold some, the lowest price to sell them at a profit (after the AH cut); and the AH price now with the difference in %. Option "Your AH buy price in item tooltips".
- Options: "Use the game's font", in case some labels or buttons show no text (some pills, Setup guide).
- **Queue** button in the profession window, above Create All, with its own quantity box (the game's box stops at what your bags can make): adds the selected recipe to the craft queue that many times. The box remembers the last number.
- Craft queue: type how many of each recipe you want (Enter to apply, 0 removes it) instead of clicking − and +.
- Options › Legacy talents: **Bartering rank** (5 % off vendor prices per rank). Reagents bought from a vendor cost that much less in margins and in the shopping list.
- Overview: the chart is now Net worth, with Gold and Stock toggles. Gold alone is your gold over time as before; Stock alone the value of everything in stock; both stack them, gold at the bottom and stock above in another colour, the top line being your net worth, and the tooltip gives the total and each part. The stock value is recorded once an hour from now on (it can't be rebuilt for the past): before its first recording the chart shows the gold alone. Reset all data erases it. AH profit stays a view of its own.
- Lists: favorite recipes. Right-click a recipe in Cooking or Alchemy, "★ Add to favorites" (recipes starred in the game's profession window count too). These lists then show only your favorites and their materials; the "★ Favorites" pill shows every recipe again.
- Lists: a search box at the top of the left menu. The results replace the list: items of your lists whose name matches, then any other item with a price on your realm (accents ignored).
- Item search: the magnifier in the window header (or `/ipg search`) finds any item with a price on your realm as you type, accents ignored, with its price and 7-day change. Enter or click opens its price history; shift-click an item to search it.
- Item search: the magnifier in the window header (or `/ipg search`) finds any item with a price on your realm as you type, accents ignored, with its price and 7-day change. Enter or click opens its price history; shift-click an item to search it.
- Mailbox, Send tab: "Gold on your characters" shows how much gold each of your characters has (as of their last login), richest first, with the total. Click one to send to it. The window is a little taller and shows more bag items.
- Scroll bars on every scrolling list (Lists and its menu, Stock, Market, History, the craft advisor, the queue, the mailbox and its Send tab, Disenchant, the vendor list): they show where you are, drag the bar or click the track to jump.
- Settings: Master Chef rank (WoW Forever Legacy talent, 0 to 5). Cooking margins, Queue profitable and the Cooking leveling route count its extra results on average (+10 % per rank).
- Mail: rules, like TSM's mailing operations. A rule sends a kind of item (Leather, Herb, Food & Drink, Flask… the game's item types), the items you crafted, one of your lists or one item to one of your characters, keeping a number on the sender. In the Send tab, "By rules" selects everything that matches for the recipient with the most items; check and Send. "Rules…" opens the editor (first matching rule wins, a character never mails itself).
- Overview: the Sales card splits your AH sales by origin: farmed or looted, trading profit (resold minus what you paid) and crafted; hover for the detail. Rebuilt from the logs already kept (oldest units sold first, mail between your characters keeps the origin, a craft uses up its reagents); items owned before tracking count as farmed.
- Mail: "Collect expired" button next to Collect gold, to take back the items of expired and cancelled auctions (sales and other mail stay).
- Mail: send part of a stack. Click the quantity of a checked item to type it, or use Shift with − / +; the addon splits the stack into a free bag slot when you send.
- Lists: the Cooking list filters foods by buff (Strength, Agility, Stamina, Intellect, Spirit, AP, SP, HP, Misc), read from each food's tooltip so Forever's own foods are covered.

### Changed
- Stock tab: the Where column is gone (the tooltip still says where each item is), and the filters are All and Watched. Right-click an item, Watch, to follow its profit in the Watched list (empty at first). There, Bought at is the average price you paid for the units you still hold (purchases followed until you sell them, at the AH or to a vendor, oldest first), Profit what the item is worth now minus what it cost: the price paid for the units you bought, 0 for those you looted or crafted, and the AH deposits lost on expired or cancelled listings. Gain is the % on the units bought at the AH only: their value now minus what they cost (with their share of the deposits), over that cost; looted, crafted and vendor-bought units don't count in it. The line at the top adds it all up. Three pills next to the filters pick the AH price the Watched list uses: 5 days (median of the last 5 days' usual price), Today (today's usual price) or Now (the lowest listing at your last scan), and the "worth" line follows it; All keeps the cautious value.
- Lists › Enchanting: every enchanting recipe (not only the enchants specs use), highest level first, with its level before its name. Two rows of filters replace the role buttons: the part (Chest, Bracer, Gloves, Boots, 2H Weapon, Weapon, Shield, Off-Hand, Cloak, and Other for the oils, wands and rods), then the stat (Strength, Agility, Stamina, Intellect, Spirit, SP, HP, as on Cooking, then Stats, Defense, Misc). Only the stats the chosen part has are shown, and both rows shrink to fit the list. Hovering an enchant shows its effect (+15 Agility).
- Queue profitable and Today: crafted gear needs your own sales to count as demand. The market's "sold per day" counts every auction that disappears, and crafted gear expires a lot (leveling crafts posted again and again), so without a sale of your own it only gets one test craft.
- Settings › Modules: the Lists, Market and Stock tabs can be turned off, so the window only shows what you use. The Stock tab starts off (turn it on there); the Overview's "Stock value" card keeps its total either way, and opens the tab when it is on. Scans and price history keep running for a tab that is off.
- Characters is no longer a tab: the Characters button at the top right of Settings opens it, and "← Settings" goes back. `/ipg chars` and the minimap menu still open it.
- Repost advice moved out of the chat. When you post an item that keeps expiring, Auctionator's "Post anyway?" confirmation (the one it shows when a vendor pays more) now also says to wait ("Expired 2× in a row: wait 2 days before posting it again") or to vendor it. The item tooltip at the AH and at vendors shows the same advice in one line. The message fits in two lines, so it no longer runs under the dialog's buttons. A single expiry no longer shows any advice: an auction often expires once (undercut, quiet hours).
- Queue profitable: a craft for the AH needs real demand. It is skipped when the AH buys less than 1 a day (yours or the market's sales, setting) or when more than 7 days of sales are listed (setting); an item with no data gets one test craft, marked "test". Crafts are queued by expected profit per day, so a big margin on an item nobody buys no longer fills the queue. The message also counts the recipes left out because they earn less than your minimum profit or margin (reagents count at their market price, so selling them raw pays as much).
- Market › Farm: what is worth farming now, for your characters. Raw materials anyone can loot (cloth, meat & fish, elemental) or your gathering professions collect (Skinning, Mining, Herbalism), plus the reagents of your recipes; rare drops, anything a recipe makes (Golden Rod, bolts…) and enchanting mats are left out. Columns: price, sold per day, 7-day trend against the 30-day usual price, and your gold per hour where you farmed it (loot log and time per zone). Rising prices with falling stock are marked "farm now". Right-click a row for its Wowhead link. (The link popup adds itself to the game's popup list without replacing it, so Blizzard popups, the Esc menu and vendors are not tainted.)
- Routine becomes **Today**: one list of the crafts worth doing right now, by profession. Only recipes your characters know, profitable at current prices (after the AH cut) and that the market actually buys (the queue's demand check); for each, its profit per craft, expected profit per day, and how many times the character who knows it can make it with the materials they hold (vendor materials never limit it). Each recipe lists only the characters who know it (not every character with the profession). Click a craft to see its AH materials: per craft, what you hold and what to buy, with the price. What you can make right now comes first; the rest is dimmed. The list is evaluated again when prices, your recipes or the settings change. It never opens by itself; the header button or `/ipg today` opens it. The vendor bar stays: at a vendor, an item you uncheck in the "Sell to vendor" list is kept for good (Settings › Data shows how many and can forget them), and "Keep them" works with everything unchecked.
- Price history: new storage. Every item now keeps a daily summary for 30 days (lowest, usual and highest price, quantity listed, units within 10 % of the lowest, estimated units sold), then one per week for a year. Items in your lists keep every scan for 7 days and a daily summary for 6 months. Your existing history is converted once at the first login (a full game restart is needed after updating).
- Price history: every profession item is now kept in detail (every scan for 7 days, a daily summary for 6 months): what any recipe makes, its recipe item and its materials, for every profession, plus items in your lists.
- Sold/day now shows for items in no list after a day with two scans or more, so most leveling-route steps get one. A full scan that no longer sees an item counts its units as gone.
- Usual and market prices use the median of each day's lowest prices instead of the day's last reading, so one cheap listing moves them less.
- Price history window: hover shows the usual price, the highest of the day's lowest prices and the units within 10 % of the lowest; long ranges show weekly points.
- AH: a full scan no longer drops the listings whose item the game had not loaded yet (they came back without quantity or price, mostly right after login): it waits for them, like Auctionator. Each scan logs how many auctions it read; one far below the usual size is flagged partial in the AH bar and does not mark unseen items as sold out, nor count them as sales in the Market tab.
- AH: the Scan button always runs a full scan. It no longer falls back to a scan of your professions' items when the server does not answer; it waits up to 5 min, and an answer that comes later is still recorded.
- Queue profitable: only recipes earning at least 2s per craft by default (setting). A new craft starts with one stack at most, sized on what the AH sells per day; a batch that sells out within 2 h doubles the next one, one that mostly comes back is halved, and a single item never goes above 5 stacks.
- Lists: By recipe / Flat list moved next to the Auctionator button.
- Leveling route: clicking an alternative uses that recipe for the step's skill range. "Reset my choices" clears these picks.

### Removed
- AH: the Buy reagents, Post and Cancel undercut buttons next to Scan, and the "Selling at the AH" settings that went with them. Buying and posting stay with the AH or Auctionator; the addon keeps the shopping list and the prices. The AH bar shrinks to one compact row: the Scan button and its status line. The "click Scan" reminder is gone: the bar already says how long ago the last full scan was.

### Fixed
- Since the font change, every text fell back to the game font (the font objects' SetFont returns nothing, read as a failure), and the shopping list's ✓ showed as an empty box. The addon font is back; the ✓ marks are now the game's ready-check icon, drawn with any font, and the rule delete button uses ×.
- The Queue button did not appear in the profession window, and opening the window raised a Lua error (`attempt to call global 'QueueButton'`) that stopped the rest of the advisor setup.
- Labels and buttons left blank (Market "All" and "AH flip", "Setup guide"…): every text now uses one font object per size, set again once in the world, which redraws them all.
- Lua error every minute in instances (Track.lua:244, "attempt to perform boolean test on a secret boolean value"): the 12.x client can return the AFK flag and the level as secret values there. They are now checked with `issecretvalue` (new `ns.Plain`) before being tested.
- Stock tab: the mail count could be wiped again when the game closed the mailbox without its MAIL_CLOSED event (seen on Forever): the mailbox now also ends with the interaction window's close event. The last item taken just before closing the mailbox is no longer left counted in the mail (the inbox is read right away instead of 1.5 s later).
- Stock tab (Watched list) and the trading split: once the loot or gold log was full (each new entry drops the oldest one), their figures stopped following new purchases and sales until a /reload. The cache now also follows the newest entry of each log.
- Morning full scans were flagged as partial ("206142 auctions read, usually ~375637"): the AH has half as many listings at 9 am as at night. A scan is now judged on the number of different items listed (about 7 000 at any hour) and on listings the game never sent; the listing count only flags an answer far below even a morning scan.
- Stock tab and restocking: items waiting in the mail were never counted. The mailbox was read again as it closed, when the game has already emptied its copy, which wiped the count; it is now read only while open. Open each character's mailbox once to count what it holds. Items you mail to one of your characters now count right away ("In the mail to your characters"): the recipient was compared with the first name only ("Jean"), never with the full name ("Jean Banque"), so nothing was counted until the alt opened its mailbox. The Stock tooltip also names each character by its full name.
- Wrong materials for three crafted items when no character had opened their profession: Enchanted Leather counted a Greater Eternal Essence instead of a Lesser one, Flask of Supreme Power lacked its 10 Mountain Silversage, and Major Healing Potion used the Classic recipe instead of Forever's (1 Golden Sansam, 3 Soothing Spices). The recipe data now comes before the hand-written recipes, and a test keeps the two in agreement.
- AH sales collected from the mail were sometimes recorded as plain mail (13 g of Rugged Leather sales showed as "Mail"): when the game adds up several mails in one gold change, any of the expected mails can make up the sum, not only the first ones.
- Coins looted after a visit to the mailbox were filed as mail income (the mailbox stayed "open" for the addon when the game did not send its close event): looting now wins, closing any interaction window ends the mailbox, vendor or AH context, and a coin message corrects a guessed "mail".
- Some pills had no label (Market "All" and "AH flip", Cooking "All", "Agility", "Intellect"): the font files are loaded at start and every label is drawn again once in the world and when the window first opens.
- Mail: an item right-clicked from the bags while the mailbox is open went into the game's hidden send form, where you could not see or remove it. It now shows checked in the Send tab like the others; right-click a row to remove it.
- AH purchases by buyout were sometimes logged under the wrong item (the last one searched, e.g. the item Auctionator looked up while you posted). The item now comes from the listing you bought.
- Overview: Top AH sales lists 5 items, so the last one no longer runs into the version number.
- Price history: the chart tooltip showed "Listed" twice.
- Craft queue: one refresh after a series of bag changes instead of one per change (selling 20 items at a vendor froze the game 50 ms each time).
- Setup guide: a profession just learned (skill under 5, e.g. Cooking 1 on a new alt) no longer asks to be opened; levelling it opens the window anyway.
- Mail, Send tab: clicking one of your characters under "To" now enables the Send button right away (it stayed greyed until something else changed).
- Lists: the 7-day bars are proportional to the price, so a 10 % drop no longer looks like a crash; days without a scan show as a faint dash.
- Lists, cooldown view: the Cooldown and Per day columns no longer overlap.
- Lists: an item with nothing to do shows "normal" in the Verdict column (with the reason in its tooltip) instead of a blank, and the green count next to a list says what it counts when you hover it (items under their usual price).
- Lists: BUY and SELL need prices from at least 5 days of the last week. With only 2 or 3 days of scans (or scans that missed listings, before the full scan fix), the "usual" price was too high and almost everything showed BUY; the tooltip now says it is cheap today but needs more scans.
- Lists: a crafted item is no longer marked FARM. When nobody sells it, it shows CRAFT if one of your characters knows the recipe (a chance to sell it), otherwise nothing; FARM stays for materials. The verdict reasons are translated.
- The addon no longer touches the game's own popup and Esc tables. Writing into them made the game treat its own code as coming from the addon, so it blocked protected actions: buying a bank tab, cancelling a logout, the Esc menu while casting, selling at a vendor. The addon's windows close on Esc by themselves, and its confirmations (new list, reset) use its own dialog.
- Market › Vendor flip: only real flips. A listing must be at least 10 % under the vendor price, and the flip worth 5 s or more; before, 1 copper under the vendor price counted, so the tab filled with gear dumped a few copper under it (7 c on a 26 s item).
- Profession window: when ForeverRecipes is loaded (it now shows its own profit in the recipe list), the addon's profit next to each recipe stays off so the two no longer overlap. `/ipg profit` turns it back on.
- Mail: AH sales collected together (the game sometimes adds up the gold of several mails before telling the addon) were recorded as plain mail money, so they were missing from Sales and Top AH sales. Each one is recorded as a sale with its item now. Sales already recorded as mail money stay as they are.
- Mail: sending part of a stack for two different items at once now splits them one after the other, so the game does not refuse the second split.
- Mail: the "Collect only" buttons no longer try to take items when your bags are full (they waited 4 s on each mail); they take the gold and stop.
- Overview: the Stock value card now matches the Stock tab. It updates when your bags change and when the game loads item prices it did not have yet.
- Leveling route showed recipes as Known after you looked at someone else's profession (a link, guild or NPC window). Those recipes are no longer saved, and the wrong ones are cleaned up at login or when you next open your own profession window.
- Item names that never appeared or blinked every few seconds in Lists, Market and Stock; prices next to recipes in the profession window no longer redraw constantly.

## [1.0.0] - 2026-11-23

First stable release: everything up to 0.25.0, now developed by two maintainers through reviewed pull requests.

### Added
- CI on every pull request: Lua 5.1 syntax check, toc check, smoke tests in English and French (`tests/run.lua`).
- `CONTRIBUTING.md`: branches, pull requests, changelog, versioning and release process.
- Release notes are taken from this changelog.

## [0.25.0] - 2026-11-23

### Added
- Leveling route: choose how crafts are sold (AH, Merchant, Disenchant, or the best of several); disenchant values from Auctionator's Classic table.
- Price history window: lowest and market price per scan, units gone and newly listed, ranges from 1 day to All; merged with the 0.24.0 price card. `/ipg item` and `/ipg price` open it.
- Lists: Cooking and Alchemy recipe lists, sortable columns, cooldown and profit-per-day columns for daily cooldowns.
- `/ipg perf` profiler.

### Changed
- Recipe data comes from ForeverMaster: Forever skill thresholds and yields for all 2,160 recipes.
- Crafts that make 2 count as 2, cooldown recipes leave the route, a recipe is paid for once.
- Merchant materials count in recipe costs.
- Realm lookup worked out once per session; data saved under an empty realm name is merged back.

### Fixed
- Market tab freezes (realm lookup, refresh loops, caches).

## [0.24.0] - 2026-11-20

### Added
- Price card: price curve, usual-price band, vendor price line, four key numbers, volatility. Opens on click in Lists, Market and Stock, and with `/ipg price`.

## [0.23.1] - 2026-11-20

### Fixed
- Prices and scans are kept when `GetRealmName()` returns an empty string (Forever 1.60.1).

## [0.23.0] - 2026-11-18

### Added
- Stock tab: everything you own on every character, valued at AH or vendor price, sortable.
- Market: Vendor crafts filter, recipes that sell to a vendor for more than their materials cost.

### Changed
- Leveling route shows the gold balance signed: − when a step costs, + when it earns.

## [0.22.3] - 2026-11-18

### Added
- Mail: choose how many stacks to send.

## [0.22.2] - 2026-11-18

### Fixed
- Mail tooltips show the real bag item, next to the window.

## [0.22.1] - 2026-11-18

### Changed
- Best route rows redesigned: skill gauge, source pills, folded alternatives.

### Fixed
- Mail collection waited up to 5 s per mail when several AH sales were identical.

## [0.22.0] - 2026-11-17

### Added
- Best leveling route per profession, with close alternatives and trainer cost capture.
