-- Hagglethorn: Buy and Sell tabs for the 3.3.5a auction house.
local _, ns = ...

local PAGE, ROW_HEIGHT = 50, 37
local DURATIONS = { AUCTION_DURATION_ONE or "12 Hours", AUCTION_DURATION_TWO or "24 Hours", AUCTION_DURATION_THREE or "48 Hours" }

local Money = GetCoinTextureString
local function Log(msg) DEFAULT_CHAT_FRAME:AddMessage("|cffd9a441Hagglethorn|r " .. msg) end

-- different items can share a name, such as normal and heroic drops
local function ItemId(link) return link and link:match("item:(%d+)") end

---------------------------------------------------------------- pricing

-- Buy keeps each buyable stack as one number, so a scan allocates nothing per auction
-- page: where the scan saw it. Stacks are at most 1000, and all three just fit in the 53 bits a number holds exactly
local function Pack(count, buyout, page) return (buyout * 2048 + math.min(page or 0, 2047)) * 2048 + count end
local function Unpack(v)
	local count = v % 2048
	v = (v - count) / 2048
	local page = v % 2048
	return count, (v - page) / 2048, page
end
ns.Pack = Pack

local function Cheaper(x, y)
	local xn, xb = Unpack(x)
	local yn, yb = Unpack(y)
	local l, r = xb * yn, yb * xn
	if l ~= r then return l < r end
	return xn > yn -- fewer clicks
end

-- an item holds its packed stacks as its array part
-- of the cheapest stack, nil when nothing is for sale; sorts the stacks, cheapest per unit first, if any were added
local function UnitPrice(item)
	if item.dirty then
		table.sort(item, Cheaper)
		item.dirty = nil
	end
	if not item[1] then return end
	local count, buyout = Unpack(item[1])
	return buyout / count
end

