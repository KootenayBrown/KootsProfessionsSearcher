# Changelog

## 1.3.3

Changes for v1.3.3

New: Plan
- A pinned recipe popup has a Plan section under Materials (have / need): set how many you want to make, and it shows each material's total need and how many to buy, counting your bags and bank.
- For materials you make yourself, it also shows what to make them from and how much of that to buy.

Changes
- The popup has more room: lines separate the item's stats, its materials and the Plan.
- The popup's width fits its longest line, so nothing is cut off.
- The Legacy Points list opens on top of the Leveling tab instead of beside the panel, so the windows stay narrow. Every character starts closed each time, and the panel grows as you open characters, up to the Professions window's height; past that a scroll bar shows. Close it with its Close button or the Legacy Points button (now bright green).
- The recipe popup's footer reads "Open AH search, click a material to search AH."

## 1.3.2

Changes for v1.3.2

Fixes
- The Characters button is now called Legacy Points, and no longer shows a tooltip that covered the list.

## 1.3.1

Changes for v1.3.1

New: Characters list
- On the Leveling tab, the Characters button shows every character on this realm with each profession's skill, in a list beside the panel, sorted by name. Click a name to open or close it, or the heading to open or close them all. A character shows up after logging in once.
- Legacy: for Alchemy, Blacksmithing, Enchanting, Engineering, Leatherworking and Tailoring, the list shows the account's best skill and which character has it, which of the 150, 225 and 300 Legacy points are done, how far the next one is, and the points earned out of 18. Professions no character has yet show as not started.

Changes
- Herbalism, Mining and Skinning say "levels by gathering" when no recipe gives skill, instead of "nothing gives skill".

Fixes
- Leveling tab: big counts like "make 100" or "bank 1250" now show in full instead of being cut off.

## 1.3.0

Changes for v1.3.0

New: Leveling tab
- A Leveling tab beside Search shows your professions with your skill, the rank cap, and which rank to train next.
- For the open profession it lists your learned recipes that still give skill points: how many you can make, the chance of a skill point, and where the recipe changes color next.
- Sorted by Best value (the most expected skill points for the fewest materials) or by color, with the recipes you can make now listed first.
- Blacksmithing knows every recipe's color levels. Other professions learn them as you level.
- When a profession reaches its highest skill, the tab congratulates you.
- /kps level opens the tab.

New: Create bar
- Create All, count and Create buttons on the Leveling tab craft the recipe you clicked, like the Professions window.
- Before you craft, it checks the station and tools, your materials and your bag space, and says why when you can't, for example "Requires: Anvil" or "Bags full". It stops at what fits in your bags.
- Bag Space shows how many bag slots you have left: green, orange at 3 or fewer, red when full. It flashes 3 times when it turns orange, then once each time a slot is used with 2 or 1 left.

Changes
- The panel's width fits the longest recipe name. Drag the bottom-right corner to change the height, up to 20 rows; longer lists scroll.
- The Search list's requirement column shows only the item's required level, or Any.

## 1.2.0

Changes for v1.2.0

New: Skill-up arrows
- Each recipe in the list shows the same skill-up arrow as the Professions window: orange, yellow or green, or a blank space when crafting it no longer gives a skill point.
- The arrows update as your skill rises, and only show for your own learned recipes (not in other players' professions).

## 1.1.1

Changes
- Koot's minimap button: the tooltip no longer shows the "Drag: move button" line. Dragging the button still works.

## 1.1.0

New: Materials in the popup
- The popup lists each material the recipe needs with what you have and what it takes, for example 3 / 5, plus anything in your bank (+2 bank), from anywhere.
- Green when your bags have enough, yellow when you'd need the bank too, red when you're short. Materials you can make yourself are tagged (you make).
- Works for recipes you haven't learned, and in other players' professions with your own counts, so you know what to bring (tagged (they make)).
- Counts update as your bags change.

New: Pinned popup and Auction House search
- Clicking a result opens the recipe and keeps its popup up. Close it with its X, Clear, or by closing the panel.
- Click a material in the pinned popup to search the Auction House for it. Shift-click links it in chat.

New: Koot's minimap button
- One minimap button for all your Koot's addons. Left-click for a menu: Koot's Professions Searcher lists your professions: click one and it opens with the search panel beside it. Right-click for Options.
- Also listed in the game's addon menu beside the minimap.

New: Koot's Addons in Options
- Esc > Options > AddOns > Koot's Addons (or /koots): the minimap button setting, and a page for each Koot's addon.

## 1.0.0

First release.

Search by level
- Search the open profession by the crafted item's required player level: a level (`17`) or a range (`15-30`), plus words to match names (`17 cloak`).
- A number always means player level. Items with no level requirement count as level 1.
- Search button (an empty box searches 1 to your level) and a Clear button that sets everything back to default.
- Sort by level, low to high or high to low (then by profession skill, then name).
- Every matching item is listed, with no limit. The scroll bar only shows when the list is longer than the panel.

Filters
- Learned only, Usable by me and Gear only.
- Usable by me checks your armor skills (no mail on a druid), weapon and class limits, and gear that needs a profession skill you don't have (such as engineering goggles). Items like Mithril Spurs, which a blacksmith applies for you, stay listed.
- Type buttons (Cloth, Leather, Mail, Plate, Weapons, Other) showing only what the open profession makes. Your choice is remembered per profession.
- Favorites button: shows only the recipes you starred in the Professions window. A gold star marks them in the list.

Requirement tags
- Every row shows what the item needs: Lvl for player level (red when above your level), Skill for profession skill (gathering and camp items), both when an item needs both, and Any when it needs neither.

Compare popup
- Hover a result to see the item's stats, what you have equipped in that slot, and the stat changes if you equip it.
- For skill items it says what skill is needed and whether you have it.

Works with the Professions window
- Click a result to open the recipe in the Professions window.
- The selected recipe is highlighted in gold. Picking a recipe in the Professions window highlights it in the panel and scrolls to it, without changing your search.
- Spyglass sidebar tab on the Professions window to show or hide the panel. The panel opens beside the sidebar tabs.
- The top bar shows the open profession.

Every profession
- Works with every crafting profession, including the items Enchanters make (rods, oils, wands and so on), plus gathering and camp items by profession skill.

Other players' professions
- Works on linked and guild professions: the top bar shows "Name - Profession", only what they know is listed, and Usable by me starts on so you see what they can make for you. The settings there are temporary, so your own setup is untouched.
- Skill tags show in yellow (it needs a crafter with that skill), and the popup shows your skill, if any, and the crafter's.

Commands
- `/kps` shows or hides the panel, `/kps <search>` searches, `/kps help` lists commands.
