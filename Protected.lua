-- Protected characters: sellers we don't undercut. Auctions from the player's own account are
-- protected by the game's own flag; anyone else (a friend, a second account) by name, from a
-- list the user keeps. Names are matched when rows are built, so a change shows at once.
local _, ns = ...
local R = ns.Rules

-- A search result's sellers, kept with the scan: names (as the game gives them; "player" is
-- me), how many sellers there are, and whether one is on my account.
function ns.ReadSellers(info, row)
  row.sellers = {}
  local owners = ns.plain(info.owners)
  if type(owners) == "table" then
    for _, name in ipairs(owners) do
      name = ns.plain(name)
      if type(name) == "string" and name ~= "" then row.sellers[#row.sellers + 1] = name end
    end
  end
  row.sellerCount = ns.plain(info.totalNumberOfOwners)
  row.account = ns.plain(info.containsAccountItem) and true or false
  return row
end

function ns.MarkProtected(results)
  local list = ns.db and ns.db.protected or {}
  for _, r in ipairs(results) do r.friend = R.IsProtected(r, list) end
  return results
end

-- Names only matter once there's a name to look for.
function ns.NeedsNames(results, listed)
  return ns.db ~= nil and next(ns.db.protected) ~= nil and R.NamesMissing(results, listed)
end

-- { "Name", ... } in alphabetical order
function ns.ProtectedNames()
  local out = {}
  for _, name in pairs(ns.db.protected) do out[#out + 1] = name end
  table.sort(out)
  return out
end

-- Both return the name as listed, or nil when there was nothing to do.
function ns.Protect(name)
  local key, shown = R.NameKey(name)
  if not key or ns.db.protected[key] then return nil end
  ns.db.protected[key] = shown
  ns.Changed()
  return shown
end

function ns.Unprotect(name)
  local key = R.NameKey(name)
  local shown = key and ns.db.protected[key]
  if not shown then return nil end
  ns.db.protected[key] = nil
  ns.Changed()
  return shown
end
