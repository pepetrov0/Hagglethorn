-- Self-check outside the game, not in the TOC: lua5.1 test.lua
-- A fake auction house drives the real addon: tabs, search, buy and sell.
local noop = function() end
local frames, labels = {}, {}

local function Widget(name)
	local w = { shown = true, scripts = {}, text = "", name_ = name }
	function w:SetScript(k, v) self.scripts[k] = v end
	function w:HookScript(k, v)
		local old = self.scripts[k]
		self.scripts[k] = old and function(...) old(...) v(...) end or v
	end
	function w:Show() self.shown = true end
	function w:Hide() self.shown = false end
	function w:Click() if self.scripts.OnClick then self.scripts.OnClick(self) end end
	function w:IsShown() return self.shown end
	w.IsVisible = w.IsShown
	function w:SetText(t)
		self.text = tostring(t)
		if self.scripts.OnTextChanged then self.scripts.OnTextChanged(self) end
	end
	w.SetNumber = w.SetText
	function w:GetText() return self.text end
	function w:SetTexture(t) self.texture = t end
	function w:GetNumber() return tonumber(self.text) or 0 end
	function w:GetName() return self.name_ end
	function w:SetID(id) self.id = id end
	function w:GetID() return self.id end
	function w:SetPoint(...) self.point = { ... } end
	function w:GetPoint() return unpack(self.point) end
	function w:Enable() self.enabled = true end
	function w:Disable() self.enabled = false end
	function w:CreateTexture() return Widget() end
	function w:CreateFontString()
		labels[#labels + 1] = Widget()
		return labels[#labels]
	end
	w.level, w.children = 0, {}
	function w:GetParent() return self.parent end
	function w:GetFrameLevel() return self.level end
	function w:SetFrameLevel(l) self.level = l end
	function w:GetChildren() return (table.unpack or unpack)(self.children) end
	return setmetatable(w, { __index = function() return noop end })
end

local sellItem, sellId, vendor = nil, 1, 0
function CreateFrame(_, name, parent, template)
	-- this template looks its textures up by name
	assert(name or template ~= "UIPanelButtonTemplate2", "UIPanelButtonTemplate2 needs a name")
	local f = Widget(name)
	frames[#frames + 1] = f
	f.parent = parent
	if parent and parent.children then parent.children[#parent.children + 1] = f end
	if name then _G[name] = f end
	if template == "GameTooltipTemplate" then function f:GetItem() return sellItem, "item:" .. sellId .. ":" .. sellItem end end
	if template == "UICheckButtonTemplate" then _G[name .. "Text"] = Widget() end
	if template == "FauxScrollFrameTemplate" then _G[name .. "ScrollBar"] = Widget() end
	if template == "AuctionSortButtonTemplate" then _G[name .. "Arrow"] = Widget() end
	return f
end

AuctionFrame = Widget()
AuctionFrame.numTabs = 3
for i = 1, 3 do _G["AuctionFrameTab" .. i] = Widget() end
for _, part in ipairs({ "TopLeft", "Top", "TopRight", "BotLeft", "Bot", "BotRight" }) do _G["AuctionFrame" .. part] = Widget() end
function PanelTemplates_SetTab() end
function MoneyInputFrame_GetCopper(f) return f.copper or 0 end
function MoneyInputFrame_SetCopper(f, v) f.copper = v; f.changed() end
function MoneyInputFrame_SetOnValueChangedFunc(f, fn) f.changed = fn end
function PanelTemplates_SetNumTabs(f, n) f.numTabs = n end

local noPopup
local clock = 0
GetTime = function() return clock end
local log, popup, posted, money = {}, nil, nil, 100000
DEFAULT_CHAT_FRAME = { AddMessage = function(_, m) log[#log + 1] = m end }
StaticPopupDialogs = {}
StaticPopup_Show = function(which, a, b, data) if noPopup then return end popup = { which = which, data = data } return popup end
local clicked = false
local function Accept()
	local dialog, data = StaticPopupDialogs[popup.which], popup.data
	popup, clicked = nil, true
	dialog.OnAccept(nil, data)
	clicked = false
end
local function Click(name)
	clicked = true
	_G[name]:Click()
	clicked = false
end
ITEM_QUALITY_COLORS = { [1] = { r = 1, g = 1, b = 1 } }
ALL = "All"
GetCVarBool = noop
RESET = "Reset"
UnitLevel = function() return 80 end
GetAuctionInvTypes = function() return "HEAD", true end
HEAD = "Head"
GetAuctionItemClasses = function() return "Weapon", "Trade Goods" end
GetAuctionItemSubClasses = function() return "Cloth", "Metal" end
ERR_AUCTION_BID_PLACED, ERR_ITEM_NOT_FOUND = "Bid accepted.", "Item not found."
strtrim = function(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
for _, fn in ipairs({ "PanelTemplates_EnableTab", "StaticPopup_Hide", "FauxScrollFrame_Update",
	"FauxScrollFrame_SetOffset", "UIDropDownMenu_Initialize", "UIDropDownMenu_SetWidth", "UIDropDownMenu_SetText",
	"ClearCursor", "PanelTemplates_TabResize", "FauxScrollFrame_OnVerticalScroll", "MoneyFrame_SetType", "MoneyFrame_Update",
	"FilterButton_SetType", "PlaySound", "SetCVar" }) do _G[fn] = noop end
function hooksecurefunc(name, hook)
	local old = _G[name] or noop
	-- hook first: the game answers a query later, while the fake house does so at once
	_G[name] = function(...) hook(...) old(...) end
end
local menus, texts = {}, {}
UIDropDownMenu_Initialize = function(f, fn) menus[f:GetName()] = fn end
UIDropDownMenu_SetText = function(f, t) texts[f:GetName()] = t end
UIDropDownMenu_CreateInfo = function() return {} end
FauxScrollFrame_GetOffset = function() return 0 end
GetCoinTextureString = tostring
GetMoney = function() return money end
UnitName = function() return "Me" end
GetItemInfo = function(name) name = name:gsub("^item:%d+:", "") return name, "item:1:" .. name, 1, 1, 1, "", "", 20, "", "", vendor end
GetItemCount = function() return 40 end
GetAuctionSellItemInfo = function() if sellItem then return sellItem, "tex", 10, 1 end end
CalculateAuctionDeposit = function() return 5 end
ERR_AUCTION_STARTED = "Auction created."
local listed = {}
StartAuction = function(...) assert(clicked, "blocked: no click"); posted = { ... }; listed[#listed + 1] = posted end
local rightClickSells
SetAuctionsTabShowing = function(on) rightClickSells = on end
GetContainerNumSlots = function(bag) return bag == 0 and 1 or 0 end
GetContainerItemLink = function() return "item:1:Linen Cloth" end
GetContainerItemInfo = function() return "tex", 5, false end
PickupContainerItem = noop
ClickAuctionSellItemButton = function() sellItem = "Linen Cloth" end

-- the fake house: name, count, buyout, owner, item id (1 if left out); 50 per page
local house, page, queried = {}, 0, false
CanSendAuctionQuery = function() return true end
local function Matches()
	local out = {}
	for _, a in ipairs(house) do
		if a[1]:lower():find(queried:lower(), 1, true) then out[#out + 1] = a end
	end
	return out
end
local events
local function Fire(...) events.scripts.OnEvent(events, ...) end
local asked
QueryAuctionItems = function(name, ...) asked = { ... }; queried, page = name, asked[6]; Fire("AUCTION_ITEM_LIST_UPDATE") end
GetNumAuctionItems = function()
	local n = #Matches()
	return math.max(0, math.min(50, n - page * 50)), n
end
GetAuctionItemInfo = function(_, i)
	local a = Matches()[page * 50 + i]
	return a[1], "tex", a[2], 1, true, 1, 1, 1, a[3], 0, nil, a[4]
end
GetAuctionItemLink = function(_, i)
	local a = Matches()[page * 50 + i]
	return "item:" .. (a[5] or 1) .. ":" .. a[1]
end
local bids, lose, mute = {}, 0, false -- lose: how many of the next bids fail
PlaceAuctionBid = function(_, i, price)
	assert(clicked, "blocked: no click")
	local a = Matches()[page * 50 + i]
	assert(a[3] == price and a[4] ~= "Me")
	bids[#bids + 1] = a
	for j, b in ipairs(house) do if b == a then table.remove(house, j) break end end
end

local ns = {}
assert(loadfile("Hagglethorn.lua"))("Hagglethorn", ns)
local driver, rival = frames[1], frames[2]
events = frames[#frames]

-- pricing
local list = { { count = 20, buyout = 2000, owner = "A" }, { count = 1, buyout = 50, owner = "B" },
	{ count = 5, buyout = 100, owner = "Me" }, { count = 5, buyout = 0, owner = "C" } }
local function Item(...)
	local stacks = {}
	for i, a in ipairs({ ... }) do stacks[i] = ns.Pack(a[1], a[2]) end
	stacks.dirty = true
	return stacks
end
local picks, got, cost = ns.Plan(Item({ 20, 2000 }, { 1, 50 }), 2)
assert(#picks == 1 and got == 20 and cost == 2000) -- the large stack covers it alone
picks, got, cost = ns.Plan(Item({ 1000, 2000000000 }), 1)
assert(got == 1000 and cost == 2000000000) -- the largest stack and price survive packing
picks, got, cost = ns.Plan({ ns.Pack(1000, 2147483647, 2047) }, 1)
assert(got == 1000 and cost == 2147483647) -- with the page as well
-- cheapest per unit first, however small the difference
picks, got, cost = ns.Plan(Item({ 20, 200000 }, { 1, 9900 }, { 1, 9800 }), 22)
assert(#picks == 3 and picks[1] == ns.Pack(1, 9800) and picks[2] == ns.Pack(1, 9900) and got == 22 and cost == 219700)
-- a tie goes to the larger stack
picks = ns.Plan(Item({ 1, 1000 }, { 2, 2000 }), 2)
assert(#picks == 1 and picks[1] == ns.Pack(2, 2000))
-- and only while it fits in what is missing
picks, got = ns.Plan(Item({ 1, 100 }, { 1, 100 }, { 20, 2000 }), 1)
assert(#picks == 1 and got == 1)
picks, got = ns.Plan(Item({ 1, 100 }, { 1, 100 }, { 20, 2000 }, { 20, 2000 }), 22)
assert(#picks == 3 and got == 22)
-- extras are only taken when they are a bargain
picks, got, cost = ns.Plan(Item({ 1, 100 }, { 200, 19800 }), 1)
assert(#picks == 1 and got == 1 and cost == 100)
picks, got, cost = ns.Plan(Item({ 5, 100 }, { 20, 800 }, { 1, 90 }), 6)
assert(#picks == 2 and got == 6 and cost == 190)
picks, got, cost = ns.Plan(Item({ 10, 900 }, { 20, 1000 }), 10)
assert(#picks == 1 and got == 20 and cost == 1000)
-- a larger stack can complete the cheaper ones
picks, got, cost = ns.Plan(Item({ 20, 200 }, { 20, 220 }, { 5, 250 }), 25)
assert(#picks == 2 and got == 40 and cost == 420)
assert(#ns.Plan(Item({ 1, 100 }), 0) == 0 and #ns.Plan(Item(), 5) == 0)
-- at the same unit price, the smallest that covers it
picks, got = ns.Plan(Item({ 20, 2000 }, { 5, 500 }), 1)
assert(#picks == 1 and got == 5)
picks, got = ns.Plan(Item({ 1, 100 }, { 20, 2000 }), 50)
assert(#picks == 2 and got == 21) -- not enough for sale: all of it
local function Price(auctions, size, me)
	local best, cut = ns.Undercut(auctions, me)
	return ns.SellPrice(best, cut, size)
end
assert(Price(list, 10, "Me") == 200) -- my own is cheapest: match it
assert(Price(list, 10, "X") == 198) -- 1% under
assert(Price({ { count = 20, buyout = 100, owner = "A" } }, 20, "Me") == 99) -- cheap items keep 1%
assert(Price({ { count = 1, buyout = 1000, owner = "A" } }, 1, "Me") == 990) -- where 1% reaches 10 copper
assert(Price({ { count = 2, buyout = 100000, owner = "A" } }, 20, "Me") == 999800) -- never more than 10 copper per unit
assert(Price({}, 1, "Me") == nil)

-- run queued queries; answer each bid
local function Run()
	for _ = 1, 2000 do
		if not driver.shown then return end
		local before = #bids
		driver.scripts.OnUpdate(driver, 0.1)
		if popup and popup.which == "HAGGLETHORN_BUY" then Accept() end
		if #bids > before and not mute then
			if lose > 0 then
				lose = lose - 1
				Fire("UI_ERROR_MESSAGE", ERR_ITEM_NOT_FOUND)
			else Fire("CHAT_MSG_SYSTEM", ERR_AUCTION_BID_PLACED) end
		end
	end
	error("job never finished")
end

AuctionFrame.level = 99 -- and the addon's frames end up below it
Fire("AUCTION_HOUSE_SHOW")
assert(AuctionFrame.numTabs == 5)
local arrange = frames[4] -- the Buy panel
assert(arrange.level == 100 and arrange.children[1].level > 99) -- lifted above the window, or it takes every click
assert(not AuctionFrameTab1.shown and not AuctionFrameTab2.shown)
assert(AuctionFrameTopLeft.texture == "Interface\\AuctionFrame\\UI-AuctionFrame-Browse-TopLeft") -- opens on Buy

-- Reset is greyed out until there is something to clear
local reset
for _, f in ipairs(frames) do if f.text == RESET then reset = f end end
assert(reset.enabled == false)
HagglethornSearch:SetText("x")
assert(reset.enabled)
reset:Click()
assert(reset.enabled == false)
HagglethornFilter1:Click()
assert(reset.enabled)
reset:Click()
assert(reset.enabled == false)

-- buy: 60 pages' worth of other stacks in front of the cheap ones
for i = 1, 60 do house[#house + 1] = { "Copper Ore", 1, 500, "A" } end
house[#house + 1] = { "Copper Ore", 10, 1000, "B" }
house[#house + 1] = { "Copper Ore", 5, 400, "C" }
house[#house + 1] = { "Copper Ore", 5, 10, "Me" }
house[#house + 1] = { "Copper Ore Bar", 1, 1, "A" }
AuctionFrameTab4:Click()
HagglethornSearch:SetText("copper ore")
HagglethornSearchButton:Click()
Run()
assert(asked[7] == nil and asked[8] == nil) -- unfiltered means nil, not 0
HagglethornQuantity:SetNumber(15)
assert(HagglethornBuyButton.enabled)
Click("HagglethornBuyButton")
Run()
assert(#bids == 2 and bids[1][3] + bids[2][3] == 1400)
assert(log[#log]:find("Bought 15 x item:1:Copper Ore for 1400.", 1, true))
local function Rows()
	local out = {}
	for _, f in ipairs(frames) do
		if rawget(f, "entry") and f.shown then out[#out + 1] = f end
	end
	return out
end
for _, f in ipairs(Rows()) do -- the row drops the stacks just bought, and never counts my own
	if f.entry.name == "Copper Ore" then
		assert(f.entry.available == 60 and #f.entry == 60)
	end
end

-- the cheapest on the page is offered first, wherever it is listed
house, bids = { { "Copper Ore", 1, 300, "A" }, { "Copper Ore", 1, 100, "B" }, { "Copper Ore", 1, 200, "C" } }, {}
HagglethornSearchButton:Click()
Run()
HagglethornQuantity:SetNumber(3)
Click("HagglethornBuyButton")
Run()
assert(#bids == 3 and bids[1][3] == 100 and bids[2][3] == 200 and bids[3][3] == 300)
for i = 1, 60 do house[i] = { "Copper Ore", 1, 500, "A" } end

-- cancelling the question buys nothing
house[#house + 1] = { "Copper Ore", 2, 100, "D" }
HagglethornSearchButton:Click()
Run()
bids = {}
HagglethornQuantity:SetNumber(1)
Click("HagglethornBuyButton")
for _ = 1, 100 do
	if popup then break end
	driver.scripts.OnUpdate(driver, 0.1)
end
for _ = 1, 200 do if driver.shown then driver.scripts.OnUpdate(driver, 1) end end
assert(driver.shown) -- an open question never times out
StaticPopupDialogs.HAGGLETHORN_BUY.OnCancel()
popup = nil
assert(not driver.shown and #bids == 0 and HagglethornBuyButton.enabled)

-- a bid someone else beat us to does not count: the next cheapest takes its place
bids, lose = {}, 1
HagglethornQuantity:SetNumber(3)
Click("HagglethornBuyButton")
Run()
assert(#bids == 4 and bids[1][3] == 100 and log[#log]:find("Bought 3 x item:1:Copper Ore for 1500.", 1, true))

-- nor does one that is gone before we get to it
house[#house + 1] = { "Copper Ore", 2, 100, "D" }
HagglethornSearchButton:Click()
Run()
table.remove(house)
bids = {}
HagglethornQuantity:SetNumber(2)
Click("HagglethornBuyButton")
Run()
assert(#bids == 2 and log[#log]:find("Bought 2 x item:1:Copper Ore for 1000.", 1, true))

-- and it ends once nothing is left
house, bids = {}, {}
Click("HagglethornBuyButton")
Run()
assert(#bids == 0 and log[#log]:find("Nothing bought.", 1, true))

-- headers sort, and reverse on a second click
house = { { "Ore B", 1, 100, "A" }, { "Ore A", 3, 900, "A" } }
HagglethornSearch:SetText("ore")
HagglethornSearchButton:Click()
Run()
local function First()
	HagglethornQuantity:SetNumber(1)
	return Rows()[1].entry.name
end
assert(First() == "Ore A") -- same rarity: by name
HagglethornBuyHeader5:Click()
assert(First() == "Ore B")
HagglethornBuyHeader5:Click()
assert(First() == "Ore A")

-- another item starts at 1 again, the same one keeps its quantity
local rows = {}
for _, f in ipairs(Rows()) do rows[f.entry.name] = f end
local function Pick(name) rows[name]:Click() end
function IsModifiedClick() return false end
Pick("Ore A")
HagglethornQuantity:SetNumber(3)
Pick("Ore A")
assert(HagglethornQuantity:GetNumber() == 3)
Pick("Ore B")
assert(HagglethornQuantity:GetNumber() == 1)

-- a category can be searched without a name
HagglethornFilter2:Click() -- Trade Goods
HagglethornFilter4:Click() -- its Metal
HagglethornSearch:SetText("")
HagglethornSearchButton:Click()
Run()
assert(asked[4] == 2 and asked[5] == 2)

-- sell: full stacks, then the rest as a smaller one, each 1% under the cheapest
house = { { "Linen Cloth", 20, 2000, "A" }, { "Linen Cloth", 1, 300, "B" } }
sellItem = "Linen Cloth"
AuctionFrameTab5:Click()
assert(rightClickSells)
assert(not HagglethornCreateButton.enabled) -- still checking prices
Run()
assert(HagglethornCreateButton.enabled)
HagglethornSellQuantity:SetNumber(41) -- only 40
assert(not HagglethornCreateButton.enabled)
assert(HagglethornMaxItems.enabled) -- 10 in the slot, 40 in the bags
HagglethornMaxItems:Click()
assert(HagglethornSellQuantity:GetNumber() == 40 and not HagglethornMaxItems.enabled)
HagglethornMaxStack:Click()
assert(HagglethornStackSize:GetNumber() == 20 and not HagglethornMaxStack.enabled)
HagglethornSellQuantity:SetNumber(25)
HagglethornStackSize:SetNumber(10)
Click("HagglethornCreateButton")
assert(#listed == 1 and posted[1] == 990 and posted[2] == 990 and posted[4] == 10 and posted[5] == 2)
assert(not HagglethornCreateButton.enabled) -- remainder pending
local poster
for _, f in ipairs(frames) do if f.scripts.OnUpdate and f ~= driver and not rawget(f, "name_") then poster = f end end
local function Tick() if poster.shown then poster.scripts.OnUpdate(poster, 0.6) end end
sellItem = nil
Fire("NEW_AUCTION_UPDATE")
Fire("AUCTION_MULTISELL_UPDATE", 1, 2)
Tick()
assert(#listed == 1 and not sellItem) -- not before the last full stack
Fire("AUCTION_MULTISELL_UPDATE", 2, 2)
Tick(); Tick()
assert(#listed == 1 and popup.which == "HAGGLETHORN_LIST") -- asks first
Accept()
assert(#listed == 2 and posted[1] == 495 and posted[4] == 5 and posted[5] == 1 and not poster.shown)

-- fewer than one stack: a single small auction
sellItem = nil
Fire("NEW_AUCTION_UPDATE")
sellItem = "Linen Cloth"
Fire("NEW_AUCTION_UPDATE")
Run()
HagglethornSellQuantity:SetNumber(3)
HagglethornStackSize:SetNumber(20)
Click("HagglethornCreateButton")
assert(#listed == 3 and posted[1] == 297 and posted[4] == 3 and posted[5] == 1)
sellItem = nil
Fire("NEW_AUCTION_UPDATE")
assert(not HagglethornCreateButton.enabled)

-- leaving mid-search lists nothing; coming back searches again
sellItem = "Linen Cloth"
Fire("NEW_AUCTION_UPDATE")
AuctionFrameTab1:Click()
assert(not rightClickSells)
assert(not driver.shown and not HagglethornCreateButton.enabled)
AuctionFrameTab5:Click()
Run()
assert(HagglethornCreateButton.enabled)

-- same name, different item: separate rows, nothing preselected, and only the picked one is bought
sellItem = nil
Fire("NEW_AUCTION_UPDATE")
AuctionFrameTab4:Click()
house = { { "Twin Blade", 1, 100, "A", 7 }, { "Twin Blade", 1, 900, "A", 8 } }
HagglethornSearch:SetText("twin blade")
HagglethornSearchButton:Click()
Run()
assert(#Rows() == 2 and not HagglethornBuyButton.enabled)
for _, f in ipairs(Rows()) do if f.entry.link:find("item:8:", 1, true) then f:Click() break end end
HagglethornQuantity:SetNumber(1)
bids = {}
Click("HagglethornBuyButton")
Run()
assert(#bids == 1 and bids[1][5] == 8)

-- and Sell prices against the same item only
house = { { "Twin Blade", 1, 100, "A", 7 }, { "Twin Blade", 1, 900, "A", 8 } }
sellItem, sellId = "Twin Blade", 8
AuctionFrameTab5:Click()
Run()
HagglethornSellQuantity:SetNumber(1)
HagglethornStackSize:SetNumber(1)
Click("HagglethornCreateButton")
assert(posted[1] == 891)
sellItem, sellId = nil, 1
Fire("NEW_AUCTION_UPDATE")

-- leaving while a bid is out: the answer still counts, and Sell then picks up its slot
local function Bid(stacks)
	house = stacks
	AuctionFrameTab4:Click()
	HagglethornSearch:SetText("copper ore")
	HagglethornSearchButton:Click()
	Run()
	HagglethornQuantity:SetNumber(1)
	bids, mute = {}, true
	Click("HagglethornBuyButton")
	for _ = 1, 100 do
		if #bids > 0 then break end
		driver.scripts.OnUpdate(driver, 0.1)
		if popup then Accept() end
	end
	mute = false
	assert(#bids == 1)
end
Bid({ { "Copper Ore", 5, 400, "A" } })
local before = #log
sellItem = "Linen Cloth"
AuctionFrameTab5:Click()
assert(driver.shown and #log == before)
Fire("CHAT_MSG_SYSTEM", ERR_AUCTION_BID_PLACED)
assert(log[#log]:find("Bought 5 x item:1:Copper Ore for 400.", 1, true))
house = { { "Linen Cloth", 1, 100, "A" } }
Run()
HagglethornSellQuantity:SetNumber(25)
HagglethornStackSize:SetNumber(10)
assert(HagglethornCreateButton.enabled)

-- the last full stack goes up while a bid is out: the remainder still gets its turn
Click("HagglethornCreateButton")
sellItem = nil
Bid({ { "Copper Ore", 5, 400, "A" } })
Fire("AUCTION_MULTISELL_UPDATE", 2, 2)
Fire("CHAT_MSG_SYSTEM", ERR_AUCTION_BID_PLACED)
Tick(); Tick()
assert(popup.which == "HAGGLETHORN_LIST")
Accept()
assert(posted[4] == 5 and posted[5] == 1)

-- a bid nobody answers is never called "Nothing bought."
Bid({ { "Copper Ore", 5, 400, "A" } })
before = #log
driver.scripts.OnUpdate(driver, 16)
assert(not driver.shown and #log == before + 1 and log[#log]:find("No answer for 5 x", 1, true))

-- a search cut short says so in the chat and selects nothing
house = {}
for i = 1, 60 do house[i] = { "Copper Ore", 1, 500, "A" } end
HagglethornSearchButton:Click()
driver.scripts.OnUpdate(driver, 0.1)
driver.scripts.OnUpdate(driver, 0.1) -- page 1 read
CanSendAuctionQuery = function() return true end
driver.scripts.OnUpdate(driver, 0.1) -- page 2 asked
CanSendAuctionQuery = function() return false end
driver.scripts.OnUpdate(driver, 16)
assert(driver.shown) -- asks for the page once more
CanSendAuctionQuery = function() return true end
driver.scripts.OnUpdate(driver, 0.1)
CanSendAuctionQuery = function() return false end
driver.scripts.OnUpdate(driver, 16)
CanSendAuctionQuery = function() return true end
assert(not driver.shown and log[#log]:find("did not answer", 1, true) and not HagglethornBuyButton.enabled)
local function Incomplete()
	for _, f in ipairs(labels) do if f.text:find("Incomplete results", 1, true) then return true end end
	return false
end
assert(Incomplete())
Rows()[1]:Click()
assert(HagglethornBuyButton.enabled) -- buying from it is allowed
HagglethornSearchButton:Click()
Run()
assert(not Incomplete())

-- one lost answer is made up for by the retry
HagglethornSearchButton:Click()
driver.scripts.OnUpdate(driver, 0.1)
CanSendAuctionQuery = function() return false end
driver.scripts.OnUpdate(driver, 16)
CanSendAuctionQuery = function() return true end
Run()
assert(not Incomplete() and Rows()[1].entry.available == 60)

-- a search the game never lets out gives up
CanSendAuctionQuery = function() return false end
HagglethornSearchButton:Click()
driver.scripts.OnUpdate(driver, 59)
assert(driver.shown)
driver.scripts.OnUpdate(driver, 2)
CanSendAuctionQuery = function() return true end
assert(not driver.shown and log[#log]:find("not taking searches", 1, true))

-- a page waits one second for missing seller names
house[1][4] = nil
HagglethornSearchButton:Click()
driver.scripts.OnUpdate(driver, 0.1)
driver.scripts.OnUpdate(driver, 0.5)
assert(asked[6] == 0)
driver.scripts.OnUpdate(driver, 0.6)
driver.scripts.OnUpdate(driver, 0.1)
assert(asked[6] == 1)
Run()
house[1][4] = "A"

-- a question the game refuses to show ends the purchase
noPopup = true
Click("HagglethornBuyButton")
Run()
noPopup = false
assert(log[#log - 1]:find("could not be shown", 1, true) and HagglethornSearchButton.enabled)

-- buying goes straight to the page of the cheapest
local function BuyOne(change)
	HagglethornSearchButton:Click()
	Run()
	change()
	local pages, query = {}, QueryAuctionItems
	QueryAuctionItems = function(...) pages[#pages + 1] = select(7, ...) query(...) end
	bids = {}
	before = #log
	HagglethornQuantity:SetNumber(1)
	Click("HagglethornBuyButton")
	Run()
	QueryAuctionItems = query
	return table.concat(pages, " ")
end
for i = 1, 200 do house[i] = { "Copper Ore", 1, 500, "A" } end
house[151] = { "Copper Ore", 1, 100, "B" }
assert(BuyOne(noop) == "3" and bids[1][3] == 100)
-- one that moved to an earlier page is still found
house[151] = { "Copper Ore", 1, 100, "B" }
assert(BuyOne(function() table.remove(house, 1) end) == "3 2" and bids[1][3] == 100 and #log == before + 1)
-- or to a later one
table.insert(house, 100, { "Copper Ore", 1, 100, "B" })
assert(BuyOne(function() table.insert(house, 1, { "Copper Ore", 1, 500, "A" }) end) == "1 0 2" and bids[1][3] == 100)
table.remove(house, 1)
-- one that is gone: the pages next to it, then every other page once, then the next cheapest
table.insert(house, 60, { "Copper Ore", 1, 100, "B" })
local walked = BuyOne(function() table.remove(house, 60) end)
assert(walked:find("^1 0 2 3 %d$") and bids[1][3] == 500 and log[before + 1]:find("already gone", 1, true))
-- the last page is no longer there
for i = #house, 1, -1 do house[i] = nil end
for i = 1, 50 do house[i] = { "Copper Ore", 1, 500, "A" } end
house[51] = { "Copper Ore", 1, 100, "B" }
assert(BuyOne(function() table.remove(house, 1) end) == "1 0" and bids[1][3] == 100)
house = {}
for i = 1, 60 do house[i] = { "Copper Ore", 1, 500, "A" } end

-- another addon's query mid-search never ends up in the results
house[61] = { "Junk", 1, 1, "A" }
HagglethornSearchButton:Click()
for _ = 1, 20 do
	if not driver.shown then break end
	driver.scripts.OnUpdate(driver, 0.1)
	QueryAuctionItems("junk", nil, nil, nil, nil, nil, 0)
end
Run()
local found = {}
for _, f in ipairs(Rows()) do found[f.entry.name or ""] = f.entry.available end
assert(found["Copper Ore"] == 60 and not found.Junk)

-- while it goes on, everything that searches is off and says why
local function Quiet() while rival.shown do rival.scripts.OnUpdate(rival, 0.5) end end
assert(rival.shown and not HagglethornSearchButton.enabled and not HagglethornBuyButton.enabled)
local tip
GameTooltip = Widget()
function GameTooltip:SetText(t) tip = t end
HagglethornSearchButton.scripts.OnEnter(HagglethornSearchButton)
assert(tip:find("Another addon", 1, true))
HagglethornSearch.scripts.OnEnterPressed()
assert(not driver.shown)
Quiet()
assert(HagglethornSearchButton.enabled and HagglethornBuyButton.enabled)

-- Sell waits, then checks the price by itself
QueryAuctionItems("junk", nil, nil, nil, nil, nil, 0)
sellItem = "Linen Cloth"
house = { { "Linen Cloth", 1, 100, "A" } }
AuctionFrameTab5:Click()
assert(not driver.shown and not HagglethornCreateButton.enabled and not HagglethornSellRefresh.enabled)
Quiet()
assert(driver.shown)
Run()
assert(HagglethornCreateButton.enabled)

-- swapping the item meanwhile must not price it from the old item's search
house = { { "Wool Cloth", 1, 900, "A" } }
for _ = 1, 60 do house[#house + 1] = { "Linen Cloth", 1, 100, "A" } end -- two pages: still running at the swap
HagglethornSellRefresh:Click()
driver.scripts.OnUpdate(driver, 0.1)
QueryAuctionItems("junk", nil, nil, nil, nil, nil, 0)
sellItem = "Wool Cloth"
Fire("NEW_AUCTION_UPDATE")
Run()
assert(not HagglethornCreateButton.enabled)
Quiet()
Run()
HagglethornSellQuantity:SetNumber(1)
HagglethornStackSize:SetNumber(1)
Click("HagglethornCreateButton")
assert(posted[1] == 891)
AuctionFrameTab4:Click()

-- never below the vendor price, with a warning
local function Warned()
	for _, f in ipairs(labels) do if f.text:find("Too cheap", 1, true) then return true end end
	return false
end
local function Sell(name, stacks, pays)
	sellItem, house, vendor = nil, stacks, pays
	Fire("NEW_AUCTION_UPDATE")
	sellItem = name
	Fire("NEW_AUCTION_UPDATE")
	Run()
	HagglethornSellQuantity:SetNumber(20)
	HagglethornStackSize:SetNumber(20)
end
AuctionFrameTab5:Click()
Sell("Linen Cloth", { { "Linen Cloth", 1, 1, "A" } }, 13)
assert(Warned() and HagglethornUnitPrice.copper == 13)
Click("HagglethornCreateButton")
assert(posted[1] == 260 and posted[2] == 260)

-- a typed price wins, survives a tab change, and is floored too
Sell("Linen Cloth", { { "Linen Cloth", 1, 100, "A" } }, 13)
assert(not Warned() and HagglethornUnitPrice.copper == 99)
MoneyInputFrame_SetCopper(HagglethornUnitPrice, 500)
AuctionFrameTab4:Click()
AuctionFrameTab5:Click()
assert(HagglethornUnitPrice.copper == 500 and not driver.shown)
clock = clock + 61 -- an old suggestion is checked again, the typed price stays
AuctionFrameTab4:Click()
AuctionFrameTab5:Click()
assert(driver.shown)
Run()
assert(HagglethornUnitPrice.copper == 500)
Click("HagglethornCreateButton")
assert(posted[1] == 10000)
MoneyInputFrame_SetCopper(HagglethornUnitPrice, 5)
assert(Warned() and HagglethornUnitPrice.copper == 5) -- what was typed stays
Click("HagglethornCreateButton")
assert(posted[1] == 260)
MoneyInputFrame_SetCopper(HagglethornUnitPrice, 0)
assert(not HagglethornCreateButton.enabled)
MoneyInputFrame_SetCopper(HagglethornUnitPrice, 2000000000)
Click("HagglethornCreateButton")
assert(posted[1] == 2147483647)
HagglethornSellRefresh:Click()
Run()
assert(HagglethornUnitPrice.copper == 99)

-- a refused question gives up on the last stack instead of blocking Sell
Sell("Linen Cloth", { { "Linen Cloth", 1, 100, "A" } }, 0)
HagglethornSellQuantity:SetNumber(25)
Click("HagglethornCreateButton")
Fire("CHAT_MSG_SYSTEM", ERR_AUCTION_STARTED)
noPopup = true
Tick()
noPopup = false
assert(not poster.shown and log[#log]:find("was not listed", 1, true))
Run()
assert(HagglethornCreateButton.enabled)

-- clicking an auction goes 10 copper per unit under it; one without a buyout does nothing
Sell("Linen Cloth", { { "Linen Cloth", 1, 100, "A" }, { "Linen Cloth", 2, 1000, "B" }, { "Linen Cloth", 3, 0, "C" }, { "Linen Cloth", 4, 20, "D" } }, 0)
local function ClickStack(count)
	for _, f in ipairs(Rows()) do if f.entry.count == count then return f:Click() end end
	error("no such row")
end
ClickStack(2)
assert(HagglethornUnitPrice.copper == 490)
ClickStack(3)
assert(HagglethornUnitPrice.copper == 490)
Click("HagglethornCreateButton")
assert(posted[1] == 9800)
ClickStack(4)
assert(HagglethornUnitPrice.copper == 1) -- never below 1 copper

-- what is in the box is what gets listed: above the cheapest, and also when typing ends on the suggested number
Sell("Linen Cloth", { { "Linen Cloth", 1, 100, "A" } }, 0)
for _, typed in ipairs({ 9, 99, 250, 99 }) do
	MoneyInputFrame_SetCopper(HagglethornUnitPrice, typed)
	Click("HagglethornCreateButton")
	assert(posted[1] == typed * 20 and posted[2] == typed * 20)
end

-- nobody is selling: a typed price is enough, and the next item does not inherit it
Sell("Rare Thing", {}, 0)
assert(not HagglethornCreateButton.enabled)
MoneyInputFrame_SetCopper(HagglethornUnitPrice, 700)
Click("HagglethornCreateButton")
assert(posted[1] == 14000)
Sell("Other Thing", {}, 0)
assert(HagglethornUnitPrice.copper == 0 and not HagglethornCreateButton.enabled)

-- a tab added later hides ours, and does not cover Auctions
AuctionFrameTab6 = Widget()
AuctionFrameTab6:SetPoint("LEFT", AuctionFrameTab5, "RIGHT", -8, 0)
AuctionFrame.numTabs = 6
arrange.scripts.OnUpdate(arrange)
assert(not arrange.scripts.OnUpdate) -- only once
assert(select(2, AuctionFrameTab6:GetPoint()) == AuctionFrameTab3)
assert(rightClickSells)
PanelTemplates_SetTab(AuctionFrame, 6)
assert(not rightClickSells)
local listings = #listed
Fire("NEW_AUCTION_UPDATE")
assert(not driver.shown and #listed == listings)
AuctionFrame.numTabs = 5
sellItem = nil
AuctionFrameTab4:Click()

-- an empty search stops the running one and leaves Refresh on the last real search
HagglethornSearchButton:Click()
driver.scripts.OnUpdate(driver, 0.1)
HagglethornSearch:SetText("")
reset:Click()
HagglethornSearchButton:Click()
assert(not driver.shown and not HagglethornBuyButton.enabled and #Rows() == 0)

-- a table's size doubles past 4 and past 8 fields: a big scan keeps thousands of these
local function Fields(t)
	local n = t.dirty and 0 or 1 -- room for `dirty`
	for k in pairs(t) do if type(k) == "string" then n = n + 1 end end
	return n
end
house = { { "Linen Cloth", 1, 100, "A" } }
HagglethornSearch:SetText("linen cloth")
HagglethornSearchButton:Click()
Run()
assert(Fields(Rows()[1].entry) <= 8)
AuctionFrameTab5:Click()
Sell("Linen Cloth", house, 0)
local auctions = 0
for _, f in ipairs(Rows()) do
	if f.entry.owner then
		auctions = auctions + 1
		assert(Fields(f.entry) - 1 <= 4)
	end
end
assert(auctions == 1)

-- the duration is saved, and the copy loaded below starts with it
UIDropDownMenu_AddButton = function(entry) if entry.text == "12 Hours" then entry.func() end end
menus.HagglethornDuration()
assert(HagglethornDB.duration == 1)
texts = {}

-- the ElvUI skin runs against a second copy of the addon without raising anything
function geterrorhandler() return error end
ElvUI = { { Media = { Textures = {} }, media = { bordercolor = { 0, 0, 0 } }, TexCoords = { 0, 1, 0, 1 },
	GetModule = function() return setmetatable({}, { __index = function() return noop end }) end } }
AuctionFrame.backdrop = Widget()
local make = CreateFrame
function CreateFrame(...)
	local f = make(...)
	f.backdrop = Widget()
	function f:GetHighlightTexture() return Widget() end
	function f:GetFrameLevel() return 2 end
	return f
end
assert(loadfile("Hagglethorn.lua"))("Hagglethorn", {})
events = frames[#frames]
Fire("AUCTION_HOUSE_SHOW")
assert(texts.HagglethornDuration == "12 Hours")
print("ok")
