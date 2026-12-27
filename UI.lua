-- The FirstListing tab: registered with LibAHTab (Auctionator ships it) so it sits with
-- Auctionator's tabs at the bottom of the AH and draws inside AuctionHouseFrame. Without
-- LibAHTab it falls back to a panel docked right of the AH.
-- Top: Scan, progress, Post Next, settings, show ignored. Below: one row per item.
local _, ns = ...

local ROW_H = 24
local HEADER_H = 58
local frame, rows, offset, data = nil, {}, 0, {}
local settingsPanel

-- Columns: { key, title, width, justify }
local COLS = {
  { "name", "Item", 190, "LEFT" },
  { "bags", "Bags", 40, "RIGHT" },
  { "qty", "Qty", 40, "CENTER" },
  { "mine", "My price", 80, "RIGHT" },
  { "ahead", "Ahead", 50, "RIGHT" },
  { "price", "Post at", 100, "CENTER" },
  { "status", "Status", 100, "LEFT" },
  { "actions", "", 172, "LEFT" },
}

local STATUS_TEXT = {
  notScanned = { "not scanned", 0.6, 0.6, 0.6 },
  noPrice = { "no price", 0.6, 0.6, 0.6 },
  undercut = { "undercut", 1, 0.6, 0.1 },
  front = { "front", 0.3, 1, 0.3 },
  notListed = { "not listed", 0.9, 0.9, 0.9 },
}

local function text(parent, font, justify)
  local t = parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlightSmall")
  t:SetJustifyH(justify or "LEFT")
  t:SetWordWrap(false)
  return t
end

local function button(parent, label, w, h)
  local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  b:SetSize(w, h or 22)
  b:SetText(label)
  return b
end

local function tip(f, title, body)
  f:HookScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText(title)
    if body then GameTooltip:AddLine(body, 1, 1, 1, true) end
    GameTooltip:Show()
  end)
  f:HookScript("OnLeave", function() GameTooltip:Hide() end)
end

local function editBox(parent, w)
  local e = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
  e:SetSize(w, 20)
  e:SetAutoFocus(false)
  e:SetFontObject("GameFontHighlightSmall")
  e:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
  return e
end

-- Pointing at an action holds the scan so the AH is free when you click (Scanner.Hold).
-- Hooked on the button, so it works while the button is greyed out waiting for the AH too.
local function holdOnHover(b)
  b:SetMotionScriptsWhileDisabled(true)
  b:HookScript("OnEnter", function() ns.Scanner.Hold(true) end)
  b:HookScript("OnLeave", function() ns.Scanner.Hold(false) end)
end

-- ---------------------------------------------------------------------------------------------
-- Rows
-- ---------------------------------------------------------------------------------------------
local function colX(i)
  local x = 8
  for j = 1, i - 1 do x = x + COLS[j][3] end
  return x
end

local function rowTooltip(self)
  local r = self.row
  if not r then return end
  GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
  if r.link then GameTooltip:SetHyperlink(r.link) else GameTooltip:SetText(r.name) end
  GameTooltip:AddLine(" ")
  if r.hist then GameTooltip:AddDoubleLine(r.histSource .. " price", ns.Money(r.hist), 1, 1, 1, 1, 1, 1) end
  if r.priceSource == "front" then GameTooltip:AddLine("Post at = the front price.", 0.7, 0.7, 0.7)
  elseif r.priceSource == "history" then GameTooltip:AddLine("Post at = " .. r.histSource .. "'s price (no listings).", 0.7, 0.7, 0.7)
  elseif r.priceSource == "edit" then GameTooltip:AddLine("Post at = your price, until the next scan.", 0.7, 0.7, 0.7) end
  if r.bait then
    local b = r.bait
    local where = b.source == "listings" and "where other sellers' supply starts" or "recent price"
    GameTooltip:AddLine(("Bait: %d from other sellers at %s, below %d%% of %s (%s). Post Next skips this row."):format(
      b.units, ns.Money(b.front), ns.settings.baitPct, ns.Money(b.wall), where), 1, 0.3, 0.3, true)
  end
  GameTooltip:AddLine(r.ignored and "Right-click: show it again." or "Right-click: hide (not for sale).", 0.5, 0.8, 1)
  GameTooltip:Show()
end

