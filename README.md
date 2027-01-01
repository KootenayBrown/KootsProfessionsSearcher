# Koot's Professions Searcher

Created by **Kootenay Brown**

Search the recipes of the profession you have open by the crafted item's **Requires Level**, and see which ones you can actually use. The **Leveling** tab shows what to craft next to level the profession, and crafts it for you. Made for World of Warcraft: Forever.

## How to use

1. Open a profession (for example Leatherworking). A spyglass tab appears on the right edge of the Professions window, below the other tabs. Click it to show or hide the search panel. The panel remembers: if you closed it with the tab, it stays closed until you click the tab again. The X on the panel only closes it for now.
2. Type a level in the box:
   - `17` items that require level 17
   - `15-30` a range
   - A number always means **player level**. Items with no level requirement count as level 1, so they show in any search that starts at 1 (like `1-58`).
   - Add words to match names: `17 cloak`
   - Click **Search** (or press Enter). With the box empty, Search looks for 1 to your level.
   - **Clear** (next to Search) empties the box and sets every option back to its default (Learned only on, everything else off).
3. Each of your learned recipes shows the same skill-up arrow as the Professions window: orange (a skill point every craft), yellow, green, or a blank space when crafting it no longer gives a skill point. The arrows update as your skill rises. They don't show in other players' professions.
   A gold star marks recipes you have starred as favorites in the Professions window. It only mirrors the main window: set and remove favorites with the star there. The **Favorites** button shows only your starred recipes (click it again, or pick a type, to go back).
4. Hover a result to see a small compare popup beside the panel: the item's stats, what you currently have equipped in that slot, and what changes if you equip it (or "You can't wear Mail armor" when you can't).
5. Click a result to open that recipe in the Professions window. The row is highlighted in gold, and its popup stays up (pinned) so you can use the materials list. Click the X on the popup, press Clear, or close the panel to unpin it.
6. Pick a recipe in the Professions window and the panel highlights it too and scrolls to it, without changing your search or filters.

### Materials

The popup lists what the recipe needs, with what you have and what it takes, for example `3 / 5`. Your count is your bags; anything extra in your bank shows as `(+2 bank)`, wherever you are.

- **Green:** you have enough in your bags.
- **Yellow:** you have enough only if you get the rest from your bank.
- **Red:** you're short.
- **(you make):** a material you can craft yourself in this profession. In someone else's profession it says **(they make)**.

On a pinned popup, click a material to search the Auction House for it (the AH has to be open). Shift-click a material to link it in chat. Hover it for the item's tooltip. Materials show for recipes you haven't learned too, and in another player's profession the counts are still yours, so you know what to bring them.

Every matching item is listed, however many there are. The scroll bar only shows when the list is longer than the panel.

The panel's width fits the longest recipe name. Drag the bottom-right corner to change the height, up to 20 rows; longer lists scroll. Each tab remembers its own height.

## Options

- **Learned only** (on by default): only recipes you know. Turn it off to see recipes you haven't learned yet (shown faded).
- **Usable by me:** hides items you can't use: armor your character has no skill for (for example mail on a druid, checked from your armor skills) and anything the game marks red on the item, such as weapons you can't use or class-only items. Items above your level stay listed, with "Lvl" in red. Gear that needs a profession skill you don't have (engineering goggles) is hidden, since you can't wear it. Other items that need a skill stay listed, since a skill line doesn't always mean you can't use the item (a blacksmith applies Mithril Spurs for you).
- **Gear only:** hides reagents, bags and other items you don't equip.
- **Type buttons (All, Cloth, Leather, Mail, Plate, Weapons, Other):** show one kind of item. Only the types the open profession makes are shown, for example Leather and Mail for Leatherworking, or Mail, Plate and Weapons for Blacksmithing. Cloaks, kits, stones, potions and reagents are under Other. Your choice is remembered per profession.
- **Sort ^ / Sort v:** sort by required level, low to high or high to low. Items with the same level are sorted by profession skill, then name.

**Requirement tags** on each row:
- **Lvl 58**: the player level the item needs. Red when it's above your level.
- **Any**: no player level needed.

Items that need a profession skill show it in the popup: "Needs Blacksmithing 215" plus whether you have it. In someone else's window it also says whether you have that profession (and your skill if you do) and shows the crafter's skill, for example "Holy Frostnugget: Blacksmithing 300".

### Plan

Click a result to pin its popup. Under **Materials (have / need)**, **Plan** has a count box: type or click the arrows (Shift-click for 10) to set how many you want to make. Under the **Mats** and **QTY** headings, for that many crafts, each material shows what you need and how many to buy, counting your bags and bank, for example `need 70, buy 67`. Materials you make yourself also show what to make them from and how much of that to buy. The count is remembered for each recipe.

Lines separate the item's stats, its materials and the Plan, and the popup's width fits its longest line.

## Leveling tab

Click **Leveling** at the top of the panel (or type `/kps level`).

