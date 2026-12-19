# Changelog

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