local function buildRow(parent, i)
  local f = CreateFrame("Button", nil, parent)
  f:SetHeight(ROW_H)
  f:SetPoint("TOPLEFT", 0, -HEADER_H - (i - 1) * ROW_H)
  f:SetPoint("RIGHT", parent, "RIGHT", -20, 0)
  f:RegisterForClicks("RightButtonUp")

  f.bg = f:CreateTexture(nil, "BACKGROUND")
  f.bg:SetAllPoints()
  f.bg:SetColorTexture(1, 1, 1, i % 2 == 0 and 0.04 or 0)
  f.red = f:CreateTexture(nil, "BACKGROUND", nil, 1)
  f.red:SetAllPoints()
  f.red:SetColorTexture(0.8, 0.1, 0.1, 0.25)
  f:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")

  f.icon = f:CreateTexture(nil, "ARTWORK")
  f.icon:SetSize(ROW_H - 4, ROW_H - 4)
  f.icon:SetPoint("LEFT", colX(1), 0)
  f.name = text(f, "GameFontHighlightSmall")
  f.name:SetPoint("LEFT", f.icon, "RIGHT", 4, 0)
  f.name:SetWidth(COLS[1][3] - ROW_H - 4)

  f.bags = text(f, nil, "RIGHT"); f.bags:SetPoint("LEFT", colX(2), 0); f.bags:SetWidth(COLS[2][3] - 6)

  f.qty = editBox(f, COLS[3][3] - 14)
  f.qty:SetPoint("LEFT", colX(3) + 8, 0)
  f.qty:SetNumeric(true)
  f.qty:SetMaxLetters(4)
  f.qty:SetJustifyH("CENTER")
  local function saveQty(self)
    local n = tonumber(self:GetText())
    if f.row and n and n >= 1 then ns.db.qty[f.row.key] = n end
    self:ClearFocus()
    ns.Changed()
  end
  f.qty:SetScript("OnEnterPressed", saveQty)
  f.qty:SetScript("OnEditFocusLost", saveQty)

  f.mine = text(f, nil, "RIGHT"); f.mine:SetPoint("LEFT", colX(4), 0); f.mine:SetWidth(COLS[4][3] - 6)
  f.ahead = text(f, nil, "RIGHT"); f.ahead:SetPoint("LEFT", colX(5), 0); f.ahead:SetWidth(COLS[5][3] - 6)

  f.price = editBox(f, COLS[6][3] - 14)
  f.price:SetPoint("LEFT", colX(6) + 8, 0)
  f.price:SetJustifyH("RIGHT")
  local function savePrice(self)
    if not f.row then return end
    local typed = ns.Rules.ParseMoney(self:GetText())
    if typed and typed ~= f.row.price then ns.priceEdit[f.row.key] = typed end
    self:ClearFocus()
    ns.Changed()
  end
  f.price:SetScript("OnEnterPressed", savePrice)
  f.price:SetScript("OnEditFocusLost", savePrice)
  tip(f.price, "Post at", "Type a price like 1g 20s 5c (a bare number is copper). It holds until the next scan of this item.")

  f.status = text(f); f.status:SetPoint("LEFT", colX(7) + 4, 0); f.status:SetWidth(COLS[7][3] - 6)

  f.post = button(f, "Post", 50, 20)
  f.post:SetPoint("LEFT", colX(8), 0)
  f.post:SetScript("OnClick", function() if f.row then ns.Actions.Post(f.row) end end)
  holdOnHover(f.post)
  f.cancel = button(f, "Cancel", 74, 20)
  f.cancel:SetPoint("LEFT", f.post, "RIGHT", 2, 0)
  f.cancel:SetScript("OnClick", function() if f.row then ns.Actions.Cancel(f.row) end end)
  holdOnHover(f.cancel)
  tip(f.cancel, "Cancel", "Cancels one of your auctions of this item that someone is ahead of. One per click.")

  local function toggleIgnore()
    if not f.row then return end
    ns.db.ignore[f.row.key] = (not f.row.ignored) or nil
    ns.Changed()
  end
  f.hide = button(f, "Hide", 44, 20)
  f.hide:SetPoint("LEFT", colX(8) + 126, 0)
  f.hide:SetScript("OnClick", toggleIgnore)
  tip(f.hide, "Hide / Show", "Hide: you carry this item but don't list it. It leaves the list, Scan and "
    .. "Post Next skip it. Tick Show hidden to see hidden items; Show brings one back.")

  f:SetScript("OnClick", function(_, btn)
    if btn == "RightButton" then toggleIgnore() end
  end)
  f:SetScript("OnEnter", rowTooltip)
  f:SetScript("OnLeave", function() GameTooltip:Hide() end)
  return f
