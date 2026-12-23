<div align="center">

# Hagglethorn

*Buy a quantity cheapest first, sell just under the cheapest*

![WoW](https://img.shields.io/badge/WoW-3.3.5a-148eff?style=flat-square)
![Version](https://img.shields.io/badge/version-0.1.3-6f42c1?style=flat-square)

[Installation](#installation) • [Buy](#buy) • [Sell](#sell) • [Development](#development)

</div>

Replaces the auction house's Browse and Bids tabs with **Buy** and **Sell**, and opens on Buy. World of Warcraft 3.3.5a.

With it enabled you cannot place bids or see the auctions you have bid on. Buy purchases by buyout only.

## Installation

1. Download the source archive of the [latest release](https://github.com/pepetrov0/Hagglethorn/releases), extract it and rename the folder to `Hagglethorn`.
2. Copy it into your client's `Interface/AddOns` directory, so that you have `Interface/AddOns/Hagglethorn/Hagglethorn.toc`.
3. Restart the game, and check that **Hagglethorn** is enabled in the AddOns list on the character selection screen.

## Buy

1. Type an item name (or shift-click an item), or pick a category, and click **Search**. Level, rarity and usable filters narrow the search.
2. Pick the item and enter a quantity in the bottom bar. You see the total before you buy. Click a column header to sort, and again to reverse.
3. Click **Buy**, then **Accept** for each auction. The game requires a click for every purchase. Stacks are chosen to cover the quantity you asked for at the best overall cost. If one is not where it was, the pages before and after are checked, then all the others. If it is gone, the rest is planned again, so check the price before you accept.

Stacks can't be split, so you may get more than you asked for. The bottom bar shows how many you will get. Extra units count as worth half the cheapest price per unit, so a larger stack is only chosen when it is a bargain or nothing else covers the quantity. Your own auctions are skipped. Purchases arrive by mail. Leaving the tab stops the buying.

If the auction house stops answering during a search, the title says **Incomplete results**. You can still buy, but cheaper auctions may be missing; **Refresh** searches again.

While another addon is searching the auction house, searching, refreshing and buying are greyed out; hover over a button to see why. Sell checks its price as soon as the other addon is done.

## Sell

1. Right-click an item in your bags, or drag it into the slot.
2. Set the number of items to sell (each **Maximum** button fills in the most your bags and the item allow), the stack size and the duration.
3. Check the unit price, type your own, or click an auction in the list to go 10 copper per unit under it. Then check the total and click **Create Auction**. The duration is remembered.

Items are listed in full stacks, and any remainder as one smaller stack, which you confirm with **Accept** once the full ones are up.

The suggested price is 1% under the cheapest buyout per unit but never more than 10 copper under, or equal to it if the cheapest is yours. The starting bid equals the buyout. If nobody is selling the item, enter a unit price yourself. **Refresh** checks the market again and brings the suggestion back. A suggestion older than a minute is checked again when you return to the tab.

Nothing is listed for less than a vendor pays: a lower price is raised to the vendor price, with a warning. The auction house also takes a cut of the sale, so a vendor is then the better deal.

## Development

`lua5.1 test.lua` runs the addon against a fake auction house.

## License

[MIT](LICENSE)
