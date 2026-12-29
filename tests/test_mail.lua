local ns = load_addon({ "Core.lua", "Rules.lua", "Protected.lua", "Prices.lua", "Inventory.lua", "Mail.lua" })
local M = ns.Mail

local G = {
  AUCTION_EXPIRED_MAIL_SUBJECT = "Auction expired: %s",
  AUCTION_REMOVED_MAIL_SUBJECT = "Auction cancelled: %s",
  AUCTION_OUTBID_MAIL_SUBJECT = "Outbid on %s",
  AUCTION_SOLD_MAIL_SUBJECT = "Auction successful: %s",
}

test("subject patterns from the client's formats", function()
  local p = M.SubjectPatterns(G)
  eq(#p, 4)
  eq(M.IsAHSubject("Auction expired: Copper Ore (5)", p), true)
  eq(M.IsAHSubject("Auction cancelled: Copper Ore", p), true)
  eq(M.IsAHSubject("Outbid on Linen Cloth", p), true)
  eq(M.IsAHSubject("Re: Auction expired: x", p), false)
  eq(M.IsAHSubject("Subassembly: materials", p), false)
  eq(M.IsAHSubject(nil, p), false)
end)

test("format characters are escaped", function()
  local p = M.PatternFromFormat("Sold (%s) - %d.")
  eq(("Sold (Ore) - 12."):match(p) ~= nil, true)
  eq(("Sold Ore - 12."):match(p) ~= nil, false)
end)

-- A stubbed inbox: letters = { { subject, money, cod, items = { {id, count} }, invoice } }
local function mailbox(letters, free)
  local api = {
    GetInboxNumItems = function() return #letters end,
    GetInboxHeaderInfo = function(i)
      local l = letters[i]
      return nil, nil, "Auction House", l.subject, l.money, l.cod or 0, 1, #l.items > 0
    end,
    GetInboxInvoiceInfo = function(i) return letters[i].invoice end,
    GetInboxItem = function(i, j)
      local it = letters[i] and letters[i].items[j]
      if it then return "name", it.id, nil, it.count end
    end,
    TakeInboxMoney = function(i) letters[i].money = 0; if #letters[i].items == 0 then table.remove(letters, i) end end,
    TakeInboxItem = function(i, j)
      table.remove(letters[i].items, j)
      free.n = free.n - 1
      if #letters[i].items == 0 and letters[i].money == 0 then table.remove(letters, i) end
    end,
    C_Container = { GetContainerNumFreeSlots = function(bag) return bag == 0 and free.n or 0 end },
  }
  for k, v in pairs(G) do api[k] = v end
  local ns = load_addon({ "Core.lua", "Rules.lua", "Protected.lua", "Prices.lua", "Inventory.lua", "Mail.lua" }, api)
  fire("ADDON_LOADED", "FirstListing")
  fire("MAIL_SHOW")
  return ns
end

test("collect: AH mail only, bottom up, money even with full bags", function()
  local free = { n = 1 }
  local letters = {
    { subject = "Hello", money = 500, items = { { id = 1, count = 1 } } },
    { subject = "x", money = 1000, items = {}, invoice = "seller" },
    { subject = "Auction expired: Ore", money = 0, items = { { id = 2770, count = 1 }, { id = 2770, count = 1 } } },
    { subject = "Auction successful: Ore", money = 0, items = {}, invoice = "seller_temp_invoice" },
  }
  local ns = mailbox(letters, free)
  ns.Mail.Collect()
  advance(30)
  eq(#letters, 3, "the sale letter is gone")
  eq(letters[1].subject, "Hello"); eq(letters[1].money, 500)
  eq(#letters[2].items, 1, "one expired item left: bags full")
  eq(letters[3].invoice, "seller_temp_invoice")
  eq(free.n, 0)
end)
