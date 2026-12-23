<div align="center">

# Hagglethorn

*Buy a quantity cheapest first, sell 1% under the cheapest*

![WoW](https://img.shields.io/badge/WoW-3.3.5a-148eff?style=flat-square)
![Version](https://img.shields.io/badge/version-0.1.1-6f42c1?style=flat-square)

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
3. Click **Buy**, then **Accept** for each auction. The game requires a click for every purchase. The cheapest stacks per unit are chosen, counting each auction as 10s more for the extra click, so a full stack beats slightly cheaper singles. Ties go to the larger stack. Neither makes you buy more than you asked for. If one is already gone, the next cheapest is offered instead, so check the price before you accept.

Stacks can't be split, so you may get a few more than you asked for. Your own auctions are skipped. Purchases arrive by mail. Leaving the tab stops the buying.

While another addon is searching the auction house, searching, refreshing and buying are greyed out; hover over a button to see why. Sell checks its price as soon as the other addon is done.

## Sell

1. Drag an item from your bags into the slot.
2. Set the number of items to sell (each **Maximum** button fills in the most your bags and the item allow), the stack size and the duration.
3. Check the total and click **Create Auction**.

Items are listed in full stacks, and any remainder as one smaller stack, which you confirm with **Accept** once the full ones are up.

The price is set for you: 1% under the cheapest buyout per unit, or equal to it if the cheapest is yours. The starting bid equals the buyout. If nobody is selling the item, use the Auctions tab.

## Development

`lua5.1 test.lua` runs the addon against a fake auction house.