-- which stacks to buy for at least `want` units: the lowest cost, where each unit beyond that is credited at half
-- the cheapest unit price, so extras are only taken when they are a bargain. Everything when there is not enough
-- shortcut: tries one larger stack on top of the cheapest that fit, not every combination; a knapsack would be exact
function ns.Plan(item, want)
	local picks, got, cost = {}, 0, 0
	if want < 1 or #item == 0 then return picks, got, cost end
	local credit = UnitPrice(item) / 2 -- sorts them too
	local best, last, keep, units, spent -- the best larger stack: its score, itself, the picks before it, and the totals
	for _, v in ipairs(item) do
		if got >= want then break end
		local count, buyout = Unpack(v)
		if count <= want - got then
			picks[#picks + 1], got, cost = v, got + count, cost + buyout
		else
			-- it completes the picks so far, without the last ones it makes needless
			local k, u, c = #picks, got + count, cost + buyout
			while k > 0 do
				local n, b = Unpack(picks[k])
				if u - n < want then break end
				k, u, c = k - 1, u - n, c - b
			end
			local score = c - credit * u
			if not best or score < best then best, last, keep, units, spent = score, v, k, u, c end
		end
	end
	if last and (got < want or best < cost - credit * got) then
		for i = #picks, keep + 1, -1 do picks[i] = nil end
		picks[keep + 1], got, cost = last, units, spent
	end
	return picks, got, cost
end

-- cheapest unit price, and how much to go under it per unit: 1% but at most 10 copper, or nothing if that one is yours
function ns.Undercut(auctions, me)
	local best, mine
	for _, a in ipairs(auctions) do
		if a.buyout > 0 then
			local unit = a.buyout / a.count
			if not best or unit < best then
				best, mine = unit, a.owner == me
			elseif unit == best and a.owner == me then
				mine = true
			end
		end
	end
	return best, best and (mine and 0 or math.min(best * 0.01, 10))
end

function ns.SellPrice(best, cut, size)
	return best and math.max(1, math.floor(best * size - cut * size))
end

---------------------------------------------------------------- auction queries

local job -- the running search or purchase
local function Buying() return job and job.buying end
local driver = CreateFrame("Frame")
driver:Hide()
local BUSY = "Another addon is searching the auction house. You can search once it is done."
local rival = CreateFrame("Frame") -- shown while another addon is searching
rival:Hide()
local function Busy() return rival:IsShown() end
local buy, sell -- the two panels

local function Status(panel, msg) panel.status:SetText(msg or "") end

-- a hidden panel is redrawn when its tab is opened
local function Refresh()
	if buy:IsVisible() then buy:Update() end
	if sell:IsVisible() then sell:Update() end
end

local function Stop(msg, complete)
	local j = job
	if j and j.state == "bid" then -- the gold may be spent already: finish once the answer is in
		j.stop = msg or ""
		return
	end
	job = nil
	driver:Hide()
	if not j then return end
	if j.buying then StaticPopup_Hide("HAGGLETHORN_BUY") end
	if msg then Status(j.panel, msg) end
	if j.done then j.done(complete) end
	Refresh()
	-- Sell ignored its slot while the last bid was out
	if j.buying and sell:IsVisible() then sell:Item() end
end

-- the list covers the panel's status, so a failure also goes to the chat
local function Fail(msg)
	Log(msg)
	Stop(msg)
end

local function Ask(j, page)
	j.page, j.state, j.time = page, "send", 0
end

local function Start(j)
	if Buying() then return end
	j.filter = j.filter or {}
	job = j
	Ask(j, j.page or 0)
	driver:Show()
	Refresh()
end

-- false while names are still on their way from the server
local function Arrived()
	for i = 1, GetNumAuctionItems("list") do
		local name, _, _, _, _, _, _, _, _, _, _, owner = GetAuctionItemInfo("list", i)
		if not name or not owner then return false end
	end
	return true
end

local function Deliver(j)
	local shown, total = GetNumAuctionItems("list")
	j.retried = nil
	j.onPage(j, shown, math.ceil(total / PAGE))
end

driver:SetScript("OnUpdate", function(_, elapsed)
	local j = job
	j.time = j.time + elapsed
	if j.state == "send" then
		if CanSendAuctionQuery() then
			j.state, j.time, j.answered = "asking", 0, false
			local q = j.filter
			QueryAuctionItems(j.query, q.min, q.max, q.slot, q.class, q.subclass, j.page, q.usable, q.quality)
			j.state = "wait"
		elseif j.time > 60 then
			Fail("The auction house is not taking searches.")
		end
	elseif j.state == "wait" and j.answered and CanSendAuctionQuery() then
		if j.time >= 1 or Arrived() then Deliver(j) end
	elseif j.state ~= "confirm" and j.time > 15 then
		if j.state == "bid" then
			j.result(nil)
		elseif j.retried then
			Fail("The auction house did not answer.")
		else
			j.retried = true
			Ask(j, j.page)
		end
	end
end)

hooksecurefunc("QueryAuctionItems", function()
	local j = job
	if not buy or j and j.state == "asking" then return end -- our own
	rival.quiet = 0
	if not Busy() then
		rival:Show()
		Refresh()
	end
	if not j or j.state ~= "wait" then return end
	-- its answer will replace the list: take our page while it is still there, or ask for it again
	if j.answered and GetNumAuctionItems("list") > 0 and Arrived() then
		Deliver(j)
	else
		Ask(j, j.page)
	end
end)

-- done once it lets two seconds go by in which it could have sent the next query
rival:SetScript("OnUpdate", function(self, elapsed)
	if not CanSendAuctionQuery() then return end
	self.quiet = self.quiet + elapsed
	if self.quiet < 2 then return end
	self:Hide()
	Refresh()
	if sell:IsVisible() then sell:Item() end -- its price check may have been waiting
end)

-- reads every page of a query, handing each row's index and page to `each`
local function Scan(panel, query, each, done, filter)
	FauxScrollFrame_SetOffset(panel.scroll, 0)
	panel.scroll:SetVerticalScroll(0)
	Start({
		panel = panel, query = query, done = done, filter = filter,
		onPage = function(j, shown, pages)
			for i = 1, shown do each(i, j.page) end
			if j.page + 1 < pages then
				Status(panel, ("Searching... page %d of %d"):format(j.page + 2, pages))
				Ask(j, j.page + 1)
			else
				Stop("", true)
			end
		end,
	})
	Status(panel, "Searching...")
end

local function Remove(item, v)
	for i, stack in ipairs(item) do
		if stack == v then
			item.available = item.available - Unpack(v)
			return table.remove(item, i)
		end
	end
end

-- the game only takes a bid straight from a click, so each auction gets its own confirmation
StaticPopupDialogs.HAGGLETHORN_BUY = {
	text = "%s\n%s",
	button1 = ACCEPT,
	button2 = CANCEL,
	OnAccept = function(_, j) j.accept() end,
	OnCancel = function() Stop("") end,
	timeout = 0,
	whileDead = 1,
	hideOnEscape = 1,
}

-- buys the stacks planned for `want` units, one at a time
local function Purchase(item, want)
	local picks, units, spent, done = ns.Plan(item, want), 0, 0, 0
	if #picks == 0 then return end
	local id, me = ItemId(item.link), UnitName("player")
	local j = { panel = buy, query = item.name, buying = true }
	local unsure -- a bid was never answered
	local row, pick -- the auction being asked about: its row on the page and which pick it fills
	local tried = {} -- pages without a pick since the last bid
	local function PageOf(p) return (select(3, Unpack(p))) end
	-- what a row of the page sells, packed without its page; nil when it is not this item or your own
	local function Stack(i)
		local name, _, count, _, _, _, _, _, buyout, _, _, owner = GetAuctionItemInfo("list", i)
		if name == item.name and owner ~= me and ItemId(GetAuctionItemLink("list", i)) == id then
			return Pack(count, buyout or 0)
		end
	end
	-- to where the cheapest pick was last seen
	local function Next()
		tried = {}
		Ask(j, PageOf(picks[1]))
	end
	-- a pick was gone: cover what is still missing with the next cheapest
	local function Repick()
		picks = ns.Plan(item, want - units)
		if #picks == 0 then return Stop("") end
		Log("An auction was already gone. Trying the next cheapest, check the price.")
		Next()
	end
	j.onPage = function(_, shown, pages)
		local wanted = {} -- the first pick of each stack size and price
		for i = #picks, 1, -1 do
			local count, buyout = Unpack(picks[i])
			wanted[Pack(count, buyout)] = i
		end
		pick = nil -- the cheapest on this page
		for i = 1, shown do
			local p = wanted[Stack(i)]
			if p and (not pick or p < pick) then row, pick = i, p end
		end
		if pick then
			j.state = "confirm"
			local count, buyout = Unpack(picks[pick])
			local progress = ("%d of %d"):format(done + 1, done + #picks)
			buy.strip:SetText("Buying " .. progress)
			if not StaticPopup_Show("HAGGLETHORN_BUY",
				("Buy %d x %s for %s?"):format(count, item.link or item.name, Money(buyout)),
				"Auction " .. progress, j) then
				Fail("The question could not be shown. Close other popups and try again.")
			end
			return
		end
		tried[j.page] = true
		if pages == 0 then pages = j.page end -- past the end
		local function Look(page)
			if tried[page] or page < 0 or page >= pages then return false end
			buy.strip:SetText(("Looking on page %d of %d"):format(page + 1, pages))
			Ask(j, page)
			return true
		end
		-- where each pick was seen, one page before and one after
		for _, p in ipairs(picks) do
			local page = PageOf(p)
			if Look(page) or Look(page - 1) or Look(page + 1) then return end
		end
		-- then all others, backwards: sold auctions move the ones behind them to earlier pages
		for back = 1, pages do
			if Look((j.page - back) % pages) then return end
		end
		for _, p in ipairs(picks) do Remove(item, p) end
		Repick()
	end
	j.accept = function()
		if job ~= j or j.state ~= "confirm" then return end
		local count, price = Unpack(picks[pick])
		-- the page may have changed while the question was open
		if Stack(row) ~= Pack(count, price) then return Ask(j, j.page) end
		j.bid, j.state, j.time = table.remove(picks, pick), "bid", 0
		PlaceAuctionBid("list", row, price)
	end
	-- bought: true, false, or nil when no answer came
	j.result = function(bought)
		local p = j.bid
		local count, price = Unpack(p)
		j.bid, j.state = nil, "answered"
		Remove(item, p)
		if bought == nil then
			unsure = true
			Log(("No answer for %d x %s at %s. It may still have been bought, check your mail."):format(count, item.link or item.name, Money(price)))
			return Stop(j.stop or "The auction house did not answer.")
		end
		if bought then units, spent, done = units + count, spent + price, done + 1 end
		buy:Update()
		if j.stop then return Stop(j.stop) end
		if not bought then return Repick() end
		if #picks == 0 then Stop("") else Next() end
	end
	j.done = function()
		if units > 0 then
			Log(("Bought %d x %s for %s."):format(units, item.link or item.name, Money(spent)))
		elseif not unsure then
			Log("Nothing bought.")
		end
	end
	j.page = PageOf(picks[1])
	Start(j)
	buy.strip:SetText("Buying...")
end

---------------------------------------------------------------- widgets
-- anchors and sizes below are Blizzard_AuctionUI.xml's, so the tabs line up with the game's own

local function Label(parent, font, str, ...)
	local fs = parent:CreateFontString(nil, "ARTWORK", font)
	fs:SetPoint(...)
	fs:SetText(str)
	return fs
end

-- Template2 has separate end caps, so wide buttons stay crisp
local function Button(parent, name, label, width, onClick, template)
	local b = CreateFrame("Button", name, parent, template or "UIPanelButtonTemplate")
	b:SetSize(width, 22)
	b:SetText(label)
	b:SetScript("OnClick", onClick)
	return b
end

local function SetEnabled(b, on)
	if on then b:Enable() else b:Disable() end
end

local function SetShown(w, on)
	if on then w:Show() else w:Hide() end
end

local function HideTooltip() GameTooltip:Hide() end

-- says why a button that searches is greyed out
local function ExplainBusy(b)
	b:SetMotionScriptsWhileDisabled(true)
	b:SetScript("OnEnter", function(self)
		if not Busy() then return end
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetText(BUSY, nil, nil, nil, nil, 1)
		GameTooltip:Show()
	end)
	b:SetScript("OnLeave", HideTooltip)
end

local function EditBox(parent, name, width, height, numeric, letters)
	local e = CreateFrame("EditBox", name, parent, "InputBoxTemplate")
	e:SetSize(width, height)
	e:SetAutoFocus(false)
	if numeric then e:SetNumeric(true) end
	e:SetMaxLetters(letters)
	e:SetScript("OnEnterPressed", e.ClearFocus)
	return e
end

local function MoneyFrame(parent, name)
	local f = CreateFrame("Frame", name, parent, "SmallMoneyFrameTemplate")
	MoneyFrame_SetType(f, "AUCTION")
	return f
end

local function ScrollFrame(parent, name, width, height, side, x, y)
	local scroll = CreateFrame("ScrollFrame", name, parent, "FauxScrollFrameTemplate")
	scroll:SetSize(width, height)
	scroll:SetPoint("TOPRIGHT", parent, side, x, y)
	local function Track(from, to, size, point, relative, dy)
		local t = scroll:CreateTexture(nil, "ARTWORK")
		t:SetTexture("Interface\\PaperDollInfoFrame\\UI-Character-ScrollBar")
		t:SetTexCoord(from, to, 0, size / 256)
		t:SetSize(31, size)
		t:SetPoint(point, scroll, relative, -2, dy)
	end
	Track(0, 0.484375, 256, "TOPLEFT", "TOPRIGHT", 5)
	Track(0.515625, 1, 106, "BOTTOMLEFT", "BOTTOMRIGHT", -2)
	return scroll
end

local function ItemButton(row)
	local item = CreateFrame("Button", nil, row)
	item:SetSize(32, 32)
	item:SetPoint("TOPLEFT")
	row.icon = item:CreateTexture(nil, "BORDER")
	row.icon:SetAllPoints()
	row.count = item:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
	row.count:SetPoint("BOTTOMRIGHT", -5, 2)
	local border = item:CreateTexture(nil, "ARTWORK")
	border:SetTexture("Interface\\Buttons\\UI-Quickslot2")
	border:SetSize(60, 60)
	border:SetPoint("CENTER")
	row.art[#row.art + 1] = border -- ElvUI draws its own
	item:SetPushedTexture("Interface\\Buttons\\UI-Quickslot-Depress")
	item:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
	return item
end

-- column headers, item rows and a scroll bar, as Blizzard's Browse and Auctions lists
local function List(panel, name, layout, fill, onClick)
	local count, widths, last = layout.rows, layout.widths, nil
	for i, width in ipairs(widths) do
		local h = CreateFrame("Button", name .. "Header" .. i, panel, "AuctionSortButtonTemplate")
		h:SetSize(width, 19)
		if last then
			h:SetPoint("LEFT", last, "RIGHT", -2, 0)
		else
			h:SetPoint("TOPLEFT", layout.headerX or layout.x, layout.headerY)
		end
		h:SetText(layout.titles[i])
		h.arrow = _G[h:GetName() .. "Arrow"]
		h.arrow:Hide()
		panel.headers[i], last = h, h
	end

	local scroll = ScrollFrame(panel, name .. "Scroll", layout.scrollWidth, layout.scrollHeight, "TOPRIGHT", layout.scrollX, layout.scrollY)
	panel.scroll, panel.layout = scroll, layout

	-- click a header to sort by it, again to reverse
	local column, reversed = layout.sort, false
	local function Before(x, y)
		local value = layout.keys[column]
		local a, b = value(x), value(y)
		if a == b then return x.name and x.name < y.name end -- Sell's have no name
		if reversed then return a > b end
		return a < b
	end
	function panel.Sort()
		table.sort(panel.data, Before)
		for i, h in ipairs(panel.headers) do
			h.arrow:SetTexCoord(0, 0.5625, reversed and 1 or 0, reversed and 0 or 1)
			SetShown(h.arrow, i == column)
		end
	end

	local rows = {}
	local function Update()
		local data = panel.data
		-- rows and the last column shrink to make room for the scroll bar
		local long = #data > count
		last:SetWidth(long and layout.narrow or widths[#widths])
		if panel.OnScroll then panel.OnScroll(long) end
		FauxScrollFrame_Update(scroll, #data, count, ROW_HEIGHT)
		local offset = FauxScrollFrame_GetOffset(scroll)
		for i, row in ipairs(rows) do
			local entry = data[i + offset]
			row.entry = entry
			if entry then
				row:SetWidth(layout.row[long and 2 or 1])
				row.hover:SetWidth(layout.hover[long and 2 or 1])
				fill(row, entry)
			end
			SetShown(row, entry)
		end
	end
	scroll:SetScript("OnVerticalScroll", function(self, offset)
		FauxScrollFrame_OnVerticalScroll(self, offset, ROW_HEIGHT, Update)
	end)

	for i = 1, count do
		local row = CreateFrame("Button", nil, panel)
		row:SetHeight(ROW_HEIGHT)
		row:SetPoint("TOPLEFT", layout.x, layout.rowY - (i - 1) * ROW_HEIGHT)

		local function Frame(from, to)
			local t = row:CreateTexture(nil, "BACKGROUND")
			t:SetTexture("Interface\\AuctionFrame\\UI-AuctionItemNameFrame")
			t:SetTexCoord(from, to, 0, 1)
			t:SetSize(10, 32)
			return t
		end
		local first, final, middle = Frame(0, 0.078125), Frame(0.75, 0.828125), Frame(0.078125, 0.75)
		first:SetPoint("LEFT", 34, 2)
		final:SetPoint("RIGHT", 0, 2)
		middle:SetPoint("LEFT", first, "RIGHT")
		middle:SetPoint("RIGHT", final, "LEFT")
		row.art = { first, middle, final }

		row.hover = row:CreateTexture(nil, "HIGHLIGHT")
		row.hover:SetTexture("Interface\\HelpFrame\\HelpFrameButton-Highlight")
		row.hover:SetTexCoord(0, 1, 0, 0.578125)
		row.hover:SetBlendMode("ADD")
		row.hover:SetHeight(32)
		row.hover:SetPoint("TOPLEFT", 33, 0)
		row:SetHighlightTexture(row.hover)

		local item = ItemButton(row)
		row.item = item
		row.name = Label(row, "GameFontNormal", "", "TOPLEFT", 43, 0)
		row.name:SetSize(layout.nameWidth, layout.cellHeight)
		row.name:SetJustifyH("LEFT")
		row.cells = {}
		for c, cell in ipairs(layout.cells) do
			local fs = Label(row, "GameFontHighlightSmall", "", "TOPLEFT", cell[1], 0)
			fs:SetSize(cell[2], layout.cellHeight)
			row.cells[c] = fs
		end
		row.money = MoneyFrame(row, name .. "Row" .. i .. "Money")
		row.money:SetPoint("RIGHT", row, "RIGHT", 10, 3)

		local function Click()
			if IsModifiedClick() then
				HandleModifiedItemClick(row.entry.link)
			elseif onClick then
				onClick(row.entry)
			end
		end
		row:SetScript("OnClick", Click)
		item:SetScript("OnClick", Click)
		item:SetScript("OnEnter", function(self)
			row:LockHighlight()
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:SetHyperlink(row.entry.link)
			GameTooltip:Show()
		end)
		item:SetScript("OnLeave", function()
			if not row.selected then row:UnlockHighlight() end
			HideTooltip()
		end)
		rows[i] = row
	end
	for i, h in ipairs(panel.headers) do
		h:SetScript("OnClick", function()
			if column == i then
				reversed = not reversed
			else
				-- as on Browse, levels start from the highest
				column, reversed = i, i == layout.highFirst
			end
			panel.Sort()
			Update()
		end)
	end
	panel.Sort()
	panel.rows = rows
	return Update
end

local function FillRow(row, item, unit)
	row.icon:SetTexture(item.texture)
	row.name:SetText(item.name)
	local c = ITEM_QUALITY_COLORS[item.quality or 1]
	row.name:SetTextColor(c.r, c.g, c.b)
	if row.skin then row.skin(c) end
	if unit then MoneyFrame_Update(row.money:GetName(), math.floor(unit + 0.5)) end
	SetShown(row.money, unit)
end

local PARTS = { "TopLeft", "Top", "TopRight", "BotLeft", "Bot", "BotRight" }

local function Panel(title, art)
	local p = CreateFrame("Frame", nil, AuctionFrame)
	p:SetSize(758, 447)
	p:SetPoint("TOPLEFT")
	p:Hide()
	p.data, p.headers, p.art = {}, {}, art
	p.title = Label(p, "GameFontNormal", title, "TOP", 0, -18)
	p.close = Button(p, nil, CLOSE, 80, function() HideUIPanel(AuctionFrame) end)
	p.close:SetPoint("BOTTOMRIGHT", 66, 14)
	return p
end

---------------------------------------------------------------- Buy

-- the Browse tab's category list: class, then subclass, then slot
local function Categories(p)
	local COUNT = 15
	local classes = { GetAuctionItemClasses() }
	local chosen = {} -- the picked index of each kind of line
	local lines
	local buttons = {}
	local scroll = ScrollFrame(p, "HagglethornFilterScroll", 160, 305, "TOPLEFT", 158, -105)
	p.filterScroll = scroll

	local function Build()
		lines = {}
		for i, name in ipairs(classes) do
			lines[#lines + 1] = { "class", name, i }
			if i == chosen.class then
				for j, sub in ipairs({ GetAuctionItemSubClasses(i) }) do
					lines[#lines + 1] = { "subclass", sub, j }
					if j == chosen.subclass then
						local types = { GetAuctionInvTypes(i, j) } -- token, shown, token, shown...
						for t = 1, #types, 2 do
							if types[t + 1] then
								lines[#lines + 1] = { "invtype", _G[types[t]], (t + 1) / 2, t + 1 == #types }
							end
						end
					end
				end
			end
		end
	end

	local function Update()
		FauxScrollFrame_Update(scroll, #lines, COUNT, 20)
		if p.OnFilters then p.OnFilters(#lines > COUNT) end
		local offset = FauxScrollFrame_GetOffset(scroll)
		for i, b in ipairs(buttons) do
			local line = lines[i + offset]
			b.line = line
			if line then
				b:SetWidth(#lines > COUNT and 136 or p.filterWidth or 156)
				FilterButton_SetType(b, line[1], line[2], line[4])
				if chosen[line[1]] == line[3] then b:LockHighlight() else b:UnlockHighlight() end
			end
			SetShown(b, line)
		end
	end
	scroll:SetScript("OnVerticalScroll", function(self, offset)
		FauxScrollFrame_OnVerticalScroll(self, offset, 20, Update)
	end)

	for i = 1, COUNT do
		local b = CreateFrame("Button", "HagglethornFilter" .. i, p, "AuctionClassButtonTemplate")
		if i == 1 then
			b:SetPoint("TOPLEFT", 23, -105)
		else
			b:SetPoint("TOPLEFT", buttons[i - 1], "BOTTOMLEFT")
		end
		b:SetScript("OnClick", function(self)
			local kind, index = self.line[1], self.line[3]
			if kind == "class" then
				chosen = { class = chosen.class ~= index and index or nil }
			elseif kind == "subclass" then
				chosen.subclass, chosen.invtype = chosen.subclass ~= index and index or nil, nil
			else
				chosen.invtype = index
			end
			PlaySound("igMainMenuOptionCheckBoxOn")
			Build()
			Update()
			p.FiltersChanged()
		end)
		buttons[i] = b
	end
	p.filters = buttons
	Build()
	Update()

	return function() return chosen.class, chosen.subclass, chosen.invtype end, function()
		chosen = {}
		Build()
		Update()
		p.FiltersChanged()
	end
end

local function Check(parent, name, label)
	local c = CreateFrame("CheckButton", name, parent, "UICheckButtonTemplate")
	c:SetSize(24, 24)
	_G[name .. "Text"]:SetFontObject(GameFontHighlightSmall)
	_G[name .. "Text"]:SetText(label)
	return c
end

local function CreateBuy()
	local p = Panel("Buy Auctions", { "Browse-TopLeft", "Browse-Top", "Browse-TopRight", "Browse-BotLeft", "Auction-Bot", "Bid-BotRight" })
	local selected, term, filter
	local quality -- nil = all

	local nameText = Label(p, "GameFontHighlightSmall", NAME, "TOPLEFT", 80, -41)
	local search = EditBox(p, "HagglethornSearch", 140, 16, false, 63)
	search:SetPoint("TOPLEFT", nameText, "BOTTOMLEFT", 3, -2)
	local levelText = Label(p, "GameFontHighlightSmall", LEVEL_RANGE, "BOTTOMLEFT", p, "TOPLEFT", 230, -47)
	local minLevel = EditBox(p, "HagglethornMinLevel", 25, 16, true, 2)
	minLevel:SetPoint("TOPLEFT", levelText, "BOTTOMLEFT", 3, -6)
	local hyphen = Label(p, "GameFontHighlightSmall", "-", "LEFT", minLevel, "RIGHT", 0, 1)
	local maxLevel = EditBox(p, "HagglethornMaxLevel", 25, 16, true, 2)
	maxLevel:SetPoint("LEFT", minLevel, "RIGHT", 12, 0)

	local drop = CreateFrame("Frame", "HagglethornRarity", p, "UIDropDownMenuTemplate")
	drop:SetPoint("TOPLEFT", levelText, "BOTTOMRIGHT", -5, -1)
	Label(drop, "GameFontHighlightSmall", RARITY, "BOTTOMLEFT", drop, "TOPLEFT", 20, 0)
	local function Rarity(value)
		quality = value
		UIDropDownMenu_SetText(drop, value and _G["ITEM_QUALITY" .. value .. "_DESC"] or ALL)
		p.FiltersChanged()
	end
	UIDropDownMenu_Initialize(drop, function()
		for value = -1, #ITEM_QUALITY_COLORS - 2 do
			local entry = UIDropDownMenu_CreateInfo()
			entry.text = value < 0 and ALL or _G["ITEM_QUALITY" .. value .. "_DESC"]
			entry.checked = (quality or -1) == value
			entry.func = function() Rarity(value >= 0 and value or nil) end
			UIDropDownMenu_AddButton(entry)
		end
	end)
	UIDropDownMenu_SetText(drop, ALL)

	local usable = Check(p, "HagglethornUsable", USABLE_ITEMS)
	usable:SetPoint("LEFT", "HagglethornRarityButton", "RIGHT", 10, 13)
	-- the same setting as the Browse tab's box
	local dress = Check(p, "HagglethornDressUp", DISPLAY_ON_CHARACTER)
	dress:SetPoint("TOPLEFT", usable, "BOTTOMLEFT", 0, 2)
	dress:SetScript("OnShow", function(self) self:SetChecked(GetCVarBool("auctionDisplayOnCharacter")) end)
	dress:SetScript("OnClick", function(self)
		SetCVar("auctionDisplayOnCharacter", self:GetChecked() and "1" or "0")
		if ShowOnPlayerCheckButton then ShowOnPlayerCheckButton:SetChecked(self:GetChecked()) end
	end)

	local category, clearCategory = Categories(p)

	p.status = Label(p, "GameFontNormal", BROWSE_SEARCH_TEXT, "TOP", 115, -120)

	local quantity = EditBox(p, "HagglethornQuantity", 70, 20, true, 5)
	quantity:SetPoint("TOPLEFT", p, "BOTTOMLEFT", 316, 36)
	local quantityText = Label(p, "GameFontHighlightSmall", "Quantity", "RIGHT", quantity, "LEFT", -10, 0)
	p.strip = Label(p, "GameFontHighlightSmall", "", "LEFT", quantity, "RIGHT", 12, 0)

	-- different items can share a name, and the id alone does not tell "of the Bear" from "of the Eagle"
	local function Key(name, link) return name .. ":" .. (ItemId(link) or "") end

	-- a different item starts again at 1; the key survives a refresh
	local picked
	local function Select(item)
		selected = item
		local key = Key(item.name, item.link)
		if key ~= picked or quantity:GetNumber() == 0 then
			picked = key
			quantity:SetNumber(1)
		end
	end

	local function Search(keep)
		if Buying() or Busy() then return end
		local text = strtrim(search:GetText())
		search:ClearFocus()
		if not keep then
			local class, subclass, slot = category()
			local wanted = {
				min = tonumber(minLevel:GetText()), max = tonumber(maxLevel:GetText()),
				class = class, subclass = subclass, slot = slot, quality = quality,
				usable = usable:GetChecked() and 1 or nil,
			}
			-- an empty search would page through the whole auction house
			if text == "" and not class then
				Stop("")
				p.data, selected, p.incomplete = {}, nil, nil
				p:Update()
				return Status(p, "Type a name or pick a category.")
			end
			term, filter = text, wanted
		end
		selected, p.incomplete = nil, nil
		local items, byKey, me = {}, {}, UnitName("player")
		p.data = items
		Scan(p, term, function(i, page)
			local name, texture, count, quality, usable, level, _, _, buyout, _, _, owner = GetAuctionItemInfo("list", i)
			if not name then return end
			local link = GetAuctionItemLink("list", i)
			local key = Key(name, link)
			local item = byKey[key]
			if not item then
				-- 8 fields with `dirty`: a ninth would double the size of the table
				item = { name = name, link = link, texture = texture, quality = quality,
					level = level, usable = usable, available = 0 }
				byKey[key] = item
				items[#items + 1] = item
			end
			if buyout and buyout > 0 and owner ~= me then
				item[#item + 1] = Pack(count, buyout, page)
				item.available, item.dirty = item.available + count, true
			end
		end, function(complete)
			p.Sort()
			p.incomplete = not complete
			if not complete then return end
			if #items == 0 then Status(p, BROWSE_NO_RESULTS) end
			-- an exact match needs no click, unless several items share the name
			local match, matches = byKey[keep], 1
			if not match then
				local name = term:lower()
				matches = 0
				for _, item in ipairs(items) do
					-- lengths first: lower() makes a new string
					if #item.name == #name and item.name:lower() == name then match, matches = item, matches + 1 end
				end
			end
			if matches == 1 then Select(match) end
		end, filter)
	end
	p.searchButton = Button(p, "HagglethornSearchButton", SEARCH, 80, function() Search() end)
	p.searchButton:SetPoint("TOPRIGHT", 25, -39)
	local reset = Button(p, nil, RESET, 80, function()
		search:SetText("")
		minLevel:SetText("")
		maxLevel:SetText("")
		usable:SetChecked(nil)
		Rarity(nil)
		clearCategory()
	end)
	reset:SetPoint("TOPLEFT", 78, -75)
	function p.FiltersChanged()
		SetEnabled(reset, search:GetText() ~= "" or minLevel:GetText() ~= "" or maxLevel:GetText() ~= ""
			or usable:GetChecked() or quality or category())
	end
	for _, box in ipairs({ search, minLevel, maxLevel }) do
		box:SetScript("OnEnterPressed", function() Search() end)
		box:SetScript("OnTextChanged", p.FiltersChanged)
	end
	usable:SetScript("OnClick", p.FiltersChanged)
	p.FiltersChanged()

	p.buyButton = Button(p, "HagglethornBuyButton", "Buy", 80, function()
		quantity:ClearFocus()
		Purchase(selected, quantity:GetNumber())
	end)
	p.buyButton:SetPoint("RIGHT", p.close, "LEFT")
	p.refresh = Button(p, nil, REFRESH or "Refresh", 80, function() p:Reload() end)
	p.refresh:SetPoint("RIGHT", p.buyButton, "LEFT")

	local function UpdateForm()
		if Buying() then return p.buyButton:Disable() end -- the strip shows the progress
		local total, can = "", false
		local want = quantity:GetNumber()
		if selected and want > 0 then
			local _, got, cost = ns.Plan(selected, want)
			if got == 0 then
				total = "|cffff2020None for sale.|r"
			else
				can = cost <= GetMoney()
				total = ("%s%s|r (%d)"):format(can and "Total: " or "|cffff2020Total: ", Money(cost), got)
				if got < want then total = total .. " |cffff2020all|r" end
			end
		end
		p.strip:SetText(total)
		SetEnabled(p.buyButton, can and not job and not Busy())
	end
	quantity:SetScript("OnTextChanged", UpdateForm)

	local update = List(p, "HagglethornBuy", {
		x = 195, headerX = 186, headerY = -82, rowY = -110, rows = 8,
		widths = { 214, 57, 91, 76, 207 }, narrow = 184,
		titles = { RARITY, LEVEL_ABBR, "Available", "Auctions", "Unit Price" },
		scrollWidth = 465, scrollHeight = 306, scrollX = 39, scrollY = -105,
		row = { 625, 600 }, hover = { 589, 562 },
		sort = 1, highFirst = 2,
		keys = {
			function(item) return item.quality or 1 end,
			function(item) return item.level or 0 end,
			function(item) return item.available end,
			function(item) return #item end,
			function(item) return UnitPrice(item) or math.huge end,
		},
		nameWidth = 167, cellHeight = 32, cells = { { 205, 52 }, { 267, 65 }, { 345, 78 } },
	}, function(row, item)
		row.selected = item == selected
		FillRow(row, item, UnitPrice(item))
		local level = item.level or ""
		if item.level and item.level > UnitLevel("player") then level = RED_FONT_COLOR_CODE .. level .. FONT_COLOR_CODE_CLOSE end
		row.cells[1]:SetText(level)
		row.cells[2]:SetText(item.available)
		row.cells[3]:SetText(#item)
		if item.usable then row.icon:SetVertexColor(1, 1, 1) else row.icon:SetVertexColor(1, 0.1, 0.1) end
		if row.selected then row:LockHighlight() else row:UnlockHighlight() end
	end, function(item)
		if GetCVarBool("auctionDisplayOnCharacter") then DressUpItemLink(item.link) end
		if Buying() then return end
		Select(item)
		p:Update()
	end)

	function p:Reload()
		Search(selected and Key(selected.name, selected.link) or "")
	end

	function p:Update()
		update()
		UpdateForm()
		if #p.data > 0 and not job then Status(p) end
		p.title:SetText(p.incomplete and #p.data > 0 and "Buy Auctions - |cffff2020Incomplete results|r" or "Buy Auctions")
		SetEnabled(p.refresh, term and not job and not Busy())
		SetEnabled(p.searchButton, not Buying() and not Busy())
	end

	p.ui = { nameText = nameText, search = search, levelText = levelText, minLevel = minLevel, hyphen = hyphen,
		maxLevel = maxLevel, drop = drop, usable = usable, dress = dress, reset = reset, quantity = quantity,
		quantityText = quantityText }
	for _, b in ipairs({ p.searchButton, p.buyButton, p.refresh }) do ExplainBusy(b) end
	p.buttons = { p.searchButton, reset, p.buyButton, p.refresh, p.close }
	return p
end

---------------------------------------------------------------- Sell

local function CreateSell()
	local p = Panel("Sell Items", { "Auction-TopLeft", "Auction-Top", "Auction-TopRight", "Auction-BotLeft", "Auction-Bot", "Auction-BotRight" })
	local item -- what sits in the game's sell slot
	local post -- set while an incomplete stack waits for the full ones to be listed
	HagglethornDB = HagglethornDB or {}
	local duration = HagglethornDB.duration or 3

	local tabText = Label(p, "GameFontHighlightSmall", CREATE_AUCTION, "TOP", p, "TOPLEFT", 121, -55)
	local itemText = Label(p, "GameFontNormalSmall", AUCTION_ITEM, "TOPLEFT", 25, -80)

	local slot = CreateFrame("Button", nil, p)
	slot:SetSize(37, 37)
	slot:SetPoint("TOPLEFT", 30, -94)
	local back = slot:CreateTexture(nil, "BACKGROUND")
	back:SetTexture("Interface\\AuctionFrame\\UI-AuctionFrame-ItemSlot")
	back:SetTexCoord(0.15625, 0.83203125, 0.171875, 0.796875)
	back:SetSize(173, 40)
	back:SetPoint("TOPLEFT", -2, 2)
	slot.back, p.slot = back, slot
	slot.icon = slot:CreateTexture(nil, "ARTWORK")
	slot.icon:SetAllPoints()
	slot:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
	local slotName = Label(slot, "GameFontNormal", "", "TOPLEFT", slot, "TOPRIGHT", 5, 0)
	slotName:SetSize(124, 30)
	local function Drop()
		if not (post or Buying()) then ClickAuctionSellItemButton() end
		ClearCursor()
	end
	slot:RegisterForDrag("LeftButton")
	slot:SetScript("OnClick", Drop)
	slot:SetScript("OnDragStart", Drop)
	slot:SetScript("OnReceiveDrag", Drop)
	slot:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		if GetAuctionSellItemInfo() then
			GameTooltip:SetAuctionSellItem()
		else
			GameTooltip:SetText(AUCTION_ITEM_TEXT, 1, 1, 1)
		end
	end)
	slot:SetScript("OnLeave", HideTooltip)
	-- the only way to get the link of the item in the sell slot
	local scanner = CreateFrame("GameTooltip", "HagglethornScanner", nil, "GameTooltipTemplate")
	local function SlotLink()
		scanner:SetOwner(UIParent, "ANCHOR_NONE")
		scanner:SetAuctionSellItem()
		return select(2, scanner:GetItem())
	end
	local function SetSlot(texture, name, quality)
		slot.icon:SetTexture(texture)
		slotName:SetText(name or "")
		local c = ITEM_QUALITY_COLORS[quality or 1]
		slotName:SetTextColor(c.r, c.g, c.b)
		if slot.skin then slot.skin(quality) end
	end

	local quantity = EditBox(p, "HagglethornSellQuantity", 50, 20, true, 5)
	quantity:SetPoint("TOPLEFT", 33, -147)
	local quantityText = Label(quantity, "GameFontNormalSmall", "Number of Items", "BOTTOMLEFT", quantity, "TOPLEFT", -8, 3)
	local size = EditBox(p, "HagglethornStackSize", 50, 20, true, 4)
	size:SetPoint("TOPLEFT", quantity, "BOTTOMLEFT", 0, -15)
	local sizeText = Label(size, "GameFontNormalSmall", "Stack Size", "BOTTOMLEFT", size, "TOPLEFT", -8, 3)

	-- the Auctions tab's "Maximum" buttons
	local function MaxButton(name, box, value)
		local m = Button(box, name, MAXIMUM, 100, function() box:SetNumber(value()) end, "UIPanelButtonTemplate2")
		m:SetHeight(21)
		m:SetPoint("LEFT", box, "RIGHT", 5, 1)
		-- greyed out once the box already holds it
		function m:Refresh() SetEnabled(self, not post and box:GetNumber() ~= value()) end
		return m
	end
	local maxItems = MaxButton("HagglethornMaxItems", quantity, function() return item.have end)
	local maxStack = MaxButton("HagglethornMaxStack", size, function() return math.min(item.have, item.max) end)

	local slotCount = Label(slot, "NumberFontNormal", "", "BOTTOMRIGHT", -5, 2)

	local price = CreateFrame("Frame", "HagglethornUnitPrice", p, "MoneyInputFrameTemplate")
	price:SetPoint("TOPLEFT", 33, -228)
	local priceText = Label(price, "GameFontNormalSmall", "Unit Price", "BOTTOMLEFT", price, "TOPLEFT", -8, 3)
	local shown = 0 -- what the addon last put in the price box; anything else was typed

	local info = Label(p, "GameFontHighlightSmall", "", "TOPLEFT", 25, -253)
	info:SetWidth(180)
	info:SetJustifyH("LEFT")
	info:SetSpacing(4)
	local totalText = Label(p, "GameFontHighlightSmall", "Total:", "TOPLEFT", info, "BOTTOMLEFT", 0, -6)
	local totalMoney = MoneyFrame(p, "HagglethornTotal")
	totalMoney:SetPoint("LEFT", totalText, "RIGHT", 5, 0)

	local drop = CreateFrame("Frame", "HagglethornDuration", p, "UIDropDownMenuTemplate")
	drop:SetPoint("BOTTOMRIGHT", p, "BOTTOMLEFT", 217, 89)
	local durationText = Label(drop, "GameFontNormalSmall", "Duration", "LEFT", drop, "RIGHT", -192, 3)

	local depositText = Label(p, "GameFontNormal", DEPOSIT_COLON or "Deposit:", "LEFT", p, "BOTTOMLEFT", 25, 75)
	local deposit = MoneyFrame(p, "HagglethornDeposit")
	deposit:SetPoint("LEFT", depositText, "RIGHT", 5, -1)

	-- full stacks, then what is left over as one smaller stack
	local function Split()
		local n, q = size:GetNumber(), quantity:GetNumber()
		if n < 1 or q < 1 or n > item.max or q > item.have then return end
		return math.floor(q / n), n, q % n
	end
	-- for a stack, never less than a vendor pays, and whether it had to be raised to that; nil without a price
	local function Price(count)
		local total
		if item.price then
			total = item.price * count
		elseif item.scanned then
			total = ns.SellPrice(item.best, item.cut, count)
		end
		if not total or total == 0 then return end
		local least = item.vendor * count
		return math.min(math.max(total, least), 2147483647), total < least -- the most the game can hold
	end
	-- the suggestion, until a price is typed
	local function ShowPrice()
		if item and item.price then return end
		shown = 0
		if item and item.scanned and item.best then
			shown = math.max(1, item.vendor, math.floor(item.best - item.cut + 0.5))
		end
		if MoneyInputFrame_GetCopper(price) ~= shown then MoneyInputFrame_SetCopper(price, shown) end
	end

	p.create = Button(p, "HagglethornCreateButton", CREATE_AUCTION, 191, function()
		local full, n, rest = Split()
		if full == 0 then
			local each = Price(rest)
			StartAuction(each, each, duration, rest, 1)
			return
		end
		if rest > 0 then
			post = { name = item.name, id = item.id, batch = full, count = rest, price = (Price(rest)), duration = duration, time = 0 }
			p.poster:Show()
		end
		local each = Price(n)
		StartAuction(each, each, duration, n, full)
		p:Update()
	end, "UIPanelButtonTemplate2")
	p.create:SetHeight(20)
	p.create:SetPoint("BOTTOMLEFT", 18, 39)
	p.refresh = Button(p, "HagglethornSellRefresh", REFRESH or "Refresh", 126, function() p:Reload() end, "UIPanelButtonTemplate2")
	p.refresh:SetPoint("RIGHT", p.close, "LEFT", 2, 0)
	p.status = Label(p, "GameFontHighlightSmall", "", "BOTTOMLEFT", 225, 20)

	local function UpdateForm()
		ShowPrice()
		local text, fee, total, can = "", 0, 0, false
		if item then
			local full, n, rest = Split()
			if size:GetNumber() > item.max then
				text = text .. ("\n|cffff2020Stacks hold %d.|r"):format(item.max)
			elseif quantity:GetNumber() > item.have then
				text = text .. "\n|cffff2020Not that many.|r"
			elseif full then
				if full > 0 then
					text = text .. ("\n%d x stack of %d"):format(full, n)
					fee = CalculateAuctionDeposit(duration, n, full)
					total = full * (Price(n) or 0)
				end
				if rest > 0 then
					text = text .. ("\n1 x stack of %d"):format(rest)
					fee = fee + CalculateAuctionDeposit(duration, rest, 1)
					total = total + (Price(rest) or 0)
				end
				if select(2, Price(1)) then
					text = text .. "\n|cffff2020Too cheap, using vendor price.|r"
				end
				can = total > 0 and fee <= GetMoney()
			end
		end
		info:SetText(text:sub(2)) -- every line starts with a line break
		local several = item and item.have > 1
		if several then
			maxItems:Refresh()
			maxStack:Refresh()
		end
		SetShown(quantity, several)
		SetShown(size, several)
		slotCount:SetText(several and item.have or "")
		MoneyFrame_Update("HagglethornTotal", total)
		SetShown(totalText, total > 0)
		SetShown(totalMoney, total > 0)
		MoneyFrame_Update("HagglethornDeposit", fee)
		SetEnabled(p.create, can and not job and not post)
	end
	quantity:SetScript("OnTextChanged", UpdateForm)
	size:SetScript("OnTextChanged", UpdateForm)
	MoneyInputFrame_SetOnValueChangedFunc(price, function()
		local typed = MoneyInputFrame_GetCopper(price)
		if item and (item.price or typed ~= shown) then item.price = typed end
		UpdateForm()
	end)

	UIDropDownMenu_Initialize(drop, function()
		for i, label in ipairs(DURATIONS) do
			local entry = UIDropDownMenu_CreateInfo()
			entry.text, entry.checked = label, i == duration
			entry.func = function()
				duration, HagglethornDB.duration = i, i
				UIDropDownMenu_SetText(drop, label)
				UpdateForm()
			end
			UIDropDownMenu_AddButton(entry)
		end
	end)
	UIDropDownMenu_SetWidth(drop, 80)
	UIDropDownMenu_SetText(drop, DURATIONS[duration])

	local update = List(p, "HagglethornSell", {
		x = 219, headerY = -51, rowY = -76, rows = 9,
		widths = { 283, 108, 213 }, narrow = 193,
		titles = { "Stack", "Seller", "Unit Price" },
		scrollWidth = 435, scrollHeight = 339, scrollX = 40, scrollY = -72,
		row = { 599, 576 }, hover = { 565, 543 },
		sort = 3,
		keys = {
			function(a) return a.count end,
			function(a) return a.owner or "" end,
			function(a) return a.buyout > 0 and a.buyout / a.count or math.huge end,
		},
		nameWidth = 230, cellHeight = 28, cells = { { 279, 104 } },
	}, function(row, a)
		FillRow(row, p.data, a.buyout > 0 and a.buyout / a.count)
		row.count:SetText(a.count > 1 and a.count or "")
		row.cells[1]:SetText(a.owner or "")
	end, function(a) -- go 10 copper under the clicked auction
		if not item or a.buyout == 0 then return end -- bid only
		item.price = math.max(1, math.floor(a.buyout / a.count) - 10)
		MoneyInputFrame_SetCopper(price, item.price)
		UpdateForm()
	end)

	function p:Update()
		update()
		UpdateForm()
		SetEnabled(p.refresh, item and not job and not Busy())
	end

	local function Market()
		-- what every auction has in common is kept once
		local found = { name = item.name, texture = item.texture, quality = item.quality }
		item.scanned = false
		p.data = found
		if Busy() then
			Stop() -- a check still running is for the previous item
			return Status(p, "Waiting for another addon to finish searching.")
		end
		local name, id = item.name, item.id
		Scan(p, name, function(i)
			local listed, _, count, _, _, _, _, _, buyout, _, _, owner = GetAuctionItemInfo("list", i)
			local link = GetAuctionItemLink("list", i)
			if listed == name and (not id or ItemId(link) == id) then
				found[#found + 1] = { count = count, buyout = buyout or 0, owner = owner, link = link }
			end
		end, function(complete)
			p.Sort()
			-- never suggest a price from half a search
			if complete then
				item.scanned = GetTime()
				item.best, item.cut = ns.Undercut(found, UnitName("player"))
				if not item.best then Status(p, "Nobody is selling this. Enter a unit price.") end
			end
		end)
	end

	-- back to the suggested price
	function p:Reload()
		item.price = nil
		Market()
	end

	-- called when the sell slot changes and when the tab is opened
	function p:Item()
		if post or Buying() then return p:Update() end
		local name, texture, count, quality = GetAuctionSellItemInfo()
		local link = name and SlotLink()
		local id = ItemId(link)
		if not name then
			item = nil
			p.data = {}
			SetSlot(nil)
			quantity:SetText("")
			size:SetText("")
			if job and job.panel == p then Stop() end
			Status(p, "Right-click an item in your bags, or drag it into the slot.")
		elseif not item or item.name ~= name or item.id ~= id then
			local _, _, _, _, _, _, _, max, _, _, vendor = GetItemInfo(link or name)
			item = { name = name, id = id, texture = texture, quality = quality, max = max or count, vendor = vendor or 0, have = math.max(GetItemCount(link or name), count) }
			SetSlot(texture, name, quality)
			quantity:SetNumber(count)
			size:SetNumber(count)
			Market()
		else
			item.have = math.max(GetItemCount(link or name), count)
			-- a suggestion is good for a minute
			if not (item.scanned and GetTime() - item.scanned < 60) and not (job and job.panel == p) then Market() end
		end
		p:Update()
	end

	p.poster = CreateFrame("Frame")
	p.poster:Hide()
	local function EndPost(problem)
		if not post then return end
		if problem then Log(("%s: the last stack of %d was not listed. %s"):format(post.name, post.count, problem)) end
		post, item = nil, nil
		p.poster:Hide()
		StaticPopup_Hide("HAGGLETHORN_LIST")
		if p:IsVisible() then p:Item() end
	end

	local function FindInBags(name, id)
		for bag = 0, 4 do
			for i = 1, GetContainerNumSlots(bag) do
				local link = GetContainerItemLink(bag, i)
				if link and GetItemInfo(link) == name and (not id or ItemId(link) == id) and not select(3, GetContainerItemInfo(bag, i)) then
					return bag, i
				end
			end
		end
	end

	p.poster:SetScript("OnUpdate", function(_, elapsed)
		post.time = post.time + elapsed
		if post.time > 15 then return EndPost("The auction house did not answer.") end
		-- give the bags a moment to catch up with the full stacks
		if not post.ready or post.time < 0.5 then return end
		if GetAuctionSellItemInfo() == post.name then
			p.poster:Hide() -- wait for the click
			if not StaticPopup_Show("HAGGLETHORN_LIST", ("%d x %s"):format(post.count, post.name), Money(post.price)) then
				EndPost("The question could not be shown.")
			end
		else
			local bag, i = FindInBags(post.name, post.id)
			if bag then
				PickupContainerItem(bag, i)
				ClickAuctionSellItemButton()
				ClearCursor()
			end
		end
	end)

	StaticPopupDialogs.HAGGLETHORN_LIST = {
		text = "List the last %s for %s?",
		button1 = ACCEPT,
		button2 = CANCEL,
		OnAccept = function()
			if GetAuctionSellItemInfo() ~= post.name then return EndPost("It left the slot.") end
			StartAuction(post.price, post.price, post.duration, post.count, 1)
			EndPost()
		end,
		OnCancel = function() EndPost("Cancelled.") end,
		timeout = 0,
		whileDead = 1,
		hideOnEscape = 1,
	}

	function p:PostEvent(event, a, b)
		if not post then return end
		if event == "AUCTION_HOUSE_CLOSED" then
			EndPost("The auction house was closed.")
		elseif event == "AUCTION_MULTISELL_FAILURE" then
			EndPost("Listing was interrupted.")
		elseif event == "AUCTION_MULTISELL_UPDATE" then
			post.ready, post.time = a == b, 0
		elseif event == "CHAT_MSG_SYSTEM" and a == ERR_AUCTION_STARTED and post.batch == 1 then
			post.ready, post.time = true, 0
		end
	end

	p.ui = { tabText = tabText, itemText = itemText, quantity = quantity, quantityText = quantityText, size = size,
		sizeText = sizeText, price = price, priceText = priceText, info = info, drop = drop, durationText = durationText, depositText = depositText }
	ExplainBusy(p.refresh)
	p.buttons = { maxItems, maxStack, p.create, p.refresh, p.close }
	return p
end

---------------------------------------------------------------- tabs

local function AddTab(label, panel)
	local n = AuctionFrame.numTabs + 1
	local tab = CreateFrame("Button", "AuctionFrameTab" .. n, AuctionFrame, "AuctionTabTemplate")
	tab:SetID(n)
	tab:SetText(label)
	PanelTemplates_TabResize(tab, 0)
	PanelTemplates_SetNumTabs(AuctionFrame, n)
	PanelTemplates_EnableTab(AuctionFrame, n)
	panel.tab = tab
end

local ART = "Interface\\AuctionFrame\\UI-AuctionFrame-"

-- 3.3.5 can leave children beneath their parent: take the leader's strata and level (one up
-- if it is the parent) and restack them all. leader == frame restacks in place.
local function Follow(frame, leader)
	local function Place(f, strata, level)
		local old, children, offsets = f:GetFrameLevel(), { f:GetChildren() }, {}
		for i, child in ipairs(children) do -- read before moving anything
			offsets[i] = child:GetFrameLevel() - old
			-- backdrops (ElvUI's, or marked .below) belong underneath
			if child ~= f.backdrop and not child.below then offsets[i] = math.max(offsets[i], 1) end
		end
		f:SetFrameStrata(strata)
		f:SetFrameLevel(level)
		for i, child in ipairs(children) do Place(child, strata, math.max(level + offsets[i], 0)) end
	end
	local strata, level = leader:GetFrameStrata(), leader:GetFrameLevel()
	if leader ~= frame then -- above everything in the leader's window, not only its panel
		local function Top(f)
			for _, child in ipairs({ f:GetChildren() }) do
				if child ~= frame and child:IsShown() and child:GetFrameStrata() == strata then
					level = math.max(level, child:GetFrameLevel())
					Top(child)
				end
			end
		end
		Top(leader)
		level = level + 1
	end
	Place(frame, strata, level)
end

local function OnTab(self)
	if job and self ~= job.panel.tab then Stop("Stopped.") end
	-- while on, the game puts a right-clicked bag item in the sell slot instead of using it; Auctions sets its own
	if self ~= AuctionFrameTab3 then SetAuctionsTabShowing(self == sell.tab) end
	for _, p in ipairs({ buy, sell }) do
		if p.tab == self then
			for i, part in ipairs(PARTS) do
				_G["AuctionFrame" .. part]:SetTexture(ART .. p.art[i])
			end
			p:Show()
			Follow(p, AuctionFrame)
			if p.Item then p:Item() end
			p:Update()
		else
			p:Hide()
		end
	end
end

-- ElvUI: every number here is what its AuctionHouse skin does to the Browse tab (Buy) and the Auctions tab (Sell)
local function Skin()
	if not (ElvUI and AuctionFrame.backdrop) then return end
	local E = ElvUI[1]
	local S = E:GetModule("Skins")

	local function ScrollBar(scroll)
		local bar = _G[scroll:GetName() .. "ScrollBar"]
		scroll:StripTextures()
		S:HandleScrollBar(bar)
		bar:Point("TOPLEFT", scroll, "TOPRIGHT", 3, -19)
		bar:Point("BOTTOMLEFT", scroll, "BOTTOMRIGHT", 3, 19)
	end
	local function Backdrop(p, left, top, right)
		local back = CreateFrame("Frame", nil, p)
		back:SetTemplate("Transparent")
		back:SetFrameLevel(p:GetFrameLevel() - 1)
		back.below = true
		back:Point("TOPLEFT", left, top)
		back:Point("BOTTOMRIGHT", right, 60)
		return back
	end
	local function EditBoxes(...)
		for _, e in ipairs({ ... }) do
			S:HandleEditBox(e)
			e:SetTextInsets(1, 1, -1, 1)
		end
	end
	-- x, top: where the rows start; row and last: widths without and with a scroll bar
	local function List(p, x, top, scrollWidth, scrollHeight, row, last)
		local layout = p.layout
		layout.row, layout.widths[#layout.widths], layout.narrow = row, last[1], last[2]
		ScrollBar(p.scroll)
		p.scroll:Size(scrollWidth, scrollHeight)
		p.scroll:Point("TOPRIGHT", 45, top)
		local back = Backdrop(p, x - 4, top, 66)
		p.OnScroll = function(long) back:Point("BOTTOMRIGHT", long and 45 or 66, 60) end
		for i, h in ipairs(p.headers) do
			h:StripTextures()
			h:SetNormalTexture([[Interface\Buttons\UI-SortArrow]])
			h:StyleButton()
			if i == 1 then h:Point("TOPLEFT", x - 5, top + 19) end
		end
		for i, row in ipairs(p.rows) do
			row:StripTextures()
			row:Point("TOPLEFT", x, top - 3 - (i - 1) * ROW_HEIGHT)
			row.hover:SetTexture(E.Media.Textures.Highlight)
			row.hover:SetInside()
			for _, t in ipairs(row.art) do t:Hide() end
			local item = row.item
			item:SetTemplate()
			item:StyleButton()
			item:Point("TOPLEFT", 0, -1)
			item:Size(34)
			row.icon:SetTexCoord(unpack(E.TexCoords))
			row.icon:SetInside()
			row.skin = function(c)
				row.hover:SetVertexColor(c.r, c.g, c.b, 0.35)
				item:SetBackdropBorderColor(c.r, c.g, c.b)
			end
		end
	end

	for _, p in ipairs({ buy, sell }) do
		S:HandleTab(p.tab)
		p.title:ClearAllPoints()
		p.title:Point("TOP", AuctionFrame, "TOP", 0, -5)
		for _, b in ipairs(p.buttons) do S:HandleButton(b, true) end
		p.close:Point("BOTTOMRIGHT", 66, 31)
	end

	-- Buy, as Browse
	local u = buy.ui
	List(buy, 191, -86, 616, 301, { 629, 608 }, { 209, 188 })

	S:HandleDropDownBox(u.drop, 155)
	for _, c in ipairs({ u.usable, u.dress }) do S:HandleCheckBox(c) end
	EditBoxes(u.search, u.minLevel, u.maxLevel, u.quantity)

	u.nameText:Point("TOPLEFT", 25, -19)
	u.search:Size(163, 18)
	u.search:Point("TOPLEFT", u.nameText, "BOTTOMLEFT", -5, -4)
	u.reset:Point("TOPLEFT", 104, -59)
	u.levelText:Point("BOTTOMLEFT", buy, "TOPLEFT", 233, -31)
	u.minLevel:Point("TOPLEFT", u.levelText, "BOTTOMLEFT", 0, -6)
	u.hyphen:Point("LEFT", u.minLevel, "RIGHT", 2, 1)
	u.maxLevel:Point("LEFT", u.minLevel, "RIGHT", 12, 0)
	buy.searchButton:Point("TOPRIGHT", 15, -34)

	-- the Bid price's spot
	u.quantity:Point("TOPLEFT", buy, "BOTTOMLEFT", 341, 52)
	u.quantityText:Point("RIGHT", u.quantity, "LEFT", -12, -1)
	buy.buyButton:Point("RIGHT", buy.close, "LEFT", -5, 0)
	buy.refresh:Point("RIGHT", buy.buyButton, "LEFT", -5, 0)

	ScrollBar(buy.filterScroll)
	buy.filterScroll:Size(144, 301)
	buy.filterScroll:Point("TOPRIGHT", buy, "TOPLEFT", 163, -86)
	for _, b in ipairs(buy.filters) do
		b:StripTextures()
		local highlight = b:GetHighlightTexture()
		highlight:SetTexture(E.Media.Textures.Highlight)
		highlight:SetInside()
		highlight:SetVertexColor(0.9, 0.9, 0.9, 0.35)
	end
	buy.filters[1]:Point("TOPLEFT", 23, -87)

	local left = Backdrop(buy, 19, -86, -574)
	buy.filterWidth = 157
	buy.OnFilters = function(long) left:Point("BOTTOMRIGHT", long and -595 or -574, 60) end

	-- Sell, as Auctions
	u = sell.ui
	List(sell, 219, -49, 588, 338, { 601, 580 }, { 224, 203 })

	S:HandleDropDownBox(u.drop)
	EditBoxes(u.quantity, u.size, HagglethornUnitPriceGold, HagglethornUnitPriceSilver, HagglethornUnitPriceCopper)

	u.tabText:Point("TOP", sell, "TOPLEFT", 115, -32)
	u.itemText:Point("TOPLEFT", 25, -56)

	local slot = sell.slot
	slot.back:Hide()
	slot:SetTemplate("Default", true)
	slot:StyleButton(nil, true)
	slot:Point("TOPLEFT", 30, -71)
	slot.icon:SetTexCoord(unpack(E.TexCoords))
	slot.icon:SetInside()
	slot.skin = function(quality)
		if quality then
			slot:SetBackdropBorderColor(GetItemQualityColor(quality))
		else
			slot:SetBackdropBorderColor(unpack(E.media.bordercolor))
		end
	end

	u.quantity.backdrop:SetAllPoints()
	u.quantity:Point("TOPLEFT", 34, -128)
	u.quantityText:Point("BOTTOMLEFT", u.quantity, "TOPLEFT", -8, 2)
	u.size.backdrop:SetAllPoints()
	u.size:Point("TOPLEFT", u.quantity, "BOTTOMLEFT", 0, -19)
	u.sizeText:Point("BOTTOMLEFT", u.size, "TOPLEFT", -9, 2)
	u.price:Point("TOPLEFT", 34, -212)
	u.priceText:Point("BOTTOMLEFT", u.price, "TOPLEFT", -9, 2)
	u.info:Point("TOPLEFT", 25, -236)

	u.drop:Point("BOTTOMRIGHT", sell, "BOTTOMLEFT", 216, 109)
	u.durationText:Point("LEFT", u.drop, "RIGHT", -190, 3)
	u.depositText:Point("LEFT", sell, "BOTTOMLEFT", 26, 103)
	sell.create:Width(185)
	sell.create:Point("BOTTOMLEFT", 23, 64)
	sell.refresh:Point("RIGHT", sell.close, "LEFT", -5, 0)
	sell.status:Point("BOTTOMLEFT", 225, 37)

	Backdrop(sell, 19, -49, -546)

	buy.Sort()
	sell.Sort()
end

-- Buy and Sell take the place of Browse and Bids, ahead of Auctions
local function ArrangeTabs()
	local gap = ElvUI and AuctionFrame.backdrop and -15 or -8
	local function Place(tab, ...)
		tab:ClearAllPoints()
		tab:SetPoint(...)
	end
	Place(buy.tab, "TOPLEFT", AuctionFrameTab1, "TOPLEFT")
	Place(sell.tab, "TOPLEFT", buy.tab, "TOPRIGHT", gap, 0)
	Place(AuctionFrameTab3, "TOPLEFT", sell.tab, "TOPRIGHT", gap, 0)
	AuctionFrameTab1:Hide()
	AuctionFrameTab2:Hide()
	-- a tab another addon put after Sell would cover Auctions
	for i = sell.tab:GetID() + 1, AuctionFrame.numTabs do
		local tab = _G["AuctionFrameTab" .. i]
		if tab and select(2, tab:GetPoint(1)) == sell.tab then Place(tab, "TOPLEFT", AuctionFrameTab3, "TOPRIGHT", gap, 0) end
	end
end

local function Setup()
	buy, sell = CreateBuy(), CreateSell()
	AddTab("Buy", buy)
	AddTab("Sell", sell)
	for i = 1, AuctionFrame.numTabs do _G["AuctionFrameTab" .. i]:HookScript("OnClick", OnTab) end
	-- tabs that other addons add later
	hooksecurefunc("PanelTemplates_SetTab", function(frame, id)
		if frame == AuctionFrame and id ~= buy.tab:GetID() and id ~= sell.tab:GetID() then OnTab(_G["AuctionFrameTab" .. id]) end
	end)
	AuctionFrame:HookScript("OnHide", OnTab) -- not a tab, so both panels hide

	-- shift-click an item to search for it
	hooksecurefunc("ChatEdit_InsertLink", function(link)
		local name = link and GetItemInfo(link)
		if name and buy:IsVisible() and not ChatEdit_GetActiveWindow() then buy.ui.search:SetText(name) end
	end)

	local ok, err = pcall(Skin) -- a modified ElvUI must not break the addon
	if not ok then geterrorhandler()(err) end
	ArrangeTabs()
	-- again on the next frame, once other addons have added theirs
	buy:SetScript("OnUpdate", function(self)
		self:SetScript("OnUpdate", nil)
		ArrangeTabs()
	end)

	-- Blizzard opens on Browse every time; go on to Buy. The first window is already open by now.
	AuctionFrame:HookScript("OnShow", function() buy.tab:Click() end)
	if AuctionFrame:IsShown() then buy.tab:Click() end
end

local BID_ERRORS = {}
for _, key in ipairs({ "ERR_AUCTION_DATABASE_ERROR", "ERR_AUCTION_HIGHER_BID", "ERR_ITEM_NOT_FOUND", "ERR_AUCTION_BID_OWN" }) do
	if _G[key] then BID_ERRORS[_G[key]] = true end
end

local events = CreateFrame("Frame")
events:RegisterEvent("AUCTION_HOUSE_SHOW")
events:RegisterEvent("AUCTION_HOUSE_CLOSED")
events:RegisterEvent("AUCTION_ITEM_LIST_UPDATE")
events:RegisterEvent("NEW_AUCTION_UPDATE")
events:RegisterEvent("CHAT_MSG_SYSTEM")
events:RegisterEvent("UI_ERROR_MESSAGE")
events:RegisterEvent("AUCTION_MULTISELL_UPDATE")
events:RegisterEvent("AUCTION_MULTISELL_FAILURE")
events:SetScript("OnEvent", function(_, event, msg, arg2)
	if event == "AUCTION_HOUSE_SHOW" then
		if not buy and AuctionFrame then
			Setup()
			Setup = nil -- runs once: lets go of all the code that built the tabs
		end
	elseif not buy then
		return
	elseif event == "AUCTION_HOUSE_CLOSED" then
		rival:Hide()
		Stop("")
		sell:PostEvent(event)
	elseif event == "AUCTION_ITEM_LIST_UPDATE" then
		if job and not job.answered then job.answered, job.time = true, 0 end -- names get a second from here
	elseif event == "NEW_AUCTION_UPDATE" then
		if sell:IsVisible() then sell:Item() end
	else
		sell:PostEvent(event, msg, arg2)
		if not (job and job.state == "bid") then return end
		if event == "CHAT_MSG_SYSTEM" and msg == ERR_AUCTION_BID_PLACED then
			job.result(true)
		elseif event == "UI_ERROR_MESSAGE" and msg == ERR_NOT_ENOUGH_MONEY then
			job.state = "answered"
			Fail("Not enough money.")
		elseif event == "UI_ERROR_MESSAGE" and BID_ERRORS[msg] then
			job.result(false)
		end
	end
end)
