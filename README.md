# Bilgewater Trade Co. - OneForAll Extension

Lets OneForAll's Skill-Up Helper price materials and patterns with Bilgewater Trade Co. instead of Auctionator. Choose market, lowest listing, 14-day average or low, or your own price formula from a button on the Skill-Up page. Auctionator can fill gaps. Other OneForAll pages are unchanged. Read-only: it never buys or posts.

## Requirements

- OneForAll, with its Skill-Up Helper (Professions > Skill-Up Helper)
- Bilgewater Trade Co.
- Auctionator is optional. Without it, items Bilgewater has no price for use OneForAll's own rough estimate.

## Installing

Put the `BilgewaterTradeCo_OneForAllExtension` folder in `World of Warcraft\_forever_\Interface\AddOns`, next to `OneForAll` and `BilgewaterTradeCo`, then restart the game.

## Using it

Open **Professions > Skill-Up Helper**. Left of the Recalculate button is a **Prices: ...** button. Click it to choose where auction house prices come from:

| Choice | Price used |
| --- | --- |
| Auctionator | OneForAll's normal behaviour (the default) |
| Bilgewater: market price | Market price from your full scans |
| Bilgewater: lowest listing | Lowest listing in the last full scan |
| Bilgewater: 14-day average | Average market price over 14 days (needs 3 days of history) |
| Bilgewater: 14-day low | Lowest listing in 14 days (needs 3 days of history) |
| Bilgewater: lower of market and 14-day average | `min(market, avg14)` |
| Bilgewater: custom formula... | Any Bilgewater price string, such as `max(lowest, 90% market)` |

**Use Auctionator when Bilgewater has no price** (on by default) fills in items Bilgewater has never priced. Turn it off to see only Bilgewater's prices; items without one then get OneForAll's estimate and are marked as estimates.

While a Bilgewater source is chosen, the price note under the header names it, and the scan time at the top right shows Bilgewater's last full scan. The plan is worked out again when you change source, and after each Bilgewater full scan.

Only the Skill-Up Helper and its guide are affected. OneForAll's Profit page, disenchant values, Gear Planner and run tracker keep using Auctionator, and the guide's **Send to Auctionator** button works as before.

## Commands

| Command | What it does |
| --- | --- |
| `/btcofa` | Show the current price source and the commands |
| `/btcofa <source>` | Choose a source: `auctionator`, `market`, `lowest`, `avg14`, `low14`, `cautious` or `custom` |
| `/btcofa formula <price string>` | Use your own formula, for example `/btcofa formula min(market, avg14)`. Without a formula, opens the formula box |
| `/btcofa fallback on\|off` | Turn the Auctionator fallback on or off |

## Notes

- Prices are for the realm and faction of the logged-in character, as in Bilgewater Trade Co. Run a full scan there (Dashboard > Scan prices, or `/btc scan`) for fresh prices.
- The extension reads prices through Bilgewater's public, read-only API. It can't buy, post, cancel or mail anything.
- Settings are saved account-wide in `BilgewaterTradeCo_OneForAllExtensionDB`.
