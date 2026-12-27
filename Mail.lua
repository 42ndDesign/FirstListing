-- "Collect AH Mail" on the mailbox inbox: takes the money and items from auction-house mail
-- only (sales, won items, expired, cancelled, outbid). One click runs the whole loop, as
-- Subassembly's Take from mail does: one thing per step, wait for it to leave the letter,
-- 0.5 s between takes, rescan the inbox each pass (indexes shift as letters empty).
-- Stops for items when the bags are full (money is still taken) or when the mailbox closes.
local _, ns = ...

local M = {}
ns.Mail = M

local ATTACH = ATTACHMENTS_MAX_RECEIVE or 16

-- "Auction expired: %s" -> "^Auction expired: (.+)$"
function M.PatternFromFormat(fmt)
  local p = fmt:gsub("([%^%$%(%)%.%[%]%*%+%-%?])", "%%%1")
  p = p:gsub("%%s", "(.+)"):gsub("%%d", "(%%d+)")
  return "^" .. p .. "$"
end

-- The client's own subject formats, so it works in any language.
function M.SubjectPatterns(globals)
  local out = {}
  for _, name in ipairs({ "AUCTION_EXPIRED_MAIL_SUBJECT", "AUCTION_REMOVED_MAIL_SUBJECT",
    "AUCTION_OUTBID_MAIL_SUBJECT", "AUCTION_SOLD_MAIL_SUBJECT", "AUCTION_WON_MAIL_SUBJECT" }) do
    local fmt = globals[name]
    if type(fmt) == "string" and fmt ~= "" then out[#out + 1] = M.PatternFromFormat(fmt) end
  end
  return out
end

function M.IsAHSubject(subject, patterns)
  if type(subject) ~= "string" then return false end
  for _, p in ipairs(patterns) do
    if subject:match(p) then return true end
  end
  return false
end

local patterns
local function isAHMail(i)
  local invoice = GetInboxInvoiceInfo and GetInboxInvoiceInfo(i)
  if invoice == "seller" or invoice == "buyer" then return true end
  if invoice == "seller_temp_invoice" then return false end -- sold, money not here yet
  patterns = patterns or M.SubjectPatterns(_G)
  local subject = select(4, GetInboxHeaderInfo(i))
  return M.IsAHSubject(ns.plain(subject), patterns)
end

local function freeSlots()
  local n = 0
  for _, bag in ipairs(ns.BagIDs()) do
    local free = C_Container and C_Container.GetContainerNumFreeSlots and C_Container.GetContainerNumFreeSlots(bag)
    n = n + (ns.plain(free) or 0)
  end
  return n
end

-- The next thing to take: { i, money } or { i, item = j }; skips COD letters. Walks from the
-- bottom up. bagsFull: only money counts.
local function nextTake(bagsFull)
  for i = GetInboxNumItems(), 1, -1 do
    local _, _, _, _, money, cod, _, hasItem = GetInboxHeaderInfo(i)
    money, cod = ns.plain(money) or 0, ns.plain(cod) or 0
    if cod == 0 and isAHMail(i) then
      if money > 0 then return { i = i, money = money } end
      if hasItem and not bagsFull then
        for j = 1, ATTACH do
          if GetInboxItem(i, j) then return { i = i, item = j } end
        end
      end
    end
  end
end

local mailOpen, running = false, false

function M.Collect()
  if running then return end
  if not mailOpen then return ns.Print("open a mailbox first.") end
  running = true
  local gold, items, tries = 0, 0, 0
  local stoppedFull = false
  local function finish()
    running = false
    if M.button then M.button:SetEnabled(true) end
    local msg = ("collected %s and %d item%s."):format(ns.Money(gold), items, items == 1 and "" or "s")
    if stoppedFull then msg = msg .. " Your bags are full; the rest stays in the mail." end
    ns.Print(msg)
  end
  if M.button then M.button:SetEnabled(false) end

  local step
  step = function()
    if not mailOpen then return finish() end
    local full = freeSlots() == 0
    local t = nextTake(full)
    if not t then
      if full and nextTake(false) then stoppedFull = true end
      return finish()
    end
    local i = t.i
    local check
    if t.money then
      TakeInboxMoney(i)
      check = function()
        local money = select(5, GetInboxHeaderInfo(i))
        return ns.plain(money) ~= t.money
      end
    else
      local _, id, _, count = GetInboxItem(i, t.item)
      TakeInboxItem(i, t.item)
      check = function()
        local _, id2, _, count2 = GetInboxItem(i, t.item)
        return id2 ~= id or count2 ~= count
      end
      t.count = ns.plain(count) or 1
    end
    -- wait for it to leave the letter (the server errors if rushed)
    tries = 0
    local function poll()
      if not mailOpen then return finish() end
      if not check() and tries < 10 then
        tries = tries + 1
        C_Timer.After(0.2, poll)
        return
      end
      if t.money then gold = gold + t.money else items = items + t.count end
      C_Timer.After(0.5, step)
    end
    C_Timer.After(0.2, poll)
  end
  step()
end

local function addButton()
  if M.button or not InboxFrame then return end
  local b = CreateFrame("Button", "FirstListingCollectButton", InboxFrame, "UIPanelButtonTemplate")
  b:SetSize(130, 22)
  b:SetText("Collect AH Mail")
  -- under the mail window, at the right end of the Inbox / Send Mail tab row: the inbox's own
  -- bottom row (Prev, Open All, Next) has no room. Parented to the inbox, so it hides with it.
  b:SetPoint("TOPRIGHT", MailFrame or InboxFrame, "BOTTOMRIGHT", -4, -6)
  b:SetFrameLevel(((MailFrame or InboxFrame):GetFrameLevel() or 0) + 5)
  b:SetScript("OnClick", M.Collect)
  b:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText("Collect AH Mail")
    GameTooltip:AddLine("Takes the gold and items from auction mail only: sales, won items, expired, "
      .. "cancelled and outbid. Other mail and COD letters stay put.", 1, 1, 1, true)
    GameTooltip:Show()
  end)
  b:SetScript("OnLeave", function() GameTooltip:Hide() end)
  M.button = b
end

ns.On("MAIL_SHOW", function() mailOpen = true; addButton() end)
ns.On("MAIL_CLOSED", function() mailOpen = false end)