end

local function fillRow(f, r)
  f.row = r
  if not r then f:Hide() return end
  f:Show()
  f.icon:SetTexture(r.icon or 134400)
  f.name:SetText(r.name)
  f.name:SetTextColor(r.ignored and 0.5 or 1, r.ignored and 0.5 or 1, r.ignored and 0.5 or 1)
  f.bags:SetText(r.bags > 0 and r.bags or "|cff7f7f7f0|r")
  if not f.qty:HasFocus() then f.qty:SetText(r.qty) end
  f.mine:SetText(r.myBest and ns.Money(r.myBest) or "")
  if r.scanned and r.listed and r.ahead then
    f.ahead:SetText(r.partial and ("> " .. r.ahead) or r.ahead)
  else
    f.ahead:SetText("")
  end
  if not f.price:HasFocus() then f.price:SetText(r.price and ns.Money(r.price, true) or "") end
  local st = STATUS_TEXT[r.status]
  local label = st[1]
  if r.ignored then label = "hidden" end
  if r.bait and not r.ignored then label = label .. " |cffff4040bait|r" end
  f.status:SetText(label)
  f.status:SetTextColor(st[2], st[3], st[4])
  f.red:SetShown(r.bait and not r.ignored and true or false)

  f.hide:SetText(r.ignored and "Show" or "Hide")

  -- busy: waiting on our last post/cancel, or the AH's throttle isn't free yet
  local busy = ns.Actions.IsBusy() or ns.Scanner.WillSend() or not ns.ThrottleSettled()
  f.post:SetEnabled(ns.Rules.CanPost(r, busy))
  local n = #r.targets
  f.cancel:SetShown(n > 0)
  f.cancel:SetText(("Cancel (%d)"):format(n))
  f.cancel:SetEnabled(not busy)
end

-- ---------------------------------------------------------------------------------------------
-- Refresh
-- ---------------------------------------------------------------------------------------------
local function visibleRows()
  if not frame then return 0 end
  local h = frame:GetHeight() or 400
  return math.max(1, math.floor((h - HEADER_H - 4) / ROW_H))
end

