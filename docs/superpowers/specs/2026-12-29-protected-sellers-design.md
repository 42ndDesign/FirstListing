# Protected sellers

Two friends don't want to undercut each other, and each wants their own alts left alone too.

**Rule (agreed with the user, 2026-12-29):** while a protected seller is in front, stay out: don't
undercut them, and don't match their price, because the newest auction at a price goes first. As
soon as a third party is in front, either friend may take the front, passing the other.

- **Who is protected:** listings the game flags as the player's own account (`containsAccountItem`),
  and names on a list the player keeps (`FirstListingDB.protected`). Nothing syncs between players.
- **Grouped rows:** a search row can hold several sellers. It's protected only when every seller
  other than the player is named and on the list. The account flag doesn't say which seller it
  means, so it counts only for a row with one seller that isn't the player.
- **In front = the first search row.** If it's protected, the row is *held*: status *protected*, no
  Cancel, not bait, skipped by Post Next; Post works only above that price.
- **Not in front:** protected units don't count as ahead of the player's auctions, and aren't bait.
- **Late names:** the game can send names after the listings. With a non-empty list, a search
  missing a name that matters waits 0.5 s and looks again, then searches once more, then treats the
  seller as a stranger. The tooltip shows "name not given".
