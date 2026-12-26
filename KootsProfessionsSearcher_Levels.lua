-- Koot's Professions Searcher: skill levels where recipes change color.
-- One line per recipe: name|yellow|green|grey (WoW: Forever, game version 1.60.1).
-- The game itself only tells the grey level, so the addon uses a line here
-- only when its grey level matches what the game says for that recipe.
-- Add more professions the same way: one entry per profession name.
KootsProfessionsSearcher_Levels = {
    ["Blacksmithing"] = [[
Copper Rod|10|13|15
Rough Copper Vest|15|35|55
Rough Sharpening Stone|15|35|55
Rough Weightstone|15|35|55
Sharpening Wheel|20|20|20
Copper Bracers|20|40|60
Coarse Sharpening Stone|40|48|55
Coarse Weightstone|40|48|55
Gemmed Copper Boots|40|40|40
Glowing Copper Boots|40|40|40
Strange Copper Boots|40|40|40
Rough Grinding Stone|45|65|85
Coarse Grinding Stone|50|70|90
Copper Chain Pants|50|70|90
Copper Mace|55|75|95
Azure Skyforged Chain|55|58|60
Azure Skyforged Wristguards|55|58|60
Cloudy Skyforged Chain|55|58|60
Cloudy Skyforged Wristguards|55|58|60
Copper Axe|60|80|100
Copper Chain Boots|60|80|100
Rough Copper Chain Boots|60|65|70
Azure Skyforged Gauntlets|60|63|65
Azure Skyforged Greaves|60|63|65
Cloudy Skyforged Gauntlets|60|63|65
Cloudy Skyforged Greaves|60|63|65
Copper Claymore|65|85|105
Copper Dagger|65|85|105
Copper Shortsword|65|85|105
Azure Skyforged Chainmail|65|68|70
Azure Skyforged Legguards|65|68|70
Cloudy Skyforged Chainmail|65|68|70
Cloudy Skyforged Legguards|65|68|70
Copper Battle Axe|70|90|110
Copper Chain Belt|70|90|110
Copper Chain Vest|70|90|110
Runed Copper Gauntlets|75|95|115
Runed Copper Pants|75|95|115
Silver Skeleton Key|75|85|95
Gemmed Copper Gauntlets|75|95|115
Heavy Copper Maul|80|100|120
Ironforge Chain|80|100|120
Silver Rod|80|83|85
Thick War Axe|85|105|125
Acolyte's Chain Belt|85|105|125
Crusader's Chain Belt|85|105|125
Guard's Chain Belt|85|105|125
Protector's Chain Belt|85|105|125
Veteran's Chain Belt|85|105|125
Acolyte's Chain Shirt|85|85|85
Crusader's Chain Shirt|85|85|85
Guard's Chain Shirt|85|85|85
Protector's Chain Shirt|85|85|85
Runed Copper Belt|85|105|125
Veteran's Chain Shirt|85|85|85
Runed Copper Bracers|90|103|115
Runed Copper Breastplate|95|115|135
Heavy Grinding Stone|100|113|125
Heavy Sharpening Stone|100|108|115
Heavy Weightstone|100|108|115
Rough Bronze Boots|100|115|130
Acolyte's Chain Leggings|100|100|100
Crusader's Chain Leggings|100|100|100
Guard's Chain Leggings|100|100|100
Protector's Chain Leggings|100|100|100
Veteran's Chain Leggings|100|100|100
Big Bronze Knife|110|125|140
Heavy Copper Broadsword|110|130|150
Acolyte's Gloves|110|125|140
Brass Knuckles|110|125|140
Crusader's Gloves|110|125|140
Guard's Gloves|110|125|140
Protector's Gloves|110|125|140
Veteran's Gloves|110|125|140
Pearl-handled Dagger|115|130|145
Rough Bronze Bracers|115|130|145
Rough Bronze Shoulders|115|130|145
Bronze Mace|115|130|145
Acolyte's Boots|115|130|145
Crusader's Boots|115|130|145
Guard's Boots|115|130|145
Protector's Boots|115|130|145
Veteran's Boots|115|130|145
Ironforge Breastplate|115|135|155
Cracked Blacksmith Hammer|115|118|120
Bronze Axe|120|135|150
Rough Bronze Leggings|120|135|150
Rough Bronze Cuirass|120|135|150
Golden Skeleton Key|125|135|145
Iron Buckle|125|128|130
Acolyte's Silvered Chain Helm|125|140|155
Bronze Dory|125|140|155
Bronze Shortsword|125|140|155
Crusader's Silvered Chain Helm|125|140|155
Guard's Silvered Chain Helm|125|140|155
Protector's Silvered Chain Helm|125|140|155
Veteran's Silvered Chain Helm|125|140|155
Patterned Bronze Bracers|125|140|155
Golden Rod|130|133|135
Deadly Bronze Poniard|130|145|160
Silvered Bronze Shoulders|130|145|160
Sterling Silver Boots|130|145|160
Acolyte's Chain Helm|130|130|130
Crusader's Chain Helm|130|130|130
Guard's Chain Helm|130|130|130
Protector's Chain Helm|130|130|130
Veteran's Chain Helm|130|130|130
Bronze Greatsword|135|150|165
Heavy Bronze Mace|135|150|165
Silvered Bronze Boots|135|150|165
Silvered Bronze Breastplate|135|150|165
Sterling Silver Gauntlet|135|150|165
Sterling Silver Leggings|135|150|165
Bronze Battle Axe|140|155|170
Ironforge Gauntlets|140|155|170
Silvered Bronze Gauntlets|140|155|170
Acolyte's Silvered Chain Shirt|140|155|170
Crusader's Silvered Chain Shirt|140|155|170
Guard's Silvered Chain Shirt|140|155|170
Protector's Silvered Chain Shirt|140|155|170
Sterling Silver Shoulders|140|155|170
Veteran's Silvered Chain Shirt|140|155|170
Anvil|140|140|140
Iridescent Hammer|145|160|175
Green Iron Boots|150|165|180
Mighty Iron Hammer|150|165|180
Shining Silver Breastplate|150|165|180
Bronze Warhammer|155|170|185
Green Iron Leggings|155|168|180
Acolyte's Silvered Chain Leggings|155|170|185
Crusader's Silvered Chain Leggings|155|170|185
Green Iron Gauntlets|155|170|185
Guard's Silvered Chain Leggings|155|170|185
Iron Shield Spike|155|170|185
Protector's Silvered Chain Leggings|155|170|185
Sterling Silver Breastplate|155|170|185
Veteran's Silvered Chain Leggings|155|170|185
Iron Fists|155|168|180
Silvered Bronze Leggings|155|168|180
Solid Iron Maul|155|168|180
Justicar's Belt|155|155|155
Officer's Belt|155|155|155
Prefect's Belt|155|155|155
Sentinel's Belt|155|155|155
Warder's Belt|155|155|155
Barbaric Iron Breastplate|160|173|185
Barbaric Iron Shoulders|160|173|185
Green Iron Shoulders|160|173|185
Hardened Iron Shortsword|160|173|185
Green Iron Bracers|165|178|190
Iron Counterweight|165|178|190
Green Iron Helm|170|183|195
Golden Iron Destroyer|170|183|195
Golden Scale Leggings|170|183|195
Hard Gold Cuirass|170|183|195
Solid Grinding Stone|175|180|185
Solid Sharpening Stone|175|180|185
Solid Weightstone|175|180|185
Truesilver Skeleton Key|175|185|195
Barbaric Iron Helm|175|188|200
Golden Scale Shoulders|175|188|200
Hard Gold Boots|175|188|200
Jade Serpentblade|175|188|200
Glinting Steel Dagger|180|193|205
Green Iron Hauberk|180|193|205
Truesilver Rod|180|183|185
Barbaric Iron Boots|180|193|205
Moonsteel Broadsword|180|193|205
Golden Scale Bracers|185|198|210
Barbaric Iron Gloves|185|198|210
Hard Gold Bracers|185|198|210
Massive Iron Axe|185|198|210
Polished Steel Boots|185|198|210
Steel Spear|185|198|210
Azure Skyforged Helm|185|188|190
Azure Skyforged Pauldrons|185|188|190
Cloudy Skyforged Helm|185|188|190
Cloudy Skyforged Pauldrons|185|188|190
Edge of Winter|190|203|215
Golden Scale Coif|190|203|215
Hard Gold Leggings|190|203|215
Iron Morningstar|190|203|215
Searing Golden Blade|190|203|215
Steel Weapon Chain|190|203|215
Golden Scale Cuirass|195|208|220
Hard Gold Coif|195|208|220
Heavy Mithril Gauntlet|200|210|220
Heavy Mithril Shoulder|200|210|220
Steel Breastplate|200|213|225
Frost Tiger Blade|200|213|225
Golden Scale Boots|200|213|225
Hard Gold Gauntlet|200|213|225
Hard Gold Pauldrons|200|213|225
Justicar's Gauntlet|200|213|225
Officer's Gauntlet|200|213|225
Prefect's Gauntlet|200|213|225
Sentinel's Gauntlet|200|213|225
Shadow Crescent Axe|200|213|225
Warder's Gauntlet|200|213|225
Golden Scale Gauntlets|200|210|220
Mithril Shortsword|200|210|220
Mithril Blacksmith Hammer|200|203|205
Inlaid Mithril Cylinder|200|213|225
Mithril Plate Pants|205|215|225
Heavy Mithril Pants|205|215|225
Justicar's Boots|205|205|205
Officer's Boots|205|205|205
Prefect's Boots|205|205|205
Sentinel's Boots|205|205|205
Warder's Boots|205|205|205
Heavy Mithril Axe|210|223|235
Steel Plate Helm|210|220|230
Mithril Plate Bracers|210|220|230
Mithril Shield Spike|210|220|230
Mithril Warhammer|210|220|230
Mithril Plate Gloves|215|225|235
Mithril Claws|215|225|235
Mithril Claymore|215|225|235
Ornate Mithril Gloves|215|225|235
Ornate Mithril Pants|215|225|235
Shining Mithril Breastplate|215|225|235
Shining Mithril Pauldrons|215|225|235
Truesilver Gauntlets|220|230|240
Blue Glittering Axe|220|233|245
Ornate Mithril Shoulders|220|230|240
Shining Mithril Boots|220|230|240
Heavy Mithril Breastplate|225|235|245
Mithril Coif|225|235|245
Wicked Mithril Blade|225|238|250
Orcish War Leggings|225|235|245
Big Black Mace|230|243|255
Dense Grinding Stone|230|233|235
Dense Sharpening Stone|230|233|235
Dense Weightstone|230|233|235
Heavy Mithril Boots|230|240|250
Justicar's Pauldrons|230|240|250
Mithril Plate Shoulders|230|240|250
Mithril Spurs|230|240|250
Mithril Stiletto|230|240|250
Officer's Pauldrons|230|240|250
Prefect's Pauldrons|230|240|250
Sentinel's Pauldrons|230|240|250
Warder's Pauldrons|230|240|250
Heavy Mithril Helm|230|240|250
Ornate Mithril Breastplate|235|245|255
The Shatterer|235|248|260
Charged Mithril Battleaxe|235|245|255
Shining Mithril Helm|235|245|255
Ornate Mithril Boots|240|250|260
Ornate Mithril Helm|240|250|260
Truesilver Breastplate|240|250|260
Dazzling Mithril Rapier|240|253|265
Shining Mithril Gauntlet|240|250|260
Shining Mithril Pants|240|250|260
Phantom Blade|245|258|270
Runed Mithril Hammer|245|258|270
Thorium Armor|245|255|265
Thorium Belt|245|255|265
Arcanite Rod|250|255|260
Arcanite Skeleton Key|250|255|260
Blight|250|263|275
Justicar's Wristguards|250|263|275
Officer's Wristguards|250|263|275
Prefect's Wristguards|250|263|275
Sentinel's Wristguards|250|263|275
Warder's Wristguards|250|263|275
Thorium Bracers|250|260|270
Ebon Shiv|255|268|280
Radiant Belt|255|265|275
Justicar's Gloves|255|255|255
Officer's Gloves|255|255|255
Prefect's Gloves|255|255|255
Sentinel's Gloves|255|255|255
Warder's Gloves|255|255|255
Thorium Greatsword|260|273|285
Truesilver Champion|260|273|285
Blessed Plate Boots|260|270|280
Blessed Plate Pauldrons|260|270|280
Dark Iron Pulverizer|260|270|280
Imperial Plate Belt|260|270|280
Imperial Plate Shoulders|260|270|280
Justicar's Sabatons|260|270|280
Officer's Sabatons|260|270|280
Prefect's Sabatons|260|270|280
Sentinel's Sabatons|260|270|280
Warder's Sabatons|260|270|280
Blessed Plate Gauntlet|265|275|285
Dark Iron Mail|265|275|285
Imperial Plate Bracers|265|275|285
Radiant Breastplate|265|275|285
Bleakwood Hew|270|283|295
Inlaid Thorium Hammer|270|283|295
Dark Iron Sunderer|270|280|290
Justicar's Waistguard|270|280|290
Officer's Waistguard|270|280|290
Prefect's Waistguard|270|280|290
Sentinel's Waistguard|270|280|290
Thorium Cestus|270|280|290
Thorium Greatmace|270|280|290
Thorium Shield Spike|270|280|290
Warder's Waistguard|270|280|290
Dawn's Edge|275|288|300
Ornate Thorium Handaxe|275|288|300
Blessed Plate Bracers|275|285|295
Dark Iron Shoulders|275|285|295
Imperial Plate Gauntlets|275|285|295
Thorium Boots|275|285|295
Thorium Helm|275|285|295
Arcanite Blacksmith Hammer|275|278|280
Blazing Rapier|280|293|305
Enchanted Battlehammer|280|293|305
Huge Thorium Battleaxe|280|293|305
Dark Iron Plate|280|290|300
Radiant Gloves|280|290|300
Thorium Poleaxe|280|293|305
Serenity|285|298|310
Dawnbringer Shoulders|285|295|305
Fiery Plate Gauntlets|285|295|305
Girdle of the Dawn|285|295|305
Radiant Boots|285|295|305
Corruption|290|303|315
Volcanic Hammer|290|303|315
Blessed Plate Belt|290|300|310
Blessed Plate Leggings|290|300|310
Bold Dirk|290|300|310
Dark Iron Bracers|290|300|310
Fiery Chain Girdle|290|300|310
Imperial Plate Boots|290|300|310
Imperial Plate Helm|290|300|310
Radiant Circlet|290|300|310
Clutchlord's Grips|290|293|295
Goregasher Grips|290|293|295
Blessed Plate Helm|295|305|315
Imperial Plate Chest|295|305|315
Runic Plate Boots|295|305|315
Runic Plate Shoulders|295|305|315
Thorium Leggings|295|305|315
Clutchlord's Support|295|298|300
Goregasher Support|295|298|300
Clutchlord's Stompers|295|298|300
Goregasher Stompers|295|298|300
Blessed Plate Chest|300|310|320
Imperial Plate Leggings|300|310|320
Radiant Leggings|300|310|320
Runic Plate Helm|300|310|320
Annihilator|300|305|315
Blackguard|300|305|315
Ebon Hand|300|305|315
Elemental Sharpening Stone|300|300|300
Master Forge|300|300|300
Nightfall|300|305|315
Runic Breastplate|305|315|325
Runic Plate Leggings|305|315|325
Whitesoul Helm|310|320|330
Azerothium Legplates|310|318|325
Depleted Thorium Sabatons|310|318|325
Evergreen Shield|310|318|325
Forest Defender's Axe|310|318|325
Greenhammer|310|318|325
Heavy Thorium Gauntlets|310|318|325
Ironwood Blade|310|318|325
Dark Iron Brazier|315|315|315
Heavy Obsidian Belt|320|330|340
Light Obsidian Belt|320|330|340
Arcanite Champion|320|330|340
Arcanite Reaper|320|330|340
Bagh Nakh|320|330|340
Black Amnesty|320|330|340
Black Grasp of the Destroyer|320|330|340
Blackfury|320|330|340
Bloodsoul Breastplate|320|330|340
Bloodsoul Gauntlets|320|330|340
Bloodsoul Shoulders|320|330|340
Breastplate of Salvation|320|330|340
Champion's Legplates|320|330|340
Dark Iron Boots|320|330|340
Dark Iron Destroyer|320|330|340
Dark Iron Gauntlets|320|330|340
Dark Iron Helm|320|330|340
Dark Iron Leggings|320|330|340
Dark Iron Reaver|320|330|340
Darkrune Breastplate|320|330|340
Darkrune Gauntlets|320|330|340
Darkrune Helm|320|330|340
Darksoul Breastplate|320|330|340
Darksoul Leggings|320|330|340
Darksoul Shoulders|320|330|340
Enchanted Thorium Breastplate|320|330|340
Enchanted Thorium Helm|320|330|340
Enchanted Thorium Leggings|320|330|340
Enriched Thorium Breastplate|320|330|340
Enriched Thorium Helm|320|330|340
Enriched Thorium Leggings|320|330|340
Fiery Chain Shoulders|320|330|340
Frostguard|320|330|340
Gloves of the Dawn|320|330|340
Hammer of the Titans|320|330|340
Heartseeker|320|330|340
Icebane Bracers|320|330|340
Icebane Breastplate|320|330|340
Icebane Gauntlets|320|330|340
Jagged Obsidian Shield|320|330|340
Legionite Glaive|320|330|340
Lionheart Helm|320|330|340
Martyr's Legplates|320|330|340
Masterwork Stormhammer|320|330|340
Obsidian Mail Tunic|320|330|340
Persuader|320|330|340
Sageblade|320|330|340
Stalwart Helm|320|330|340
Stormcarver|320|330|340
Stronghold Gauntlets|320|330|340
Thick Obsidian Breastplate|320|330|340
Titanic Leggings|320|330|340
Blood Talon|325|338|350
Darkspear|325|338|350
Sulfuron Hammer|325|338|350
]],
}
