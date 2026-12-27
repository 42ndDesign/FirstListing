# FirstListing

A WoW Forever addon for bank alts. On Forever only the front listing of an item sells, and at
equal price the newest auction sorts first. FirstListing is one Auction House tab that shows
where each of your auctions stands and gives a button for each fix: post at the front price,
cancel what's been passed, and collect the AH mail afterwards.

Requires Auctionator (for its price history and the LibAHTab tab library).

- Design: `docs/superpowers/specs/2026-12-01-firstlisting-design.md`
- In-game checklist: `docs/TESTING.md`
- Tests: `uv run --with lupa python3 tests/run.py` and `uv run --with lupa python3 tests/syntax.py`
- Deploy to the game (WSL): `scripts/deploy.sh`, then `/reload`