local function refresh()
  if not frame or not frame:IsVisible() then return end
  data = ns.BuildRows()
  local n = visibleRows()
  offset = math.max(0, math.min(offset, #data - n))
  for i = 1, math.max(n, #rows) do
    if i <= n then
      rows[i] = rows[i] or buildRow(frame, i)
      fillRow(rows[i], data[offset + i])
    elseif rows[i] then
      rows[i]:Hide()
    end
  end
  frame.scroll:SetMinMaxValues(0, math.max(0, #data - n))
  frame.scroll:SetValue(offset)
  frame.scroll:SetShown(#data > n)

  local done, total = ns.Scanner.Progress()
  if done then
    frame.progress:SetText(("Scanning %d/%d"):format(done, total))
  else
    local scanned = 0
    for _, r in ipairs(data) do if r.scanned then scanned = scanned + 1 end end
    frame.progress:SetText(("%d items, %d scanned"):format(#data, scanned))
  end
  frame.scan:SetText(done and "Scanning…" or "Scan")
  frame.scan:SetEnabled(not done)
  local waiting = ns.Actions.IsBusy()
  local throttled = ns.Scanner.WillSend() or not ns.ThrottleSettled()
  local nextRow = ns.Rules.PickNext(data)
  frame.postNext:SetEnabled(not waiting and not throttled and nextRow ~= nil)
  frame.busy:SetText(waiting and "waiting for the server…" or throttled and "AH busy…" or "")
  -- in case the AH's "ready" event doesn't come: look again shortly
  if throttled then C_Timer.After(0.25, ns.Changed) end
  frame.empty:SetShown(#data == 0)
end
ns.RefreshTab = refresh
ns.On("FL_CHANGED", refresh)

-- ---------------------------------------------------------------------------------------------
-- Settings popup
-- ---------------------------------------------------------------------------------------------
local function buildSettings(anchor)
  local p = CreateFrame("Frame", nil, frame, "BackdropTemplate")
  p:SetSize(230, 178)
  p:SetPoint("TOPRIGHT", anchor, "BOTTOMRIGHT", 0, -4)
  p:SetFrameStrata("DIALOG")
  if p.SetBackdrop then
    p:SetBackdrop({ bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
      edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 14,
      insets = { left = 3, right = 3, top = 3, bottom = 3 } })
    p:SetBackdropColor(0, 0, 0, 0.92)
  end
  p:EnableMouse(true)
  p:Hide()

  local dl = text(p, "GameFontNormalSmall"); dl:SetPoint("TOPLEFT", 12, -12); dl:SetText("Duration")
  p.dur = {}
  for i, label in ipairs(ns.DURATIONS) do
    local b = button(p, label, 52, 20)
    b:SetPoint("TOPLEFT", 12 + (i - 1) * 56, -28)
    b:SetScript("OnClick", function() ns.settings.duration = i; p:Sync() end)
    p.dur[i] = b
  end

  local function numberRow(y, label, field, help)
    local l = text(p, "GameFontNormalSmall"); l:SetPoint("TOPLEFT", 12, y); l:SetText(label)
    local e = editBox(p, 44)
    e:SetNumeric(true)
    e:SetPoint("TOPRIGHT", -14, y + 4)
    local function save(self)
      local n = tonumber(self:GetText())
      if n then ns.settings[field] = n end
      self:SetText(ns.settings[field])
      self:ClearFocus()
      ns.Changed()
    end
    e:SetScript("OnEnterPressed", save)
    e:SetScript("OnEditFocusLost", save)
    tip(e, label, help)
    return e
  end
  p.maxAhead = numberRow(-62, "Items ahead allowed", "maxItemsAhead",
    "More than this many items listed ahead of your best price counts as undercut. 0 = you must be in front.")
  p.pct = numberRow(-90, "Bait below (%)", "baitPct",
    "Other sellers' units priced below this percentage of where their supply starts are bait: the row "
      .. "is drawn in red and Post Next skips it.")
  p.depth = numberRow(-118, "Bait: up to (units)", "baitDepth",
    "Supply starts past this many of other sellers' units; fewer cheap units than this can be bait. "
      .. "With this many or fewer listed, a recent price from your price addon is used instead, if you have one.")

  local close = button(p, "Close", 60, 20)
  close:SetPoint("BOTTOMRIGHT", -10, 10)
  close:SetScript("OnClick", function() p:Hide() end)

  function p:Sync()
    for i, b in ipairs(self.dur) do
      local fs = b:GetFontString()
      if fs then fs:SetTextColor(1, i == ns.settings.duration and 0.82 or 1, i == ns.settings.duration and 0 or 1) end
      b:SetAlpha(i == ns.settings.duration and 1 or 0.6)
    end
    self.maxAhead:SetText(ns.settings.maxItemsAhead)
    self.pct:SetText(ns.settings.baitPct)
    self.depth:SetText(ns.settings.baitDepth)
  end
  p:SetScript("OnShow", function(self) self:Sync() end)
  return p
end

-- ---------------------------------------------------------------------------------------------
-- The frame
-- ---------------------------------------------------------------------------------------------
local function build(parent)
  frame = CreateFrame("Frame", "FirstListingFrame", parent)
  frame:EnableMouseWheel(true)

  frame.scan = button(frame, "Scan", 90)
  frame.scan:SetPoint("TOPLEFT", 62, -4) -- clear of the AH's portrait (Auctionator uses x=65)
  frame.scan:SetScript("OnClick", function() ns.ScanAll() end)
  tip(frame.scan, "Scan", "Reads your auctions, then searches every row to see who is ahead of you.")

  frame.postNext = button(frame, "Post Next", 100)
  frame.postNext:SetPoint("LEFT", frame.scan, "RIGHT", 6, 0)
  frame.postNext:SetScript("OnClick", function() ns.Actions.PostNext() end)
  holdOnHover(frame.postNext)
  tip(frame.postNext, "Post Next", "Posts the first row that is undercut or not listed and has stock. "
    .. "Bind a key: Options > Keybindings > AddOns > FirstListing.")

  frame.progress = text(frame, "GameFontNormalSmall")
  frame.progress:SetPoint("LEFT", frame.postNext, "RIGHT", 12, 0)
  frame.busy = text(frame, "GameFontDisableSmall")
  frame.busy:SetPoint("LEFT", frame.progress, "RIGHT", 12, 0)

  local settings = button(frame, "Settings", 80)
  settings:SetPoint("TOPRIGHT", -8, -4)
  settings:SetScript("OnClick", function() settingsPanel:SetShown(not settingsPanel:IsShown()) end)
  settingsPanel = buildSettings(settings)

  local showIgnored = CreateFrame("CheckButton", nil, frame, "UICheckButtonTemplate")
  showIgnored:SetSize(22, 22)
  showIgnored:SetPoint("RIGHT", settings, "LEFT", -96, 0)
  local sl = text(showIgnored, "GameFontNormalSmall")
  sl:SetPoint("LEFT", showIgnored, "RIGHT", 2, 0)
  sl:SetText("Show hidden")
  showIgnored:SetScript("OnShow", function(self) self:SetChecked(ns.settings.showIgnored) end)
  showIgnored:SetScript("OnClick", function(self) ns.settings.showIgnored = self:GetChecked() and true or false; ns.Changed() end)

  -- column headers
  for i, c in ipairs(COLS) do
    local h = text(frame, "GameFontNormalSmall", c[4] == "RIGHT" and "RIGHT" or "LEFT")
    h:SetPoint("TOPLEFT", colX(i) + (i == 1 and 0 or 4), -38)
    h:SetWidth(c[3] - 6)
    h:SetText(c[2])
  end

  local ok, slider = pcall(CreateFrame, "Slider", nil, frame, "UIPanelScrollBarTemplate")
  if not ok then
    -- no scroll bar template on this client: a bare slider (the mouse wheel still scrolls)
    slider = CreateFrame("Slider", nil, frame)
    slider:SetWidth(16)
    slider:SetOrientation("VERTICAL")
    slider:SetThumbTexture("Interface\\Buttons\\UI-ScrollBar-Knob")
  end
  frame.scroll = slider
  frame.scroll:SetPoint("TOPRIGHT", -4, -HEADER_H - 16)
  frame.scroll:SetPoint("BOTTOMRIGHT", -4, 16)
  frame.scroll:SetValueStep(1)
  frame.scroll:SetObeyStepOnDrag(true)
  frame.scroll:SetScript("OnValueChanged", function(_, v)
    v = math.floor(v + 0.5)
    if v ~= offset then offset = v; refresh() end
  end)
  frame:SetScript("OnMouseWheel", function(_, delta)
    offset = math.max(0, offset - delta * 3)
    refresh()
  end)

  frame.empty = text(frame, "GameFontDisable", "CENTER")
  frame.empty:SetPoint("CENTER")
  frame.empty:SetText("Nothing to post: no sellable items in your bags and no auctions listed.")

  frame:SetScript("OnShow", function()
    refresh()
    -- after the owned list read on AH open has had a moment
    C_Timer.After(0.6, function() if frame:IsVisible() then ns.AutoScan() end end)
  end)
  frame:SetScript("OnSizeChanged", function() refresh() end)
end

-- ---------------------------------------------------------------------------------------------
-- Placement: an AH tab (LibAHTab), or a docked panel without it
-- ---------------------------------------------------------------------------------------------
local TAB_ID = "FirstListing"
local placed = false

local function place()
  if placed or not AuctionHouseFrame then return end
  placed = true
  local lib = LibStub and LibStub("LibAHTab-1-0", true)
  if lib then
    build(AuctionHouseFrame)
    -- the same content area as Auctionator's tabs
    frame:SetPoint("TOPLEFT", AuctionHouseFrame, "TOPLEFT", 4, -26)
    frame:SetPoint("BOTTOMRIGHT", AuctionHouseFrame, "BOTTOMRIGHT", -4, 27)
    lib:CreateTab(TAB_ID, frame, "FirstListing", "FirstListing")
    ns.tabMode = "tab"
  else
    build(UIParent)
    frame:SetSize(840, 500)
    frame:SetPoint("TOPLEFT", AuctionHouseFrame, "TOPRIGHT", 4, 0)
    local bg = frame:CreateTexture(nil, "BACKGROUND", nil, -1)
    bg:SetAllPoints()
    bg:SetColorTexture(0.05, 0.05, 0.05, 0.92)
    ns.tabMode = "panel"
    AuctionHouseFrame:HookScript("OnHide", function() frame:Hide() end)
  end
end

function ns.ShowTab()
  if not ns.AHOpen() then return ns.Print("open the Auction House first.") end
  place()
  if ns.tabMode == "tab" then
    LibStub("LibAHTab-1-0"):SetSelected(TAB_ID)
  else
    frame:Show()
  end
end

ns.On("AUCTION_HOUSE_SHOW", function()
  -- next frame, so Auctionator's tabs come first
  C_Timer.After(0, function()
    place()
    if ns.tabMode == "panel" then frame:Show() end
    refresh()
  end)
end)