- **Your professions:** each profession with your skill, the rank cap, and how many of your recipes still give skill. When you reach a rank cap, it says which rank to train next (Journeyman, Expert, Artisan). Herbalism, Mining and Skinning say **levels by gathering** when no recipe gives skill.
- **Craft next:** for the profession you have open, your learned recipes that still give skill points. Each row shows the skill-up arrow, how many you can make (**make 3**), or could make with your bank (**bank 2**), the chance of a skill point in the arrow's color, and where the recipe changes color next, for example `yellow at 120` (dimmed, for information only).
- **Sorted:** click to switch between **Best value** (the most expected skill points for the fewest materials; the best one is tagged **Best**) and **Color**. Recipes you can make now are always listed first.
- **Color levels:** Blacksmithing knows where every recipe turns yellow, green and grey. Other professions learn the levels as you level them, so their chances fill in over time.
- **Max skill:** when a profession reaches its highest skill, the tab congratulates you.

### Create bar

Click a recipe in the list, then click **Create All**, or pick a count and click **Create**, just like the Professions window.

- Before crafting, it checks that you're not in combat, the station and tools the recipe needs, your materials and your bag space. When you can't craft, the buttons grey out and the line beside **Sorted** says why, for example `Requires: Anvil`, `Not enough materials` or `Bags full`.
- It never makes more than fits in your bags. When bag space is the limit, the line says `Bag room for 5` and Create All stops there.
- **Bag Space: N remaining** shows your free bag slots: green, orange at 3 or fewer, red when full. It flashes 3 times when it turns orange, then once for each slot used with 2 or 1 left.

### Characters list

Click **Legacy Points** at the top right of the Leveling tab to open a list on top of the tab. Every character starts closed each time. The panel grows as you open characters, up to the Professions window's height, and past that a scroll bar shows. Close it with its **Close** button or the Legacy Points button; it also closes when you switch to Search or close the panel.

- **Legacy (account):** Alchemy, Blacksmithing, Enchanting, Engineering, Leatherworking and Tailoring each give one Legacy point for the whole account at 150, 225 and 300 skill. Each line shows the account's best skill and which character has it, for example `Blacksmithing 150 (Syzmic): 150 done, next 225 (75 to go)`, so you know which character to level. When another character passes the leader, it takes the line. The heading counts the points earned, for example `1 of 18`, and professions no character has yet show as not started.
- **Characters on this realm:** sorted by name, each with its professions and skill, for example `Tailoring  91 / 150`. Click a name to open or close it, or click the heading to open or close them all.
- A character shows up after logging in once. The list can't read the game's Legacy window; it works from the skills it has seen.

## Another player's profession

Open someone else's profession (a linked recipe list or a guild member's) and the panel works the same way, kept simple:

- The top bar shows their name and the profession, for example "Dalymer - Leatherworking".
- Only the recipes they know are listed, so **Learned only** is hidden.
- **Favorites** and the stars are hidden: those are your own flags.
- It starts with an empty search and **Usable by me** on, so you see what they can make that you can use. Click it off to see everything they know. **Clear** goes back to these defaults.
- Nothing you change there touches your own saved setup. When you open your own profession again, your search and filters are back.

Works with every crafting profession. In Enchanting, the items Enchanters make (rods, oils, wands and so on) are listed. Enchant spells put on gear don't make an item, so they aren't.

The top bar shows the open profession. The addon name and version are shown at the bottom left of the panel.

## Koot's minimap button and Options

- **One Koot's minimap button** is shared by every Koot's addon you have. Left-click it for a menu: **Koot's Professions Searcher** lists your professions: click one (for example Leatherworking) and it opens with the search panel beside it. If a Professions window is already open, it shows or hides the panel. Right-click the entry for its Options page. It is also in the game's addon menu beside the minimap.
- **Esc > Options > AddOns > Koot's Addons** (or `/koots`) holds the shared minimap button setting, the list of your Koot's addons, and a page for each addon.

## Commands

| Command | What it does |
|---|---|
| `/kps` | Show or hide the panel (same as the tab) |
| `/kps <search>` | Search, for example `/kps 17` or `/kps 15-30 boots` |
| `/kps level` | Open the Leveling tab |
| `/kps help` | List commands in chat |
| `/koots` | Open Koot's Addons in Options |

## What it is and isn't

- **It is** a lightweight search and leveling assistant for the profession you have open, using the game's own recipe and item data.
- **It isn't** a recipe database: it only sees the profession window you have open, and unlearned recipes only when "Learned only" is off.
- Enchant spells and other recipes that don't make an item aren't listed.
- The Leveling tab lists only recipes you've learned, and only for your own professions.
- The Create bar crafts only where the Professions window can, at the station the recipe needs.
- Your search and filter settings are shared by all characters on your account.
- The first search in a profession may take a second while the game loads item details. Items the game never sends (recipes that don't exist in Forever) are left out after a few seconds.
