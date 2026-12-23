-- Self-check outside the game, not in the TOC: lua5.1 test.lua
-- A fake auction house drives the real addon: tabs, search, buy and sell.
local noop = function() end
local frames, named = {}, {}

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
	function w:SetID(i) self.id = i end
	function w:GetID() return self.id end
	function w:Enable() self.enabled = true end
	function w:Disable() self.enabled = false end
	function w:CreateTexture() return Widget() end
	function w:CreateFontString() return Widget() end
	return setmetatable(w, { __index = function() return noop end })
end

function CreateFrame(_, name, _, template)
	-- this template looks its textures up by name
	assert(name or template ~= "UIPanelButtonTemplate2", "UIPanelButtonTemplate2 needs a name")
	local f = Widget(name)
	frames[#frames + 1] = f
	if name then named[name], _G[name] = f, f end
	if template == "UICheckButtonTemplate" then _G[name .. "Text"] = Widget() end
	if template == "FauxScrollFrameTemplate" then _G[name .. "ScrollBar"] = Widget() end
	if template == "AuctionSortButtonTemplate" then _G[name .. "Arrow"] = Widget() end
	return f
end

AuctionFrame = Widget()
AuctionFrame.numTabs = 3
for i = 1, 3 do _G["AuctionFrameTab" .. i] = Widget() end
for _, part in ipairs({ "TopLeft", "Top", "TopRight", "BotLeft", "Bot", "BotRight" }) do _G["AuctionFrame" .. part] = Widget() end
function PanelTemplates_SetNumTabs(f, n) f.numTabs = n end

local log, popup, posted, money, sellItem = {}, nil, nil, 100000, nil
DEFAULT_CHAT_FRAME = { AddMessage = function(_, m) log[#log + 1] = m end }
StaticPopupDialogs = {}
StaticPopup_Show = function(which, a, b, data) popup = { which = which, data = data } end
local clicked = false
local function Accept()
	local dialog, data = StaticPopupDialogs[popup.which], popup.data
	popup, clicked = nil, true
	dialog.OnAccept(nil, data)
	clicked = false
end
local function Click(name)
	clicked = true
	named[name].scripts.OnClick(named[name])
	clicked = false
end
ITEM_QUALITY_COLORS = { [1] = { r = 1, g = 1, b = 1 } }
NORMAL_FONT_COLOR, HIGHLIGHT_FONT_COLOR, ALL = ITEM_QUALITY_COLORS[1], ITEM_QUALITY_COLORS[1], "All"
GetCVarBool = noop
RESET = "Reset"
UnitLevel = function() return 80 end
GetAuctionInvTypes = function() return "HEAD", true end
HEAD = "Head"
GetAuctionItemClasses = function() return "Weapon", "Trade Goods" end
GetAuctionItemSubClasses = function() return "Cloth", "Metal" end
ERR_AUCTION_BID_PLACED, ERR_ITEM_NOT_FOUND = "Bid accepted.", "Item not found."
strtrim = function(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
for _, fn in ipairs({ "PanelTemplates_EnableTab", "StaticPopup_Hide", "hooksecurefunc", "FauxScrollFrame_Update",
	"FauxScrollFrame_SetOffset", "UIDropDownMenu_Initialize", "UIDropDownMenu_SetWidth", "UIDropDownMenu_SetText",
	"MoneyInputFrame_SetOnValueChangedFunc", "ClearCursor", "PanelTemplates_TabResize", "FauxScrollFrame_OnVerticalScroll", "MoneyFrame_SetType", "MoneyFrame_Update",
	"FilterButton_SetType", "PlaySound", "SetCVar" }) do _G[fn] = noop end
FauxScrollFrame_GetOffset = function() return 0 end
MoneyInputFrame_SetCopper = function(f, c) f.copper = c end
MoneyInputFrame_GetCopper = function(f) return f.copper or 0 end
MoneyInputFrame_ResetMoney = function(f) f.copper = 0 end
GetCoinTextureString = tostring
GetMoney = function() return money end
UnitName = function() return "Me" end
GetItemInfo = function(name) return name, "item:" .. name, 1, 1, 1, "", "", 20 end
GetItemCount = function() return 40 end
GetAuctionSellItemInfo = function() if sellItem then return sellItem, "tex", 10, 1 end end
CalculateAuctionDeposit = function() return 5 end
ERR_AUCTION_STARTED = "Auction created."
local listed = {}
StartAuction = function(...) assert(clicked, "blocked: no click"); posted = { ... }; listed[#listed + 1] = posted end
GetContainerNumSlots = function(bag) return bag == 0 and 1 or 0 end
GetContainerItemLink = function() return "Linen Cloth" end
GetContainerItemInfo = function() return "tex", 5, false end
PickupContainerItem = noop
ClickAuctionSellItemButton = function() sellItem = "Linen Cloth" end

-- the fake house: 2 per page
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
local asked
QueryAuctionItems = function(name, ...) asked = { ... }; queried, page = name, asked[6]; events.scripts.OnEvent(events, "AUCTION_ITEM_LIST_UPDATE") end
GetNumAuctionItems = function()
	local n = #Matches()
	return math.max(0, math.min(50, n - page * 50)), n
end
GetAuctionItemInfo = function(_, i)
	local a = Matches()[page * 50 + i]
	return a[1], "tex", a[2], 1, true, 1, 1, 1, a[3], 0, nil, a[4]
end
GetAuctionItemLink = function(_, i) return "item:" .. Matches()[page * 50 + i][1] end
local bids, lose = {}, false
PlaceAuctionBid = function(_, i, price)
	assert(clicked, "blocked: no click")
	local a = Matches()[page * 50 + i]
	assert(a[3] == price and a[4] ~= "Me")
	bids[#bids + 1] = a
	for j, b in ipairs(house) do if b == a then table.remove(house, j) break end end
end

local ns = {}
assert(loadfile("Hagglethorn.lua"))("Hagglethorn", ns)
local driver = frames[1]
events = frames[#frames]

-- pricing
local list = { { count = 20, buyout = 2000, owner = "A" }, { count = 1, buyout = 50, owner = "B" },
	{ count = 5, buyout = 100, owner = "Me" }, { count = 5, buyout = 0, owner = "C" } }
local function Item(...)
	local stacks = {}
	for i, a in ipairs({ ... }) do stacks[i] = ns.Pack(a[1], a[2]) end
	return { auctions = stacks, dirty = true }
end
local n, got, cost = ns.Plan(Item({ 20, 2000 }, { 1, 50 }), 2)
assert(n == 2 and got == 21 and cost == 2050) -- cheapest per unit first, stacks whole
n, got, cost = ns.Plan(Item({ 1000, 2000000000 }), 1)
assert(got == 1000 and cost == 2000000000) -- the largest stack and price survive packing
local function Price(auctions, size, me)
	local best, factor = ns.Undercut(auctions, me)
	return ns.SellPrice(best, factor, size)
end
assert(Price(list, 10, "Me") == 200) -- my own is cheapest: match it
assert(Price(list, 10, "X") == 198) -- 1% under
assert(Price({ { count = 20, buyout = 100, owner = "A" } }, 20, "Me") == 99) -- cheap items keep 1%
assert(Price({}, 1, "Me") == nil)

-- run queued queries; answer each bid
local function Run()
	for _ = 1, 2000 do
		if not driver.shown then return end
		local before = #bids
		driver.scripts.OnUpdate(driver, 0.1)
		if popup and popup.which == "HAGGLETHORN_BUY" then Accept() end
		if #bids > before then
			if lose then events.scripts.OnEvent(events, "UI_ERROR_MESSAGE", ERR_ITEM_NOT_FOUND)
			else events.scripts.OnEvent(events, "CHAT_MSG_SYSTEM", ERR_AUCTION_BID_PLACED) end
		end
	end
	error("job never finished")
end

events.scripts.OnEvent(events, "AUCTION_HOUSE_SHOW")
assert(AuctionFrame.numTabs == 5)
assert(not AuctionFrameTab1.shown and not AuctionFrameTab2.shown)
assert(AuctionFrameTopLeft.texture == "Interface\\AuctionFrame\\UI-AuctionFrame-Browse-TopLeft") -- opens on Buy

-- Reset is greyed out until there is something to clear
local reset
for _, f in ipairs(frames) do if f.text == RESET then reset = f end end
assert(reset.enabled == false)
HagglethornSearch:SetText("x")
assert(reset.enabled)
reset.scripts.OnClick()
assert(reset.enabled == false)
HagglethornFilter1.scripts.OnClick(HagglethornFilter1)
assert(reset.enabled)
reset.scripts.OnClick()
assert(reset.enabled == false)

-- buy: 60 pages' worth of other stacks in front of the cheap ones
for i = 1, 60 do house[#house + 1] = { "Copper Ore", 1, 500, "A" } end
house[#house + 1] = { "Copper Ore", 10, 1000, "B" }
house[#house + 1] = { "Copper Ore", 5, 400, "C" }
house[#house + 1] = { "Copper Ore", 5, 10, "Me" }
house[#house + 1] = { "Copper Ore Bar", 1, 1, "A" }
AuctionFrameTab4.scripts.OnClick(AuctionFrameTab4)
HagglethornSearch:SetText("copper ore")
HagglethornSearchButton.scripts.OnClick()
Run()
assert(asked[7] == nil and asked[8] == nil) -- unfiltered means nil, not 0
HagglethornQuantity:SetNumber(12)
assert(HagglethornBuyButton.enabled)
Click("HagglethornBuyButton")
Run()
assert(#bids == 2 and bids[1][3] + bids[2][3] == 1400)
assert(log[#log]:find("Bought 15 x item:Copper Ore for 1400.", 1, true))
for _, f in ipairs(frames) do -- the row drops the stacks just bought, and never counts my own
	if rawget(f, "entry") and f.shown and f.entry.name == "Copper Ore" then
		assert(f.entry.available == 60 and #f.entry.auctions == 60)
	end
end

-- cancelling the question buys nothing
house[#house + 1] = { "Copper Ore", 2, 100, "D" }
HagglethornSearchButton.scripts.OnClick()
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

-- an auction someone else got first is reported, not replaced by a dearer one
bids, lose = {}, true
HagglethornQuantity:SetNumber(1)
Click("HagglethornBuyButton")
Run()
assert(#bids == 1 and log[#log]:find("Nothing bought.", 1, true))

-- headers sort, and reverse on a second click
house = { { "Ore B", 1, 100, "A" }, { "Ore A", 3, 900, "A" } }
HagglethornSearch:SetText("ore")
HagglethornSearchButton.scripts.OnClick()
Run()
local function First()
	HagglethornQuantity:SetNumber(1)
	local rowName
	for _, f in ipairs(frames) do
		if rawget(f, "entry") and f.shown then rowName = f.entry.name break end
	end
	return rowName
end
assert(First() == "Ore A") -- same rarity: by name
HagglethornBuyHeader5.scripts.OnClick()
assert(First() == "Ore B")
HagglethornBuyHeader5.scripts.OnClick()
assert(First() == "Ore A")

-- another item starts at 1 again, the same one keeps its quantity
local rows = {}
for _, f in ipairs(frames) do
	if rawget(f, "entry") and f.shown then rows[f.entry.name] = f end
end
local function Pick(name) rows[name].scripts.OnClick(rows[name]) end
function IsModifiedClick() return false end
Pick("Ore A")
HagglethornQuantity:SetNumber(3)
Pick("Ore A")
assert(HagglethornQuantity:GetNumber() == 3)
Pick("Ore B")
assert(HagglethornQuantity:GetNumber() == 1)

-- a category can be searched without a name
HagglethornFilter2.scripts.OnClick(HagglethornFilter2) -- Trade Goods
HagglethornFilter4.scripts.OnClick(HagglethornFilter4) -- its Metal
HagglethornSearch:SetText("")
HagglethornSearchButton.scripts.OnClick()
Run()
assert(asked[4] == 2 and asked[5] == 2)

-- sell: full stacks, then the rest as a smaller one, each 1% under the cheapest
house = { { "Linen Cloth", 20, 2000, "A" }, { "Linen Cloth", 1, 300, "B" } }
sellItem = "Linen Cloth"
AuctionFrameTab5.scripts.OnClick(AuctionFrameTab5)
assert(not HagglethornCreateButton.enabled) -- still checking prices
Run()
assert(HagglethornCreateButton.enabled)
HagglethornSellQuantity:SetNumber(41) -- only 40
assert(not HagglethornCreateButton.enabled)
assert(HagglethornMaxItems.enabled) -- 10 in the slot, 40 in the bags
HagglethornMaxItems.scripts.OnClick()
assert(HagglethornSellQuantity:GetNumber() == 40 and not HagglethornMaxItems.enabled)
HagglethornMaxStack.scripts.OnClick()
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
events.scripts.OnEvent(events, "NEW_AUCTION_UPDATE")
events.scripts.OnEvent(events, "AUCTION_MULTISELL_UPDATE", 1, 2)
Tick()
assert(#listed == 1 and not sellItem) -- not before the last full stack
events.scripts.OnEvent(events, "AUCTION_MULTISELL_UPDATE", 2, 2)
Tick(); Tick()
assert(#listed == 1 and popup.which == "HAGGLETHORN_LIST") -- asks first
Accept()
assert(#listed == 2 and posted[1] == 495 and posted[4] == 5 and posted[5] == 1 and not poster.shown)

-- fewer than one stack: a single small auction
sellItem = nil
events.scripts.OnEvent(events, "NEW_AUCTION_UPDATE")
sellItem = "Linen Cloth"
events.scripts.OnEvent(events, "NEW_AUCTION_UPDATE")
Run()
HagglethornSellQuantity:SetNumber(3)
HagglethornStackSize:SetNumber(20)
Click("HagglethornCreateButton")
assert(#listed == 3 and posted[1] == 297 and posted[4] == 3 and posted[5] == 1)
sellItem = nil
events.scripts.OnEvent(events, "NEW_AUCTION_UPDATE")
assert(not HagglethornCreateButton.enabled)

-- leaving mid-search lists nothing; coming back searches again
sellItem = "Linen Cloth"
events.scripts.OnEvent(events, "NEW_AUCTION_UPDATE")
AuctionFrameTab1.scripts.OnClick(AuctionFrameTab1)
assert(not driver.shown and not HagglethornCreateButton.enabled)
AuctionFrameTab5.scripts.OnClick(AuctionFrameTab5)
Run()
assert(HagglethornCreateButton.enabled)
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
events.scripts.OnEvent(events, "AUCTION_HOUSE_SHOW")
print("ok")
