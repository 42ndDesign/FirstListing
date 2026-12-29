-- Protected sellers: the rules, the list, and rows built from a scan.
local ns = load_addon({ "Core.lua", "Rules.lua", "Protected.lua", "Prices.lua", "Inventory.lua" })
local R = ns.Rules
fire("ADDON_LOADED", "FirstListing")

local LIST = { ["bob smith"] = "Bob Smith", ["ann lee"] = "Ann Lee" }
-- o: mine, count (sellers in all), account
local function row(unit, qty, sellers, o)
  o = o or {}
  local r = { unit = unit, quantity = qty, mine = o.mine or 0, sellers = sellers, sellerCount = o.count or #sellers, account = o.account }
  r.friend = R.IsProtected(r, LIST)
  return r
end
local BOB, STRANGER = { "Bob Smith" }, { "Some One" }

test("protected: by name, whatever the case, spacing or realm", function()
  truthy(row(1, 1, { "Bob Smith" }).friend); truthy(row(1, 1, { "bob  SMITH " }).friend)
  truthy(row(1, 1, { "Bob Smith-Realm" }).friend)
  eq(row(1, 1, { "Bob" }).friend, false); eq(row(1, 1, STRANGER).friend, false); eq(row(1, 1, {}).friend, false)
end)

test("protected: a shared row only when every other seller is known and protected", function()
  truthy(row(1, 5, { "Bob Smith", "Ann Lee" }).friend)
  truthy(row(1, 5, { "player", "Bob Smith" }, { mine = 2 }).friend)
  eq(row(1, 5, { "Bob Smith", "Some One" }).friend, false)
  eq(row(1, 5, { "Bob Smith" }, { count = 2 }).friend, false, "one seller isn't named")
end)

test("protected: my account's auctions without a list, but not a row shared with others", function()
  truthy(R.IsProtected({ quantity = 1, mine = 0, sellers = {}, account = true }, {}))
  eq(R.IsProtected({ quantity = 5, mine = 0, sellers = { "Alt", "Some One" }, sellerCount = 2, account = true }, {}), false)
  eq(R.IsProtected({ quantity = 5, mine = 2, sellers = { "player", "Some One" }, sellerCount = 2, account = true }, {}), false,
    "the flag may only mean me")
end)

test("protected in front: held; a stranger in front: not held, even with a friend behind", function()
  eq(R.HeldPrice({ row(100, 1, BOB), row(100, 1, STRANGER) }), 100)
  eq(R.HeldPrice({ row(100, 1, STRANGER), row(100, 1, BOB) }), nil)
  eq(R.HeldPrice({ row(100, 3, { "player", "Bob Smith" }, { mine = 1 }) }), nil, "I share the front")
  eq(R.HeldPrice({}), nil)
end)

test("protected: a friend's units aren't ahead of me, a stranger's are", function()
  local by = R.ItemsAhead({ row(100, 5, BOB), row(100, 1, { "player" }, { mine = 1 }) }, true)
  eq(by[100].ahead, 0)
  by = R.ItemsAhead({ row(90, 2, STRANGER), row(100, 5, BOB), row(100, 1, { "player" }, { mine = 1 }) }, true)
  eq(by[100].ahead, 2)
end)

test("protected: Post only above the friend's price; Post Next skips; status", function()
  local r = { scanned = true, held = 100, price = 100, bags = 3, listed = false }
  r.status = R.Status(r, { maxItemsAhead = 0 })
  eq(r.status, "protected"); eq(R.CanPost(r, false), false); eq(R.PickNext({ r }), nil)
  r.price = 99; eq(R.CanPost(r, false), false)
  r.price = 101; eq(R.CanPost(r, false), true); eq(R.PickNext({ r }), nil)
end)

test("protected: a friend's cheap units aren't bait", function()
  eq(R.Bait({ row(10, 1, BOB), row(100, 20, STRANGER) }, nil, 75, 5), nil)
  truthy(R.Bait({ row(10, 1, STRANGER), row(100, 20, STRANGER) }, nil, 75, 5))
end)

test("protected: paging goes on past a friend's units to find mine", function()
  eq(R.ShouldStopPaging({ row(100, 50, BOB) }, 100, 0), false)
  eq(R.ShouldStopPaging({ row(100, 50, STRANGER) }, 100, 0), true)
end)

test("names missing: the front row, or every row down to mine", function()
  eq(R.NamesMissing({ row(1, 1, {}) }, false), true)
  eq(R.NamesMissing({ row(1, 1, STRANGER), row(1, 1, {}) }, false), false)
  eq(R.NamesMissing({ row(1, 1, STRANGER), row(1, 1, {}) }, true), true)
  eq(R.NamesMissing({ row(1, 1, {}, { mine = 1 }), row(1, 1, {}) }, true), false)
end)

test("the list: add, duplicate, remove; the slash command keeps the name's case", function()
  local said
  ns.Print = function(m) said = m end
  SlashCmdList.FIRSTLISTING("protect  Bob Smith ")
  eq(ns.ProtectedNames()[1], "Bob Smith"); truthy(said:find("Bob Smith is protected"))
  eq(ns.Protect("BOB SMITH"), nil); eq(#ns.ProtectedNames(), 1); eq(ns.Protect("  "), nil)
  SlashCmdList.FIRSTLISTING("protect"); eq(said, "protected: Bob Smith")
  SlashCmdList.FIRSTLISTING("unprotect bob smith"); eq(#ns.ProtectedNames(), 0)
end)
