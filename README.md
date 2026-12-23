# Hagglethorn

Adds **Buy** and **Sell** tabs to the auction house. World of Warcraft 3.3.5a.

## Installation

Put the folder in `Interface/AddOns/Hagglethorn` and restart the game.

## Buy

1. Type an item name (or shift-click an item), or pick a category, and click **Search**. Level, rarity and usable filters work as on Browse.
2. Pick the item and enter a quantity in the bottom bar. You see the total before you buy. Click a column header to sort, and again to reverse.
3. Click **Buy**, then **Accept** for each auction. The game requires a click for every purchase. The cheapest stacks per unit are offered first.

Stacks can't be split, so you may get a few more than you asked for. Your own auctions are skipped. Purchases arrive by mail. Leaving the tab stops the buying.

## Sell

1. Drag an item from your bags into the slot.
2. Set the number of items to sell (each **Maximum** button fills in the most your bags and the item allow), the stack size and the duration.
3. Check the total and click **Create Auction**.

Items are listed in full stacks, and any remainder as one smaller stack, which you confirm with **Accept** once the full ones are up.

The price is set for you: 1% under the cheapest buyout per unit, or equal to it if the cheapest is yours. The starting bid equals the buyout. If nobody is selling the item, use the Auctions tab.

## Development

`lua5.1 test.lua` runs the addon against a fake auction house.
